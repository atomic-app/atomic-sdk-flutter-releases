//
// AACFlutterLogger.swift
// Atomic SDK - Flutter
// Copyright © 2021 Atomic.io Limited. All rights reserved.
//

import Foundation
import os.log

@objc(AACFlutterLogger)
final class AACFlutterLogger: NSObject {

    // Lazily-initialized singleton; `static let` gives the same once-only guarantee
    // as the Objective-C dispatch_once.
    private static let sharedLogger = AACFlutterLogger()

    private var loggingEnabled = false

    /**
     Sets whether debug logging should be enabled within the Flutter wrapper. This can be useful in debug
     builds when integrating the wrapper. Defaults to `NO`. Turning this on or off takes immediate effect.

     @param enabled Whether logging should be enabled within the Flutter wrapper.
     */
    static func setLoggingEnabled(_ enabled: Bool) {
        sharedLogger.loggingEnabled = enabled
    }

    /**
     Logs an error message using the Unified Logging Framework, if logging is enabled using the above method.

     Use this method to send out a message indicating a failed situation or action.

     @param message The message to log.
     */
    static func error(_ message: String) {
        if sharedLogger.loggingEnabled == false {
            return
        }

        os_log("%{public}@", "❌ AtomicSDK Flutter \(message)")
    }

    /**
     Logs a warning message using the Unified Logging Framework, if logging is enabled using the above method.

     Use this method to send out a message indicating a situation or event that needs to be
     noticed and examined but is not a failure.

     @param message The message to log.
     */
    static func warn(_ message: String) {
        if sharedLogger.loggingEnabled == false {
            return
        }

        os_log("%{public}@", "⚠️ AtomicSDK Flutter \(message)")
    }

    /**
     Sends a log message to the system log, if logging is enabled using the above method.

     @param message The message to log.
     */
    static func log(_ message: String) {
        if sharedLogger.loggingEnabled == false {
            return
        }

        os_log("%{public}@", "AtomicSDK Flutter \(message)")
    }
}
