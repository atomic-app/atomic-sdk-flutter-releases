//
// AACFlutterSessionDelegateResolutionRequest.swift
// Atomic SDK - Flutter
// Copyright © 2022 Atomic.io Limited. All rights reserved.
//

import Foundation
import AtomicSwiftUISDK

/**
 Used internally by the SDK to match an auth token response to its original request.
 */
@objc(AACFlutterSessionDelegateResolutionRequest)
final class AACFlutterSessionDelegateResolutionRequest: NSObject {

    /**
     Handler returned by the AACSessionDelegate implementation, called when a token is provided.
     (IUO: assigned by the session delegate immediately after creation, as in the
     Objective-C original, whose nonnull property was likewise only set after init.
     Calling it unassigned traps - the Objective-C nil-block call crashed too.)
     */
    var handler: AACSessionAuthenticationTokenHandler!

    /**
     Generated identifier that represents a specific authentication token request.
     */
    let identifier: String = UUID().uuidString
}
