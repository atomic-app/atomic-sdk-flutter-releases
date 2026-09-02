//
// ContainerConfiguration+Flutter.swift
// Atomic SDK - Flutter
// Copyright © 2026 Atomic.io Limited. All rights reserved.
//
// Builds an AtomicSwiftUISDK ContainerConfiguration from the Flutter creation dictionary,
// shared by the stream-container, single-card, horizontal-container, and modal-container
// views. The single-card dictionary's extra automaticallyLoadNextCard key is deliberately
// unmapped: the SwiftUI SDK always advances to the next card, so the flag is a documented
// no-op. The horizontal keys (emptyStyle / headerAlignment / lastCardAlignment /
// scrollMode) map onto the configuration's horizontal* fields, and the modal key
// (modalContainerPosition) maps onto modalContainerPosition; each is inert for the views
// that never send it.
//

import SwiftUI
import AtomicSwiftUISDK

private let kCustomStringMapping: [String: ContainerConfiguration.CustomString] = [
    "votingUseful": .votingUseful,
    "cardListTitle": .cardListTitle,
    "cardSnoozeTitle": .snoozeTitle,
    "votingNotUseful": .votingNotUseful,
    "allCardsCompleted": .allCardsCompleted,
    "awaitingFirstCard": .awaitingFirstCard,
    "votingFeedbackTitle": .votingFeedbackTitle,
    "cardListFooterMessage": .cardListFooterMessage,
    "tryAgainTitle": .tryAgainTitle,
    "dataLoadFailedMessage": .dataLoadFailedMessage,
    "noInternetConnectionMessage": .noInternetConnectionMessage,
    "toastCardDismissedMessage": .toastCardDismissedMessage,
    "toastCardCompletedMessage": .toastCardCompletedMessage,
    "toastCardSnoozeMessage": .toastCardSnoozeMessage,
    "toastCardFeedbackMessage": .toastCardFeedbackMessage,
    "processingStateMessage": .processingStateMessage,
    "processingStateCancelButtonTitle": .processingStateCancelButtonTitle,
    "toastFileUploadFailedMessage": .toastFileUploadFailedMessage,
    "requestCameraAccessMessage": .requestCameraAccessMessage,
    "requestCameraAccessSettingsTitle": .requestCameraAccessSettingsTitle,
    "thumbnailImageActionLinkTitle": .thumbnailImageActionLinkTitle,
    "thumbnailVideoActionLinkTitle": .thumbnailVideoActionLinkTitle,
    "cardDismissTitle": .dismissTitle,
    "votingFeedbackValidationMessage": .votingFeedbackValidationMessage,
]

private let kInterfaceStyleMapping: [String: ContainerConfiguration.InterfaceStyle] = [
    "automatic": .automatic,
    "light": .light,
    "dark": .dark,
]

private let kPresentationStyleMapping: [String: ContainerConfiguration.PresentationStyle] = [
    "withoutButton": .withoutButton,
    "withActionButton": .withActionButton,
    // AtomicSwiftUISDK has no equivalent of the Flutter `withContextualButton`; it degrades to
    // `.withoutButton`.
    "withContextualButton": .withoutButton,
]

private let kColourScale = 255.0

extension ContainerConfiguration {

