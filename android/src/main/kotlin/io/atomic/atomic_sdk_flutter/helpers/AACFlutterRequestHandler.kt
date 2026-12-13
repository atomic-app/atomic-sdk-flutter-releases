package io.atomic.atomic_sdk_flutter.helpers

import android.net.Uri
import io.atomic.aaccore.AACCertificatePin
import io.atomic.aaccore.AACNetworkRequestDisposition
import io.atomic.aaccore.AACNetworkRequestHandler
import io.atomic.atomic_sdk_flutter.AACFlutterLogger

/**
 * Answers the engine's request-disposition question from a host-suffix rule list supplied by the
 * Dart layer.
 *
 * The engine asks for a disposition on the thread that is about to make the request and needs the
 * answer before it can proceed. Forwarding the question to the Dart layer and awaiting the reply
 * would block that thread on a round-trip the Flutter engine may not be able to service, so the
 * rules are resolved entirely in-process: the Dart layer sends the whole policy up front and this
 * class evaluates it.
 */
internal class AACFlutterRequestHandler(policyJson: Map<*, *>) : AACNetworkRequestHandler {

  private class Rule(val hostSuffix: String, val disposition: AACNetworkRequestDisposition)

  private val logger = AACFlutterLogger()
  private val rules: List<Rule>
  private val fallback: AACNetworkRequestDisposition

  init {
    val parsedRules = mutableListOf<Rule>()
    (policyJson["rules"] as? List<*>)?.forEach { rawRule ->
      // A rule that cannot be understood is skipped rather than applied loosely: applying a
      // partially-parsed pinning rule is worse than falling through to the fallback.
      val ruleJson = rawRule as? Map<*, *>
      val hostSuffix = ruleJson?.get("hostSuffix") as? String
      val disposition = dispositionFrom(ruleJson?.get("disposition"))
      if (hostSuffix == null || disposition == null) {
        logger.warn("Skipped a request policy rule that could not be parsed: $rawRule.")
      } else {
        parsedRules += Rule(hostSuffix.lowercase(), disposition)
      }
    }
    rules = parsedRules
    fallback = dispositionFrom(policyJson["fallback"]) ?: AACNetworkRequestDisposition.Allow
  }

  override fun dispositionForAtomicRequest(url: String): AACNetworkRequestDisposition {
    val host = hostOf(url)
    // First match wins, so the Dart layer's documented rule order is what takes effect. The
    // suffix match is dot-anchored: a rule for `atomic.io` covers `api.atomic.io` but not
    // `notatomic.io`.
    for (rule in rules) {
      if (host == rule.hostSuffix || host.endsWith(".${rule.hostSuffix}")) {
        return rule.disposition
      }
    }
    return fallback
  }

  /**
   * The request's host, lowercased; a URL whose host cannot be read matches only the fallback.
   *
   * The URL arrives as the string form of a request the engine's HTTP stack already accepted, so
   * it is read with a parser at least as tolerant: a stricter grammar would throw on characters
   * that stack leaves raw in query strings (or drop hosts it dislikes), and every such miss would
   * send a governed request to the fallback instead of its rule - failing open for exactly the
   * hosts the policy names.
   */
  private fun hostOf(url: String): String = Uri.parse(url).host?.lowercase() ?: ""

  private fun dispositionFrom(raw: Any?): AACNetworkRequestDisposition? {
    val rawJson = raw as? Map<*, *> ?: return null
    return when (rawJson["kind"] as? String) {
      "allow" -> AACNetworkRequestDisposition.Allow
      "deny" -> AACNetworkRequestDisposition.Deny
      "allowWithPins" -> {
        val hashes = (rawJson["pins"] as? List<*>)
          ?.filterIsInstance<String>()
          ?.filter { it.isNotEmpty() }
          ?.distinct()
          ?: emptyList()
        // Pinning against an empty set would be indistinguishable from not pinning at all, so an
        // empty or unusable pin list denies instead. The caller asked for pinning; silently
        // allowing the request would defeat the reason they asked.
        if (hashes.isEmpty()) {
          logger.warn(
            "A request policy rule asked for certificate pinning but supplied no usable pins; " +
              "denying those requests."
          )
          return AACNetworkRequestDisposition.Deny
        }
        // Each pin must be the base64-encoded SHA-256 of the certificate's Subject Public Key
        // Info. The engine re-parses the whole pin set per request, so one entry off the strict
        // form would fail every request to the matched host with no indication of the cause. A
        // hex digest is the mistake that tooling invites, and a trailing newline is what a piped
        // digest command emits; checking here turns an unexplained failure into a named one.
        val unusable = hashes.filterNot(::isDigestSizedBase64)
        if (unusable.isNotEmpty()) {
          logger.warn(
            "Certificate pin(s) $unusable are not a base64-encoded SHA-256 hash of a " +
              "certificate's Subject Public Key Info, so the pin set cannot be used and requests " +
              "to the matched host are denied. A hex digest is the usual cause; supply the " +
              "base64 form instead."
          )
          return AACNetworkRequestDisposition.Deny
        }
        AACNetworkRequestDisposition.AllowWithCertificatePins(hashes.map(::AACCertificatePin))
      }

      else -> null
    }
  }

  /**
   * Whether [hash] is the strict base64 spelling of a 32-byte digest: exactly 43 base64
   * characters and one padding character.
   *
   * The shape check is deliberately strict where a lenient decoder would do: the engine's HTTP
   * stack parses each pin again at request time with a parser that tolerates nothing beyond this
   * form and throws mid-request on anything else, so what passes here must be exactly what that
   * parser accepts. A trailing newline or stray punctuation from a copied digest is caught here
   * with a named log instead of failing every request to the matched host.
   */
  private fun isDigestSizedBase64(hash: String): Boolean = DIGEST_BASE64_FORM.matches(hash)

  private companion object {
    /** The base64 spelling of a SHA-256 digest: 32 bytes encode to 43 characters plus one pad. */
    val DIGEST_BASE64_FORM = Regex("[A-Za-z0-9+/]{43}=")
  }
}
