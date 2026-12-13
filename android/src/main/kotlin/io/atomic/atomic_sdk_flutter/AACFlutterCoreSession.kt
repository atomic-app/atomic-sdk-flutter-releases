package io.atomic.atomic_sdk_flutter

import io.atomic.aaccore.AACCore
import io.atomic.aaccore.AACCoreSessionDelegate
import io.atomic.aaccore.ApiProtocol
import io.atomic.aaccore.LoginConfiguration
import io.atomic.aaccore.LogoutResult
import io.atomic.aaccore.model.publicApi.AACEmbeddedFont
import io.atomic.aaccore.model.publicApi.AACPushNotificationParseResult
import io.atomic.aaccore.model.publicApi.AnalyticsEvent
import io.atomic.aaccore.model.publicApi.FlushEventsResult
import io.atomic.aaccore.model.publicApi.NotificationDay
import io.atomic.aaccore.model.publicApi.NotificationTimeframe
import io.atomic.aaccore.model.publicApi.UpdateUserResult
import io.atomic.aaccore.model.publicApi.UserMetricsResult
import io.atomic.aaccore.model.publicApi.UserSettings
import io.atomic.aaccore.model.publicApi.toMapOfAny
import io.atomic.aaccore.notifications.NotificationError
import io.atomic.actioncards.publicinterface.PushNotificationResult
import io.atomic.actioncards.publicinterface.sendPushNotificationReceipt
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterRequestHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch

/**
 * The outcome of handing a push payload to the session engine.
 */
sealed class AACPushTrackingOutcome {

  /** The payload was an Atomic notification, and the Atomic Platform accepted its receipt. */
  data object Tracked : AACPushTrackingOutcome()

  /** The payload was not tracked, for the given reason. */
  data class NotTracked(
    val message: String,
    val reason: AACPushTrackingFailureReason,
    val statusCode: Int? = null
  ) : AACPushTrackingOutcome()
}

/** Why a push payload was not tracked, with the value that the wire sends. */
enum class AACPushTrackingFailureReason(val wireValue: String) {
  InvalidPayload("invalidPayload"),
  NetworkError("networkError"),
  ReceiptFailed("receiptFailed")
}

private const val NOT_ATOMIC_PUSH_MESSAGE = "Failed to convert push payload to an Atomic object."
private const val TRACK_PUSH_FAILED_DETAILS = "Failed to track received push notification."
private const val ATOMIC_PUSH_PAYLOAD_KEY = "atomic"

/**
 * The wire notification in [payload], parsed without a receipt, or null when it is not a valid
 * Atomic push or has no card instance ID.
 */
internal fun wirePushNotificationFrom(
  payload: Map<*, *>,
  parse: (String) -> AACPushNotificationParseResult = {
    AACCore.shared.notificationFromPushPayload(it)
  }
): Map<String, Any?>? {
  val atomicPayloadJson = payload[ATOMIC_PUSH_PAYLOAD_KEY] as? String ?: return null
  val notification = when (val parsed = parse(atomicPayloadJson)) {
    is AACPushNotificationParseResult.Success -> parsed.notification
    AACPushNotificationParseResult.NotAtomicPush,
    is AACPushNotificationParseResult.MissingRequiredFields,
    is AACPushNotificationParseResult.InvalidPayload -> return null
  }
  // Required by the Dart notification, as on iOS.
  val cardInstanceId = notification.cardInstanceId ?: return null
  val containerId = notification.streamContainerIds.firstOrNull() ?: return null
  return mapOf(
    "containerId" to containerId,
    "cardInstanceId" to cardInstanceId,
    "detail" to notification.detail.toMapOfAny(),
    "atomicPushId" to notification.atomicPushId,
    "endUserId" to notification.endUserId,
    "organisationId" to notification.organisationId,
    "streamContainerIds" to notification.streamContainerIds,
    "ia" to notification.issuedAt,
    "sig" to notification.signature
  )
}

