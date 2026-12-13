//
// AACFlutterPlugin.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Flutter
import AtomicSwiftUISDK

// MARK: - SDK-event serialization (file-scope functions, mirroring the ObjC C functions
// that sat above -startObservingSDKEvents: in the Objective-C original)

private func eventTypeString(_ eventType: AACSDKEventType) -> String {
    switch eventType {
    case .userRedirected:
        return "UserRedirected"
    case .runtimeVarsUpdated:
        return "RuntimeVarsUpdated"
    case .cardVotedDown:
        return "CardVotedDown"
    case .requestFailed:
        return "RequestFailed"
    case .videoPlayed:
        return "VideoPlayed"
    case .videoCompleted:
        return "VideoCompleted"
    case .cardSubviewExited:
        return "CardSubviewExited"
    case .cardSubviewDisplayed:
        return "CardSubviewDisplayed"
    case .cardCompleted:
        return "Submitted"
    case .cardDismissed:
        return "Dismissed"
    case .cardDisplayed:
        return "CardDisplayed"
    case .cardVotedUp:
        return "CardVotedUp"
    case .snoozeOptionsDisplayed:
        return "SnoozeOptionsDisplayed"
    case .snoozeOptionsCanceled:
        return "SnoozeOptionsCanceled"
    case .cardSnoozed:
        return "Snoozed"
    case .cardFeedUpdated:
        return "CardFeedUpdated"
    case .streamDisplayed:
        return "StreamDisplayed"
    case .sdkInitialized:
        return "SdkInitialized"
    case .notificationReceived:
        return "NotificationReceived"
    case .userFileUploadsStarted:
        return "UserFileUploadsStarted"
    case .userFileUploadsFailed:
        return "UserFileUploadsFailed"
    case .userFileUploadsCompleted:
        return "UserFileUploadsCompleted"
    default:
        return "UnknownEvent"
    }
}

/// Converts an SDK payload map to a String-keyed map the method channel can encode, matching the
/// Dart side's `cast<String, dynamic>()`. Several event payloads are declared `[AnyHashable: Any]`.
private func jsonSafeEventMap(_ dict: [AnyHashable: Any]?) -> [String: Any]? {
    guard let dict = dict else { return nil }
    var result = [String: Any](minimumCapacity: dict.count)
    for (key, value) in dict {
        result[String(describing: key)] = value
    }
    return result
}

/// Serializes a snooze duration as its set calendar components, keyed by unit name. Unset units are
/// omitted rather than reported as zero, so the host can tell "no hours" from "not expressed in
/// hours".
private func snoozePeriodJson(_ components: DateComponents) -> [String: Any] {
    var result = [String: Any]()
    if let year = components.year { result["year"] = NSNumber(value: year) }
    if let month = components.month { result["month"] = NSNumber(value: month) }
    if let day = components.day { result["day"] = NSNumber(value: day) }
    if let hour = components.hour { result["hour"] = NSNumber(value: hour) }
    if let minute = components.minute { result["minute"] = NSNumber(value: minute) }
    if let second = components.second { result["second"] = NSNumber(value: second) }
    return result
}

private func cardViewStateString(_ cardViewState: AACSDKEventCardViewState) -> String? {
    switch cardViewState {
    case .defaultView:
        return "topview"
    case .subview:
        return "subview"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventCardViewState")
        return nil
    }
}

private func downVoteReasonString(_ reason: AACSDKEventVoteDownReason) -> String? {
    switch reason {
    case .tooOften:
        return "too-often"
    case .other:
        return "other"
    case .notRelevant:
        return "not-relevant"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventVoteDownReason")
        return nil
    }
}

private func redirectMethodString(_ redirectMethod: AACSDKEventRedirectLinkMethod) -> String? {
    switch redirectMethod {
    case .payload:
        return "payload"
    case .url:
        return "url"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventRedirectLinkMethod")
        return nil
    }
}

private func detailString(_ detail: AACSDKEventRedirectDetailType) -> String? {
    switch detail {
    case .image:
        return "image"
    case .linkButton:
        return "linkButton"
    case .submitButton:
        return "submitButton"
    case .textLink:
        return "textLink"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventRedirectDetailType")
        return nil
    }
}

private func sourceString(_ source: AACSDKEventActionSource) -> String? {
    switch source {
    case .swipe:
        return "swipe-menu"
    case .overflow:
        return "overflow-menu"
    case .cardButton:
        return "card-button"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventActionSource")
        return nil
    }
}

private func streamModeString(_ streamMode: AACSDKEventStreamMode) -> String? {
    switch streamMode {
    case .vertical:
        return "stream"
    case .horizontal:
        return "horizon"
    case .single:
        return "single"
    case .modal:
        return "modal"
    default:
        AACFlutterLogger.warn("Unknown AACSDKEventStreamMode")
        return nil
    }
}

@objc(AACFlutterPlugin)
public final class AACFlutterPlugin: NSObject, FlutterPlugin {

    let channel: FlutterMethodChannel
    var cardCountObservers = [String: AACFlutterCardCountObserver]()
    /// Active API-driven stream-container observers, keyed by the String token handed to Dart.
    /// The value is the opaque observer object returned by AtomicSwiftUISDK; stopping an
    /// observation requires passing back this exact object.
    var streamObservers: [String: any NSObjectProtocol] = [:]
    private var sessionDelegate: AACFlutterSessionDelegate?
    /// Held strongly for as long as the policy is in force, so the delegate outlives the channel
    /// call that installed it regardless of whether the SDK retains it.
    private var requestDelegate: AACFlutterRequestDelegate?
    private var authTokenRetryInterval: TimeInterval = 0
    private var authTokenExpiryInterval: TimeInterval = 60
    private var authTokenUserIdAttribute: String?
    // Tracks whether the `initialise` channel method has run. Guards the call sites that
    // would otherwise raise NSExceptions inside the SDK (Swift cannot catch those).
    // Deliberately NOT reset on logout - the SDK's environment/API-key state also survives logout.
    private var hasInitialised = false

