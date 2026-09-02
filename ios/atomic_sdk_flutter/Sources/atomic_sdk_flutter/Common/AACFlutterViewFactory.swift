//
// AACFlutterViewFactory.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import UIKit

/**
 Base view factory for Atomic stream containers or single card views.
 */
@objc(AACFlutterViewFactory)
class AACFlutterViewFactory: NSObject, FlutterPlatformViewFactory {

    /**
     The binary messenger to use when communicating back to Flutter.
     */
    let messenger: FlutterBinaryMessenger

    /**
     Creates a new factory for an Atomic stream container or single card view, using the supplied binary messenger.
     */
    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        // Overridden by subclasses. The Objective-C original returned nil here, but the
        // annotated Flutter protocol imports a non-optional return. The base factory is
        // never registered (only its subclasses are), so this is unreachable.
        fatalError("AACFlutterViewFactory subclasses must override create(withFrame:viewIdentifier:arguments:).")
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        return FlutterJSONMessageCodec.sharedInstance()
    }
}
