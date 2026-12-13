package io.atomic.atomic_sdk_flutter.helpers

import io.atomic.aaccore.eventObserver.AACEventObserverEvent
import io.atomic.aaccore.eventObserver.SDKEvent
import io.atomic.aaccore.model.publicApi.AnalyticsEvent
import io.atomic.aaccore.model.publicApi.toMapOfAny
import io.atomic.atomic_sdk_flutter.AACFlutterLogger
import io.atomic.atomic_sdk_flutter.utils.toLocalWireString
import java.time.Instant
import java.util.UUID
import kotlin.time.Duration

/**
 * Serializes the session engine's observed events into the SDK-event wire the Dart layer parses.
 *
 * The engine reports an event to its observers before it stamps the event with an identifier, a
 * timestamp and a user id, so those three are supplied here: the first two are minted per event and
 * the user id comes from the caller, except where the event names one itself. Everything else is
 * read from the event, through the same fields and with the same strings the engine records for it,
 * so the wire reports what the platform recorded.
 *
 * Stateless, so it can serve every consumer of that one event stream.
 */
internal object AACFlutterCoreSDKEventSerializer {

  private val logger = AACFlutterLogger()

  /**
   * Returns the wire form of [observerEvent], or null when the event has no place on this wire.
   */
  fun wireEventFrom(observerEvent: AACEventObserverEvent): Map<String, Any?>? {
    // When the event reached this bridge, which is the closest this platform can get to when it
    // happened, and the one moment every time this event reports is measured from.
    val receivedAt = Instant.now()
    return when (observerEvent) {
      is AACEventObserverEvent.SDKAnalyticsEvent ->
        analyticsWireEvent(observerEvent.analyticsEvent, receivedAt)

      is AACEventObserverEvent.SDKGeneratedEvent ->
        generatedWireEvent(observerEvent.sdkEvent, receivedAt)
    }
  }

