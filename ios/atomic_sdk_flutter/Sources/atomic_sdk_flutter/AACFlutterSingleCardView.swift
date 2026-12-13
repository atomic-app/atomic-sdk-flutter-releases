//
// AACFlutterSingleCardView.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/**
 Factory responsible for creating single card views in Flutter.
 */
final class AACFlutterSingleCardViewFactory: AACFlutterViewFactory {

    override func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return AACFlutterSingleCardView(frame: frame, viewIdentifier: viewId, arguments: args, binaryMessenger: messenger)
    }
}

/**
 View that hosts the SwiftUI single card container in a UIHostingController, for use in
 Flutter. The card is plain content whose height is reported to Flutter over the sizeChanged
 channel method; the height machinery and safe-area opt-out live in AACFlutterSizeChangingView.
 */
final class AACFlutterSingleCardView: AACFlutterSizeChangingView {

    override var viewType: String {
        return "io.atomic.sdk.singleCard"
    }

    override func rootView(model: AACFlutterSwiftUIHostModel) -> AnyView {
        // LazySingleCardContainer rather than SingleCardContainer: it pins the SDK's subview
        // presentation to the modal path. Host apps can embed the Flutter view controller
        // inside a UINavigationController (add-to-app), which the SDK's navigation detection
        // would otherwise pick up, routing subviews through a navigation stack this platform
        // view does not provide.
        return sizeReporting(LazySingleCardContainer(containerId: model.containerId, configuration: model.configuration))
    }
}
