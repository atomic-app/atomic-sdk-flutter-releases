package io.atomic.atomic_sdk_flutter.helpers

import java.util.UUID

typealias SessionDelegateCallback = (String?) -> Unit

private class AACFlutterSessionDelegateResolutionRequest(val handler: SessionDelegateCallback) {
  val identifier = UUID.randomUUID().toString()
}

/**
 * Tracks the authentication token requests waiting on the host.
 *
 * Requests are keyed by identifier because more than one can be outstanding at a time, and the
 * host answers each independently.
 *
 * Requests are registered and resolved from the main thread.
 */
class AACFlutterSessionDelegate {
  private var sessionDelegateRequests = mutableMapOf<String, AACFlutterSessionDelegateResolutionRequest>()

  fun didReceiveAuthenticationToken(token: String, identifier: String) {
    // A token with no request waiting on it answers a request this delegate no longer holds, from
    // before the session or the delegate changed, so there is nothing left to hand it to.
    val handler = sessionDelegateRequests[identifier]?.handler ?: return
    handler(token)
    sessionDelegateRequests.remove(identifier)
  }

  fun didRequestNewAuthenticationToken(callback: SessionDelegateCallback): String {
    val request = AACFlutterSessionDelegateResolutionRequest(callback)
    sessionDelegateRequests[request.identifier] = request
    return request.identifier
  }

  /**
   * Abandons every request still waiting on the host. Called when the session ends or a delegate is
   * registered afresh, both of which may bring a different user, so a token answering one of these
   * requests belongs to a session that is no longer current.
   */
  fun clearAllRequests() {
    sessionDelegateRequests.clear()
  }
}
