//
// AACFlutterModalContainerView.swift
// Atomic SDK - Flutter
// Copyright © 2026 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/**
 Factory responsible for creating modal container anchors in Flutter.
 */
final class AACFlutterModalContainerViewFactory: AACFlutterViewFactory {

    override func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return AACFlutterModalContainerView(frame: frame, viewIdentifier: viewId, arguments: args, binaryMessenger: messenger)
    }
}

/**
 View that hosts the SwiftUI modal container anchor in a UIHostingController, for use in Flutter.

 The SDK attaches its modal container to a view rather than rendering one, observing the feed
 from wherever it is attached and displaying the card in a window of its own. The hosted content
 is therefore a zero-size clear view: it exists only to keep the SDK's observation alive, so this
 view reports no size back to Flutter and does not subclass AACFlutterSizeChangingView. The Dart
 layer gives the platform view a one-point frame (a zero-size platform view is not guaranteed to
 be created) and guarantees that only one anchor is mounted at a time.
 */
final class AACFlutterModalContainerView: AACFlutterSwiftUIView {

    override var viewType: String {
        return "io.atomic.sdk.modalContainer"
    }

    override func rootView(model: AACFlutterSwiftUIHostModel) -> AnyView {
        return AnyView(
            Color.clear
                .frame(width: 0, height: 0)
                .modalContainer(containerId: model.containerId, configuration: model.configuration)
        )
    }
}
