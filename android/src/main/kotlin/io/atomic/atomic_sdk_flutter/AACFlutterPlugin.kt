package io.atomic.atomic_sdk_flutter

import io.atomic.atomic_sdk_flutter.helpers.AACFlutterSessionDelegate
import io.atomic.atomic_sdk_flutter.helpers.SessionDelegateCallback
import io.atomic.atomic_sdk_flutter.utils.asListOfType
import io.atomic.atomic_sdk_flutter.utils.asStringMap
import io.atomic.atomic_sdk_flutter.utils.asStringMapOfType
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.FlutterPlugin.FlutterPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch

/**
 * Flutter plugin for Atomic SDK on Android
 * AACFlutterPlugin is the entry point between Flutter and Android by using a
 * Flutter Method Channel.
 **/
class AACFlutterPlugin : FlutterPlugin, MethodCallHandler {

  private val coreSession = AACFlutterCoreSession()
  private lateinit var channel: MethodChannel
  private val flutterLogger = AACFlutterLogger()
  // Registered, replaced and read only from the main thread: the channel calls that register it and
  // answer its requests all arrive there, and the token requests the engine raises on its own
  // threads are hopped to it before they reach this field.
  private var flutterSessionDelegate: AACFlutterSessionDelegate? = null

  /**
   * Whether a Flutter engine is attached, and with it whether [channel] can still carry a message.
   *
   * Set from the engine's attach and detach callbacks, and read where a token request lands after
   * its hop to the main thread, so every access is on that one thread: a request checked there
   * cannot race the detach that clears this, and one arriving after the engine has gone is answered
   * without a token instead of being sent nowhere.
   */
  private var isAttached = false

  /** Reports the session engine's events on the SDK-event wire. */
  private val coreSDKEvents = AACFlutterCoreSDKEvents { sdkEventJson ->
    channel.invokeMethod("onSDKEvent", mapOf("sdkEventJson" to sdkEventJson))
  }

  /** Reports a stream container's card count to the host for as long as it observes one. */
  private val coreCardCount = AACFlutterCoreCardCount { identifier, cardCount ->
    channel.invokeMethod(
      "cardCountChanged",
      mapOf("identifier" to identifier, "cardCount" to cardCount)
    )
  }

  /**
   * Reports a stream container's cards to the host for as long as it observes one, and performs the
   * actions the host takes on them.
   */
  private val coreCards = AACFlutterCoreCards { identifier, cards ->
    channel.invokeMethod(
      "onStreamContainerObserved",
      mapOf("identifier" to identifier, "cards" to cards)
    )
  }

  /** Reconstructs the per-view card events the platform views report to the host. */
  private val coreCardEvents = AACFlutterCoreCardEvents()

  override fun onAttachedToEngine(binding: FlutterPluginBinding) {
    channel = MethodChannel(binding.binaryMessenger, SESSION_CHANNEL)
    channel.setMethodCallHandler(this)

    val singleCardViewFactory =
      AACFlutterSingleCardViewFactory(binding.binaryMessenger, coreCardEvents)
    binding
      .platformViewRegistry
      .registerViewFactory("io.atomic.sdk.singleCard", singleCardViewFactory)

    val streamContainerFactory =
      AACFlutterStreamContainerFactory(binding.binaryMessenger, coreCardEvents)
    binding
      .platformViewRegistry
      .registerViewFactory("io.atomic.sdk.streamContainer", streamContainerFactory)

    val horizontalContainerFactory =
      AACFlutterHorizontalContainerViewFactory(binding.binaryMessenger, coreCardEvents)
    binding
      .platformViewRegistry
      .registerViewFactory("io.atomic.sdk.horizontalContainer", horizontalContainerFactory)

    val modalContainerFactory =
      AACFlutterModalContainerViewFactory(binding.binaryMessenger, coreCardEvents)
    binding
      .platformViewRegistry
      .registerViewFactory("io.atomic.sdk.modalContainer", modalContainerFactory)

    // Set once the channel and the view factories are in place, so that a token request is only
    // sent on a channel that is ready to carry it.
    isAttached = true
  }

