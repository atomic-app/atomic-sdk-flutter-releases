//
// AACFlutterRequestDelegate.swift
// Atomic SDK - Flutter
// Copyright © 2026 Atomic.io Limited. All rights reserved.
//

import Foundation
import AtomicSwiftUISDK

/**
 Answers the SDK's request-disposition question from a host-suffix rule list supplied by Flutter.

 The SDK asks for a disposition on the thread that is about to make the request and needs the answer
 before it can proceed. Forwarding the question to Flutter and awaiting the reply would block that
 thread on a round-trip the Flutter engine may not be able to service, so the rules are resolved
 entirely in-process: Flutter sends the whole policy up front and this class evaluates it.
 */
final class AACFlutterRequestDelegate: NSObject, AACRequestDelegate {

    private struct Rule {
        let hostSuffix: String
        let disposition: AACRequestDisposition
    }

    private let rules: [Rule]
    private let fallback: AACRequestDisposition

    init(policyJson: [AnyHashable: Any]) {
        var parsedRules = [Rule]()
        if let rawRules = policyJson["rules"] as? [[String: Any]] {
            for rawRule in rawRules {
                // A rule that cannot be understood is skipped rather than applied loosely: applying
                // a partially-parsed pinning rule is worse than falling through to the fallback.
                guard let hostSuffix = rawRule["hostSuffix"] as? String,
                      let disposition = Self.disposition(from: rawRule["disposition"]) else {
                    AACFlutterLogger.warn("Skipped a request policy rule that could not be parsed: \(rawRule).")
                    continue
                }
                parsedRules.append(Rule(hostSuffix: hostSuffix.lowercased(), disposition: disposition))
            }
        }
        rules = parsedRules
        fallback = Self.disposition(from: policyJson["fallback"]) ?? .allow()
        super.init()
    }

    func disposition(forAtomicRequest requestUrl: URL) -> AACRequestDisposition {
        let host = requestUrl.host?.lowercased() ?? ""
        // First match wins, so the Dart layer's documented rule order is what takes effect. The
        // suffix match is dot-anchored: a rule for `atomic.io` covers `api.atomic.io` but not
        // `notatomic.io`.
        for rule in rules where host == rule.hostSuffix || host.hasSuffix(".\(rule.hostSuffix)") {
            return rule.disposition
        }
        return fallback
    }

    /// Length of a SHA-256 digest in bytes, which a usable pin must decode to.
    private static let sha256ByteCount = 32

    private static func isDigestSizedBase64(_ hash: String) -> Bool {
        guard let decoded = Data(base64Encoded: hash) else { return false }
        return decoded.count == sha256ByteCount
    }

    private static func disposition(from raw: Any?) -> AACRequestDisposition? {
        guard let raw = raw as? [String: Any], let kind = raw["kind"] as? String else { return nil }
        switch kind {
        case "allow":
            return .allow()
        case "deny":
            return .deny()
        case "allowWithPins":
            let hashes = (raw["pins"] as? [String])?.filter { !$0.isEmpty } ?? []
            // Pinning against an empty set would be indistinguishable from not pinning at all, so an
            // empty or unusable pin list denies instead. The caller asked for pinning; silently
            // allowing the request would defeat the reason they asked.
            if hashes.isEmpty {
                AACFlutterLogger.error("A request policy rule asked for certificate pinning but supplied no usable pins; denying those requests.")
                return .deny()
            }
            // Each pin must be the base64-encoded SHA-256 of the certificate's Subject Public Key
            // Info. The SDK rejects the entire pin set if any one entry does not decode to a
            // digest-sized value, which cancels every request to the matched host with no
            // indication of the cause. A hex digest is the mistake that tooling invites: its
            // characters are all valid base64, so it decodes cleanly but to the wrong length.
            // Checking here turns an unexplained connection failure into a named one.
            let unusable = hashes.filter { !Self.isDigestSizedBase64($0) }
            if unusable.isEmpty == false {
                AACFlutterLogger.error("""
                    Certificate pin(s) \(unusable) are not a base64-encoded SHA-256 hash of a \
                    certificate's Subject Public Key Info, so the pin set cannot be used and \
                    requests to the matched host are denied. A hex digest is the usual cause; \
                    supply the base64 form instead.
                    """)
                return .deny()
            }
            return .allow(with: Set(hashes.map { AACCertificatePin(sha256Hash: $0) }))
        default:
            return nil
        }
    }
}
