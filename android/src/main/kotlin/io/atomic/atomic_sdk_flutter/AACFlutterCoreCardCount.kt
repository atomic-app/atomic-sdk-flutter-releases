package io.atomic.atomic_sdk_flutter

import io.atomic.aaccore.AACCore
import io.atomic.aaccore.ContainerConfiguration
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreCardFilters
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch

/**
 * Reports how many cards a stream container holds, for as long as the host observes it.
 *
 * The engine serves a card count only as part of a container's feed, so each observer subscribes to
 * the feed of the container it watches, with the filters and the polling interval the host asked
 * for, and reports the count that feed carries. A count the host has already been told is not
 * reported again, since the wire's contract is a callback whenever the count changes.
 *
 * [onCountChanged] receives an observer's token and its new count, on the main thread.
 *
 * Observers are held here so that the host can stop one by its token, and so that the end of a
 * session or of the host can stop all of them; a subscription nobody stops keeps polling the
 * container for the rest of the process.
 */
class AACFlutterCoreCardCount(private val onCountChanged: (String, Int) -> Unit) {

  /**
   * One observer: its feed subscription, and the last count reported for it.
   *
   * [subscriptionToken] is the engine's own token, held so the subscription can be canceled, and
   * forgotten once it has been.
   */
  private class CardCountObserver(var subscriptionToken: String?) {

    /** The count the host was last told, or null until it has been told one. */
    var reportedCount: Int? = null
  }

  private val logger = AACFlutterLogger()

  // Observers are created, read and removed on the main thread only: the channel calls that start
  // and stop them arrive there, and every count the engine reports is handed to the main thread
  // before it is looked up here.
  private val observers = mutableMapOf<String, CardCountObserver>()
  private var observersStarted = 0

  /**
   * Starts observing the card count for [containerId] and reports the token naming the observer.
   *
   * [pollingIntervalMillis] is how often the count is refreshed while the transport polls, in
   * milliseconds, and anything below one second becomes one second. [filtersJson] is the wire's
   * filter list, whose filters narrow which cards are counted; a filter the engine cannot express
   * is left out rather than failing the call.
   */
  fun observe(
    containerId: String,
    pollingIntervalMillis: Int,
    filtersJson: List<Map<String, *>>
  ): String {
    val token = nextToken()
    val configuration = ContainerConfiguration(
      containerId,
      AACFlutterCoreCardFilters.cardListFiltersFrom(filtersJson)
    ).apply {
      pollingIntervalInMilli = pollingIntervalMillis.coerceAtLeast(MINIMUM_POLLING_INTERVAL_MILLIS)
      // The transport is left as the engine has it, so the host's own choice of API protocol
      // decides it for every container alike.
    }

    val subscriptionToken =
      AACCore.shared.subscribeToUpdatesForContainer(configuration) { cardFeed ->
        // A feed the engine could not load carries no count, so there is nothing to report.
        val totalCards = cardFeed?.metadata?.totalCards ?: return@subscribeToUpdatesForContainer
        onMainThread { report(token, totalCards) }
      }

    // Recorded once the engine has taken the subscription, so a subscription that could not start
    // leaves nothing behind to stop. No update can be missed by recording it this late: the engine
    // reports from its own thread and every update is handed to the main thread, which is running
    // this until it returns.
    observers[token] = CardCountObserver(subscriptionToken)
    return token
  }

  /**
   * Stops the observer [token] names and reports whether it named one. An observer already stopped,
   * including by the end of a session, is no longer known, which is answered the same way as a
   * token that never named an observer.
   */
  fun stopObserving(token: String): Boolean {
    val observer = observers.remove(token) ?: return false
    cancel(observer)
    return true
  }

  /**
   * Stops every observer and forgets them, which is what the end of a session and the loss of the
   * host both call for. Stopping one of them afterwards reports that it is not known, and no
   * subscription is left running.
   */
  fun stopAll() {
    observers.values.forEach { cancel(it) }
    observers.clear()
  }

  /**
   * Reports [totalCards] for the observer [token] names, unless it has stopped or has already been
   * reported that count. Runs on the main thread, which is the only thread the host can be called
   * from and the one the observers are kept on.
   */
  private fun report(token: String, totalCards: Int) {
    // An update already on its way when its observer stopped belongs to nobody.
    val observer = observers[token] ?: return
    if (observer.reportedCount == totalCards) {
      return
    }
    observer.reportedCount = totalCards
    try {
      onCountChanged(token, totalCards)
    } catch (e: Exception) {
      // A count that could not be delivered is not worth ending the host app for.
      logger.error(e)
    }
  }

  /**
   * Cancels an observer's feed subscription. The token is forgotten with it, so an observer reached
   * again is canceled only the once.
   */
  private fun cancel(observer: CardCountObserver) {
    observer.subscriptionToken?.let { AACCore.shared.unsubscribeToUpdatesForContainer(it) }
    observer.subscriptionToken = null
  }

  /**
   * Mints the token naming an observer. The host holds it as an opaque string, so it need only be
   * unique among the observers this session started. Minted on the main thread, with the rest of
   * the bookkeeping.
   */
  private fun nextToken(): String {
    observersStarted += 1
    return "AACFlutterCardCountObserver-$observersStarted"
  }

  private fun onMainThread(action: () -> Unit) {
    CoroutineScope(Dispatchers.Main + NonCancellable).launch { action() }
  }

  private companion object {
    /** The wire documents a polling interval of at least one second; a shorter one becomes it. */
    const val MINIMUM_POLLING_INTERVAL_MILLIS = 1000
  }
}