    public static func register(with registrar: FlutterPluginRegistrar) {
        let factory = AACFlutterStreamContainerFactory(messenger: registrar.messenger())
        registrar.register(factory, withId: "io.atomic.sdk.streamContainer")

        let scvFactory = AACFlutterSingleCardViewFactory(messenger: registrar.messenger())
        registrar.register(scvFactory, withId: "io.atomic.sdk.singleCard")

        let hcvFactory = AACFlutterHorizontalContainerViewFactory(messenger: registrar.messenger())
        registrar.register(hcvFactory, withId: "io.atomic.sdk.horizontalContainer")

        let mcvFactory = AACFlutterModalContainerViewFactory(messenger: registrar.messenger())
        registrar.register(mcvFactory, withId: "io.atomic.sdk.modalContainer")

        let channel = FlutterMethodChannel(name: "io.atomic.sdk.session", binaryMessenger: registrar.messenger())
        let plugin = AACFlutterPlugin(channel: channel)
        registrar.addMethodCallDelegate(plugin, channel: channel)
    }

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    // Handle method calls for static methods on the SDK.
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "setApiBaseUrl":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setApiBaseUrl(args[0] as! String, result: result)
        case "initialise":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSString.self, NSDictionary.self, NSNumber.self], allowNull: true) { result(error); return }
            let args = call.arguments as! [Any]
            guard let environmentId = args[0] as? String, let apiKey = args[1] as? String else {
                result(FlutterError(code: "InvalidArguments", message: "You must supply an environment ID and an API key when you initialise the Atomic SDK.", details: nil))
                return
            }
            initialise(environmentId: environmentId, apiKey: apiKey, hostContext: args[2] as? [String: Any])
            result(true)
        case "enableDebugMode":
            if let error = validateArguments(call.arguments, types: [NSNumber.self]) { result(error); return }
            let args = call.arguments as! [Any]
            // int32Value matches ObjC's C-int truncation of -intValue before widening to NSInteger.
            enableDebugMode(Int((args[0] as! NSNumber).int32Value))
            result(true)
        case "onAuthTokenReceived":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            sessionDelegate?.didReceiveAuthenticationToken(args[0] as? String, forIdentifier: args[1] as! String)
            result(true)
        case "logout":
            if let error = validateArguments(call.arguments, types: []) { result(error); return }
            logout(deregisterNotifications: false, result)
        case "logoutWithNotificationsDeregistered":
            if let error = validateArguments(call.arguments, types: []) { result(error); return }
            logout(deregisterNotifications: true, result)
        case "registerDeviceForNotifications":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            registerDeviceForNotifications(args[0] as! String, environment: args[1] as! String, result: result)
        case "registerStreamContainersForNotifications":
            if let error = validateArguments(call.arguments, types: [NSArray.self]) { result(error); return }
            let args = call.arguments as! [Any]
            registerStreamContainers(forNotifications: args[0] as! [String], result: result)
        case "registerStreamContainersForNotificationsEnabled":
            if let error = validateArguments(call.arguments, types: [NSArray.self, NSNumber.self]) { result(error); return }
            let args = call.arguments as! [Any]
            let enabled = (args[1] as! NSNumber).boolValue
            registerStreamContainers(forNotifications: args[0] as! [String], enabled: enabled, result: result)
        case "deregisterDeviceForNotifications":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            deregisterDeviceForNotifications(environment: args[0] as! String, result: result)
        case "notificationFromPushPayload":
            if let error = validateArguments(call.arguments, types: [NSDictionary.self]) { result(error); return }
            let args = call.arguments as! [Any]
            notificationFromPushPayload(args[0] as! [String: Any], result: result)
        case "startObservingSDKEvents":
            if let error = validateArguments(call.arguments, types: []) { result(error); return }
            startObservingSDKEvents(result)
        case "stopObservingSDKEvents":
            if let error = validateArguments(call.arguments, types: []) { result(error); return }
            stopObservingSDKEvents(result)
        case "observeCardCount":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSNumber.self, NSArray.self]) { result(error); return }
            let args = call.arguments as! [Any]
            observeCardCount(args[0] as! String, atPollingInterval: args[1] as! NSNumber, filterJsonList: args[2] as! [[String: Any]], result: result)
        case "stopObservingCardCount":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            stopObservingCardCount(args[0] as! String, result: result)
        case "trackPushNotificationReceived":
            if let error = validateArguments(call.arguments, types: [NSDictionary.self]) { result(error); return }
            let args = call.arguments as! [Any]
            trackPushNotificationReceived(args[0] as! [String: Any], result: result)
        case "requestCardCount":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            requestCardCount(forStreamContainerWithIdentifier: args[0] as! String, result: result)
        case "userMetrics":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            userMetrics(forStreamContainerWithIdentifier: args[0] as! String, result: result)
        case "registerEmbeddedFonts":
            if let error = validateArguments(call.arguments, types: [NSArray.self]) { result(error); return }
            let args = call.arguments as! [Any]
            registerEmbeddedFonts(args[0] as! [[String: Any]])
            result(true)
        case "setApiProtocol":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setApiProtocol(args[0] as! String)
            result(true)
        case "setRequestPolicy":
            if let error = validateArguments(call.arguments, types: [NSDictionary.self], allowNull: true) { result(error); return }
            let args = call.arguments as! [Any]
            setRequestPolicy(args[0] as? [AnyHashable: Any])
            result(true)
        case "setSessionDelegateRetryInterval":
            if let error = validateArguments(call.arguments, types: [NSNumber.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setSessionDelegateRetryInterval(args[0] as! NSNumber)
            result(true)
        case "setSessionDelegateExpiryInterval":
            if let error = validateArguments(call.arguments, types: [NSNumber.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setSessionDelegateExpiryInterval(args[0] as! NSNumber)
            result(true)
        case "setSessionDelegateTokenUserIdAttribute":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setSessionDelegateTokenUserIdAttribute(args[0] as! String)
            result(true)
        case "sendCustomEvent":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSDictionary.self], allowNull: true) { result(error); return }
            let args = call.arguments as! [Any]
            let properties = args[1] as? [String: Any]
            sendCustomEvent(args[0] as! String, properties: properties, result: result)
        case "flushEvents":
            flushEvents(result)
        case "setEventFlushInterval":
            if let error = validateArguments(call.arguments, types: [NSNumber.self]) { result(error); return }
            let args = call.arguments as! [Any]
            AACSession.setEventFlushInterval((args[0] as! NSNumber).doubleValue)
            result(true)
        case "updateUser":
            if let error = validateArguments(call.arguments, types: [NSDictionary.self]) { result(error); return }
            let args = call.arguments as! [Any]
            updateUser(args[0] as! [String: Any], result: result)
        case "validateUserSettings":
            if let error = validateArguments(call.arguments, types: [NSDictionary.self]) { result(error); return }
            let args = call.arguments as! [Any]
            validateUserSettings(args[0] as! [String: Any], result: result)
        case "setClientAppVersion":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            setClientAppVersion(args[0] as! String)
            result(true)
        case "setSessionDelegate":
            // No argument validation, matching the Objective-C original.
            settingUpSessionDelegate()
            result(true)
        case "observeStreamContainer":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSDictionary.self]) { result(error); return }
            let args = call.arguments as! [Any]
            observeStreamContainer(args[0] as! String, configJson: args[1] as! [String: Any], result: result)
        case "stopObservingStreamContainer":
            if let error = validateArguments(call.arguments, types: [NSString.self]) { result(error); return }
            let args = call.arguments as! [Any]
            stopObservingStreamContainer(args[0] as! String, result: result)
        case "executeCardAction":
            if let error = validateArguments(call.arguments, types: [NSString.self, NSString.self, NSString.self, NSObject.self], allowNull: true) { result(error); return }
            let args = call.arguments as! [Any]
            executeCardAction(containerId: args[0] as! String, cardId: args[1] as! String, actionType: args[2] as! String, actionArg: args[3], result: result)
        default:
            // Matches the Objective-C original: unknown methods warn and return YES,
            // not FlutterMethodNotImplemented.
            AACFlutterLogger.warn("Method call (\(call.method)) not implemented.")
            result(true)
        }
    }

    // MARK: - Argument validation (replaces the AACValidateArguments macros, which cannot be
    // imported: every failure is logged and the last failure message is returned as the
    // FlutterError. Unlike the macros, an argument-count mismatch or a non-array argument
    // returns a clean FlutterError instead of trapping; neither case is reachable from the
    // shipped Dart layer.)
    private func validateArguments(_ arguments: Any?, types: [AnyClass], allowNull: Bool = false) -> FlutterError? {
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

        if args.count != types.count {
            failureMessage = "Argument validation failed: count mismatch. Expected \(types.count) arguments but received \(args.count)."
            AACFlutterLogger.log(failureMessage)
        }

        for i in 0..<min(args.count, types.count) {
            var passed = (args[i] as AnyObject).isKind(of: types[i])
            if !passed && allowNull {
                passed = args[i] is NSNull
            }
            if !passed {
                failureMessage = "Argument validation failed: argument at index \(i) was not of type \(NSStringFromClass(types[i])), got \(args[i]) instead."
                AACFlutterLogger.log(failureMessage)
            }
        }

        if !failureMessage.isEmpty {
            return FlutterError(code: "InvalidArguments", message: failureMessage, details: nil)
        }
        return nil
    }

    private func generateFlutterError(_ error: NSError) -> FlutterError {
        let errorCode = "\(error.domain) (error code \(error.code))"
        var underlyingErrorDescription: String?
        if let underlyingError = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            underlyingErrorDescription = "Underlying error: \(underlyingError.localizedDescription)"
        }
        return FlutterError(code: errorCode, message: error.localizedDescription, details: underlyingErrorDescription)
    }

    // The SDK errors have no HTTP status code.
    private func flutterError(_ error: NSError, reason: String) -> FlutterError {
        let flutterError = generateFlutterError(error)
        var wireDetails: [String: Any] = ["reason": reason]
        wireDetails["details"] = flutterError.details
        return FlutterError(code: flutterError.code, message: flutterError.message, details: wireDetails)
    }

    private func pushTrackingFailureReason(_ error: NSError) -> String {
        if error.domain == AACSessionPushTrackingError.errorDomain {
            switch AACSessionPushTrackingErrorCode(rawValue: error.code) {
            case .invalidPayload:
                return "invalidPayload"
            case .networkError:
                return "networkError"
            default:
                break
            }
        }
        // Android reports each transport failure as a network error.
        return hasURLError(error) ? "networkError" : "receiptFailed"
    }

    private func flushEventsFailureReason(_ error: NSError) -> String {
        if error.domain == AACSessionFlushEventsError.errorDomain,
           AACSessionFlushEventsErrorCode(rawValue: error.code) == .networkError {
            return "networkError"
        }
        // The private token user ID mismatch error of the SDK analytics queue.
        if errorChain(of: error, contains: { $0.domain == "io.atomic.AnalyticsQueue" && $0.code == 2 }) {
            return "otherUserEvents"
        }
        // Android reports each transport failure as a network error.
        return hasURLError(error) ? "networkError" : "dataError"
    }

    private func hasURLError(_ error: NSError) -> Bool {
        errorChain(of: error, contains: { $0.domain == NSURLErrorDomain })
    }

    private func errorChain(of error: NSError, contains predicate: (NSError) -> Bool) -> Bool {
        var current: NSError? = error
        while let candidate = current {
            if predicate(candidate) {
                return true
            }
            current = candidate.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    // MARK: - SDK method implementations

    private func executeCardAction(containerId: String, cardId: String, actionType: String, actionArg: Any?, result: @escaping FlutterResult) {
        let action: AACSessionCardAction
        if actionType == "Dismiss" {
            action = AACSessionCardAction(dismissActionWithContainerId: containerId, cardId: cardId)
        } else if actionType == "Snooze" {
            action = AACSessionCardAction(snoozeActionWithContainerId: containerId, cardId: cardId, snoozeInterval: (actionArg as! NSNumber).doubleValue)
        } else if actionType == "Submit" {
            let arr = actionArg as! [Any]
            action = AACSessionCardAction(submitActionWithContainerId: containerId, cardId: cardId, submitButtonName: arr[0] as! String, submitValues: arr[1] as! [String: Any])
        } else {
            NSException(name: NSExceptionName("ExecuteCardActionTypeException"), reason: "Unknown actionType: \(actionType)", userInfo: nil).raise()
            // Unreachable - raise() always throws; satisfies definite initialization of `action`.
            return
        }
        AACSession.onCardAction(action) { error in
            if error == nil {
                result("Success")
            } else {
                let nsError = error! as NSError
                NSLog("Error executing card action: %@", nsError)
                // The domain guard matters: several SDK error domains reuse raw codes 0/1, so a
                // code-only comparison could misclassify an unrelated error as NetworkError/DataError.
                if nsError.domain == AACSessionCardActionsErrorDomain,
                   nsError.code == AACSessionCardActionsError.Code.networkError.rawValue {
                    result("NetworkError")
                } else if nsError.domain == AACSessionCardActionsErrorDomain,
                          nsError.code == AACSessionCardActionsError.Code.dataError.rawValue {
                    result("DataError")
                } else {
                    NSException(name: NSExceptionName("OnCardActionException"), reason: "Unknown error: \(nsError)", userInfo: nil).raise()
                }
            }
        }
    }

    private func settingUpSessionDelegate() {
        if sessionDelegate != nil {
            return
        }
        let delegate = AACFlutterSessionDelegate()
        sessionDelegate = delegate

        delegate.authTokenCallback = { [weak self] identifier in
            // Mirrors the Objective-C weakSelf dance: checked before dispatching,
            // optional-chained at execution time.
            if self != nil {
                DispatchQueue.main.async {
                    self?.channel.invokeMethod("authTokenRequested", arguments: [
                        "identifier": identifier!
                    ])
                }
            }
        }
        delegate.retryIntervalFromFlutter = authTokenRetryInterval
        delegate.expiryIntervalFromFlutter = authTokenExpiryInterval
        delegate.tokenUserIdAttributeFromFlutter = authTokenUserIdAttribute
        AACSession.setSessionDelegate(delegate)
    }

    private func setClientAppVersion(_ versionString: String) {
        AACSession.setClientAppVersion(versionString)
    }
    private func weekday(fromString weekdayString: String) -> AACUserNotificationTimeframeWeekdays {
        if weekdayString == "monday" {
            return .monday
        } else if weekdayString == "tuesday" {
            return .tuesday
        } else if weekdayString == "wednesday" {
            return .wednesday
        } else if weekdayString == "thursday" {
            return .thursday
        } else if weekdayString == "friday" {
            return .friday
        } else if weekdayString == "saturday" {
            return .saturday
        } else if weekdayString == "sunday" {
            return .sunday
        }
        return .default
    }

    private func validateUserSettings(_ userSettings: [String: Any], result: @escaping FlutterResult) {
        // Returns nil when valid; the Dart layer surfaces the message as-is.
        result(parseUserSettings(userSettings).validate())
    }

    private func updateUser(_ userSettings: [String: Any], result: @escaping FlutterResult) {
        AACSession.updateUser(parseUserSettings(userSettings)) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                AACFlutterLogger.log("Failed to update the user. \(nsError)")
                let errorCode = "\(nsError.domain) (error code \(nsError.code))"
                let flutterError = FlutterError(code: errorCode, message: nsError.localizedDescription, details: nil)
                result(flutterError)
            }
        }
    }

    private func parseUserSettings(_ userSettings: [String: Any]) -> AACUserSettings {
        let parsedSettings = AACUserSettings()
        if let parsedStringValue = userSettings["externalID"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.externalID = parsedStringValue
        }
        if let parsedStringValue = userSettings["name"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.name = parsedStringValue
        }
        if let parsedStringValue = userSettings["email"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.email = parsedStringValue
        }
        if let parsedStringValue = userSettings["phone"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.phone = parsedStringValue
        }
        if let parsedStringValue = userSettings["city"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.city = parsedStringValue
        }
        if let parsedStringValue = userSettings["country"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.country = parsedStringValue
        }
        if let parsedStringValue = userSettings["region"] as? String, !parsedStringValue.isEmpty {
            parsedSettings.region = parsedStringValue
        }
        parsedSettings.notificationsEnabled = (userSettings["notificationsEnabled"] as? NSNumber)?.boolValue ?? false

        // Custom text fields.
        if let textCustomFields = userSettings["textCustomFields"] as? [String: Any] {
            for (key, value) in textCustomFields {
                parsedSettings.setText(value as! String, forCustomField: key)
            }
        }

        // Custom date fields.
        if let dateCustomFields = userSettings["dateCustomFields"] as? [String: Any] {
            for (key, value) in dateCustomFields {
                // Dart sends toIso8601String() output, which always parses; a non-string
                // value or nil parse (both unreachable) skips the field rather than trapping.
                if let date = (value as? String)?.aacFlutter_NSDateFromDateString() {
                    parsedSettings.setDate(date, forCustomField: key)
                }
            }
        }

        if let notificationTimeframes = userSettings["notificationTimeframes"] as? [String: Any] {
            for (key, value) in notificationTimeframes {
                let weekday = self.weekday(fromString: key)
                let timeframes = value as! [[String: Any]]
                var parsedTimeframes = [AACUserNotificationTimeframe]()
                for timeframe in timeframes {
                    // int32Value matches ObjC's C-int truncation of -intValue at each field.
                    let parsedTimeframe = AACUserNotificationTimeframe(startHour: Int((timeframe["startHour"] as? NSNumber)?.int32Value ?? 0),
                                                                       startMinute: Int((timeframe["startMinute"] as? NSNumber)?.int32Value ?? 0),
                                                                       endHour: Int((timeframe["endHour"] as? NSNumber)?.int32Value ?? 0),
                                                                       endMinute: Int((timeframe["endMinute"] as? NSNumber)?.int32Value ?? 0))
                    parsedTimeframes.append(parsedTimeframe)
                }
                parsedSettings.setNotificationTime(parsedTimeframes, weekday: weekday)
            }
        }

        return parsedSettings
    }

    private func sendCustomEvent(_ eventName: String, properties: [String: Any]?, result: @escaping FlutterResult) {
        let event = AACCustomEvent(name: eventName, properties: properties)
        AACSession.send(event) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                AACFlutterLogger.log("Failed to send custom event. \(nsError)")
                let errorCode = "\(nsError.domain) (error code \(nsError.code))"
                let flutterError = FlutterError(code: errorCode, message: nsError.localizedDescription, details: nil)
                result(flutterError)
            }
        }
    }

    private func flushEvents(_ result: @escaping FlutterResult) {
        // Without a session delegate, the SDK raises an NSException that Swift cannot catch.
        guard sessionDelegate != nil else {
            let errMsg = "Failed to flush analytics events: You must call `AACSession.setSessionDelegate` or `AACSession.login` before you flush analytics events."
            AACFlutterLogger.error(errMsg)
            result(FlutterError(code: "flushEvents", message: errMsg, details: ["reason": "dataError"]))
            return
        }
        AACSession.flushEvents { error in
            DispatchQueue.main.async {
                if let nsError = error as NSError? {
                    AACFlutterLogger.log("Failed to flush analytics events. \(nsError)")
                    result(self.flutterError(nsError, reason: self.flushEventsFailureReason(nsError)))
                } else {
                    result(true)
                }
            }
        }
    }

    private func setSessionDelegateExpiryInterval(_ expiryInterval: NSNumber) {
        if expiryInterval.doubleValue < 0 {
            return
        }
        authTokenExpiryInterval = expiryInterval.doubleValue
        if let sessionDelegate = sessionDelegate {
            sessionDelegate.expiryIntervalFromFlutter = expiryInterval.doubleValue
            AACSession.setSessionDelegate(sessionDelegate)
        }
    }

    private func setSessionDelegateRetryInterval(_ retryInterval: NSNumber) {
        if retryInterval.doubleValue < 0 {
            return
        }
        authTokenRetryInterval = retryInterval.doubleValue
        if let sessionDelegate = sessionDelegate {
            sessionDelegate.retryIntervalFromFlutter = retryInterval.doubleValue
            AACSession.setSessionDelegate(sessionDelegate)
        }
    }

    private func setSessionDelegateTokenUserIdAttribute(_ userIdAttribute: String) {
        authTokenUserIdAttribute = userIdAttribute
        if let sessionDelegate = sessionDelegate {
            sessionDelegate.tokenUserIdAttributeFromFlutter = userIdAttribute
            AACSession.setSessionDelegate(sessionDelegate)
        }
    }

    private func setRequestPolicy(_ policyJson: [AnyHashable: Any]?) {
        guard let policyJson = policyJson else {
            requestDelegate = nil
            AACSession.setRequestDelegate(nil)
            return
        }
        let delegate = AACFlutterRequestDelegate(policyJson: policyJson)
        requestDelegate = delegate
        AACSession.setRequestDelegate(delegate)
    }

    private func setApiProtocol(_ protocolName: String) {
        if protocolName == "http" {
            AACSession.setApiProtocol(.http)
        } else if protocolName == "webSockets" {
            AACSession.setApiProtocol(.webSockets)
        }
    }

    private func registerEmbeddedFonts(_ fontList: [[String: Any]]) {
        let dicFontWeight: [String: AACFontWeight] = [
            "bold": .weightBold,
            "regular": .weightRegular,
            "weight100": .weight100,
            "weight200": .weight200,
            "weight300": .weight300,
            "weight400": .weight400,
            "weight500": .weight500,
            "weight600": .weight600,
            "weight700": .weight700,
            "weight800": .weight800,
            "weight900": .weight900,
            "weight950": .weight950
        ]
        let dicFontStyle: [String: AACFontStyle] = [
            "italic": .italic,
            "normal": .normal
        ]
        var embeddedFonts = [AACEmbeddedFont]()
        for fontRaw in fontList {
            // A missing or unknown weight/style key falls back to the default case
            // (.weightRegular / .normal), preserving the long-standing behavior.
            let weight = dicFontWeight[fontRaw["weight"] as? String ?? ""] ?? AACFontWeight.weightRegular
            let style = dicFontStyle[fontRaw["style"] as? String ?? ""] ?? AACFontStyle.normal
            let font = AACEmbeddedFont(familyName: fontRaw["familyName"] as! String,
                                       postscriptName: fontRaw["postscriptName"] as! String,
                                       weight: weight,
                                       style: style)
            embeddedFonts.append(font)
        }
        AACSession.register(embeddedFonts)
    }
    private func userMetrics(forStreamContainerWithIdentifier containerId: String, result: @escaping FlutterResult) {
        AACSession.userMetrics { response, error in
            if error == nil {
                var totalCards = 0
                var unseenCards = 0

                if containerId.isEmpty {
                    totalCards = response?.totalCards() ?? 0
                    unseenCards = response?.unseenCards() ?? 0
                } else {
                    totalCards = response?.totalCardsForStreamContainer(withId: containerId) ?? 0
                    unseenCards = response?.unseenCardsForStreamContainer(withId: containerId) ?? 0
                }

                result([
                    "totalCards": totalCards,
                    "unseenCards": unseenCards
                ])
            } else {
                let nsError = error! as NSError
                AACFlutterLogger.log("Failed to request user metrics. \(nsError)")
                let errorCode = "\(nsError.domain) (error code \(nsError.code))"
                let flutterError = FlutterError(code: errorCode, message: nsError.localizedDescription, details: nil)
                result(flutterError)
            }
        }
    }

    private func requestCardCount(forStreamContainerWithIdentifier containerId: String, result: @escaping FlutterResult) {
        AACSession.requestCardCountForStreamContainer(withIdentifier: containerId) { cardCount in
            if let cardCount = cardCount {
                // int32Value matches ObjC's @([cardCount intValue]) boxing.
                result(cardCount.int32Value)
            } else {
                let errMsg = "The card count is not available for this stream container (\(containerId))."
                AACFlutterLogger.log(errMsg)
                let flutterError = FlutterError(code: "AACSessionRequestCardCountForStreamContainerErrorDomain (error code 1)", message: errMsg, details: nil)
                result(flutterError)
            }
        }
    }

    private func setApiBaseUrl(_ url: String, result: @escaping FlutterResult) {
        let parsedUrl = URL(string: url)
        var errMsg: String?
        if let parsedUrl = parsedUrl {
            // Swift cannot catch the NSException the SDK raises here. The only plugin-reachable
            // raise inside setApiBaseUrl is AACService's NSInternalInconsistencyException when
            // the SDK has been initialised but no session delegate is set; this guard reproduces
            // that case's error text instead.
            if hasInitialised && sessionDelegate == nil {
                errMsg = "Failed to set API base URL: You must call `+[AACSession setSessionDelegate:]` before interacting with the Atomic SDK."
            } else {
                AACSession.setApiBaseUrl(parsedUrl)
            }
        } else {
            errMsg = "Failed to set API base URL: `\(url)` is not a valid URL."
        }
        if let errMsg = errMsg {
            AACFlutterLogger.error(errMsg)
            result(FlutterError(code: "setApiBaseUrl", message: errMsg, details: nil))
        } else {
            result(true)
        }
    }

    private func initialise(environmentId: String, apiKey: String, hostContext: [String: Any]?) {
        AACSession.initialise(withEnvironmentId: environmentId, apiKey: apiKey, hostContext: hostContext)
        // Records that the SDK has been initialised, for the setApiBaseUrl guard.
        hasInitialised = true
    }

    private func enableDebugMode(_ level: Int) {
        AACSession.enableDebugMode(level)
        AACFlutterLogger.setLoggingEnabled(level > 0)
    }

    private func logout(deregisterNotifications: Bool, _ result: @escaping FlutterResult) {
        // Stop all active observers before logging out: card-count observers live in
        // AACFlutterPlugin+CardCount.swift; API-driven stream observers live in
        // AACFlutterPlugin+ApiDrivenCards.swift.
        stopAllCardCountObservers()
        stopAllStreamObservers()

        let completion: AACSessionLogoutCompletionHandler = { error in
            self.sessionDelegate = nil
            self.authTokenUserIdAttribute = nil
            if let error = error {
                AACFlutterLogger.error("Errors when logging out. \(error as NSError)")
                result(self.generateFlutterError(error as NSError))
            } else {
                result(true)
            }
        }

        if deregisterNotifications {
            AACSession.logout(withNotificationsDeregistered: true, completionHandler: completion)
        } else {
            AACSession.logout(completion)
        }
    }
    private func trackPushNotificationReceived(_ payload: [String: Any], result: @escaping FlutterResult) {
        AACSession.trackPushNotificationReceived(payload) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                AACFlutterLogger.log("Failed to track push notification receipt. The push notification payload may not be for an Atomic notification. \(nsError)")
                result(self.flutterError(nsError, reason: self.pushTrackingFailureReason(nsError)))
            }
        }
    }

    private func registerStreamContainers(forNotifications containerIds: [String], result: @escaping FlutterResult) {
        AACSession.registerStreamContainers(forPushNotifications: containerIds) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                if containerIds.count > 0 {
                    AACFlutterLogger.error("Failed to register push notifications for stream containers \(containerIds[0]) etc. \(nsError)")
                } else {
                    AACFlutterLogger.error("Failed to register push notifications for stream containers. \(nsError)")
                }
                result(self.generateFlutterError(nsError))
            }
        }
    }

    private func registerStreamContainers(forNotifications containerIds: [String], enabled: Bool, result: @escaping FlutterResult) {
        AACSession.registerStreamContainers(forPushNotifications: containerIds,
                                            notificationsEnabled: enabled) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                if containerIds.count > 0 {
                    AACFlutterLogger.error("Failed to register push notifications for stream containers \(containerIds[0]) etc. \(nsError)")
                } else {
                    AACFlutterLogger.error("Failed to register push notifications for stream containers. \(nsError)")
                }
                result(self.generateFlutterError(nsError))
            }
        }
    }

    private func pushNotificationEnvironment(from value: String) -> AACPushNotificationEnvironment {
        switch value {
        case "sandbox": return .sandbox
        case "production": return .production
        default: return .both
        }
    }

    private func registerDeviceForNotifications(_ pushToken: String, environment: String, result: @escaping FlutterResult) {
        let tokenData = pushToken.aacFlutter_dataFromHexString()

        // Swift cannot catch the NSInternalInconsistencyException the SDK raises from this call
        // when no session delegate has been set; this guard returns the equivalent FlutterError
        // instead. Other exception types crash, as they always have.
        if sessionDelegate == nil {
            AACFlutterLogger.warn("Failed to register push notifications for the device because it's called before initialisation.")
            result(FlutterError(code: "Failed to register push notifications for the device.",
                                message: "Called before SDK initialisation.",
                                details: nil))
            return
        }

        AACSession.registerDevice(forNotifications: tokenData,
                                  environment: pushNotificationEnvironment(from: environment)) { error in
            if error == nil {
                result(true)
            } else {
                result(self.generateFlutterError(error! as NSError))
            }
        }
    }

    private func deregisterDeviceForNotifications(environment: String, result: @escaping FlutterResult) {
        AACSession.deregisterDeviceForNotifications(with: pushNotificationEnvironment(from: environment)) { error in
            if error == nil {
                result(true)
            } else {
                let nsError = error! as NSError
                AACFlutterLogger.error("Failed to deregister device for push notifications. \(nsError)")
                result(self.generateFlutterError(nsError))
            }
        }
    }

    private func notificationFromPushPayload(_ payload: [String: Any], result: @escaping FlutterResult) {
        guard let notification = AACSession.notification(fromPushPayload: payload) else {
            result(nil)
            return
        }

        result([
            "containerId": notification.containerId,
            "cardInstanceId": notification.cardInstanceId,
            "detail": notification.detail,
            "atomicPushId": notification.atomicPushId,
            "endUserId": notification.endUserId,
            "organisationId": notification.organisationId,
            "streamContainerIds": notification.streamContainerIds,
            "ia": notification.ia,
            "sig": notification.sig
        ])
    }
    private func startObservingSDKEvents(_ result: @escaping FlutterResult) {
        AACSession.observeSDKEvents(completionHandler: { sdkEvent in
            var userId: String? = nil
            var cardCount: NSNumber? = nil
            var propertiesJson = [String: Any]()
            var cardContextJson = [String: Any]()
            var containerId: String? = nil
            var streamContextJson = [String: Any]()
            let rawContents = sdkEvent.getRawContents()
            if let requestFailed = sdkEvent as? AACSDKEventRequestFailed {
                propertiesJson["path"] = requestFailed.failedEndpoint
                propertiesJson["statusCode"] = NSNumber(value: requestFailed.failedStatusCode)
                userId = requestFailed.endUserId
                containerId = requestFailed.streamContainerId
                // A failed request can span several containers, which `containerId` cannot express.
                propertiesJson["streamContainerIds"] = requestFailed.streamContainerIds
                cardContextJson["cardInstanceId"] = requestFailed.cardInstanceId
                // Push fields of a rejected receipt, only in the raw contents.
                let rawProperties = rawContents["properties"] as? [String: Any]
                propertiesJson["atomicPushId"] = rawProperties?["atomicPushId"] as? String
                propertiesJson["organisationId"] = rawProperties?["organisationId"] as? String
                propertiesJson["ia"] = rawProperties?["ia"] as? NSNumber
                propertiesJson["sig"] = rawProperties?["sig"] as? String
                propertiesJson["notificationDetail"] = jsonSafeEventMap(rawProperties?["detail"] as? [AnyHashable: Any])
            }
            else if let authEVT = sdkEvent as? AACSDKEventAuthEVT {
                userId = authEVT.endUserId
                if let sTEVT = sdkEvent as? AACSDKEventSTEVT {
                    containerId = sTEVT.streamContainerId
                    if let cardFeedUpdated = sdkEvent as? AACSDKEventCardFeedUpdated {
                        cardCount = NSNumber(value: cardFeedUpdated.cardCount)
                    }
                    else if let streamDisplayed = sdkEvent as? AACSDKEventStreamDisplayed {
                        streamContextJson["streamLength"] = NSNumber(value: streamDisplayed.streamLength)
                        streamContextJson["streamLengthVisible"] = NSNumber(value: streamDisplayed.streamLengthVisible)
                        streamContextJson["displayMode"] = streamModeString(streamDisplayed.streamMode)
                    }
                    else if let cREVT = sdkEvent as? AACSDKEventCREVT {
                        cardContextJson["cardInstanceId"] = cREVT.cardInstanceId
                        if let cardSnoozed = sdkEvent as? AACSDKEventCardSnoozed {
                            propertiesJson["unsnooze"] = cardSnoozed.unsnoozeDate.aacFlutter_ISONSStringFromNSDate()
                            propertiesJson["snoozePeriod"] = snoozePeriodJson(cardSnoozed.snoozePeriod)
                        }
                        else if let cardCompleted = sdkEvent as? AACSDKEventCardCompleted {
                            propertiesJson["submittedValues"] = jsonSafeEventMap(cardCompleted.submittedValues)
                        }
                        else if let cardVotedDown = sdkEvent as? AACSDKEventCardVotedDown {
                            propertiesJson["message"] = cardVotedDown.otherMessage
                            propertiesJson["reason"] = downVoteReasonString(cardVotedDown.reason)
                            propertiesJson["source"] = sourceString(cardVotedDown.source)
                        }
                        else if let cardVotedUp = sdkEvent as? AACSDKEventCardVotedUp {
                            propertiesJson["source"] = sourceString(cardVotedUp.source)
                        }
                        else if let runtimeVarsUpdated = sdkEvent as? AACSDKEventRuntimeVarsUpdated {
                            propertiesJson["resolvedVariables"] = jsonSafeEventMap(runtimeVarsUpdated.resolvedVariables)
                        }
                        else if let userRedirected = sdkEvent as? AACSDKEventUserRedirected {
                            propertiesJson["linkMethod"] = redirectMethodString(userRedirected.redirectMethod)
                            propertiesJson["redirectPayload"] = jsonSafeEventMap(userRedirected.redirectPayload)
                            propertiesJson["url"] = userRedirected.redirectUrl?.absoluteString
                            propertiesJson["detail"] = detailString(userRedirected.detail)
                        }
                        else if let cardSubEVT = sdkEvent as? AACSDKEventCardSubEVT {
                            propertiesJson["subviewId"] = cardSubEVT.subviewId
                            propertiesJson["subviewLevel"] = NSNumber(value: cardSubEVT.subviewLevel)
                            propertiesJson["subviewTitle"] = cardSubEVT.subviewTitle
                        }
                        else if let videoEvent = sdkEvent as? AACSDKEventVideoEvent {
                            propertiesJson["url"] = videoEvent.videoUrl?.absoluteString
                        }
                        // The remaining branches are sibling AACSDKEventCREVT subclasses, so their
                        // order relative to one another does not matter; each only has to sit
                        // inside this chain to be reached.
                        else if let cardDisplayed = sdkEvent as? AACSDKEventCardDisplayed {
                            propertiesJson["payloadMetadata"] = jsonSafeEventMap(cardDisplayed.payloadMetadata)
                        }
                        else if let notificationReceived = sdkEvent as? AACSDKEventNotificationReceived {
                            propertiesJson["atomicPushId"] = notificationReceived.atomicPushId
                            propertiesJson["organisationId"] = notificationReceived.organisationId
                            propertiesJson["streamContainerIds"] = notificationReceived.streamContainerIds
                            propertiesJson["ia"] = notificationReceived.ia
                            propertiesJson["sig"] = notificationReceived.sig
                            // Kept distinct from the `detail` key, which carries the redirect
                            // component for a user-redirected event.
                            propertiesJson["notificationDetail"] = jsonSafeEventMap(notificationReceived.detail)
                        }
                        else if let fileUploads = sdkEvent as? AACSDKEventUsrFlUpldEVT {
                            propertiesJson["fileInfo"] = fileUploads.fileInfo.map { file in
                                ["filename": file.filename, "bucketId": file.bucketId]
                            }
                        }
                    }
                }
            }

            if let eventHavingViewState = sdkEvent as? AACSDKEventHasViewState {
                propertiesJson["subviewId"] = eventHavingViewState.subviewId
                propertiesJson["subviewLevel"] = NSNumber(value: eventHavingViewState.subviewLevel)
                propertiesJson["subviewTitle"] = eventHavingViewState.subviewTitle
                cardContextJson["cardViewState"] = cardViewStateString(eventHavingViewState.cardViewState)
            }

            // NOTICE These three values can only be seen in getRawContents
            cardContextJson["cardPresentation"] = (rawContents["cardContext"] as? [String: Any])?["cardPresentation"]
            cardContextJson["cardInstanceStatus"] = (rawContents["cardContext"] as? [String: Any])?["cardInstanceStatus"]
            streamContextJson["cardPositionInStream"] = (rawContents["streamContext"] as? [String: Any])?["cardPositionInStream"]

            let sdkEventJson: [String: Any] = [
                "identifier": sdkEvent.eventId,
                "eventName": eventTypeString(sdkEvent.eventType),
                "timestamp": sdkEvent.timeStamp.aacFlutter_ISONSStringFromNSDate(),
                "userId": userId ?? NSNull(),
                "cardCount": cardCount ?? NSNull(),
                "cardContext": cardContextJson,
                "properties": propertiesJson,
                "containerId": containerId ?? NSNull(),
                "streamContext": streamContextJson
            ]
            DispatchQueue.main.async {
                self.channel.invokeMethod("onSDKEvent", arguments: [
                    "sdkEventJson": sdkEventJson
                ])
            }
        })
        result(true)
    }
    private func stopObservingSDKEvents(_ result: @escaping FlutterResult) {
        AACSession.stopObservingSDKEvents()
        result(true)
    }
}
