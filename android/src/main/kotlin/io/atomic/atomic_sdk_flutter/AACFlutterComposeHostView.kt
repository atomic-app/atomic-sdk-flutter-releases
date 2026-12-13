package io.atomic.atomic_sdk_flutter

import android.content.Context
import android.content.ContextWrapper
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.annotation.VisibleForTesting
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsAnimationCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.lifecycle.setViewTreeViewModelStoreOwner
import androidx.savedstate.SavedStateRegistry
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import io.atomic.aaccore.model.publicApi.RuntimeVariableResolutionCard
import io.atomic.actioncards.publicinterface.AACCardCustomAction
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.actioncards.publicinterface.StreamContainerHandlers
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterComposeContainerSettings
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreCardFilters
import io.atomic.atomic_sdk_flutter.utils.asListOfType
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch

/**
 * Base for the platform views that host a card engine container.
 *
 * The base owns everything the containers demand from a host and everything the
 * per-view channel contract expects, so a concrete view only supplies the composable
 * content:
 *
 * - An Activity-derived Context. The containers register for Activity results at first
 *   composition and their overlays attach to the Activity's content view, so a Context
 *   that does not unwrap to a [ComponentActivity] cannot host them and view creation
 *   fails saying so.
 * - ViewTree owners, one set per composition. The containers resolve their view models
 *   through the hosting view tree, and a view model's feed subscription ends only when its
 *   store clears, so each view carries its own owners and clears them on disposal rather
 *   than borrowing the Activity's, which would share view models between views on one
 *   container and leak the subscription until the Activity died.
 * - An inset boundary. The containers pad themselves with the window's safe-drawing insets
 *   as if they spanned the window, while the host framework has already positioned this
 *   view inside its own layout, so the boundary consumes window insets before they reach
 *   the composition. Text input loses nothing: the engine reads no IME insets, and
 *   keyboard avoidance stays with the host layout on every platform.
 *
 * Reloading is a composition epoch: the engine has no reload call and pins its transport,
 * intervals and handlers when a container's view models are first built, so refresh and
 * updateVariables end the current epoch (destroying the owners, which clears the view
 * models and with them the feed subscription) and start a fresh one. Filters are the one
 * update the engine applies in place, so applyFilters recomposes with a changed
 * configuration instead.
 */
