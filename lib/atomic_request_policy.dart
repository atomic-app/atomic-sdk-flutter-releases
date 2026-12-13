import 'package:flutter/foundation.dart';

/// A certificate that requests are allowed to be served by, identified by the base64-encoded
/// SHA-256 hash of its "Subject Public Key Info".
///
/// The encoding matters: the hash must be base64, not the hex digest that certificate tooling
/// prints by default. A hex digest is silently unusable - its characters are all valid base64, so
/// it decodes without error but to the wrong length - and one unusable pin invalidates the whole
/// set, denying every request to the host it applies to. Extract the correct value with:
///
/// ```sh
/// openssl x509 -in cert.pem -pubkey -noout \
///   | openssl pkey -pubin -outform der \
///   | openssl dgst -sha256 -binary \
///   | openssl enc -base64
/// ```
///
/// Listing the same hash more than once in a pin set is harmless; only the distinct hashes are
/// pinned against.
@immutable
class AACCertificatePin {
  const AACCertificatePin(this.sha256Hash);

  /// The base64-encoded SHA-256 hash of the certificate's "Subject Public Key Info".
  final String sha256Hash;
}

/// What the SDK should do with a request it is about to make.
@immutable
sealed class AACRequestDisposition {
  const AACRequestDisposition();

  /// Allow the request, trusting whichever certificate the system trusts.
  const factory AACRequestDisposition.allow() = AACRequestAllow;

  /// Allow the request only if it is served by a certificate matching one of [pins].
  ///
  /// Passing an empty set is a configuration error and is treated as [AACRequestDisposition.deny],
  /// so that a mistake fails closed rather than silently dropping pinning.
  ///
  /// On iOS, video playback is more restricted than other requests when pinned: the media URL
  /// must be HTTPS, and HLS (`.m3u8`) streams are not supported at all, so a pinned rule that
  /// covers your media host breaks HLS video on cards there. If you serve HLS, scope your rules so
  /// the media host falls outside them, or give it [AACRequestDisposition.allow].
  const factory AACRequestDisposition.allowWithPins(
    Set<AACCertificatePin> pins,
  ) = AACRequestAllowWithPins;

  /// Refuse the request.
  const factory AACRequestDisposition.deny() = AACRequestDeny;

  Map<String, dynamic> toJson();
}

/// Allow the request, trusting whichever certificate the system trusts.
final class AACRequestAllow extends AACRequestDisposition {
  const AACRequestAllow();

  @override
  Map<String, dynamic> toJson() => const {'kind': 'allow'};
}

/// Allow the request only if it is served by a certificate matching one of [pins].
final class AACRequestAllowWithPins extends AACRequestDisposition {
  const AACRequestAllowWithPins(this.pins);

  /// Convenience for the common case of pinning against a set of hashes. Repeated hashes are
  /// collapsed to one pin.
  AACRequestAllowWithPins.hashes(Iterable<String> sha256Hashes)
      : pins = sha256Hashes.toSet().map(AACCertificatePin.new).toSet();

  /// The certificates the request may be served by.
  final Set<AACCertificatePin> pins;

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'allowWithPins',
        'pins': pins.map((pin) => pin.sha256Hash).toList(),
      };
}

/// Refuse the request.
final class AACRequestDeny extends AACRequestDisposition {
  const AACRequestDeny();

  @override
  Map<String, dynamic> toJson() => const {'kind': 'deny'};
}

/// Applies a [disposition] to requests whose host is, or is a subdomain of, [hostSuffix].
@immutable
class AACRequestRule {
  const AACRequestRule({required this.hostSuffix, required this.disposition});

  /// The host to match, compared case-insensitively. A rule for `atomic.io` matches `atomic.io`
  /// and `api.atomic.io`, but not `notatomic.io`.
  final String hostSuffix;

  /// What to do with requests matching [hostSuffix].
  final AACRequestDisposition disposition;

  Map<String, dynamic> toJson() => {
        'hostSuffix': hostSuffix,
        'disposition': disposition.toJson(),
      };
}

/// Decides which network requests the SDK may make, and which certificates it will accept for
/// them.
///
/// The policy is a list of [rules] evaluated in order, with the first matching rule winning, and a
/// [fallback] for requests no rule matches. Order specific hosts ahead of broader ones.
///
/// The policy is evaluated inside the SDK at the moment each request is made, so it must be set
/// before the requests you intend to govern. Set it once during app startup, ahead of
/// `AACSession.initialise`.
///
/// ```dart
/// await AACSession.setRequestPolicy(
///   const AACRequestPolicy(
///     rules: [
///       AACRequestRule(
///         hostSuffix: 'atomic.io',
///         disposition: AACRequestDisposition.allowWithPins({
///           AACCertificatePin('<hash>'),
///         }),
///       ),
///     ],
///     fallback: AACRequestDisposition.deny(),
///   ),
/// );
/// ```
@immutable
class AACRequestPolicy {
  const AACRequestPolicy({
    this.rules = const [],
    this.fallback = const AACRequestDisposition.allow(),
  });

  /// The rules to evaluate, in order. The first rule whose host matches decides the request.
  final List<AACRequestRule> rules;

  /// What to do with a request no rule in [rules] matches. Defaults to
  /// [AACRequestDisposition.allow], which leaves the SDK's default behavior unchanged.
  final AACRequestDisposition fallback;

  Map<String, dynamic> toJson() => {
        'rules': rules.map((rule) => rule.toJson()).toList(),
        'fallback': fallback.toJson(),
      };
}