@Suppress("DEPRECATION")
internal fun PushNotificationResult.toPushTrackingOutcome(): AACPushTrackingOutcome = when (this) {
  is PushNotificationResult.Success -> AACPushTrackingOutcome.Tracked
  PushNotificationResult.NotAtomicPush -> invalidPayload(NOT_ATOMIC_PUSH_MESSAGE)
  is PushNotificationResult.Error.InvalidJson -> invalidPayload(message)
  is PushNotificationResult.Error.MissingRequiredFields -> invalidPayload(message)
  is PushNotificationResult.Error.InvalidSource -> invalidPayload(message)
  is PushNotificationResult.Error.Unknown -> invalidPayload(message)
  is PushNotificationResult.Error.NetworkError ->
    AACPushTrackingOutcome.NotTracked(message, AACPushTrackingFailureReason.NetworkError)
  // The engine reports these for status codes 401 and 400.
  is PushNotificationResult.Error.InvalidSignature -> receiptFailed(message, 401)
  is PushNotificationResult.Error.InvalidRequest -> receiptFailed(message, 400)
  is PushNotificationResult.Error.ReceiptFailed -> receiptFailed(message, statusCode)
}

/** The outcome of [send], with an exception that it throws as a failed receipt. */
internal suspend fun pushTrackingOutcome(
  send: suspend () -> PushNotificationResult
): AACPushTrackingOutcome = try {
  send().toPushTrackingOutcome()
} catch (e: CancellationException) {
  throw e
} catch (e: Exception) {
  receiptFailed(e.message.orEmpty(), null)
}

/** Channel error details that keep the `details` value Dart has always received. */
internal fun pushTrackingWireDetails(
  reason: AACPushTrackingFailureReason,
  statusCode: Int? = null
): Map<String, Any?> = mapOf(
  "reason" to reason.wireValue,
  "statusCode" to statusCode,
  "details" to TRACK_PUSH_FAILED_DETAILS
)

private fun invalidPayload(message: String) =
  AACPushTrackingOutcome.NotTracked(message, AACPushTrackingFailureReason.InvalidPayload)

private fun receiptFailed(message: String, statusCode: Int?) =
  AACPushTrackingOutcome.NotTracked(
    // The engine can send an empty message for a rejected receipt.
    message.ifBlank {
      if (statusCode == null) "Notification receipt failed."
      else "Notification receipt failed with status $statusCode."
    },
    AACPushTrackingFailureReason.ReceiptFailed,
    statusCode
  )

/** Why the queued analytics events were not sent, with the value that the wire sends. */
enum class AACFlushEventsFailureReason(val wireValue: String) {
  NetworkError("networkError"),
  DataError("dataError")
}

/** The channel error of a flush that did not send the events. */
internal data class AACFlushEventsChannelError(
  val message: String,
  val details: Map<String, Any?>
)

private const val FLUSH_EVENTS_FAILED_MESSAGE = "Could not send analytics events."

/** The result of [flush], with an exception that it throws as a data error. */
internal suspend fun flushEventsResult(
  flush: suspend () -> FlushEventsResult
): FlushEventsResult = try {
  flush()
} catch (e: CancellationException) {
  throw e
} catch (e: Exception) {
  FlushEventsResult.DataError(e.message?.takeIf { it.isNotBlank() } ?: FLUSH_EVENTS_FAILED_MESSAGE)
}

/** The channel error of this result, or null when the flush sent the events. */
internal fun FlushEventsResult.toChannelError(): AACFlushEventsChannelError? = when (this) {
  FlushEventsResult.Success -> null
  is FlushEventsResult.NetworkError ->
    flushEventsChannelError(message, AACFlushEventsFailureReason.NetworkError, null)
  is FlushEventsResult.DataError ->
    flushEventsChannelError(message, AACFlushEventsFailureReason.DataError, statusCode)
}

private fun flushEventsChannelError(
  message: String,
  reason: AACFlushEventsFailureReason,
  statusCode: Int?
) = AACFlushEventsChannelError(
  message,
  mapOf("reason" to reason.wireValue, "statusCode" to statusCode)
)

/** Starts a session in the engine. */
internal typealias AACEngineLogin = (
  environmentId: String,
  apiKey: String,
  apiHost: String,
  loginConfiguration: LoginConfiguration,
  sessionDelegate: AACCoreSessionDelegate
) -> Unit