  /**
   * Serializes an analytics event, the branch of the stream carrying user interactions, container
   * display and request failures.
   *
   * The values are read through the event interfaces rather than per event case, which is how the
   * engine assembles the same event for the platform, so an event case that gains one of these
   * fields reports it without this mapping naming the case.
   */
  private fun analyticsWireEvent(
    event: AnalyticsEvent,
    receivedAt: Instant
  ): Map<String, Any?>? {
    // A custom event is one the host itself just sent. The wire has no event type for it and no
    // field to carry its name, so reporting it back would say less than the host already knows.
    if (event is AnalyticsEvent.CustomEvent) {
      return null
    }

    val cardContext = mutableMapOf<String, Any?>()
    val streamContext = mutableMapOf<String, Any?>()
    val properties = mutableMapOf<String, Any?>()
    var containerId: String? = null

    if (event is AnalyticsEvent.EventWithMultipleContainerIds) {
      val containerIds = event.containerIds
      // An event spanning several containers names none of them as its container, which is the same
      // rule the engine applies when it records the event.
      containerId = containerIds?.singleOrNull()
      properties["streamContainerIds"] = containerIds
    }
    if (event is AnalyticsEvent.EventWithContainerId) {
      containerId = event.containerId
    }
    if (event is AnalyticsEvent.EventWithCardContext) {
      cardContext["cardInstanceId"] = event.cardContext.cardInstanceId
      cardContext["cardInstanceStatus"] = event.cardContext.cardInstanceStatus
      cardContext["cardPresentation"] = event.cardContext.cardPresentation?.toJsonString()
      cardContext["cardViewState"] = event.cardContext.cardViewState?.toJsonString()
      // Cards carry a single level of subview, so an event on a subview is level one and everything
      // else is level zero, including an event that does not say which view it happened on.
      properties["subviewLevel"] =
        if (event.cardContext.cardViewState is AnalyticsEvent.CardContext.CardViewState.SubView) 1 else 0
    }
    if (event is AnalyticsEvent.EventWithStreamContext) {
      streamContext["cardPositionInStream"] = event.streamContext.cardPositionInStream
      streamContext["streamLength"] = event.streamContext.streamLength
      streamContext["streamLengthVisible"] = event.streamContext.streamLengthVisible
      streamContext["displayMode"] = event.streamContext.displayMode?.toJsonString()
    }
    if (event is AnalyticsEvent.EventWithSubviewProperties) {
      properties["subviewId"] = event.subviewId
      properties["subviewTitle"] = event.subviewTitle
    }
    if (event is AnalyticsEvent.EventWithSource) {
      properties["source"] = event.source.toJsonString()
    }
    if (event is AnalyticsEvent.EventWithFeedbackType) {
      properties["reason"] = event.feedbackType.toJsonString()
      // Only free-form feedback carries a message.
      (event.feedbackType as? AnalyticsEvent.FeedbackType.Other)?.let {
        properties["message"] = it.message
      }
    }
    if (event is AnalyticsEvent.EventWithPositiveFeedbackType) {
      (event.feedbackType as? AnalyticsEvent.PositiveFeedbackType.Other)?.let {
        properties["message"] = it.message
      }
    }
    if (event is AnalyticsEvent.EventWithRuntimeVariables) {
      properties["resolvedVariables"] = event.resolvedVariables
    }
    if (event is AnalyticsEvent.EventWithUrl) {
      properties["url"] = event.url
    }
    if (event is AnalyticsEvent.RequestFailed) {
      properties["path"] = event.path
      properties["statusCode"] = event.statusCode
    }
    val pushContext = (event as? AnalyticsEvent.EventWithPushNotificationContext)
      ?.pushNotificationContext
    if (pushContext != null) {
      properties["atomicPushId"] = pushContext.atomicPushId
      properties["organisationId"] = pushContext.organisationId
      properties["streamContainerIds"] = pushContext.streamContainerIds
      properties["ia"] = pushContext.issuedAt
      properties["sig"] = pushContext.signature
      properties["notificationDetail"] = pushContext.detail.toMapOfAny()
      pushContext.cardInstanceId?.let { cardContext["cardInstanceId"] = it }
    }
    if (event is AnalyticsEvent.EventWithUserRedirectedType) {
      when (val redirect = event.userRedirectType) {
        is AnalyticsEvent.UserRedirectType.Payload -> {
          properties["linkMethod"] = "payload"
          properties["redirectPayload"] = redirect.payloadAsMap()
          properties["detail"] = redirect.detail.toJsonString()
        }

        is AnalyticsEvent.UserRedirectType.Link -> {
          properties["linkMethod"] = "url"
          properties["url"] = redirect.url
          properties["detail"] = redirect.detail.toJsonString()
        }
      }
    }

    // Only an event carrying its own user can name one, and it names the user the platform recorded
    // for it. The session engine keeps the identity it resolves for the session to itself, so every
    // other event reports no user rather than one this bridge worked out on its own, which could
    // name someone other than the user the engine is transacting as.
    val reportedUserId = (event as? AnalyticsEvent.EventWithEndUserId)?.endUserId
      ?: pushContext?.endUserId

    val eventName = when (event) {
      is AnalyticsEvent.SDKInitialized -> "SdkInitialized"
      is AnalyticsEvent.NotificationReceived -> "NotificationReceived"
      is AnalyticsEvent.StreamDisplayed -> "StreamDisplayed"
      is AnalyticsEvent.CardDisplayed -> "CardDisplayed"
      is AnalyticsEvent.CardSubviewDisplayed -> "CardSubviewDisplayed"
      is AnalyticsEvent.CardSubviewExited -> "CardSubviewExited"
      // The wire has one redirect event, whether or not the redirect happened in a subview.
      is AnalyticsEvent.UserRedirected, is AnalyticsEvent.UserRedirectedFromSubview ->
        "UserRedirected"

      is AnalyticsEvent.RuntimeVarsUpdated -> "RuntimeVarsUpdated"
      is AnalyticsEvent.CardVoteUp -> "CardVotedUp"
      is AnalyticsEvent.CardVoteDown -> "CardVotedDown"
      is AnalyticsEvent.SnoozeOptionsDisplayed -> "SnoozeOptionsDisplayed"
      is AnalyticsEvent.SnoozeOptionsCancelled -> "SnoozeOptionsCanceled"
      is AnalyticsEvent.RequestFailed -> "RequestFailed"
      is AnalyticsEvent.VideoPlayed, is AnalyticsEvent.VideoPlayedFromSubview -> "VideoPlayed"
      is AnalyticsEvent.VideoCompleted, is AnalyticsEvent.VideoCompletedFromSubview ->
        "VideoCompleted"

      else -> {
        // An event the engine has gained since this mapping was written still reaches the host,
        // named as one the wire does not know, rather than being dropped. Only the kind of event is
        // logged, since its contents belong to the user.
        logger.warn(
          "Reporting an unrecognized analytics event as $UNKNOWN_EVENT: " +
            event.javaClass.simpleName
        )
        UNKNOWN_EVENT
      }
    }

    return wireEvent(
      eventName = eventName,
      receivedAt = receivedAt,
      userId = reportedUserId,
      containerId = containerId,
      cardCount = null,
      cardContext = cardContext,
      properties = properties,
      streamContext = streamContext
    )
  }

