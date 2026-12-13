//
// AACFlutterHorizontalContainerView.swift
// Atomic SDK - Flutter
// Copyright © 2022 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/**
 Factory responsible for creating horizontal views in Flutter.
 */
final class AACFlutterHorizontalContainerViewFactory: AACFlutterViewFactory {

    override func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return AACFlutterHorizontalContainerView(frame: frame, viewIdentifier: viewId, arguments: args, binaryMessenger: messenger)
    }
}

/**
 View that hosts the SwiftUI horizontal container in a UIHostingController, for use in Flutter.
 The container is plain content whose height is reported to Flutter over the sizeChanged channel
 method; the height machinery and safe-area opt-out live in AACFlutterSizeChangingView.
 */
final class AACFlutterHorizontalContainerView: AACFlutterSizeChangingView {

    /// The width of every card, supplied in the creation dictionary. It is an initializer
    /// argument of HorizontalContainer (not a ContainerConfiguration field), so it is read here
    /// rather than by the shared configuration mapper. The SDK requires a positive width and the
    /// Dart cardWidth is a required field, so it is passed through unmodified; a non-positive
    /// width has always been rejected on this wire.
    private let cardWidth: CGFloat

    override var viewType: String {
        return "io.atomic.sdk.horizontalContainer"
    }

    override init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?, binaryMessenger messenger: FlutterBinaryMessenger) {
        var cardWidth: CGFloat = 0
        if let dict = args as? [AnyHashable: Any],
           let configuration = dict["configuration"] as? [AnyHashable: Any],
           let rawCardWidth = configuration["cardWidth"] as? NSNumber {
            cardWidth = CGFloat(rawCardWidth.doubleValue)
        }
        self.cardWidth = cardWidth
        super.init(frame: frame, viewIdentifier: viewId, arguments: args, binaryMessenger: messenger)
    }

    override func rootView(model: AACFlutterSwiftUIHostModel) -> AnyView {
        // LazyHorizontalContainer rather than HorizontalContainer: it pins the SDK's subview
        // presentation to the modal path. Host apps can embed the Flutter view controller inside
        // a UINavigationController (add-to-app), which the SDK's navigation detection would
        // otherwise pick up, routing subviews through a navigation stack this platform view does
        // not provide.
        return sizeReporting(
            LazyHorizontalContainer(containerId: model.containerId, cardWidth: cardWidth, configuration: model.configuration)
        )
    }
}
