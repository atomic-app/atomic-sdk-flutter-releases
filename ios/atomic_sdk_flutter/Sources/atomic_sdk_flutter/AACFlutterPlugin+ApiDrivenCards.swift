//
// AACFlutterPlugin+ApiDrivenCards.swift
// Atomic SDK - Flutter
// Copyright © 2026 Atomic.io Limited. All rights reserved.
//
// The API-driven card interface: observes a stream container through AtomicSwiftUISDK and
// serializes the public `Card` model over the method channel for the typed Dart card model.
//

import Flutter
import Foundation
import AtomicSwiftUISDK

private var kAACFlutterStreamObserverId = 1

// MARK: - Observe / stop / teardown

extension AACFlutterPlugin {
    func observeStreamContainer(_ containerId: String, configJson: [String: Any], result: @escaping FlutterResult) {
        let runtimeVariables = configJson["runtimeVariables"] as? [String: String]

        let config = StreamContainerObserverConfiguration()
        // Only an explicit true opts in. The `runtime-vars-updated` analytics event includes
        // resolved runtime-variable values, so it must stay off unless the consumer enabled it.
        config.sendRuntimeVariableAnalytics = (configJson["runtimeVariableAnalytics"] as? NSNumber)?.boolValue ?? false
        config.runtimeVariableResolutionTimeout = (configJson["runtimeVariableResolutionTimeout"] as? NSNumber)?.doubleValue ?? 5
        config.filters = AACSwiftUIFilterParser.parseFilters(fromJson: configJson["filters"] as? [[String: Any]])
        // cardListRefreshInterval is in seconds; the SDK floors values below 1 to 1 and maps 0 to polling off.
        config.cardListRefreshInterval = (configJson["pollingInterval"] as? NSNumber)?.doubleValue ?? 0
        // Apply every host-provided runtime-variable value to every card.
        config.onRuntimeVariablesRequested = { cards in
            guard let vars = runtimeVariables, !vars.isEmpty else { return cards }
            return cards.map { card in
                var c = card
                for (name, value) in vars { c.resolveRuntimeVariable(name: name, value: value) }
                return c
            }
        }

        // Keep the observer object in a registry keyed by a String token: the SDK stops an
        // observation only when handed back the exact observer object, so the token alone is not enough.
        let token = "AACFlutterStreamObserver-\(kAACFlutterStreamObserverId)"
        kAACFlutterStreamObserverId += 1

        let observer = AACSession.observeStreamContainer(identifier: containerId, configuration: config) { [weak self] cards in
            guard let self = self else { return }
            let cardJsonList = (cards ?? []).map { self.serialize($0, hostRuntimeVariables: runtimeVariables) }
            DispatchQueue.main.async {
                self.channel.invokeMethod("onStreamContainerObserved", arguments: [
                    "identifier": token,
                    "cards": cardJsonList,
                ])
            }
        }
        streamObservers[token] = observer
        result(token)
    }

    func stopObservingStreamContainer(_ token: String, result: @escaping FlutterResult) {
        if let observer = streamObservers[token] {
            AACSession.stopObservingStreamContainer(observer)
            streamObservers[token] = nil
        }
        result(true)
    }

    /// Stops every active API-driven stream observer. Called from `logout`.
    func stopAllStreamObservers() {
        for (_, observer) in streamObservers {
            AACSession.stopObservingStreamContainer(observer)
        }
        streamObservers.removeAll()
    }
}

// MARK: - Card -> JSON serialization

extension AACFlutterPlugin {
    func serialize(_ card: Card, hostRuntimeVariables: [String: String]?) -> [String: Any] {
        var runtimeVariablesJson = [String: Any]()
        for runtimeVar in card.runtimeVariables {
            runtimeVariablesJson[runtimeVar.name] = hostRuntimeVariables?[runtimeVar.name] ?? runtimeVar.defaultValue
        }

        var subviewsJson = [String: [String: Any]]()
        for subviewId in card.subviewIds {
            if let sv = card.subview(id: subviewId) {
                subviewsJson[subviewId] = [
                    "title": sv.coreData.title,
                    "components": sv.components.map { serializeComponent($0.data) },
                ]
            }
        }

        return [
            "id": card.instanceId,
            "lifecycleId": card.lifecycleId,
            "status": card.status,
            "runtimeVariables": runtimeVariablesJson,
            "components": card.components.map { serializeComponent($0.data) },
            "subviews": subviewsJson,
            "metadata": serializeMetadata(card),
            "actions": serializeActions(card.actionProperties),
        ]
    }