/**
 * Session-level bridge between the Flutter method channel and the Atomic session engine.
 *
 * Methods that take a [Result] own the reply for that channel call and complete it exactly once.
 * The engine invokes its completion callbacks on its own IO dispatcher, so every reply is posted
 * back to the main thread, which is the only thread a [Result] may be used from.
 */
class AACFlutterCoreSession internal constructor(private val engineLogin: AACEngineLogin) {

  constructor() : this({ environmentId, apiKey, apiHost, loginConfiguration, sessionDelegate ->
    AACCore.shared.loginWithConfiguration(
      environmentId,
      apiKey,
      apiHost,
      loginConfiguration,
      sessionDelegate
    )
  })

  /**
   * The configuration instance the engine keeps for the session.
   *
   * The engine re-reads it whenever it needs a setting, so a value written below applies to the
   * running session the next time the engine reads it, and only the values in [LoginCredentials]
   * require logging in again. The writes happen on the platform thread; when the engine's own
   * dispatchers observe one is the engine's to say.
   */
  private val loginConfiguration = LoginConfiguration().apply {
    // The engine's own claim order does not include the user id claim the platform documents, so a
    // token carrying it resolves to a generic claim and reports the wrong user. Naming the
    // documented claim as the configured attribute restores the documented order, because the
    // engine consults the configured attribute ahead of its own and keeps its own after it. A host
    // that names its own attribute overwrites this. Removable once the engine consults the
    // documented claim itself.
    tokenUserIdAttribute = DOCUMENTED_USER_ID_ATTRIBUTE
  }

  /** The values the engine reads only when it logs in. A change to any of them requires logging in again. */
  private data class LoginCredentials(
    val environmentId: String,
    val apiKey: String,
    val apiHost: String,
    val sessionDelegate: AACCoreSessionDelegate,
    val hostContext: Map<String, Any?>
  )

  private var environmentId: String? = null
  private var apiKey: String? = null
  private var hostContext: Map<String, Any?> = emptyMap()
  private var apiHost: String? = null
  private var sessionDelegate: AACCoreSessionDelegate? = null
  private var activeLogin: LoginCredentials? = null
  private var reportedUnsupportedExpiryInterval = false
  private val logger = AACFlutterLogger()

  /**
   * Records the environment and API key the session belongs to, and its host context. When
   * [loginFollows], the delegate call of the same Dart login starts the session.
   */
  fun initialise(
    environmentId: String,
    apiKey: String,
    hostContext: Map<String, Any?>,
    loginFollows: Boolean
  ) {
    this.environmentId = environmentId
    this.apiKey = apiKey
    this.hostContext = hostContext
    if (!loginFollows) {
      loginIfCredentialsComplete()
    }
  }

  /**
   * Records the host the session talks to.
   */
  fun setApiBaseUrl(apiHost: String) {
    this.apiHost = apiHost
    loginIfCredentialsComplete()
  }

  /**
   * Records how the engine asks for authentication tokens.
   */
  fun setSessionDelegate(sessionDelegate: AACCoreSessionDelegate) {
    this.sessionDelegate = sessionDelegate
    loginIfCredentialsComplete()
  }

  /**
   * Sets how long the engine waits before asking for a token again after the host failed to supply
   * one. The engine measures this in whole seconds, so a fractional part is discarded. Zero leaves
   * the interval unset, which keeps the engine's own default: a failed attempt schedules its own
   * retry paced only by this interval, so a zero interval would re-ask a failing host as fast as
   * it answers, and the engine's own documentation wants the interval above one second.
   */
  fun setTokenRetryInterval(retryInterval: Double) {
    loginConfiguration.jwtRetryTimeoutInterval = retryInterval.toLong().takeIf { it > 0 }
  }

  /**
   * Records that the token expiry interval cannot be applied.
   *
   * The engine decides expiry from the token's own claims and offers no equivalent setting, so the
   * value is accepted and dropped rather than reported as a failure. Logged once, because a host
   * may set it on every session.
   */
  fun reportUnsupportedTokenExpiryInterval() {
    if (reportedUnsupportedExpiryInterval) {
      return
    }
    reportedUnsupportedExpiryInterval = true
    logger.warn(
      "The authentication token expiry interval has no effect on Android: token expiry is " +
        "determined from the token's own expiry claim."
    )
  }