  /**
   * Serializes an event the engine generates itself, the branch of the stream carrying card
   * lifecycle changes. These events carry a container and a card instance and no wider context.
   */
  private fun generatedWireEvent(
    event: SDKEvent,
    receivedAt: Instant
  ): Map<String, Any?>? {
    val cardContext = mutableMapOf<String, Any?>()
    val properties = mutableMapOf<String, Any?>()
    var containerId: String? = null
    var cardCount: Int? = null

    val eventName = when (event) {
      is SDKEvent.CardCompleted -> {
        containerId = event.containerId
        cardContext["cardInstanceId"] = event.cardInstanceId
        properties["submittedValues"] = event.submitValues.toMapOfAny()
        "Submitted"
      }

      is SDKEvent.CardDismissed -> {
        containerId = event.containerId
        cardContext["cardInstanceId"] = event.cardInstanceId
        "Dismissed"
      }

      is SDKEvent.CardSnoozed -> {
        containerId = event.containerId
        cardContext["cardInstanceId"] = event.cardInstanceId
        applySnoozePeriod(event.snoozePeriod, receivedAt, properties)
        "Snoozed"
      }

      is SDKEvent.CardFeedUpdated -> {
        containerId = event.containerId
        // The only event reporting a card count, and it reports the count of the feed it carries.
        cardCount = event.cardFeedData?.metadata?.totalCards
        "CardFeedUpdated"
      }

      // A card action that did not take effect has no event type on this wire on either platform.
      // The per-view card-event wire is where a failed action is reported.
      is SDKEvent.CardCompleteFailed,
      is SDKEvent.CardDismissFailed,
      is SDKEvent.CardSnoozeFailed -> return null
      // Deliberately without a fallback branch: this branch of the stream is a closed set of card
      // lifecycle events, each needing its own fields, so an event the engine adds later has to be
      // mapped here rather than reported as an event the wire cannot describe.
    }

    return wireEvent(
      eventName = eventName,
      receivedAt = receivedAt,
      // No event on this branch carries a user, and the engine publishes none for the session.
      userId = null,
      containerId = containerId,
      cardCount = cardCount,
      cardContext = cardContext,
      properties = properties,
      streamContext = emptyMap()
    )
  }