  override fun onDetachedFromEngine(binding: FlutterPluginBinding) {
    // Cleared before anything else: the engine asks for tokens from its own thread, so nothing
    // may reach the channel from here on.
    isAttached = false
    channel.setMethodCallHandler(null)
    // There is no host left to report to, and the channel this reported on is going away.
    coreSDKEvents.stop()
    // The views usually unregister themselves on dispose; this is the backstop for the
    // engine going away first. Not part of releaseSessionState, because a logout must not
    // forget handlers whose views are still mounted.
    coreCardEvents.stopAll()

    val hadSession = flutterSessionDelegate != null
    releaseSessionState()

    // The session would otherwise outlive the engine. It holds the token delegate this plugin
    // registered, and through it this channel and the engine the channel belongs to, and it keeps
    // asking that delegate for tokens no host is left to answer, which the engine reads as a host
    // failing to supply one and so retries for as long as the process lives. Ending the session
    // releases that graph and stops the retries.
    try {
      coreSession.logout { }
    } catch (e: Exception) {
      flutterLogger.error(e)
    }

    if (hadSession) {
      // Worth reporting because the session ended without the host asking it to, and because
      // analytics events still queued need a token to be sent, which only the host that has gone
      // could have supplied.
      flutterLogger.warn(
        "The Atomic session ended because the Flutter engine detached. Analytics events still " +
          "queued may not have been sent."
      )
    }
  }

  /**
   * Abandons the client-side state that belongs to the session: the token requests still waiting on
   * the host, and the observers reporting to it.
   *
   * A token answering one of those requests belongs to a session that is no longer current, and an
   * observer that nothing stops holds a subscription that keeps polling its container.
   */
  private fun releaseSessionState() {
    flutterSessionDelegate?.clearAllRequests()
    flutterSessionDelegate = null
    coreCardCount.stopAll()
    coreCards.stopAll()
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    when (call.method) {
      "setApiBaseUrl" -> setApiBaseUrl(call, result)
      "initialise" -> initialise(call, result)
      "enableDebugMode" -> enableDebugMode(call, result)
      "logout" -> logout(result)
      "logoutWithNotificationsDeregistered" -> logoutWithNotificationsDeregistered(result)
      "setRequestPolicy" -> setRequestPolicy(call, result)
      "registerDeviceForNotifications" -> registerDeviceForNotifications(call, result)
      "registerStreamContainersForNotifications" -> registerStreamContainersForNotifications(call, result)
      "registerStreamContainersForNotificationsEnabled" -> registerStreamContainersForNotificationsEnabled(call, result)
      "deregisterDeviceForNotifications" -> deregisterDeviceForNotifications(result)
      "notificationFromPushPayload" -> notificationFromPushPayload(call, result)
      "observeCardCount" -> observeCardCount(call, result)
      "stopObservingCardCount" -> stopObservingCardCount(call, result)
      "observeStreamContainer" -> observeStreamContainer(call, result)
      "stopObservingStreamContainer" -> stopObservingStreamContainer(call, result)
      "requestCardCount" -> requestCardCount(call, result)
      "userMetrics" -> userMetrics(call, result)
      "trackPushNotificationReceived" -> trackPushNotificationReceived(call, result)
      "onAuthTokenReceived" -> didReceiveAuthenticationToken(call)
      "setClientAppVersion" -> setClientAppVersion(call, result)
      "setApiProtocol" -> setApiProtocol(call, result)
      "setSessionDelegateRetryInterval" -> setTokenRetryInterval(call, result)
      "setSessionDelegateExpiryInterval" -> setTokenExpiryInterval(call, result)
      "setSessionDelegateTokenUserIdAttribute" -> setTokenUserIdAttribute(call, result)
      "setSessionDelegateRequestTokenImmediately" -> setRequestTokenImmediately(call, result)
      "setSessionDelegate" -> setSessionDelegate(result)
      "updateUser" -> updateUser(call, result)
      "startObservingSDKEvents" -> startObservingSDKEvents(result)
      "stopObservingSDKEvents" -> stopObservingSDKEvents(result)
      "executeCardAction" -> executeCardAction(call, result)
      "sendCustomEvent" -> sendCustomEvent(call, result)
      "flushEvents" -> flushEvents(result)
      "setEventFlushInterval" -> setEventFlushInterval(call, result)
      "registerEmbeddedFonts" -> registerEmbeddedFonts(call, result)
      else -> result.notImplemented()
    }
  }

