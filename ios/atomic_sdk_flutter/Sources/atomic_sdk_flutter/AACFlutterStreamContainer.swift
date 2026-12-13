//
// AACFlutterStreamContainer.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/**
 Factory responsible for creating stream containers in Flutter.
 */
final class AACFlutterStreamContainerFactory: AACFlutterViewFactory {

    override func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return AACFlutterStreamContainer(frame: frame, viewIdentifier: viewId, arguments: args, binaryMessenger: messenger)
    }
}

/**
 View that hosts the SwiftUI stream container in a UIHostingController, for use in Flutter.
 Channel plumbing, hosting, and the event and runtime-variable bridges live in the base.
 */
final class AACFlutterStreamContainer: AACFlutterSwiftUIView {

    override var viewType: String {
        return "io.atomic.sdk.streamContainer"
    }

    override func rootView(model: AACFlutterSwiftUIHostModel) -> AnyView {
        // Force modal presentation of secondary pages so subview routing is deterministic across
        // add-to-app hosts, matching the single-card and horizontal views' Lazy variants. Without
        // this, .automatic would push Atomic subviews onto a host UINavigationController when present.
        return AnyView(StreamContainer(containerId: model.containerId, configuration: model.configuration, navigationMode: .forceModal))
    }
}
