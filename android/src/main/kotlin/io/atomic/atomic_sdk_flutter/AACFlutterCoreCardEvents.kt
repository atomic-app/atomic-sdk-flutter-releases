package io.atomic.atomic_sdk_flutter

import io.atomic.aaccore.AACCore
import io.atomic.aaccore.eventObserver.AACEventObserverEvent
import io.atomic.aaccore.eventObserver.SDKEvent
import io.atomic.aaccore.model.publicApi.AnalyticsEvent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Reconstructs the per-view card events from the engine's one event stream.
 *
 * The engine has no per-container card-event callback, but its card lifecycle and vote
 * events all carry the container id, so each platform view registers a handler for its
 * container here and receives the card events reconstructed from that stream. The stream is
 * collected only while at least one handler is registered.
 *
 * Every handler registered for a container receives that container's events, and a card
 * action performed through the observer API on the same container reaches them too: the
 * container id is the only discriminator the engine provides.
 *
 * Registration, removal and dispatch all happen on the main thread, which is where platform
 * views are created and disposed and the only thread the host may be called from.
 */
class AACFlutterCoreCardEvents {

  private val logger = AACFlutterLogger()
  private val handlers = mutableMapOf<String, MutableList<(Map<String, Any?>) -> Unit>>()
  private var eventScope: CoroutineScope? = null

  /** Registers [handler] for the card events of [containerId]. */
  fun register(containerId: String, handler: (Map<String, Any?>) -> Unit) {
    handlers.getOrPut(containerId) { mutableListOf() }.add(handler)
    start()
  }

  /**
   * Removes [handler] from [containerId], ending the collection when no handler remains
   * anywhere. A handler that is not registered is ignored, so removal is safe to repeat.
   */
  fun unregister(containerId: String, handler: (Map<String, Any?>) -> Unit) {
    val containerHandlers = handlers[containerId] ?: return
    containerHandlers.remove(handler)
    if (containerHandlers.isEmpty()) {
      handlers.remove(containerId)
    }
    if (handlers.isEmpty()) {
      stop()
    }
  }

  /**
   * Forgets every handler and stops collecting, for when the host itself is going away and
   * the views cannot be relied on to unregister first.
   */
  fun stopAll() {
    handlers.clear()
    stop()
  }

  private fun start() {
    if (eventScope != null) {
      return
    }
    val engineEvents = AACCore.shared.sdkEventObserverSharedFlow
    // Same collection shape as the session-level SDK-event reporting: the engine's flow
    // holds no buffer, so each event is classified off the main thread and handed on
    // without waiting, and one event that cannot be delivered neither ends the collection
    // nor holds back the events after it.
    val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    eventScope = scope
    scope.launch {
      engineEvents.collect { event -> dispatch(event, scope) }
    }
  }

  private fun stop() {
    eventScope?.cancel()
    eventScope = null
  }

  private fun dispatch(event: AACEventObserverEvent, scope: CoroutineScope) {
    val (containerId, payload) = cardEventFrom(event) ?: return
    scope.launch(Dispatchers.Main) {
      // Copied so a handler that unregisters a view while the event is delivered cannot
      // disturb this delivery.
      handlers[containerId]?.toList()?.forEach { handler ->
        try {
          handler(payload)
        } catch (e: Exception) {
          // One handler that cannot take the event is not worth the host app or the other
          // handlers.
          logger.error(e)
        }
      }
    }
  }

  /**
   * The wire's card-event payload for an engine event, or null for events that are not card
   * events. Submissions carry the name of the button that submitted the card; the failure
   * kinds carry the card alone, which is what the sibling platform reports too. Vote events
   * arrive on the analytics branch, and their card instance id is nullable there, which the
   * wire's payload allows.
   */
  private fun cardEventFrom(event: AACEventObserverEvent): Pair<String, Map<String, Any?>>? =
    when (event) {
      is AACEventObserverEvent.SDKGeneratedEvent -> when (val sdkEvent = event.sdkEvent) {
        is SDKEvent.CardCompleted ->
          sdkEvent.containerId to
            payload("cardSubmitted", sdkEvent.cardInstanceId, sdkEvent.buttonName)
        is SDKEvent.CardCompleteFailed ->
          sdkEvent.containerId to payload("cardSubmitFailed", sdkEvent.cardInstanceId)
        is SDKEvent.CardDismissed ->
          sdkEvent.containerId to payload("cardDismissed", sdkEvent.cardInstanceId)
        is SDKEvent.CardDismissFailed ->
          sdkEvent.containerId to payload("cardDismissFailed", sdkEvent.cardInstanceId)
        is SDKEvent.CardSnoozed ->
          sdkEvent.containerId to payload("cardSnoozed", sdkEvent.cardInstanceId)
        is SDKEvent.CardSnoozeFailed ->
          sdkEvent.containerId to payload("cardSnoozeFailed", sdkEvent.cardInstanceId)
        is SDKEvent.CardFeedUpdated -> null
      }
      is AACEventObserverEvent.SDKAnalyticsEvent ->
        when (val analyticsEvent = event.analyticsEvent) {
          is AnalyticsEvent.CardVoteUp ->
            analyticsEvent.containerId to
              payload("cardVotedUseful", analyticsEvent.cardContext.cardInstanceId)
          is AnalyticsEvent.CardVoteDown ->
            analyticsEvent.containerId to
              payload("cardVotedNotUseful", analyticsEvent.cardContext.cardInstanceId)
          else -> null
        }
    }

  private fun payload(
    kind: String,
    cardInstanceId: String?,
    buttonName: String? = null
  ): Map<String, Any?> = buildMap {
    put("kind", kind)
    put("cardInstanceId", cardInstanceId)
    buttonName?.let { put("buttonName", it) }
  }
}