  private fun sendCustomEvent(call: MethodCall, result: Result) {
    val args = call.arguments as List<*>;
    val eventName = args[0] as String;
    val rawProperties = args[1] as Map<*, *>?;

    coreSession.sendCustomEvent(eventName, rawProperties, result)
  }

  private fun flushEvents(result: Result) {
    coreSession.flushEvents { flushResult ->
      val error = flushResult.toChannelError()
      if (error == null) {
        result.success(true)
      } else {
        result.error(ERROR_CODE_FLUSH_EVENTS, error.message, error.details)
      }
    }
  }

  private fun setEventFlushInterval(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<Number>()
          ?: throw IllegalArgumentException("You must supply an interval when configuring the event flush interval.")
      coreSession.setEventFlushInterval(parameters[0].toLong())
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_SET_EVENT_FLUSH_INTERVAL,
        e.message,
        "Failed to set the event flush interval."
      )
    }
  }

  private fun updateUser(call: MethodCall, result: Result) {
    try {
      /// call.arguments is from [userSettings.toJsonValue()] in atomic_session.dart
      /// which is a List<Map<String, dynamic>>

      val userSettingsRaw = (call.arguments as? List<Map<String, *>>)?.get(0)
              ?: throw IllegalArgumentException("You must supply a user settings JSON map that will be parsed to an AACUserSettings object.")

      coreSession.updateUser(userSettingsRaw, result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
              ERROR_CODE_UPDATE_USER,
              e.message,
              "Failed to update user with the parsed AACUserSettings object."
      )
    }
  }

  private fun setSessionDelegate(result: Result) {
    if (flutterSessionDelegate == null) {
      flutterSessionDelegate = AACFlutterSessionDelegate()
    }
    flutterSessionDelegate?.clearAllRequests()
    try {
      coreSession.setSessionDelegate { onToken ->
        // The engine's completion takes a token rather than an optional one, so a host that
        // cannot supply one is reported as the empty token the engine reads as a failed attempt.
        requestAuthenticationToken { token -> onToken(token ?: "") }
      }
      result.success(true)
    } catch (e: Exception) {
      result.error(ERROR_SET_SESSION_DELEGATE, e.message, "Failed to set the session delegate.")
    }
  }

  /**
   * Asks the Dart layer for an authentication token on behalf of a session engine.
   *
   * The engine asks from its own thread, while the requests waiting on the host and the method
   * channel are both main-thread only, so the request is registered and sent from there. A detached
   * engine, or a session with no delegate, resolves the request without a token.
   */
  private fun requestAuthenticationToken(onToken: SessionDelegateCallback) {
    CoroutineScope(Dispatchers.Main + NonCancellable).launch {
      if (!isAttached) {
        // Once the engine is gone the channel drops what is sent on it rather than reporting that it
        // could not be delivered, so a request sent there would never be answered: the engine that
        // asked would wait out its timeout and ask again for as long as the session lasts. Answering
        // it here instead is what keeps that from starting.
        flutterLogger.warn(
          "An authentication token was requested after the Flutter engine detached, so it was " +
            "resolved without a token: no host is left to ask."
        )
        onToken(null)
        return@launch
      }
      val delegate = flutterSessionDelegate
      if (delegate == null) {
        onToken(null)
        return@launch
      }
      val identifier = delegate.didRequestNewAuthenticationToken(onToken)
      channel.invokeMethod("authTokenRequested", mapOf("identifier" to identifier))
    }
  }

  private fun setClientAppVersion(call: MethodCall, result: Result) {
    val parameterNames =
      call.arguments.asListOfType<String>()
        ?: throw IllegalArgumentException("You must supply a version string when setting up the client App version")
    coreSession.setClientAppVersion(parameterNames[0])
    result.success(true)
  }

  private fun setApiProtocol(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<String>()
          ?: throw IllegalArgumentException("You must supply an API protocol when configuring the network protocol.")
      coreSession.setApiProtocol(parameters[0])
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_SET_SESSION_DELEGATE,
        e.message,
        "Failed to set API protocol."
      )
    }
  }

  private fun setTokenUserIdAttribute(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<String>()
          ?: throw IllegalArgumentException("You must supply a user ID attribute when configuring the token user ID attribute.")
      coreSession.setTokenUserIdAttribute(parameters[0])
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_SET_TOKEN_USER_ID_ATTRIBUTE,
        e.message,
        "Failed to set token user ID attribute."
      )
    }
  }

  private fun setRequestTokenImmediately(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<Boolean>()
          ?: throw IllegalArgumentException("You must supply a flag when configuring whether an authentication token is requested immediately.")
      coreSession.setRequestTokenImmediately(parameters[0])
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_SET_SESSION_DELEGATE,
        e.message,
        "Failed to set whether an authentication token is requested immediately."
      )
    }
  }
  private fun setTokenRetryInterval(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<Number>()
          ?: throw IllegalArgumentException("You must supply a retry interval when configuring the token retry interval.")
      val retryInterval = parameters[0].toDouble()
      // A negative interval has always been rejected on this wire. The engine reads zero and
      // below as unset (its own default interval), so without this a negative would silently
      // read as unset instead of erroring.
      require(retryInterval >= 0) { "Retry interval must not be smaller than zero." }
      coreSession.setTokenRetryInterval(retryInterval)
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_SET_SESSION_DELEGATE,
        e.message,
        "Failed to set token retry interval."
      )
    }
  }

  private fun setTokenExpiryInterval(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<Number>()
          ?: throw IllegalArgumentException("You must supply an expiry interval when configuring the token expiry interval.")
      val expiryInterval = parameters[0].toDouble()
      // A negative interval has always been rejected on this wire.
      require(expiryInterval >= 0) { "Expiry interval must not be smaller than zero." }
      // The engine has no equivalent setting, so the interval is accepted and recorded as not
      // applying rather than reported as a failure.
      coreSession.reportUnsupportedTokenExpiryInterval()
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_SET_SESSION_DELEGATE,
        e.message,
        "Failed to set token expiry interval."
      )
    }
  }

  private fun didReceiveAuthenticationToken(call: MethodCall) {
    val parameters = call.arguments.asListOfType<String>() ?: throw IllegalArgumentException("You must supply a token and the linked identifier for the session delegate.")
    flutterSessionDelegate?.didReceiveAuthenticationToken(parameters[0], parameters[1])
  }

  private fun trackPushNotificationReceived(call: MethodCall, result: Result) {
    try {
      val parameters = call.arguments as ArrayList<*>
      val payloadRaw = (parameters[0] as Map<*, *>).asStringMapOfType<String>()
        ?: throw IllegalArgumentException("Notification payload was not in the expected format.")
      coreSession.trackPushNotificationReceived(payloadRaw) { outcome ->
        when (outcome) {
          AACPushTrackingOutcome.Tracked -> result.success(true)
          is AACPushTrackingOutcome.NotTracked -> result.error(
            ERROR_CODE_TRACK_PUSH_NOTIFICATION,
            outcome.message,
            pushTrackingWireDetails(outcome.reason, outcome.statusCode)
          )
        }
      }
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_TRACK_PUSH_NOTIFICATION,
        e.message,
        pushTrackingWireDetails(AACPushTrackingFailureReason.InvalidPayload)
      )
    }
  }

  private fun userMetrics(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<String>()
          ?: throw IllegalArgumentException("You must supply a stream container ID and authentication token when requesting user metrics.")
      coreSession.userMetrics(parameters[0], result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(ERROR_CODE_USER_METRICS, e.message, "Failed to request user metrics.")
    }
  }

  private fun requestCardCount(call: MethodCall, result: Result) {
    try {
      val parameters =
        (call.arguments as ArrayList<*>).asListOfType<String>()
          ?: throw IllegalArgumentException("You must supply a stream container ID and authentication token when requesting card count.")
      coreSession.requestCardCount(parameters[0], result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_REQUEST_CARD_COUNT, e.message,
        "Failed to request card count."
      )
    }
  }

  private fun setApiBaseUrl(call: MethodCall, result: Result) {
    try {
      val parameters =
        call.arguments.asListOfType<String>()
          ?: throw IllegalArgumentException("You must supply a valid URL when setting the API base URL.")
      coreSession.setApiBaseUrl(parameters[0])
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_BASE_URL, e.message,
        "Failed to set API base URL. Check the base URL provided matches that specified in the Atomic Workbench."
      )
    }
  }

  private fun initialise(call: MethodCall, result: Result) {
    try {
      val parameters = call.arguments as? List<*>
      val environmentId = parameters?.getOrNull(0) as? String
      val apiKey = parameters?.getOrNull(1) as? String
      if (environmentId == null || apiKey == null) {
        throw IllegalArgumentException("You must supply a valid environment ID and API key when initialising the Atomic SDK.")
      }
      val hostContext = (parameters.getOrNull(2) as? Map<*, *>)?.asStringMap() ?: emptyMap<String, Any?>()
      val loginFollows = parameters.getOrNull(3) as? Boolean ?: false
      coreSession.initialise(environmentId, apiKey, hostContext, loginFollows)
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_INITIALISE, e.message,
        "Failed to initialise SDK with provided environment ID and API key."
      )
    }
  }

  private fun enableDebugMode(call: MethodCall, result: Result) {
    try {
      val arguments =
        call.arguments.asListOfType<Int>()
          ?: throw IllegalArgumentException("You must provide an int value when setting the debug mode.")
      coreSession.enableDebugMode(arguments[0])
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_LOGGING, e.message,
        "Failed to set logging enabled or disabled on the SDK."
      )
    }
  }

  /**
   * Ends the session and answers the channel call once the engine has finished. The engine
   * reports only success, so a failure the host hears comes from a call that would not start;
   * the reply arrives on the main thread, which is where the session posts its completion.
   */
  private fun logout(result: Result) {
    // The requests waiting on the host and the observers running for it all belong to the session
    // that is ending, along with the user the delegate resolved from its tokens.
    releaseSessionState()
    try {
      coreSession.logout { result.success(true) }
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(ERROR_CODE_LOGOUT, e.message, "Failed to logout.")
    }
  }

  /**
   * Ends the session after deregistering this device for push notifications, so notifications
   * stop arriving for the user who signed out.
   *
   * The deregistration runs first, while the session still holds the credentials that name this
   * device, and its failure is logged rather than reported: the wire's contract is that the
   * logout proceeds regardless.
   */
  private fun logoutWithNotificationsDeregistered(result: Result) {
    coreSession.deregisterBeforeLogout {
      logout(result)
    }
  }

  /**
   * Applies the host's request policy, or removes it when the policy is null. The reply carries
   * no outcome: the policy is held engine-wide and consulted as each request is made.
   */
  private fun setRequestPolicy(call: MethodCall, result: Result) {
    val arguments = call.arguments as? List<*>
    val policyJson = arguments?.firstOrNull()
    if (arguments == null || arguments.size != 1 || (policyJson != null && policyJson !is Map<*, *>)) {
      // An argument that cannot be read must not clear a policy that is standing: silently
      // un-pinning would fail in the open direction. The error mirrors the other platform's
      // invalid-argument reply.
      result.error(
        "InvalidArguments",
        "A request policy must be supplied as a single map, or null to remove it.",
        null
      )
      return
    }
    coreSession.setRequestPolicy(policyJson as? Map<*, *>)
    result.success(true)
  }

  private fun registerDeviceForNotifications(call: MethodCall, result: Result) {
    try {
      val parameters = call.arguments.asListOfType<String>() ?: throw IllegalArgumentException("You must provide a device token when registering a device for push notifications.")
      coreSession.registerDeviceForNotifications(parameters[0], result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_REGISTER_DEVICE, e.message,
        "Failed to register device for notifications. Ensure you have provided a valid push token."
      )
    }
  }

  private fun registerStreamContainersForNotifications(call: MethodCall, result: Result) {
    try {
      val arguments = call.arguments.asListOfType<Any>()
        ?: throw IllegalArgumentException("Invalid call arguments for registering stream containers for notifications.")
      val streamContainerIds =
        arguments[0].asListOfType<String>() ?: throw IllegalArgumentException("You must provide an array of stream container IDs when registering stream containers for notifications.")
      coreSession.registerStreamContainersForNotifications(streamContainerIds, null, result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_REGISTER_STREAM, e.message,
        "Failed to register stream container for notifications. Ensure you have provided a valid array of container IDs."
      )
    }
  }

  private fun registerStreamContainersForNotificationsEnabled(call: MethodCall, result: Result) {
    try {
      val arguments = call.arguments.asListOfType<Any>()
        ?: throw IllegalArgumentException("Invalid call arguments for registering stream containers for notifications.")
      val streamContainerIds =
        arguments[0].asListOfType<String>() ?: throw IllegalArgumentException("You must provide an array of stream container IDs when registering stream containers for notifications.")
      val notificationEnabled = arguments[1] as Boolean
      coreSession.registerStreamContainersForNotifications(streamContainerIds, notificationEnabled, result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_REGISTER_STREAM, e.message,
        "Failed to register stream container for notifications. Ensure you have provided a valid array of container IDs."
      )
    }
  }

  private fun deregisterDeviceForNotifications(result: Result) {
    try {
      coreSession.deregisterDeviceForNotifications(result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_DEREGISTER, e.message,
        "Failed to deregister device for notifications."
      )
    }
  }

  private fun notificationFromPushPayload(call: MethodCall, result: Result) {
    val payload = (call.arguments as? List<*>)?.firstOrNull() as? Map<*, *>
    result.success(payload?.let(::wirePushNotificationFrom))
  }

  /**
   * Registers the fonts embedded in the host's app. The engine registers each one as it is given
   * and reports nothing back, so the call is answered the way the other platform answers it.
   */
  private fun registerEmbeddedFonts(call: MethodCall, result: Result) {
    val fontList = (call.arguments as? List<*>)?.firstOrNull() as? List<*>
    if (fontList == null) {
      flutterLogger.warn("No embedded fonts were registered: the call supplied no list of fonts.")
    } else {
      coreSession.registerEmbeddedFonts(fontList)
    }
    result.success(true)
  }

  private fun observeCardCount(call: MethodCall, result: Result) {
    try {
      val arguments = call.arguments as List<*>
      val containerId = arguments[0] as String
      val interval = arguments[1] as Int
      val filtersJsonList = (arguments[2] as List<*>).asListOfType<Map<String, *>>() ?: emptyList<Map<String, *>>()

      result.success(coreCardCount.observe(containerId, interval, filtersJsonList))
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_CARD_COUNT, e.message,
        "Failed to observe card count."
      )
    }
  }

  private fun stopObservingCardCount(call: MethodCall, result: Result) {
    try {
      val identifier = (call.arguments as List<*>)[0] as String
      result.success(coreCardCount.stopObserving(identifier))
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
        ERROR_CODE_STOP_CARD_COUNT, e.message,
        "Failed to stop observing card count."
      )
    }
  }

  private fun observeStreamContainer(call: MethodCall, result: Result) {
    val arguments = call.arguments as List<*>
    val containerId = arguments[0] as String
    val configJson = arguments[1] as Map<*, *>
    // The token identifies this observer for as long as it runs, and is what the host stops it with.
    result.success(coreCards.observe(containerId, configJson))
  }

  private fun stopObservingStreamContainer(call: MethodCall, result: Result) {
    try {
      val identifier = (call.arguments as List<*>)[0] as String
      result.success(coreCards.stopObserving(identifier))
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error( ERROR_CODE_STOP_OBSERVING_STREAM_CONTAINER, e.message, "Failed to stop observing the stream container.")
    }
  }

  /**
   * Starts reporting the engine's events on the SDK-event wire.
   */
  private fun startObservingSDKEvents(result: Result) = try {
    coreSDKEvents.start()
    result.success(true)
  }
  catch (e: Exception) {
    flutterLogger.error(e)
    result.error(
            ERROR_CODE_START_SDK_EVENTS, e.message,
            "Failed to start observing SDK events.")
  }

  private fun stopObservingSDKEvents(result: Result) {
    try {
      coreSDKEvents.stop()
      result.success(true)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
              ERROR_CODE_STOP_SDK_EVENTS, e.message,
              "Failed to stop observing SDK events.")
    }
  }

  private fun executeCardAction(call: MethodCall, result: Result) {
    try {
      val arguments = call.arguments as List<*>
      val containerId = arguments[0] as String
      val cardInstanceId = arguments[1] as String
      val actionType = arguments[2] as String
      val arg = arguments[3]

      coreCards.performAction(containerId, cardInstanceId, actionType, arg, result)
    } catch (e: Exception) {
      flutterLogger.error(e)
      result.error(
              ERROR_CODE_EXECUTE_CARD_ACTION, e.message,
              "Failed to execute card action."
      )
    }
  }

  companion object {
    const val SESSION_CHANNEL = "io.atomic.sdk.session"
    const val ERROR_CODE_BASE_URL = "0"
    const val ERROR_CODE_INITIALISE = "1"
    const val ERROR_CODE_LOGGING = "2"
    const val ERROR_CODE_LOGOUT = "3"
    const val ERROR_CODE_REGISTER_DEVICE = "4"
    const val ERROR_CODE_REGISTER_STREAM = "5"
    const val ERROR_CODE_DEREGISTER = "6"
    const val ERROR_CODE_CARD_COUNT = "7"
    // "8" was the notification-payload parse error, which this platform no longer reports.
    const val ERROR_CODE_STOP_CARD_COUNT = "9"
    const val ERROR_CODE_REQUEST_CARD_COUNT = "10"
    const val ERROR_CODE_USER_METRICS = "12"
    const val ERROR_CODE_TRACK_PUSH_NOTIFICATION = "13"
    const val ERROR_CODE_UPDATE_USER = "14"
    const val ERROR_CODE_START_SDK_EVENTS = "15"
    const val ERROR_CODE_STOP_SDK_EVENTS = "16"
    const val ERROR_CODE_STOP_OBSERVING_STREAM_CONTAINER = "17"
    const val ERROR_CODE_EXECUTE_CARD_ACTION = "18"
    const val ERROR_SET_SESSION_DELEGATE = "19"
    const val ERROR_SET_TOKEN_USER_ID_ATTRIBUTE = "20"
    const val ERROR_CODE_FLUSH_EVENTS = "21"
    const val ERROR_CODE_SET_EVENT_FLUSH_INTERVAL = "22"
  }
}