  /**
   * Assembles the wire event.
   *
   * Every key is sent on every event, including the ones holding nothing, because the Dart parser
   * reads the whole set and treats a context whose every value is absent as no context at all.
   */
  private fun wireEvent(
    eventName: String,
    receivedAt: Instant,
    userId: String?,
    containerId: String?,
    cardCount: Int?,
    cardContext: Map<String, Any?>,
    properties: Map<String, Any?>,
    streamContext: Map<String, Any?>
  ): Map<String, Any?> = mapOf(
    // The engine mints an identifier and a timestamp of its own when it sends the event, and keeps
    // both, so these name the event as this bridge saw it rather than as the platform recorded it.
    "identifier" to UUID.randomUUID().toString(),
    "timestamp" to receivedAt.toString(),
    "eventName" to eventName,
    "userId" to userId,
    "cardCount" to cardCount,
    "cardContext" to cardContext,
    "properties" to properties,
    "containerId" to containerId,
    "streamContext" to streamContext
  )

  /**
   * Reports when a snooze ends, and the units it was asked for in.
   *
   * The event carries how long the card was snoozed for while the wire carries the moment it comes
   * back, so the moment is [receivedAt] plus that length. A length that cannot be read leaves both
   * out rather than guessing at either.
   */
  private fun applySnoozePeriod(
    snoozePeriod: String,
    receivedAt: Instant,
    properties: MutableMap<String, Any?>
  ) {
    val duration = Duration.parseIsoStringOrNull(snoozePeriod)
    if (duration == null) {
      logger.warn("Cannot read the snooze period '$snoozePeriod', so the unsnooze date is omitted.")
      return
    }
    properties["unsnooze"] = receivedAt.plusMillis(duration.inWholeMilliseconds).toLocalWireString()
    statedSnoozeUnits(snoozePeriod)?.let { properties["snoozePeriod"] = it }
  }

  /**
   * Breaks a snooze length into the units it actually states, so that a host can tell two days from
   * forty-eight hours. A parsed length no longer says which units it was written in, which is why
   * this reads the text.
   */
  private fun statedSnoozeUnits(snoozePeriod: String): Map<String, Int>? {
    val match = SNOOZE_PERIOD_PATTERN.matchEntire(snoozePeriod.trim()) ?: return null
    // A length is negated as a whole, so the sign belongs to each unit it states.
    val sign = if (match.groupValues[SIGN_GROUP] == "-") -1 else 1
    val units = linkedMapOf<String, Int>()
    SNOOZE_UNIT_GROUPS.forEach { (unit, group) ->
      val stated = match.groups[group]?.value ?: return@forEach
      // The decimal separator may be either of the two the format allows.
      val value = stated.replace(',', '.').toDoubleOrNull() ?: return@forEach
      val wholeValue = value.toInt()
      if (wholeValue.toDouble() != value) {
        // The unsnooze date keeps the exact length; a unit is left out rather than stated as a
        // whole number the snooze was not asked for in.
        logger.warn("Omitting the fractional $unit unit of the snooze period '$snoozePeriod'.")
        return@forEach
      }
      units[unit] = sign * wholeValue
    }
    return units.takeIf { it.isNotEmpty() }
  }

  private const val UNKNOWN_EVENT = "UnknownEvent"

  /**
   * The snooze length format, covering exactly the units a length can be read from: days, and hours,
   * minutes and seconds after the time marker. Groups are numbered rather than named because named
   * groups are unavailable on the oldest platform version this SDK supports.
   */
  private val SNOOZE_PERIOD_PATTERN = Regex(
    """([-+])?P(?:(\d+(?:[.,]\d+)?)D)?(?:T(?:(\d+(?:[.,]\d+)?)H)?(?:(\d+(?:[.,]\d+)?)M)?(?:(\d+(?:[.,]\d+)?)S)?)?"""
  )
  private const val SIGN_GROUP = 1

  /** The unit each [SNOOZE_PERIOD_PATTERN] group holds, in the order the pattern states them. */
  private val SNOOZE_UNIT_GROUPS = listOf("day" to 2, "hour" to 3, "minute" to 4, "second" to 5)
}
