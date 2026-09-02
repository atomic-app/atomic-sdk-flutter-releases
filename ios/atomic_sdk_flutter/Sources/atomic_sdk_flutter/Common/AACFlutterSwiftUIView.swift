//
// AACFlutterSwiftUIView.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import SwiftUI
import AtomicSwiftUISDK

/**
 Backing model for a hosted SwiftUI container. Bumping `generation` recreates the
 SwiftUI view (through `.id`), which is how the `applyFilters`/`refresh`/`updateVariables`
 channel methods take effect: the released SDK exposes no in-place update on a live container.
 */
final class AACFlutterSwiftUIHostModel: ObservableObject {
    @Published var generation = 0
    var configuration: ContainerConfiguration
    let containerId: String

    init(containerId: String, configuration: ContainerConfiguration) {
        self.containerId = containerId
        self.configuration = configuration
    }
}

/**
 SwiftUI root that observes the host model and rebuilds the subclass-supplied content
 whenever the generation changes. Observation lives here, in the base, so a generation
 bump recreates any subclass's content.
 */
struct AACFlutterSwiftUIRoot: View {
    @ObservedObject var model: AACFlutterSwiftUIHostModel
    let content: (AACFlutterSwiftUIHostModel) -> AnyView

    var body: some View {
        content(model)
            .id(model.generation)
    }
}

/**
 Base view hosting an AtomicSwiftUISDK container in a UIHostingController, for use in
 Flutter. Owns the method channel, the host model, the hosting controller embedding,
 and the event and runtime-variable bridges shared by the SwiftUI-backed views.
 */
class AACFlutterSwiftUIView: NSObject, FlutterPlatformView {

    /**
     Method channel used to communicate from the native view back to Flutter.
     (IUO: the channel name needs `viewType` - a subclass override - which Swift cannot
     evaluate before super.init(); assigned immediately after it, before anything else runs.)
     */
    private(set) var channel: FlutterMethodChannel!

    private let containerId: String?
    private var hostingController: UIHostingController<AACFlutterSwiftUIRoot>?
    private var hostModel: AACFlutterSwiftUIHostModel?

    private static let unsupportedCommandCode = "01"

    /**
     Identifier for this view instance, used to derive the method-channel name.
     */
    var viewType: String {
        // Every concrete view overrides this, so the default is unreachable.
        return ""
    }

