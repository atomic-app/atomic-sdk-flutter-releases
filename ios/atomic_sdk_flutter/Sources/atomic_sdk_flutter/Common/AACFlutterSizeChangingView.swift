//
// AACFlutterSizeChangingView.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/// Carries geometry readings from the hosted view graph to the view without retaining it.
private final class AACSizeReportRelay {

    weak var view: AACFlutterSizeChangingView?

    func report(_ size: CGSize) {
        view?.reportContentSizeIfNeeded(size)
    }
}

/**
 Base for the SwiftUI-backed views whose height is dictated by their content and reported to
 Flutter over the sizeChanged channel method (the single card and horizontal container views,
 the Dart AACSizeChangingView widgets). The content is plain: it lays out at its natural
 height, the height is read from the SwiftUI content geometry, and the Dart side sizes the
 platform view from it. The hosting controller is excluded from safe-area layout (see
 makeHostingController) so the content neither insets/shifts nor overflows its frame as the
 platform view scrolls over the screen's safe areas.
 */
class AACFlutterSizeChangingView: AACFlutterSwiftUIView {

    /// The last size sent over the channel; reports are deduplicated against it.
    private var lastReportedSize: CGSize = .zero

    /// Weak hop between the hosted view graph and this view.
    private let sizeReportRelay = AACSizeReportRelay()

    /**
     Wraps subclass-supplied content in the height-reporting machinery and returns it for
     rootView(model:). fixedSize keeps the content at its ideal height even though the hosting
     view is pinned to the frame Flutter imposes; without it the measurement would echo back
     whatever height Flutter last applied. The GeometryReader reads the laid-out content size.
     */
    func sizeReporting<Content: View>(_ content: Content) -> AnyView {
        let relay = sizeReportRelay
        relay.view = self
        let reporting = content
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { proxy in
                    // onAppear + onChange rather than a PreferenceKey: onPreferenceChange
                    // callbacks were observed never firing for content hosted this way on
                    // recent iOS, so the geometry is read directly. The single-parameter
                    // onChange is deprecated from iOS 17 but is the only form available at
                    // the iOS 16 floor; it behaves identically for this value type.
                    Color.clear
                        .onAppear {
                            relay.report(proxy.size)
                        }
                        .onChange(of: proxy.size) { newSize in
                            relay.report(newSize)
                        }
                }
            )
        // Top-pin the content in a proposal-sized root so height catch-up frames cannot re-center it.
        let anchored = Color.clear
            .overlay(alignment: .top) { reporting }
        return AnyView(anchored)
    }

    override func makeHostingController(rootView: AACFlutterSwiftUIRoot) -> UIHostingController<AACFlutterSwiftUIRoot> {
        let hosting = UIHostingController(rootView: rootView)
        // The content is plain and must lay out at its natural size wherever the platform view
        // sits, never insetting or overflowing because it has scrolled over the notch or home
        // indicator. Excluding every safe-area region zeroes the hosting controller's insets, so
        // the content fills its frame exactly: no inset shifts it (which fed scroll-tracking
        // height reports) and none extends it past the frame (which overflowed the neighboring
        // Flutter widgets above and below). Deliberately does not call super, which keeps the
        // container region for the stream view's full-height content.
        if #available(iOS 16.4, *) {
            hosting.safeAreaRegions = []
        }
        // Never paint outside the platform-view frame during height catch-up frames.
        hosting.view.clipsToBounds = true
        return hosting
    }

    // MARK: - Height reporting

    /// Normalises, deduplicates, and invokes the channel method the Dart side sizes its
    /// SizedBox from.
    fileprivate func reportContentSizeIfNeeded(_ newSize: CGSize) {
        // ceil avoids the sub-point bottom clipping that fractional SwiftUI heights would
        // cause once Flutter applies the reported height as the platform view's frame.
        let normalizedSize = CGSize(width: ceil(newSize.width), height: ceil(newSize.height))
        guard normalizedSize != .zero, normalizedSize != lastReportedSize else { return }
        lastReportedSize = normalizedSize
        // A zero-height report would collapse the Flutter SizedBox and the platform view
        // would never lay out again, so the height is floored at one point.
        DispatchQueue.main.async {
            self.channel.invokeMethod("sizeChanged", arguments: [
                "width": normalizedSize.width,
                "height": max(1, normalizedSize.height)
            ])
        }
    }
}
