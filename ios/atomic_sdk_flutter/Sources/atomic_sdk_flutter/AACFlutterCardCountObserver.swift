//
// AACFlutterCardCountObserver.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Foundation

/**
 Object that wraps a native iOS SDK card count observer, for use in Flutter.
 */
@objc(AACFlutterCardCountObserver)
final class AACFlutterCardCountObserver: NSObject {

    /// Identifier used by the Flutter wrapper to distinguish card count observers.
    var identifier: String?

    /// Native object used when observing card counts, used when interacting with the iOS SDK.
    var token: NSObjectProtocol?
}