  /**
   * Names the JWT claim carrying the user id. Configuration the engine re-reads, so it applies to
   * the running session the next time the engine reads it.
   *
   * A blank name claims nothing, which is the same as naming no claim at all, so the documented
   * claim applies again rather than the engine falling back to a generic one.
   */
  fun setTokenUserIdAttribute(userIdAttribute: String) {
    loginConfiguration.tokenUserIdAttribute =
      userIdAttribute.takeIf { it.isNotBlank() } ?: DOCUMENTED_USER_ID_ATTRIBUTE
  }

  /**
   * Sets whether the engine asks the host for a token as soon as the session starts, rather than
   * when it first needs one.
   *
   * The engine reads this while logging in, so it applies to the next login and not to a session
   * already running.
   */
  fun setRequestTokenImmediately(requestImmediately: Boolean) {
    loginConfiguration.requestTokenImmediatelyAfterLogin = requestImmediately
  }

  /**
   * Ends the session, calling [onComplete] on the main thread once the engine is done. The engine
   * reports only success, so there is no outcome to pass on.
   *
   * The credentials are forgotten immediately, so a later session has to supply the full set
   * again, which is also what the wire asks of the host after a logout.
   */
  fun logout(onComplete: () -> Unit) {
    environmentId = null
    apiKey = null
    apiHost = null
    sessionDelegate = null
    activeLogin = null

    AACCore.shared.logout { logoutResult ->
      onMainThread {
        when (logoutResult) {
          LogoutResult.Success -> onComplete()
        }
      }
    }
  }

  /**
   * Logs in once every credential the engine needs is known.
   *
   * The wire supplies the credentials in separate calls with no guaranteed order, so each call
   * records its value and the login happens when the set completes. Logging in again starts a new
   * session in the engine, and each container then loads again, so it is limited to a value of
   * [LoginCredentials] that actually changed. The rest of the configuration needs no re-login,
   * since the engine holds the instance itself.
   */
  private fun loginIfCredentialsComplete() {
    val credentials = LoginCredentials(
      environmentId ?: return,
      apiKey ?: return,
      apiHost ?: return,
      sessionDelegate ?: return,
      hostContext
    )
    if (credentials == activeLogin) {
      return
    }
    // The engine reads the host context only when it logs in.
    loginConfiguration.hostContext = credentials.hostContext
    engineLogin(
      credentials.environmentId,
      credentials.apiKey,
      credentials.apiHost,
      loginConfiguration,
      credentials.sessionDelegate
    )
    // Recorded only once the engine has accepted the credentials, so a login that could not be
    // started is attempted again the next time the same set arrives.
    activeLogin = credentials
  }

  fun enableDebugMode(level: Int) {
    AACCore.shared.enableDebugMode(level)
    AACFlutterLogger.enabled = level > 0
  }

  fun setClientAppVersion(version: String) {
    AACCore.shared.setClientAppVersion(version)
  }

  fun setApiProtocol(protocolName: String) {
    AACCore.shared.apiProtocol = when (protocolName) {
      "http" -> ApiProtocol.HTTP
      "webSockets" -> ApiProtocol.WebSockets
      else -> throw IllegalArgumentException("Unsupported API protocol: $protocolName")
    }
  }

  /**
   * Reports the total and unseen card counts, either across every container or for a single one.
   * An empty [streamContainerId] asks for the aggregate figures.
   */
  fun userMetrics(streamContainerId: String, result: Result) {
    AACCore.shared.userMetrics { metricsResult ->
      onMainThread {
        when (metricsResult) {
          is UserMetricsResult.Success -> {
            val metrics = metricsResult.userMetrics
            val totalCards: Int
            val unseenCards: Int
            if (streamContainerId.isEmpty()) {
              totalCards = metrics.totalCards
              unseenCards = metrics.unseenCards
            } else {
              totalCards = metrics.totalCardsForStreamContainer(streamContainerId)
              unseenCards = metrics.unseenCardsForStreamContainer(streamContainerId)
            }
            result.success(
              mapOf(
                "totalCards" to totalCards,
                "unseenCards" to unseenCards
              )
            )
          }

          is UserMetricsResult.DataError ->
            result.error(USER_METRICS_ERROR, metricsResult.message, null)
        }
      }
    }
  }