internal abstract class AACFlutterComposeHostView(
  context: Context,
  viewType: String,
  viewId: Int,
  binaryMessenger: BinaryMessenger,
  private val settings: AACFlutterComposeContainerSettings,
  private val cardEvents: AACFlutterCoreCardEvents
) : PlatformView {

  private val logger = AACFlutterLogger()
  private val activity: ComponentActivity = componentActivityFrom(context)

  // The stable view the platform-view contract holds for this view's whole life; each
  // composition epoch swaps a ComposeView child in and out of it.
  private val host = FrameLayout(activity)

  private val channel = MethodChannel(binaryMessenger, "$viewType/$viewId")

  // Host-owned so applyFilters can recompose the content with a changed configuration, and
  // so filters survive an epoch rebuild.
  private val configurationState = mutableStateOf(settings.configuration)

  private var disposed = false
  private var epoch: CompositionEpoch? = null
  private val pendingRuntimeVariableRequests = mutableListOf<PendingRuntimeVariableRequest>()

  protected val containerId: String get() = settings.containerId

  /**
   * The value concrete views pass as the engine composables' key parameter. Unique per
   * platform-view instance, so two views on one container can never resolve the same view
   * model even if a host mounts them side by side.
   */
  protected val composableKey: String = "flutter-view-$viewId"

  // Delivered on the main thread by the card-event bridge; the payload becomes the wire's
  // cardEvent envelope.
  private val cardEventHandler: (Map<String, Any?>) -> Unit = { payload ->
    channel.invokeMethod("didTriggerCardEvent", mapOf("cardEvent" to payload))
  }

  private val handlers = StreamContainerHandlers(
    linkButtonWithPayloadActionHandler = { action ->
      reportCustomAction("didTapLinkButton", action)
      // The wire is fire-and-forget, so no subview action is returned and a subview the
      // tap came from stays open.
      null
    },
    submitButtonWithPayloadActionHandler = { action ->
      reportCustomAction("didTapSubmitButton", action)
    },
    cardDidRequestRunTimeVariablesHandler = { _, cards, completion ->
      onRuntimeVariablesRequested(cards, completion)
    }
  )

  init {
    installInsetBoundary()
    channel.setMethodCallHandler(::onMethodCall)
    cardEvents.register(settings.containerId, cardEventHandler)
    startEpoch()
    // Posted rather than sent inline so the Dart side has attached its handler for this
    // view's channel by the time the message arrives.
    onMainThread { channel.invokeMethod("viewLoaded", null) }
  }

  /**
   * The composable content this view hosts. Invoked from the base's composition with the
   * current configuration and the shared handlers; a concrete view passes both to its
   * engine composable along with [containerId] and [composableKey].
   */
  @Composable
  protected abstract fun Content(
    configuration: StreamContainerConfiguration,
    handlers: StreamContainerHandlers
  )

  override fun getView(): FrameLayout = host

  override fun dispose() {
    disposed = true
    cardEvents.unregister(settings.containerId, cardEventHandler)
    channel.setMethodCallHandler(null)
    // A request still waiting on the host is answered with its original cards, so the
    // engine falls back to the authored defaults now instead of waiting out its resolution
    // timeout against a view that has gone.
    val pending = pendingRuntimeVariableRequests.toList()
    pendingRuntimeVariableRequests.clear()
    pending.forEach { it.completion(it.cards) }
    endEpoch()
  }

  // MARK: Composition epochs

  private class CompositionEpoch(val composeView: ComposeView, val ownerScope: OwnerScope)

  private fun startEpoch() {
    val ownerScope = OwnerScope(activity.lifecycle)
    ownerScope.start()
    val composeView = ComposeView(activity).apply {
      setViewTreeLifecycleOwner(ownerScope)
      setViewTreeViewModelStoreOwner(ownerScope)
      setViewTreeSavedStateRegistryOwner(ownerScope)
      // Composition ends when the epoch's lifecycle does, not on window detach: the host
      // framework may detach and reattach the view while it stays alive.
      setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
      setContent { Content(configurationState.value, handlers) }
    }
    host.addView(
      composeView,
      FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.MATCH_PARENT
      )
    )
    epoch = CompositionEpoch(composeView, ownerScope)
  }

  private fun endEpoch() {
    val current = epoch ?: return
    epoch = null
    // Destroying the owners first disposes the composition and clears the view models,
    // which is what ends the container's feed subscription; the dead view is removed after.
    current.ownerScope.destroy()
    host.removeView(current.composeView)
  }

  private fun rebuildComposition() {
    endEpoch()
    startEpoch()
  }

  // MARK: Inbound channel

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "applyFilters" -> {
        applyFilters(call.arguments)
        result.success(true)
      }
      // The engine has no in-place reload and pins everything but filters when a
      // container's view models are built, so both reload-shaped commands rebuild the
      // composition: the fresh view models refetch the feed, ask the host to resolve
      // runtime variables again, and reload the theme, which is also how the sibling
      // platform reloads.
      "refresh", "updateVariables" -> {
        rebuildComposition()
        result.success(true)
      }
      else -> result.error(
        ERROR_CODE_UNSUPPORTED_CHANNEL_COMMAND,
        "Unsupported command: ${call.method}",
        "Failed to process channel command"
      )
    }
  }

  private fun applyFilters(argumentsRaw: Any?) {
    val filtersJson = (argumentsRaw as? List<*>)?.firstOrNull()?.asListOfType<Map<String, *>>()
      ?: emptyList()
    val filters = AACFlutterCoreCardFilters.cardListFiltersFrom(filtersJson)
    // Replaces whatever was applied before, including filters set at creation, and an
    // empty list clears them: the wire's calls are replace-all, never incremental.
    configurationState.value =
      configurationState.value.copy(filters = filters.takeIf { it.isNotEmpty() })
  }

  // MARK: Custom actions

  private fun reportCustomAction(method: String, action: AACCardCustomAction) {
    onMainThread {
      channel.invokeMethod(
        method,
        mapOf(
          "cardInstanceId" to action.cardInstanceId,
          "containerId" to action.streamContainerId,
          "actionPayload" to action.payload
        )
      )
    }
  }

  /**
   * Sends the documented size report. Concrete views that size themselves to their content
   * call this from their size observation; the stream container never does, since it
   * fills whatever bounds it is given.
   */
  protected fun reportSizeChanged(width: Int, height: Int) {
    onMainThread {
      if (disposed) {
        return@onMainThread
      }
      channel.invokeMethod("sizeChanged", mapOf("width" to width, "height" to height))
    }
  }

  // MARK: Runtime variables

  private class PendingRuntimeVariableRequest(
    val cards: List<RuntimeVariableResolutionCard>,
    val completion: (List<RuntimeVariableResolutionCard>) -> Unit
  )

  private fun onRuntimeVariablesRequested(
    cards: List<RuntimeVariableResolutionCard>,
    completion: (List<RuntimeVariableResolutionCard>) -> Unit
  ) {
    if (cards.isEmpty()) {
      completion(cards)
      return
    }
    onMainThread {
      if (disposed) {
        completion(cards)
        return@onMainThread
      }
      val request = PendingRuntimeVariableRequest(cards, completion)
      pendingRuntimeVariableRequests += request
      channel.invokeMethod(
        "requestRuntimeVariables",
        runtimeVariableRequestPayload(cards),
        object : MethodChannel.Result {
          override fun success(result: Any?) {
            complete(request, resolvedCardsFrom(result, cards))
          }

          override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            // The cards keep their authored defaults; the failure is the host's own reply,
            // so it is logged rather than rethrown at the engine.
            logger.warn(
              "The host reported an error resolving runtime variables, so default values " +
                "are used: $errorCode ${errorMessage ?: ""}"
            )
            complete(request, cards)
          }

          override fun notImplemented() {
            complete(request, cards)
          }
        }
      )
    }
  }

  /**
   * Completes [request] once. A request already completed, including by disposal answering
   * every pending request, is not completed again when its channel reply arrives late.
   */
  private fun complete(
    request: PendingRuntimeVariableRequest,
    cards: List<RuntimeVariableResolutionCard>
  ) {
    if (!pendingRuntimeVariableRequests.remove(request)) {
      return
    }
    request.completion(cards)
  }

  private fun runtimeVariableRequestPayload(
    cards: List<RuntimeVariableResolutionCard>
  ): Map<String, Any?> = mapOf(
    "cardsToResolve" to cards.map { card ->
      mapOf(
        "lifecycleId" to card.lifecycleId,
        "runtimeVariables" to card.runtimeVariables.map { (name, value) ->
          mapOf("name" to name, "defaultValue" to value)
        }
      )
    }
  )

  /**
   * Folds the host's reply back onto the cards, matched by lifecycle id as the wire has
   * always been matched. A reply of any other shape, and any entry in it that is not a
   * named text value, leaves the affected cards with their defaults.
   */
  private fun resolvedCardsFrom(
    result: Any?,
    cards: List<RuntimeVariableResolutionCard>
  ): List<RuntimeVariableResolutionCard> {
    val resolvedJson = result?.asListOfType<Map<String, *>>() ?: return cards
    return cards.map { card ->
      resolvedJson
        .filter { it["lifecycleId"] == card.lifecycleId }
        .flatMap { it["runtimeVariables"]?.asListOfType<Map<*, *>>() ?: emptyList() }
        .fold(card) { resolved, variableJson ->
          val name = variableJson["name"] as? String
          val value = variableJson["runtimeValue"] as? String
          if (name != null && value != null) resolved.resolve(name, value) else resolved
        }
    }
  }

  // MARK: Host plumbing

  private fun installInsetBoundary() {
    // The containers pad themselves with the window's safe-drawing insets as if they
    // spanned the window, while the host framework has already positioned this view inside
    // its own layout; consuming the insets here prevents that double padding. Text input
    // loses nothing, because the engine reads no IME insets at all.
    ViewCompat.setOnApplyWindowInsetsListener(host) { _, _ -> WindowInsetsCompat.CONSUMED }
    // Compose also refreshes its insets from the animation dispatch, which the listener
    // above never sees; without stopping it too, system bars animating back in after a
    // full-screen flow would re-deliver their insets and reintroduce the padding.
    ViewCompat.setWindowInsetsAnimationCallback(
      host,
      object : WindowInsetsAnimationCompat.Callback(DISPATCH_MODE_STOP) {
        override fun onProgress(
          insets: WindowInsetsCompat,
          runningAnimations: MutableList<WindowInsetsAnimationCompat>
        ): WindowInsetsCompat = insets
      }
    )
  }

  private fun componentActivityFrom(context: Context): ComponentActivity {
    var current: Context? = context
    while (current is ContextWrapper) {
      if (current is ComponentActivity) {
        return current
      }
      current = current.baseContext
    }
    throw IllegalStateException(
      "Cannot create an Atomic container: the hosting Context does not belong to a " +
        "ComponentActivity. The app's main activity must extend AACFlutterActivity (or " +
        "FlutterFragmentActivity)."
    )
  }

  private fun onMainThread(action: () -> Unit) {
    CoroutineScope(Dispatchers.Main + NonCancellable).launch { action() }
  }

  /** The owners of one composition epoch. */
  @VisibleForTesting(otherwise = VisibleForTesting.PRIVATE)
  internal class OwnerScope(
    private val hostLifecycle: Lifecycle
  ) : LifecycleOwner, ViewModelStoreOwner, SavedStateRegistryOwner {
    private val lifecycleRegistry = LifecycleRegistry(this)
    private val savedStateRegistryController = SavedStateRegistryController.create(this)

    // ON_CREATE and ON_DESTROY belong to the epoch.
    private val hostObserver = LifecycleEventObserver { _, event ->
      when (event) {
        Lifecycle.Event.ON_START,
        Lifecycle.Event.ON_RESUME,
        Lifecycle.Event.ON_PAUSE,
        Lifecycle.Event.ON_STOP -> lifecycleRegistry.handleLifecycleEvent(event)
        else -> Unit
      }
    }

    override val lifecycle: Lifecycle get() = lifecycleRegistry
    override val viewModelStore = ViewModelStore()
    override val savedStateRegistry: SavedStateRegistry
      get() = savedStateRegistryController.savedStateRegistry

    fun start() {
      savedStateRegistryController.performRestore(null)
      lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_CREATE)
      hostLifecycle.addObserver(hostObserver)
    }

    fun destroy() {
      hostLifecycle.removeObserver(hostObserver)
      lifecycleRegistry.handleLifecycleEvent(Lifecycle.Event.ON_DESTROY)
      viewModelStore.clear()
    }
  }

  private companion object {
    const val ERROR_CODE_UNSUPPORTED_CHANNEL_COMMAND = "01"
  }
}