    private func serializeMetadata(_ card: Card) -> [String: Any] {
        var m: [String: Any] = [
            "receivedAt": card.updatedTime.aacFlutter_ISONSStringFromNSDate(),
            "priority": card.priority,
        ]
        // Nullable fields: omit when nil (Dart _date()/_mapOrNull() treat absent and null identically).
        if let d = card.lastCardActiveTime { m["lastCardActiveTime"] = d.aacFlutter_ISONSStringFromNSDate() }
        if let d = card.createdDate { m["createdDate"] = d.aacFlutter_ISONSStringFromNSDate() }
        if let d = card.expiryDate { m["expiryDate"] = d.aacFlutter_ISONSStringFromNSDate() }
        // Payload maps may arrive as [AnyHashable: Any] elsewhere in the model; bridge through the
        // same JSON-safe helper used for the button/media payload maps for uniform handling.
        if let p = jsonSafeMap(card.payloadMetadata) { m["payloadMetadata"] = p }
        return m
    }

    private func serializeActions(_ a: CardActionProperties) -> [String: Any] {
        func vote(_ menu: CardActionProperties.VoteMenu) -> [String: Any] {
            switch menu {
            case .disabled: return ["overflow": false, "feedbackEnabled": false]
            case .enabled(let label):
                var v: [String: Any] = ["overflow": true, "feedbackEnabled": true]
                if let label = label { v["feedbackLabel"] = label }
                return v
            }
        }
        func overflowMenuStyle(_ style: CardActionProperties.OverflowMenuStyle) -> String {
            switch style {
            case .overflow: return "overflow"
            case .dismiss: return "dismiss"
            case .hidden: return "hidden"
            }
        }
        return [
            "dismiss": ["overflow": !a.flags.contains(.isDismissOverflowDisabled), "swipe": !a.flags.contains(.isDismissSwipeDisabled)],
            "snooze": ["overflow": !a.flags.contains(.isSnoozeOverflowDisabled), "swipe": !a.flags.contains(.isSnoozeSwipeDisabled)],
            "voteUp": vote(a.voteUpMenu),
            "voteDown": vote(a.voteDownMenu),
            // Card-level presentation, distinct from the per-action flags above: it decides what the
            // card's own menu affordance renders as, and whether swiping is available at all.
            "overflowMenuStyle": overflowMenuStyle(a.overflowMenuStyle),
            "isSwipeEnabled": a.isSwipeEnabled,
        ]
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func serializeComponent(_ c: Component) -> [String: Any] {
        switch c {
        case .textBlock(let n):
            var j: [String: Any] = ["type": "textBlock", "text": n.text, "appearance": appearanceString(n.appearance)]
            if let icon = n.icon { j["icon"] = serializeTextBlockIcon(icon) }
            if let cte = n.clickToExpandInfo { j["clickToExpand"] = serializeClickToExpand(cte) }
            return j
        case .media(let n):
            var j: [String: Any] = ["type": "media", "layout": serializeMediaLayout(n.layout), "kind": serializeMediaKind(n.kind)]
            if let u = n.thumbnailURL { j["thumbnailUrl"] = u.absoluteString }
            if let t = n.alternateText { j["alternateText"] = t }
            if let t = n.thumbnailAlternateText { j["thumbnailAlternateText"] = t }
            if let h = n.displayHeight { j["displayHeight"] = Double(h) }
            return j
        case .buttonContainer(let n):
            return ["type": "buttonContainer", "buttons": n.buttons.map { serializeButton($0) }]
        case .category(let n):
            let textItems = n.orderedVisibleTextItems.map { item -> [String: Any] in
                ["role": categoryTextRoleString(item.role), "text": item.text]
            }
            var j: [String: Any] = [
                "type": "category",
                "textItems": textItems,
                "iconDisplay": serializeCategoryIconDisplay(n.iconDisplay),
            ]
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .headline(let n):
            var j: [String: Any] = ["type": "headline", "text": n.text, "appearance": headlineAppearanceString(n.appearance)]
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .listItem(let n):
            var j: [String: Any] = [
                "type": "listItem",
                "text": n.text,
                "style": serializeListItemStyle(n.style),
                "isFirstItem": n.isFirstItem,
                "isLastItem": n.isLastItem,
                "appearance": appearanceString(n.appearance),
                "iconOwnerIsList": n.iconOwnerIsList,
            ]
            if let icon = n.icon { j["icon"] = serializeTextBlockIcon(icon) }
            if let cte = n.clickToExpandInfo { j["clickToExpand"] = serializeClickToExpand(cte) }
            return j
        case .textEditor(let n):
            var j: [String: Any] = [
                "type": "textInput",
                "editorName": n.editorName,
                "numberOfLines": n.numberOfLines,
                "format": layoutKindString(n.componentLayout.kind),
            ]
            if let label = n.componentLayout.label { j["label"] = label }
            if let placeholder = n.componentLayout.placeholder { j["placeholder"] = placeholder }
            if let defaultValue = n.defaultValue { j["defaultValue"] = defaultValue }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .numberEditor(let n):
            var j: [String: Any] = [
                "type": "numberInput",
                "editorName": n.editorName,
                "numberOfLines": n.numberOfLines,
                "format": layoutKindString(n.componentLayout.kind),
            ]
            if let label = n.componentLayout.label { j["label"] = label }
            if let placeholder = n.componentLayout.placeholder { j["placeholder"] = placeholder }
            if let defaultValue = n.defaultValue { j["defaultValue"] = defaultValue }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .switch(let n):
            var j: [String: Any] = [
                "type": "switch",
                "editorName": n.editorName,
                "label": n.label,
            ]
            if let defaultValue = n.defaultValue { j["defaultValue"] = defaultValue }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .stepper(let n):
            var j: [String: Any] = [
                "type": "stepper",
                "editorName": n.editorName,
                "label": n.label,
                "minimumValue": decimalToDouble(n.minimumValue),
                "maximumValue": decimalToDouble(n.maximumValue),
                "stepValue": decimalToDouble(n.stepValue),
            ]
            if let defaultValue = n.defaultValue, let d = Double(defaultValue) { j["defaultValue"] = d }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .checkboxGroup(let n):
            var j: [String: Any] = [
                "type": "checkboxGroup",
                "editorName": n.editorName,
                "items": n.items.map { serializeCheckboxItem($0) },
            ]
            if let defaultValue = n.defaultValue { j["defaultValue"] = defaultValue }
            return j
        case .dropdown(let n):
            var j: [String: Any] = [
                "type": "dropdown",
                "editorName": n.editorName,
                // ComponentLayout.label is optional SDK-side; the Dart model requires a non-null String here
                // (matches Section 5's AACDropdown.label), so a missing label degrades to "".
                "label": n.componentLayout.label ?? "",
                "items": n.items.map { serializeDropdownItem($0) },
                "format": layoutKindString(n.componentLayout.kind),
            ]
            if let placeholder = n.componentLayout.placeholder { j["placeholder"] = placeholder }
            if let defaultValue = n.defaultValue { j["defaultValue"] = serializeDropdownItem(defaultValue) }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .datePicker(let n):
            var j: [String: Any] = [
                "type": "datePicker",
                "editorName": n.editorName,
                // Same non-null-label coalesce as dropdown (Section 5's AACDatePicker.label is non-null).
                "label": n.componentLayout.label ?? "",
                "format": layoutKindString(n.componentLayout.kind),
            ]
            if let placeholder = n.componentLayout.placeholder { j["placeholder"] = placeholder }
            if let defaultValue = n.defaultValue { j["defaultValue"] = defaultValue.aacFlutter_ISONSStringFromNSDate() }
            if let minimumDate = n.minimumDate { j["minimumDate"] = minimumDate.aacFlutter_ISONSStringFromNSDate() }
            if let maximumDate = n.maximumDate { j["maximumDate"] = maximumDate.aacFlutter_ISONSStringFromNSDate() }
            if let icon = n.icon { j["icon"] = serializeIcon(icon) }
            return j
        case .fileUpload(let n):
            return [
                "type": "fileUpload",
                "editorName": n.editorName,
                "bucketId": n.bucketId,
                "allowedTypes": serializeFileUploadAllowedTypes(n.allowedTypes),
                "displayThumbnailPlaceholder": n.displayThumbnailPlaceholder,
                "format": layoutKindString(n.componentLayout.kind),
            ]
        }
    }

    // MARK: - Enum -> lowercase-name string helpers

    private func appearanceString(_ a: TextBlockAppearance) -> String {
        switch a {
        case .primary: return "primary"
        case .secondary: return "secondary"
        case .tertiary: return "tertiary"
        }
    }

    private func headlineAppearanceString(_ a: HeadlineAppearance) -> String {
        switch a {
        case .h1: return "h1"
        case .h2: return "h2"
        case .h3: return "h3"
        }
    }

    private func layoutKindString(_ k: ComponentLayoutKind) -> String {
        switch k {
        case .inline: return "inline"
        case .stacked: return "stacked"
        case .external: return "external"
        }
    }

    private func buttonTypeString(_ t: ButtonType) -> String {
        switch t {
        case .primary: return "primary"
        case .secondary: return "secondary"
        }
    }

    private func categoryTextRoleString(_ r: CategoryTextRole) -> String {
        switch r {
        case .main: return "main"
        case .sub: return "sub"
        }
    }

    private func categoryIconAlignmentString(_ a: CategoryIconAlignment) -> String {
        switch a {
        case .top: return "top"
        case .center: return "center"
        }
    }

    private func customIconImageTypeString(_ t: CustomIconImageType) -> String {
        switch t {
        case .svg: return "svg"
        case .raster: return "raster"
        case .auto: return "auto"
        }
    }

    // MARK: - Sub-object serializers

    private func serializeIcon(_ icon: CustomIcon) -> [String: Any] {
        var j: [String: Any] = ["content": serializeIconContent(icon.content)]
        if let alt = icon.alternativeText { j["alternativeText"] = alt }
        return j
    }

    private func serializeTextBlockIcon(_ icon: TextBlockIcon) -> [String: Any] {
        switch icon {
        case .custom(let customIcon): return ["kind": "custom", "customIcon": serializeIcon(customIcon)]
        case .placeholder: return ["kind": "placeholder"]
        }
    }

    private func serializeIconContent(_ content: CustomIconContent) -> [String: Any] {
        switch content {
        case .image(let url, let type, let fallback):
            var j: [String: Any] = ["kind": "image", "url": url.absoluteString, "imageType": customIconImageTypeString(type)]
            if let fallback = fallback { j["fallbackFontAwesomeIconName"] = fallback }
            return j
        case .fontAwesome(let name):
            return ["kind": "fontAwesome", "name": name]
        }
    }

    private func serializeClickToExpand(_ cte: ClickToExpand) -> [String: Any] {
        [
            "maxDisplayLines": cte.maxDisplayLines,
            "showTextLabel": cte.showTextLabel,
            "hideTextLabel": cte.hideTextLabel,
            "textBlockId": cte.textBlockId,
            "index": cte.index,
            "totalCount": cte.totalCount,
        ]
    }

    private func serializeCategoryIconDisplay(_ d: CategoryIconDisplay) -> [String: Any] {
        switch d {
        case .matchHeaderHeight:
            return ["kind": "matchHeaderHeight"]
        case .matchTextBlockHeight:
            return ["kind": "matchTextBlockHeight"]
        case .fixedSize(let alignment, let iconDimensionHeight):
            return [
                "kind": "fixedSize",
                "alignment": categoryIconAlignmentString(alignment),
                "iconDimensionHeight": Double(iconDimensionHeight),
            ]
        }
    }

    private func serializeListItemStyle(_ s: ListItemStyle) -> [String: Any] {
        switch s {
        case .ordered(let sequenceNumber, let indentIndicator):
            return ["kind": "ordered", "sequenceNumber": Int(sequenceNumber), "indentIndicator": indentIndicator]
        case .unordered:
            return ["kind": "unordered"]
        }
    }

    private func serializeMediaLayout(_ l: MediaLayout) -> [String: Any] {
        switch l {
        case .inline:
            return ["kind": "inline"]
        case .banner:
            return ["kind": "banner"]
        case .text(let label):
            var j: [String: Any] = ["kind": "text"]
            if let label = label { j["label"] = label }
            return j
        case .thumbnail(let label, let description):
            var j: [String: Any] = ["kind": "thumbnail"]
            if let label = label { j["label"] = label }
            if let description = description { j["description"] = description }
            return j
        }
    }

    private func serializeMediaKind(_ k: MediaKind) -> [String: Any] {
        switch k {
        case .image(let action):
            return ["kind": "image", "action": serializeImageAction(action)]
        case .video(let url):
            var j: [String: Any] = ["kind": "video"]
            if let url = url { j["url"] = url.absoluteString }
            return j
        }
    }

    private func serializeImageAction(_ a: ImageAction) -> [String: Any] {
        switch a {
        case .doNothing:
            return ["kind": "doNothing"]
        case .openSourceImage(let url):
            var j: [String: Any] = ["kind": "openSourceImage"]
            if let url = url { j["url"] = url.absoluteString }
            return j
        case .toLink(let url):
            var j: [String: Any] = ["kind": "toLink"]
            if let url = url { j["url"] = url.absoluteString }
            return j
        case .passPayload(let payload):
            var j: [String: Any] = ["kind": "passPayload"]
            if let payload = jsonSafeMap(payload) { j["payload"] = payload }
            return j
        case .toSubview(let subviewId):
            var j: [String: Any] = ["kind": "toSubview"]
            if let subviewId = subviewId { j["subviewId"] = subviewId }
            return j
        }
    }

    private func serializeButton(_ b: ButtonNode) -> [String: Any] {
        var j: [String: Any] = [
            "text": b.text,
            "type": buttonTypeString(b.type),
            "action": serializeButtonAction(b.action),
        ]
        if let icon = b.icon { j["icon"] = serializeIcon(icon) }
        return j
    }

    private func serializeButtonAction(_ a: ButtonAction) -> [String: Any] {
        switch a {
        case .doNothing:
            return ["kind": "doNothing"]
        case .toLink(let url):
            return ["kind": "toLink", "url": url.absoluteString]
        case .passPayload(let payload):
            // Non-optional [AnyHashable: Any] on the SDK side; the Dart model treats a missing/null
            // payload the same as an empty map, so default to [:] rather than omitting the key.
            return ["kind": "passPayload", "payload": jsonSafeMap(payload) ?? [:]]
        case .toSubview(let subviewId):
            return ["kind": "toSubview", "subviewId": subviewId]
        case .submit(let serverPayload, let postAction, let buttonName):
            var j: [String: Any] = ["kind": "submit", "buttonName": buttonName]
            if let serverPayload = jsonSafeMap(serverPayload) { j["serverPayload"] = serverPayload }
            if let postAction = postAction { j["postAction"] = serializeSubmitPostAction(postAction) }
            return j
        case .snooze(let snoozeDate):
            var j: [String: Any] = ["kind": "snooze"]
            if let snoozeDate = snoozeDate { j["snoozeDate"] = snoozeDate.aacFlutter_ISONSStringFromNSDate() }
            return j
        case .dismiss:
            return ["kind": "dismiss"]
        case .voteUp:
            return ["kind": "voteUp"]
        case .voteDown:
            return ["kind": "voteDown"]
        }
    }

    private func serializeSubmitPostAction(_ a: SubmitPostActionType) -> [String: Any] {
        switch a {
        case .payload(let sdkPayload):
            var j: [String: Any] = ["kind": "payload"]
            if let payload = jsonSafeMap(sdkPayload) { j["payload"] = payload }
            return j
        case .url(let url):
            return ["kind": "url", "url": url.absoluteString]
        }
    }

    private func serializeCheckboxItem(_ item: CheckboxItemNode) -> [String: Any] {
        [
            "id": item.id,
            "label": item.label,
            "index": Int(item.index),
            "totalItemCount": Int(item.totalItemCount),
        ]
    }

    private func serializeDropdownItem(_ item: DropdownItem) -> [String: Any] {
        ["title": item.title, "value": item.value]
    }

    private func serializeFileUploadAllowedTypes(_ types: FileUploadAllowedType) -> [String] {
        var result = [String]()
        if types.contains(.staticImage) { result.append("staticImage") }
        return result
    }

    // MARK: - Payload map bridging and numeric conversions

    /// Converts a payload map to a JSON-safe, String-keyed map the Flutter method channel can encode.
    /// Some SDK payload maps are declared `[AnyHashable: Any]` (e.g. `ButtonAction.passPayload`,
    /// `SubmitPostActionType.payload`); a `[String: Any]?` argument (e.g. `submit.serverPayload`,
    /// `Card.payloadMetadata`) passes through the same helper via Swift's Dictionary key upcast to
    /// `AnyHashable`, so every payload site in this file routes through one place.
    private func jsonSafeMap(_ dict: [AnyHashable: Any]?) -> [String: Any]? {
        guard let dict = dict else { return nil }
        var result = [String: Any](minimumCapacity: dict.count)
        for (key, value) in dict {
            result[String(describing: key)] = value
        }
        return result
    }

    private func decimalToDouble(_ d: Decimal) -> Double {
        (d as NSDecimalNumber).doubleValue
    }
}