    static func fromFlutterDictionary(_ dict: [AnyHashable: Any]) -> ContainerConfiguration {
        var config = ContainerConfiguration()

        if let pollingInterval = dict["pollingInterval"] as? NSNumber {
            config.cardListRefreshInterval = pollingInterval.doubleValue
        }

        if let cardVotingOptions = dict["cardVotingOptions"] as? String {
            config.cardVotingOptions = votingOption(from: cardVotingOptions)
        }

        if let launchColors = dict["launchColors"] as? [AnyHashable: Any] {
            if let colour = colour(from: launchColors["background"]) { config.launchBackgroundColor = colour }
            if let colour = colour(from: launchColors["loadingIndicator"]) { config.launchLoadingIndicatorColor = colour }
            if let colour = colour(from: launchColors["button"]) { config.launchButtonColor = colour }
            if let colour = colour(from: launchColors["text"]) { config.launchTextColor = colour }
        }

        if let interfaceStyle = dict["interfaceStyle"] as? String {
            config.interfaceStyle = kInterfaceStyleMapping[interfaceStyle] ?? .automatic
        }

        if let customStrings = dict["customStrings"] as? [String: Any] {
            for (key, value) in customStrings {
                if let value = value as? String, let mapped = kCustomStringMapping[key] {
                    config.setCustomValue(value, for: mapped)
                }
            }
        }

        if let presentationStyle = dict["presentationStyle"] as? String {
            config.presentationStyle = kPresentationStyleMapping[presentationStyle] ?? .withoutButton
        }

        if let enabledUiElements = dict["enabledUiElements"] as? [String] {
            var elements: UIElement = []
            for elementName in enabledUiElements {
                switch elementName {
                case "cardListToast": elements.insert(.cardListToast)
                case "cardListFooterMessage": elements.insert(.cardListFooterMessage)
                case "cardListHeader": elements.insert(.cardListHeader)
                case "requestCameraUsage": elements.insert(.requestCameraUsage)
                default: break
                }
            }
            // The set is assigned wholesale, so only the elements the Dart layer sends are
            // enabled; the Dart default includes requestCameraUsage.
            config.enabledUIElements = elements
        }

        if let runtimeVariableTimeout = dict["runtimeVariableResolutionTimeout"] as? NSNumber {
            config.runtimeVariableResolutionTimeout = runtimeVariableTimeout.doubleValue
        }

        if let runtimeVariableAnalytics = dict["runtimeVariableAnalytics"] as? NSNumber {
            config.sendRuntimeVariableAnalytics = runtimeVariableAnalytics.boolValue
        }

        if let cardMaxWidth = dict["cardMaxWidth"] as? NSNumber {
            let width = cardMaxWidth.doubleValue
            // Documented Flutter semantics: <= 0 uses the container width (fill); > 0 fixes the width,
            // aligned per cardMaxWidthAlignment (absent -> center, the historical default).
            if width > 0 {
                let alignment = cardMaxWidthAlignment(from: dict["cardMaxWidthAlignment"] as? String)
                config.cardMaxWidth = .fixed(CGFloat(width), alignment: alignment)
            } else {
                config.cardMaxWidth = .fill
            }
        }

        if let edges = dict["ignoresSafeAreaEdges"] as? [String], !edges.isEmpty {
            var edgeSet: Edge.Set = []
            for edge in edges {
                switch edge {
                case "top": edgeSet.insert(.top)
                case "leading": edgeSet.insert(.leading)
                case "bottom": edgeSet.insert(.bottom)
                case "trailing": edgeSet.insert(.trailing)
                default: break
                }
            }
            config.ignoresSafeAreaEdges = edgeSet
            // Absent or empty leaves the SDK default (nil = do not expand). Stream-only in the SDK.
        }

        // Applied before the container's first load, so a filtered container never shows an
        // unfiltered feed first. The applyFilters channel method replaces this set afterwards.
        if let filterJson = dict["filters"] as? [[String: Any]] {
            let parsed = AACSwiftUIFilterParser.parseFilters(fromJson: filterJson)
            config.filters = parsed.isEmpty ? nil : parsed
        }

        if let emptyStyleRaw = dict["emptyStyle"] as? String {
            config.horizontalEmptyStyle = emptyStyleRaw == "shrink" ? .shrink : .standard
        }

        if let headerAlignmentRaw = dict["headerAlignment"] as? String {
            config.horizontalTitleAlignment = headerAlignmentRaw == "left" ? .leading : .center
        }

        if let lastCardAlignmentRaw = dict["lastCardAlignment"] as? String {
            config.horizontalLastCardAlignment = horizontalLastCardAlignment(from: lastCardAlignmentRaw)
        }

        if let scrollModeRaw = dict["scrollMode"] as? String {
            config.horizontalScrollMode = horizontalScrollMode(from: scrollModeRaw)
        }

        if let position = dict["modalContainerPosition"] as? [AnyHashable: Any],
           let type = position["type"] as? String {
            config.modalContainerPosition = modalContainerPosition(from: type,
                                                                   offset: position["offset"] as? NSNumber)
        }

        return config
    }

    // `cardVotingOptions` / `VotingOption` are deprecated in the SDK (Workbench voting replaces
    // them) but still present and still sent by the Flutter layer, so it is mapped for parity;
    // the compiler's two deprecation warnings here are intentional.
    private static func votingOption(from raw: String) -> VotingOption {
        switch raw {
        case "useful": return .useful
        case "notUseful": return .notUseful
        case "both": return [.useful, .notUseful]
        default: return .none // "none" and any unrecognized value disable voting
        }
    }

    // Decodes the wire's colour (ARGB packed in an Int32) into a SwiftUI Color with the exact
    // arithmetic this wire has always been read with: int32Value matches C-int truncation, and
    // the bit-pattern reinterpret matches C's unsigned conversion under the 0xff000000 mask.
    private static func colour(from object: Any?) -> Color? {
        guard let number = object as? NSNumber else { return nil }
        let value = UInt32(bitPattern: number.int32Value)
        let opacity = (0xff000000 & value) >> 24
        let red = (0x00ff0000 & value) >> 16
        let green = (0x0000ff00 & value) >> 8
        let blue = (0x000000ff & value) >> 0
        return Color(red: Double(red) / kColourScale,
                     green: Double(green) / kColourScale,
                     blue: Double(blue) / kColourScale,
                     opacity: Double(opacity) / kColourScale)
    }

    // "left"/"center"/"scaleToFill" map 1:1. Any unrecognized value uses `.leading` (the SDK
    // default, matching the Dart default).
    private static func horizontalLastCardAlignment(from raw: String) -> HorizontalContainerLastCardAlignment {
        switch raw {
        case "center": return .center
        case "scaleToFill": return .scaleToFill
        default: return .leading
        }
    }

    // `.snap` is only available on iOS 17+ (the SDK itself defaults to `.snap` on iOS 17 and
    // `.free` on iOS 16). "free" and any unrecognized value use `.free`.
    private static func horizontalScrollMode(from raw: String) -> HorizontalContainerScrollMode {
        if raw == "snap" {
            if #available(iOS 17.0, *) {
                return .snap
            }
        }
        return .free
    }

    // "top"/"bottom" carry an offset in display points; the SDK clamps negatives to zero. A
    // missing offset means flush with the edge. "center" and any unrecognized type use
    // `.center`, the SDK default (matching the Dart default).
    private static func modalContainerPosition(from type: String, offset: NSNumber?) -> ModalContainerPosition {
        switch type {
        case "top": return .top(CGFloat(offset?.doubleValue ?? 0))
        case "bottom": return .bottom(CGFloat(offset?.doubleValue ?? 0))
        default: return .center
        }
    }

    // "leading"/"trailing" map 1:1; "center" and any unrecognized value (incl. absent) use .center,
    // the historical Flutter default when cardMaxWidth carried no alignment.
    private static func cardMaxWidthAlignment(from raw: String?) -> CardMaxWidthStrategy.Alignment {
        switch raw {
        case "leading": return .leading
        case "trailing": return .trailing
        default: return .center
        }
    }
}
