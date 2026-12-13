//
// AACFlutterSessionDelegate.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Foundation
import AtomicSwiftUISDK

/**
 Callback that asks the Flutter app for a token, with the request identifier.
 */
typealias AACFlutterAuthTokenCallback = (String?) -> Void

/**
 Session delegate that forwards each token request to the Flutter app.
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

    private var sessionDelegateRequests = [String: AACFlutterSessionDelegateResolutionRequest]()
    // Guards the requests across SDK tasks and the main thread.
    private let sessionDelegateRequestsLock = NSLock()

    func cardSessionDidRequestAuthenticationToken(handler: @escaping AACSessionAuthenticationTokenHandler) {
        let request = AACFlutterSessionDelegateResolutionRequest()
        request.handler = handler
        sessionDelegateRequestsLock.withLock {
            sessionDelegateRequests[request.identifier] = request
        }
        // Set by the plugin before the delegate is registered.
        authTokenCallback!(request.identifier)
    }

    /**
     Called by the plugin when the Flutter app returns a token.
     */
    func didReceiveAuthenticationToken(_ token: String?, forIdentifier identifier: String) {
        let request = sessionDelegateRequestsLock.withLock {
            sessionDelegateRequests.removeValue(forKey: identifier)
        }

        if let request = request {
            request.handler(token)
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