  /**
   * Reports the card count for a single stream container.
   *
   * User metrics is the one count the engine serves without a subscription. A container the user
   * has no cards in is indistinguishable from one that does not exist, so both report zero.
   */
  fun requestCardCount(streamContainerId: String, result: Result) {
    AACCore.shared.userMetrics { metricsResult ->
      onMainThread {
        when (metricsResult) {
          is UserMetricsResult.Success ->
            result.success(metricsResult.userMetrics.totalCardsForStreamContainer(streamContainerId))

          is UserMetricsResult.DataError ->
            result.error(CARD_COUNT_ERROR, metricsResult.message, null)
        }
      }
    }
  }

  fun registerDeviceForNotifications(deviceToken: String, result: Result) {
    AACCore.shared.registerDeviceForNotifications(deviceToken) { error ->
      onMainThread { completeNotificationCall(REGISTER_DEVICE_ERROR, error, result) }
    }
  }

  fun deregisterDeviceForNotifications(result: Result) {
    AACCore.shared.deregisterDeviceForNotifications { error ->
      onMainThread { completeNotificationCall(DEREGISTER_DEVICE_ERROR, error, result) }
    }
  }

  /**
   * Deregisters this device for push notifications ahead of a logout, calling [onDone] on the
   * main thread whether or not the deregistration succeeded.
   *
   * The deregistration runs before the session ends because it needs the session's own
   * credentials to name the device it removes. A failure is logged rather than reported, so the
   * logout it precedes always proceeds.
   */
  fun deregisterBeforeLogout(onDone: () -> Unit) {
    AACCore.shared.deregisterDeviceForNotifications { error ->
      if (error != null) {
        logger.warn(
          "Deregistering this device for push notifications failed during logout, so " +
            "notifications may keep arriving: ${error.describe()}."
        )
      }
      onMainThread { onDone() }
    }
  }

  /**
   * Applies the host's request policy, or removes it when [policyJson] is null.
   *
   * The policy is engine-wide and not tied to a session, which is the wire's contract for it: it
   * survives a logout and governs every request the engine makes from the moment it is set.
   */
  fun setRequestPolicy(policyJson: Map<*, *>?) {
    AACCore.shared.setNetworkRequestHandler(policyJson?.let { AACFlutterRequestHandler(it) })
  }

  /**
   * Registers the given containers for push notifications. A null [notificationsEnabled] leaves
   * the user's existing notification preference untouched.
   */
  fun registerStreamContainersForNotifications(
    streamContainerIds: List<String>,
    notificationsEnabled: Boolean?,
    result: Result
  ) {
    AACCore.shared.registerStreamContainersForNotifications(
      streamContainerIds,
      notificationsEnabled
    ) { error ->
      onMainThread { completeNotificationCall(REGISTER_STREAM_ERROR, error, result) }
    }
  }

  /**
   * Parses an incoming push payload, sends its receipt to the Atomic Platform, and calls
   * [onOutcome] on the main thread with the result.
   */
  fun trackPushNotificationReceived(
    payload: Map<String, String>,
    onOutcome: (AACPushTrackingOutcome) -> Unit
  ) {
    CoroutineScope(Dispatchers.IO + NonCancellable).launch {
      val outcome = pushTrackingOutcome { sendPushNotificationReceipt(payload) }
      onMainThread { onOutcome(outcome) }
    }
  }

