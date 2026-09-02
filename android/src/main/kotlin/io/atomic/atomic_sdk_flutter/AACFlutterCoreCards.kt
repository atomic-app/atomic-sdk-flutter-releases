package io.atomic.atomic_sdk_flutter

import io.atomic.aaccore.AACCore
import io.atomic.aaccore.ContainerAction
import io.atomic.aaccore.ContainerConfiguration
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreCardFilters
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreCardSerializer
import io.atomic.atomic_sdk_flutter.utils.asListOfType
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch

/**
 * Serves a host that draws the cards itself: it reports a stream container's cards for as long as
 * the host observes it, and carries out the actions the host takes on a card.
 *
 * Each observer subscribes to the feed of the container it watches, with the filters, the polling
 * interval and the runtime variables the host asked for, and reports the cards that feed carries.
 * A feed the engine could not load is reported as no cards at all, which is how the host is told the
 * feed is unavailable to it.
 *
 * [onCardsChanged] receives an observer's token and its cards, or null for a feed that could not be
 * loaded, on the main thread.
 *
 * Observers are held here so that the host can stop one by its token, and so that the end of a
 * session or of the host can stop all of them; a subscription nobody stops keeps polling the
 * container for the rest of the process.
 */
class AACFlutterCoreCards(
  private val onCardsChanged: (String, List<Map<String, Any?>>?) -> Unit
) {

  private val logger = AACFlutterLogger()

  // The engine's own subscription token for each observer, held so the subscription can be canceled
  // and so that an update reported for an observer that has stopped can be recognized.
  // Created, read and removed on the main thread only: the channel calls that start and stop
  // observers arrive there, and every feed the engine reports is handed to the main thread before it
  // is looked up here.
  private val subscriptionTokens = mutableMapOf<String, String>()
  private var observersStarted = 0

  /**
   * Starts observing the cards of [containerId] and reports the token naming the observer.
   *
   * [configJson] is the wire's observer configuration: the values the host has resolved for the
   * container's runtime variables, whether resolving them is reported to analytics, how long the
   * host has to resolve them, the filters narrowing which cards are reported, and how often the feed
   * is refreshed while the transport polls.
   */
  fun observe(containerId: String, configJson: Map<*, *>): String {
    val token = nextToken()
    val hostRuntimeVariables = hostRuntimeVariablesFrom(configJson["runtimeVariables"])
    val configuration = containerConfigurationFrom(containerId, configJson, hostRuntimeVariables)

    val subscriptionToken =
      AACCore.shared.subscribeToUpdatesForContainer(configuration) { cardFeed ->
        // The engine reports a feed from its own thread, so its cards are serialized there and only
        // the finished wire crosses to the main thread.
        val wireCards = cardFeed?.cardInstances?.map { card ->
          AACFlutterCoreCardSerializer.wireCardFrom(card, hostRuntimeVariables)
        }
        onMainThread { report(token, wireCards) }
      }

    // Recorded once the engine has taken the subscription, so a subscription that could not start
    // leaves nothing behind to stop. No update can be missed by recording it this late: the engine
    // reports from its own thread and every update is handed to the main thread, which is running
    // this until it returns.
    subscriptionTokens[token] = subscriptionToken
    return token
  }

  /**
   * Stops the observer [token] names and reports whether it named one. An observer already stopped,
   * including by the end of a session, is no longer known, which is answered the same way as a token
   * that never named an observer.
   */
  fun stopObserving(token: String): Boolean {
    val subscriptionToken = subscriptionTokens.remove(token) ?: return false
    AACCore.shared.unsubscribeToUpdatesForContainer(subscriptionToken)
    return true
  }

  /**
   * Stops every observer and forgets them, which is what the end of a session and the loss of the
   * host both call for. Stopping one of them afterwards reports that it is not known, and no
   * subscription is left running.
   */
  fun stopAll() {
    subscriptionTokens.values.forEach { AACCore.shared.unsubscribeToUpdatesForContainer(it) }
    subscriptionTokens.clear()
  }

  /**
   * Carries out an action the host took on a card, and answers [result] with how it went.
   *
   * [actionTypeName] is the wire's name for the action and [actionArgument] is what that action
   * carries: nothing for dismissing a card, the snooze interval in seconds for snoozing one, and the
   * name of the button pressed with the values submitted for submitting one. An argument that is not
   * what its action needs is reported as a failed call, which is how this call has always reported
   * one it could not read.
   */
  fun performAction(
    containerId: String,
    cardInstanceId: String,
    actionTypeName: String,
    actionArgument: Any?,
    result: Result
  ) {
    val action = when (actionTypeName) {
      "Dismiss" -> ContainerAction.DismissCard(cardInstanceId)
      "Snooze" -> ContainerAction.SnoozeCard(cardInstanceId, snoozeSecondsFrom(actionArgument))
      "Submit" -> submitActionFrom(cardInstanceId, actionArgument)
      else -> {
        // An action the wire does not know has always been reported this way, with the reason in
        // the slot a channel error carries its code.
        result.error("Action type not found.", "Failed to execute card action.", null)
        return
      }
    }

    AACCore.shared.performActionOn(containerId, action) { succeeded ->
      // The engine reports from its own thread, and a channel call may only be answered from the
      // main one. The engine reports whether the action was taken and nothing more, so a network
      // failure and the platform refusing the action are reported alike.
      onMainThread { result.success(if (succeeded) "Success" else "DataError") }
    }
  }

  /**
   * Reports [cards] for the observer [token] names, unless it has stopped. Runs on the main thread,
   * which is the only thread the host can be called from and the one the observers are kept on.
   */
  private fun report(token: String, cards: List<Map<String, Any?>>?) {
    // An update already on its way when its observer stopped belongs to nobody.
    if (!subscriptionTokens.containsKey(token)) {
      return
    }
    try {
      onCardsChanged(token, cards)
    } catch (e: Exception) {
      // A feed that could not be delivered is not worth ending the host app for.
      logger.error(e)
    }
  }

  /**
   * Builds the container configuration the engine subscribes with.
   *
   * Both of the wire's intervals are given in seconds and the engine measures them in milliseconds.
   * A value the wire does not carry is left as the engine has it, which is the same default the wire
   * documents. The transport is left alone too, so the host's own choice of API protocol decides it
   * for every container alike, and so is the display mode the engine tags runtime variable analytics
   * with, since an observer draws no cards of its own to report a mode for.
   */
  private fun containerConfigurationFrom(
    containerId: String,
    configJson: Map<*, *>,
    hostRuntimeVariables: Map<String, String>?
  ): ContainerConfiguration {
    val filtersJson = (configJson["filters"] as? List<*>)?.asListOfType<Map<String, *>>()
    val filters = filtersJson
      ?.let { AACFlutterCoreCardFilters.cardListFiltersFrom(it) }
      ?: emptyList()

    return ContainerConfiguration(containerId, filters).apply {
      (configJson["pollingInterval"] as? Number)?.let { pollingIntervalSeconds ->
        pollingIntervalInMilli = millisFromSeconds(pollingIntervalSeconds)
          .coerceIn(MINIMUM_POLLING_INTERVAL_MILLIS, Int.MAX_VALUE.toLong())
          .toInt()
      }
      (configJson["runtimeVariableResolutionTimeout"] as? Number)?.let { timeoutSeconds ->
        runtimeVariableResolutionTimeout = millisFromSeconds(timeoutSeconds)
      }
      (configJson["runtimeVariableAnalytics"] as? Boolean)?.let {
        runtimeVariableAnalyticsEnabled = it
      }

      // The engine asks for the values of a card's runtime variables only when it has somewhere to
      // ask, and commits the values the cards were authored with when it has not, so a host that
      // resolved nothing is left alone. Every value the host gave applies to every card that
      // declares that variable, and a card that declares none of them is returned untouched.
      if (hostRuntimeVariables != null) {
        cardDidRequestRunTimeVariablesHandler = { _, cards, completion ->
          completion(
            cards.map { card ->
              hostRuntimeVariables.entries.fold(card) { resolvedCard, (name, value) ->
                resolvedCard.resolve(name, value)
              }
            }
          )
        }
      }
    }
  }

  /**
   * The values the host resolved for the container's runtime variables, or null when it resolved
   * none.
   *
   * A runtime variable is named in text and resolved to text, so an entry of any other shape is not
   * one and is left out rather than carried on as one. Resolving no variables at all is the same as
   * the host offering nothing to resolve them with.
   */
  private fun hostRuntimeVariablesFrom(runtimeVariablesJson: Any?): Map<String, String>? {
    val runtimeVariables = runtimeVariablesJson as? Map<*, *> ?: return null
    return runtimeVariables.entries
      .mapNotNull { (name, value) ->
        if (name !is String || value !is String) {
          logger.warn(
            "A resolved runtime variable was ignored, because a variable and its value must both " +
              "be text: $name."
          )
          return@mapNotNull null
        }
        name to value
      }
      .toMap()
      .takeIf { it.isNotEmpty() }
  }

  /** How long a card is snoozed for, in the seconds the wire carries and the engine takes. */
  private fun snoozeSecondsFrom(actionArgument: Any?): Int =
    (actionArgument as? Number)?.toInt()
      ?: throw IllegalArgumentException(
        "A snooze action must carry how long the card is snoozed for, in seconds."
      )

  /**
   * The action submitting a card, which carries the button that was pressed and the values submitted
   * with it. A submitted value keeps the type the host gave it, and one the host left empty is not a
   * value.
   */
  private fun submitActionFrom(cardInstanceId: String, actionArgument: Any?): ContainerAction {
    val argument = actionArgument as? List<*>
      ?: throw IllegalArgumentException(
        "A submit action must carry the button that was pressed and the values submitted with it."
      )
    val buttonName = argument.getOrNull(0) as? String
      ?: throw IllegalArgumentException("A submit action must name the button that was pressed.")
    val submittedValuesJson = argument.getOrNull(1) as? Map<*, *>
      ?: throw IllegalArgumentException("A submit action must carry the values submitted with it.")

    val submittedValues = submittedValuesJson.entries
      .mapNotNull { (name, value) ->
        if (name !is String || value == null) {
          logger.warn("A submitted value was left out, because it must be named and have a value.")
          return@mapNotNull null
        }
        name to value
      }
      .toMap()

    return ContainerAction.SubmitCard(cardInstanceId, buttonName, submittedValues)
  }

  /**
   * Mints the token naming an observer. The host holds it as an opaque string, so it need only be
   * unique among the observers this session started. Minted on the main thread, with the rest of the
   * bookkeeping.
   */
  private fun nextToken(): String {
    observersStarted += 1
    return "AACFlutterStreamContainerObserver-$observersStarted"
  }

  private fun millisFromSeconds(seconds: Number): Long = seconds.toLong() * MILLIS_PER_SECOND

  private fun onMainThread(action: () -> Unit) {
    CoroutineScope(Dispatchers.Main + NonCancellable).launch { action() }
  }

  private companion object {
    const val MILLIS_PER_SECOND = 1000L

    /** The wire documents a polling interval of at least one second; a shorter one becomes it. */
    const val MINIMUM_POLLING_INTERVAL_MILLIS = 1000L
  }
}