    init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?, binaryMessenger messenger: FlutterBinaryMessenger) {
        var containerId: String?
        var configuration = ContainerConfiguration()
        if let dict = args as? [AnyHashable: Any] {
            configuration = ContainerConfiguration.fromFlutterDictionary(dict["configuration"] as? [AnyHashable: Any] ?? [:])
            containerId = dict["containerId"] as? String
        }
        self.containerId = containerId
        super.init()

        channel = FlutterMethodChannel(name: "\(viewType)/\(viewId)", binaryMessenger: messenger)
        // Weak: a deallocated view drops the call and the Dart future never completes,
        // which is how this channel has always treated a view that has gone.
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }

        // The SDK callbacks capture the view weakly, so a deallocated view drops events,
        // which is how these events have always been treated.
        configuration.onEvent = { [weak self] event in
            self?.handle(event: event)
        }
        configuration.onRuntimeVariablesRequested = { [weak self] cards in
            await self?.resolveRuntimeVariables(cards) ?? cards
        }

        createView(containerId: containerId, configuration: configuration)
    }

    func view() -> UIView {
        // The annotated Flutter protocol imports a non-optional return, so a view whose
        // hosting controller was never created answers an empty view. Unreachable from the
        // shipped Dart layer, which always supplies a containerId.
        return hostingController?.view ?? UIView()
    }

    /**
     Overridden by subclasses to supply the hosted SwiftUI content. Invoked lazily by the
     observing root on every body evaluation (not during the base initializer), and again
     whenever the generation changes.
     */
    func rootView(model: AACFlutterSwiftUIHostModel) -> AnyView {
        // Every concrete view overrides this, so the default is unreachable.
        return AnyView(EmptyView())
    }

    /**
     Overridden by subclasses that need a differently configured hosting controller. This is
     the single place the hosting controller's safe-area policy is decided, so overrides do
     not call super. Called once from the base initializer, so overrides must not rely on
     subclass state beyond default-initialized stored properties.
     */
    func makeHostingController(rootView: AACFlutterSwiftUIRoot) -> UIHostingController<AACFlutterSwiftUIRoot> {
        let hosting = UIHostingController(rootView: rootView)
        // The SDK already applies `.ignoresSafeArea(.keyboard)`, and this embedding has never
        // performed keyboard avoidance of its own, so exclude the keyboard region; keep the
        // container region so full-height content still respects the screen edges. (No public
        // switch before 16.4.) A view that must behave as plain, position-independent content
        // excludes every region instead.
        if #available(iOS 16.4, *) {
            hosting.safeAreaRegions = .container
        }
        return hosting
    }

    private func createView(containerId: String?, configuration: ContainerConfiguration) {
        guard let containerId = containerId else { return }

        let model = AACFlutterSwiftUIHostModel(containerId: containerId, configuration: configuration)
        hostModel = model

        let root = AACFlutterSwiftUIRoot(model: model) { [weak self] model in
            self?.rootView(model: model) ?? AnyView(EmptyView())
        }
        let hosting = makeHostingController(rootView: root)
        let hostView: UIView = hosting.view
        // The SDK paints its own launch/theme background full-bleed; keep the hosting controller
        // transparent so nothing flashes behind it.
        hostView.backgroundColor = .clear

        hostingController = hosting

        // rootViewController may be nil; the calls below keep the nil-tolerant embedding this
        // view has always performed (real calls keep their possibly-nil argument, calls on the
        // nil receiver become no-ops).
        let rootViewController: UIViewController? = self.rootViewController()
        hosting.willMove(toParent: rootViewController)
        rootViewController?.addChild(hosting)
        hosting.didMove(toParent: rootViewController)

        DispatchQueue.main.async {
            self.channel.invokeMethod("viewLoaded", arguments: nil)
        }
    }

    deinit {
        hostingController?.willMove(toParent: nil)
        hostingController?.view.removeFromSuperview()
        hostingController?.removeFromParent()
        hostingController?.didMove(toParent: nil)
        hostingController = nil
        hostModel = nil
    }

    // MARK: - Inbound channel

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "applyFilters":
            if let error = validateSingleArrayArgument(call.arguments) {
                result(error)
                return
            }
            let filterJson = ((call.arguments as! [Any])[0]) as! [[String: Any]]
            DispatchQueue.main.async {
                // Must run on the main thread as this mutates UI-bound state.
                let parsed = AACSwiftUIFilterParser.parseFilters(fromJson: filterJson)
                self.hostModel?.configuration.filters = parsed.isEmpty ? nil : parsed
                self.reload()
            }
            result(true)
        case "refresh":
            DispatchQueue.main.async { self.reload() }
            result(true)
        case "updateVariables":
            DispatchQueue.main.async { self.reload() }
            result(true)
        default:
            result(FlutterError(code: Self.unsupportedCommandCode,
                                message: "Unsupported command: \(call.method)",
                                details: "Failed to process channel command"))
        }
    }

    /// Recreates the hosted SwiftUI view with the current configuration.
    private func reload() {
        hostModel?.generation += 1
    }

    // The argument validation the single-array channel methods have always applied: logs each
    // failure, returns an InvalidArguments FlutterError on any mismatch, and is unreachable
    // from the shipped Dart layer (which always sends one array argument).
    private func validateSingleArrayArgument(_ arguments: Any?) -> FlutterError? {
        var failureMessage = ""
        let args: NSArray
        if let array = arguments as? NSArray {
            args = array
        } else {
            let description = arguments.map { String(describing: $0) } ?? "(null)"
            failureMessage = "Argument validation failed: expected NSArray but received \(description)."
            AACFlutterLogger.log(failureMessage)
            args = []
        }
        if args.count != 1 {
            failureMessage = "Argument validation failed: count mismatch. Expected 1 arguments but received \(args.count)."
            AACFlutterLogger.log(failureMessage)
        } else if !(args[0] is NSArray) {
            failureMessage = "Argument validation failed: argument at index 0 was not of type NSArray, got \(args[0]) instead."
            AACFlutterLogger.log(failureMessage)
        }
        return failureMessage.isEmpty ? nil : FlutterError(code: "InvalidArguments", message: failureMessage, details: nil)
    }

    // MARK: - Event bridge

    private func handle(event: ContainerConfiguration.Event) {
        switch event {
        case .actionButtonTapped:
            invoke("didTapActionButton", [String: Any]())
        case .linkButtonTapped(let cardInstanceId, let payload):
            invoke("didTapLinkButton", [
                "cardInstanceId": cardInstanceId,
                "containerId": containerId ?? "",
                "actionPayload": jsonSafe(payload),
                "source": "linkButton",
            ])
        case .imageTapped(let cardInstanceId, let payload):
            // Image-payload taps ride the link-button callback, distinguished by source.
            invoke("didTapLinkButton", [
                "cardInstanceId": cardInstanceId,
                "containerId": containerId ?? "",
                "actionPayload": jsonSafe(payload),
                "source": "image",
            ])
        case .submitButtonTappedWithName(let cardInstanceId, let buttonName, let payload):
            invoke("didTapSubmitButton", [
                "cardInstanceId": cardInstanceId,
                "containerId": containerId ?? "",
                "actionPayload": jsonSafe(payload),
                "buttonName": buttonName,
                "source": "submitButton",
            ])
        default:
            invokeCardEvent(cardEventPayload(for: event))
        }
    }

    /// Wire payload for a card event, or nil for kinds that have no channel mapping.
    private func cardEventPayload(for event: ContainerConfiguration.Event) -> [String: Any]? {
        switch event {
        case .cardSubmittedWithName(let cardInstanceId, let buttonName):
            return ["kind": "cardSubmitted", "cardInstanceId": cardInstanceId, "buttonName": buttonName]
        case .cardDismissed(let cardInstanceId):
            return ["kind": "cardDismissed", "cardInstanceId": cardInstanceId]
        case .cardSnoozed(let cardInstanceId):
            return ["kind": "cardSnoozed", "cardInstanceId": cardInstanceId]
        case .cardVotedUseful(let cardInstanceId):
            return ["kind": "cardVotedUseful", "cardInstanceId": cardInstanceId]
        case .cardVotedNotUseful(let cardInstanceId):
            return ["kind": "cardVotedNotUseful", "cardInstanceId": cardInstanceId]
        case .cardSubmitFailed(let cardInstanceId):
            return ["kind": "cardSubmitFailed", "cardInstanceId": cardInstanceId]
        case .cardDismissFailed(let cardInstanceId):
            return ["kind": "cardDismissFailed", "cardInstanceId": cardInstanceId]
        case .cardSnoozeFailed(let cardInstanceId):
            return ["kind": "cardSnoozeFailed", "cardInstanceId": cardInstanceId]
        case .cameraDenied(let cardInstanceId):
            return ["kind": "cameraDenied", "cardInstanceId": cardInstanceId]
        case .cameraRestricted(let cardInstanceId):
            return ["kind": "cameraRestricted", "cardInstanceId": cardInstanceId]
        default:
            // The action-style events are routed to their own channel methods before this mapping
            // is consulted, so only a kind added to the SDK in the future can reach this branch;
            // such a kind is dropped, and invokeCardEvent logs the drop.
            return nil
        }
    }

    private func invokeCardEvent(_ payload: [String: Any]?) {
        guard let payload else {
            AACFlutterLogger.warn("Dropped a card event that has no channel mapping.")
            return
        }
        invoke("didTriggerCardEvent", ["cardEvent": payload])
    }

    private func invoke(_ method: String, _ arguments: [String: Any]) {
        DispatchQueue.main.async {
            self.channel.invokeMethod(method, arguments: arguments)
        }
    }

    // Converts an SDK payload map to a String-keyed map for the method channel, matching the Dart
    // side's `cast<String, dynamic>()`. Mirrors the API-driven serializer's jsonSafeMap.
    private func jsonSafe(_ dict: [AnyHashable: Any]) -> [String: Any] {
        var result = [String: Any](minimumCapacity: dict.count)
        for (key, value) in dict {
            result[String(describing: key)] = value
        }
        return result
    }

    // MARK: - Runtime variables bridge

    private func resolveRuntimeVariables(_ cards: [Card]) async -> [Card] {
        if cards.isEmpty { return cards }

        let cardsToResolve: [[String: Any]] = cards.map { card in
            [
                "lifecycleId": card.lifecycleId,
                "runtimeVariables": card.runtimeVariables.map { ["name": $0.name, "defaultValue": $0.defaultValue] },
            ]
        }

        let reply: Any? = await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                self.channel.invokeMethod("requestRuntimeVariables",
                                          arguments: ["cardsToResolve": cardsToResolve]) { result in
                    continuation.resume(returning: result)
                }
            }
        }

        // The wire's contract: when Flutter replies with anything other than an array
        // (FlutterMethodNotImplemented, an error, or null), the cards are returned unresolved
        // and the SDK falls back to default values. Returning immediately reaches the same end
        // as waiting out the SDK's resolution timeout, without holding the cards up.
        guard let resultArray = reply as? [[String: Any]] else { return cards }

        var resolved = cards
        for cardRaw in resultArray {
            let lifecycleId = cardRaw["lifecycleId"] as? String
            let runtimeVariablesRaw = cardRaw["runtimeVariables"] as? [[String: Any]] ?? []
            for index in resolved.indices where resolved[index].lifecycleId == lifecycleId {
                for variableRaw in runtimeVariablesRaw {
                    // Skip non-string values safely (unreachable from the shipped Dart layer, which
                    // builds the reply from a Map<String, String>).
                    if let name = variableRaw["name"] as? String,
                       let value = variableRaw["runtimeValue"] as? String {
                        resolved[index].resolveRuntimeVariable(name: name, value: value)
                    }
                }
            }
        }
        return resolved
    }

    // MARK: - Flutter host lookup

    private func rootViewController() -> UIViewController? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.rootViewController is FlutterViewController {
                return window.rootViewController
            }
        }
        return nil
    }
}
