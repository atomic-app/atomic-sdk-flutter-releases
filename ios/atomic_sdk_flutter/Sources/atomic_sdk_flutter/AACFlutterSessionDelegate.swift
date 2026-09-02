//
// AACFlutterSessionDelegate.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Foundation
import AtomicSwiftUISDK

/**
 Callback used internally by the SDK to fetch an authentication token.
 */
typealias AACFlutterAuthTokenCallback = (String?) -> Void

/**
 Session delegate that immediately returns the specified token when requested.
 */
@objc(AACFlutterSessionDelegate)
final class AACFlutterSessionDelegate: NSObject, AACSessionDelegate {

    /**
     Callback used to retrieve an authentication token from the host app.
     */
    var authTokenCallback: AACFlutterAuthTokenCallback?

    /**
     Interval stored to return to iOS SDK.
     */
    var retryIntervalFromFlutter: TimeInterval = 0

    /**
     Interval stored to return to iOS SDK.
     */
    var expiryIntervalFromFlutter: TimeInterval = 60

    /**
     Custom JWT field name for the user ID, stored to return to iOS SDK.
     If nil, the SDK uses its default lookup order: atomic_sub, atomic_id, sub, id.
     */
    var tokenUserIdAttributeFromFlutter: String?

    // Property defaults above reproduce the Objective-C init assignments
    // (fresh requests dictionary, retry 0, expiry 60).
    private var sessionDelegateRequests = [String: AACFlutterSessionDelegateResolutionRequest]()

    func cardSessionDidRequestAuthenticationToken(handler: @escaping AACSessionAuthenticationTokenHandler) {
        let request = AACFlutterSessionDelegateResolutionRequest()
        request.handler = handler
        sessionDelegateRequests[request.identifier] = request
        // The Objective-C original invoked the callback property unconditionally, and
        // calling a nil block crashes there (unlike nil-messaging) - the force-unwrap
        // preserves that contract. The plugin assigns the callback before
        // AACSession.setSessionDelegate, so this is never nil when the SDK calls.
        authTokenCallback!(request.identifier)
    }

    /**
     Invoked by the SDK when a new authentication token is provided by the React Native app.
     */
    func didReceiveAuthenticationToken(_ token: String?, forIdentifier identifier: String) {
        let request = sessionDelegateRequests[identifier]

        if let request = request {
            request.handler(token)
            sessionDelegateRequests.removeValue(forKey: identifier)
        } else {
            AACFlutterLogger.error("Request received for authentication token (\(identifier)) but no matching request was found.")
        }
    }

    func retryInterval() -> TimeInterval {
        return retryIntervalFromFlutter
    }

    func expiryInterval() -> TimeInterval {
        return expiryIntervalFromFlutter
    }

    func tokenUserIdAttribute() -> String? {
        return tokenUserIdAttributeFromFlutter
    }
}