  /**
   * Sends the given profile details, custom fields and notification preferences for the current user.
   *
   * [settingsJson] is the settings map as the Dart layer serializes it. The settings are built
   * before the request starts, so an out of range or non increasing notification timeframe, which
   * the timeframe type rejects by throwing, reaches the caller as a plain exception to report
   * instead of failing mid request.
   */
  fun updateUser(settingsJson: Map<String, *>, result: Result) {
    val settings = UserSettings()
    settings.externalId = settingsJson["externalID"] as? String
    settings.name = settingsJson["name"] as? String
    settings.email = settingsJson["email"] as? String
    settings.phone = settingsJson["phone"] as? String
    settings.city = settingsJson["city"] as? String
    settings.country = settingsJson["country"] as? String
    settings.region = settingsJson["region"] as? String
    settings.notificationsEnabled = settingsJson["notificationsEnabled"] as? Boolean

    // Erasure keeps the three casts below from being checked at runtime. The Dart layer that
    // serializes these settings is the only producer of this map, so its declared shapes plus a
    // safe cast are the strongest guarantee available here.
    @Suppress("UNCHECKED_CAST")
    (settingsJson["textCustomFields"] as? Map<String, String>)?.forEach { (key, value) ->
      settings.setCustomField(value, key)
    }

    // Date custom fields arrive as ISO 8601 strings and the engine models custom fields as text
    // only, so both kinds of custom field travel the same way.
    @Suppress("UNCHECKED_CAST")
    (settingsJson["dateCustomFields"] as? Map<String, String>)?.forEach { (key, value) ->
      settings.setCustomField(value, key)
    }

    // For example: {monday=[{startHour=8, startMinute=0, endHour=17, endMinute=30}]}
    @Suppress("UNCHECKED_CAST")
    (settingsJson["notificationTimeframes"] as? Map<String, List<Map<String, Int>>>)
      ?.forEach { (day, timeframes) ->
        settings.setNotificationTimeframes(
          timeframes.map { notificationTimeframeFrom(it) },
          notificationDayFrom(day)
        )
      }

    AACCore.shared.updateUser(settings) { updateResult ->
      onMainThread {
        when (updateResult) {
          is UpdateUserResult.Success -> result.success(true)
          is UpdateUserResult.Failure -> result.error(
            AACFlutterPlugin.ERROR_CODE_UPDATE_USER,
            updateResult.message,
            "Failed to update user with the parsed AACUserSettings object."
          )
        }
      }
    }
  }

  /**
   * Queues a custom event for the current user. Property values keep the type the host supplied.
   *
   * The engine sends analytics events without reporting the outcome, so the call is answered as
   * soon as the event is queued.
   */
  fun sendCustomEvent(eventName: String, rawProperties: Map<*, *>?, result: Result) {
    val properties: Map<String, Any?> = rawProperties
      ?.entries
      ?.mapNotNull { entry ->
        val key = entry.key as? String ?: return@mapNotNull null
        val value = entry.value ?: return@mapNotNull null
        key to value
      }
      ?.toMap()
      ?: emptyMap()

    AACCore.shared.analyticsEvent(AnalyticsEvent.CustomEvent(eventName, properties))
    result.success(true)
  }

  /**
   * Sends the queued analytics events to the Atomic Platform, and calls [onResult] on the main
   * thread with the result.
   */
  fun flushEvents(onResult: (FlushEventsResult) -> Unit) {
    CoroutineScope(Dispatchers.IO + NonCancellable).launch {
      val flushResult = flushEventsResult { AACCore.shared.flushEvents() }
      onMainThread { onResult(flushResult) }
    }
  }

  fun setEventFlushInterval(seconds: Long) {
    AACCore.shared.eventFlushInterval = seconds
  }

