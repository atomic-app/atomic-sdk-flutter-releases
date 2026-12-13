package io.atomic.atomic_sdk_flutter

import io.atomic.aaccore.AACCore
import io.atomic.aaccore.eventObserver.AACEventObserverEvent
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreSDKEventSerializer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Reports the session engine's events to the host.
 *
 * The engine's own observer setter holds one callback, so it cannot serve two consumers; this
 * collects the engine's event flow instead, which leaves the same stream available to the per-view
 * card events that are reconstructed from it.
 *
 * [onEvent] receives each event in wire form, on the main thread.
 *
 * Reporting is started and stopped from the main thread, which is where the channel calls
 * controlling it arrive.
 */
class AACFlutterCoreSDKEvents(private val onEvent: (Map<String, Any?>) -> Unit) {

  private val logger = AACFlutterLogger()
  private var eventScope: CoroutineScope? = null

  /**
   * Starts reporting events, or leaves the existing reporting alone. A second collector would report
   * every event twice.
   */
  fun start() {
    if (eventScope != null) {
      return
    }
    // Reached from the thread the rest of the bridge reaches the engine from, rather than from the
    // collecting coroutine, since this is what brings the engine up when nothing else has yet.
    val engineEvents = AACCore.shared.sdkEventObserverSharedFlow
    // Each event is handed on from this scope directly rather than from the collecting coroutine, so
    // that an event that cannot be reported neither ends the collection nor holds back the events
    // after it.
    val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
    eventScope = scope
    scope.launch {
      engineEvents.collect { observerEvent -> report(observerEvent, scope) }
    }
  }

  /**
   * Stops reporting events, along with any event not yet reported. Reporting can be started again
   * afterwards.
   */
  fun stop() {
    eventScope?.cancel()
    eventScope = null
  }

  /**
   * Maps one event and hands it to the main thread.
   *
   * The engine's flow holds no buffer, so it waits for every collector to take an event before its
   * own reporting continues. This therefore maps the event and hands the result on without waiting
   * for the main thread, and because the events are handed on one after another the host receives
   * them in the order the engine reported them.
   *
   * Neither an event this bridge cannot map nor one the channel cannot carry is worth ending the
   * reporting or the host app for, so both are logged and passed over.
   */
  private fun report(observerEvent: AACEventObserverEvent, scope: CoroutineScope) {
    val wireEvent = try {
      AACFlutterCoreSDKEventSerializer.wireEventFrom(observerEvent)
    } catch (e: Exception) {
      logger.error(e)
      null
    } ?: return

    scope.launch(Dispatchers.Main) {
      try {
        onEvent(wireEvent)
      } catch (e: Exception) {
        logger.error(e)
      }
    }
  }
}