  /**
   * Registers the fonts the host has embedded in its app, so that a theme naming one of them uses
   * the embedded file rather than downloading the font it points at.
   *
   * Each entry is one font as the Dart layer serializes it. On this platform a font is located by
   * the path to its file inside the app package, which the engine loads through the app's assets;
   * the postscript name in the same entry locates it on the other platform and means nothing here.
   *
   * The engine has no way to unregister a font, so an empty list, which the wire documents as
   * clearing the registered fonts, is reported and otherwise has no effect.
   */
  fun registerEmbeddedFonts(fontList: List<*>) {
    if (fontList.isEmpty()) {
      logger.warn(
        "Embedded fonts cannot be cleared on Android, so an empty font list has no effect: the " +
          "fonts already registered stay registered."
      )
      return
    }

    fontList.forEach { entry ->
      val font = entry as? Map<*, *> ?: run {
        logger.warn("Skipped an embedded font that was not described as a set of font attributes.")
        return@forEach
      }
      val familyName = (font["familyName"] as? String)?.takeIf { it.isNotBlank() } ?: run {
        logger.warn("Skipped an embedded font that names no font family.")
        return@forEach
      }
      val typefacePath = (font["typefacePath"] as? String)?.takeIf { it.isNotBlank() } ?: run {
        // Falling back to the postscript name would register a path no asset answers to, and the
        // engine would then download the theme's remote font instead, which reads as the embedded
        // font simply being ignored.
        logger.warn(
          "The embedded font \"$familyName\" is not registered on Android, because it supplies no " +
            "typefacePath. Supply the path to the font file inside the app package, such as " +
            "flutter_assets/assets/fonts/MyFont.ttf."
        )
        return@forEach
      }

      AACCore.shared.registerEmbeddedFont(
        AACEmbeddedFont(
          familyName = familyName,
          pathOrPostscriptName = typefacePath,
          weight = engineFontWeight(font["weight"] as? String),
          // The engine reads the same two style names the wire sends.
          style = font["style"] as? String ?: "normal"
        )
      )
    }
  }

  /**
   * The font weight as the engine reads it. The wire spells a numeric weight "weight700" where the
   * engine reads the bare number, both spell a bold weight the same way, and every other value,
   * "regular" included, leaves the engine on its default weight of regular 400.
   */
  private fun engineFontWeight(wireWeight: String?): String =
    wireWeight?.removePrefix("weight") ?: "regular"

  private fun completeNotificationCall(errorCode: String, error: NotificationError?, result: Result) {
    if (error == null) {
      result.success(true)
    } else {
      result.error(errorCode, error.describe(), null)
    }
  }

  private fun notificationDayFrom(wireDay: String): NotificationDay = when (wireDay) {
    "monday" -> NotificationDay.Monday
    "tuesday" -> NotificationDay.Tuesday
    "wednesday" -> NotificationDay.Wednesday
    "thursday" -> NotificationDay.Thursday
    "friday" -> NotificationDay.Friday
    "saturday" -> NotificationDay.Saturday
    "sunday" -> NotificationDay.Sunday
    // The wire calls the fallback window "anyDay"; it applies to any weekday without a schedule
    // of its own. An unrecognized day takes the same fallback rather than being dropped.
    else -> NotificationDay.Default
  }

  private fun notificationTimeframeFrom(timeframe: Map<String, Int>): NotificationTimeframe {
    fun component(key: String): Int = timeframe[key]
      ?: throw IllegalArgumentException("A notification timeframe must supply $key.")

    return NotificationTimeframe(
      startHour = component("startHour"),
      startMinute = component("startMinute"),
      endHour = component("endHour"),
      endMinute = component("endMinute")
    )
  }

  private fun NotificationError.describe(): String = when (this) {
    is NotificationError.DeviceRegistrationError -> message
    is NotificationError.DeviceDeregisterError -> message
    is NotificationError.ContainerRegistrationError -> reason
    is NotificationError.DeviceIdentifierError -> reason
  }

  private fun onMainThread(reply: () -> Unit) {
    CoroutineScope(Dispatchers.Main + NonCancellable).launch { reply() }
  }

  private companion object {
    // The user id claim the Atomic Platform documents. The engine spells the same claim differently
    // in its own built-in order, so naming this one as the configured attribute is what makes a
    // token carrying it resolve to the user the platform recorded.
    const val DOCUMENTED_USER_ID_ATTRIBUTE = "atomic_sub"

    // Error codes the session methods have always reported. The numbered codes belong to the
    // channel handlers in AACFlutterPlugin and are referenced from there.
    const val USER_METRICS_ERROR =
      "User metrics could not be retrieved - the authentication token may be invalid."
    const val CARD_COUNT_ERROR =
      "Failed to retrieve card count. The authentication token or stream container ID may be invalid."
    const val REGISTER_DEVICE_ERROR = "Error when registering the device for notifications."
    const val REGISTER_STREAM_ERROR = "Error when registering stream containers for notifications."
    const val DEREGISTER_DEVICE_ERROR = "Error when de-registering the device for notifications."
  }
}
