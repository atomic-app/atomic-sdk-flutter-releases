package io.atomic.atomic_sdk_flutter.utils

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

// Zone-less, which is the trait every other source of these dates shares; sub-second precision
// differs by source and none of it survives a snooze-length computation worth keeping.
private val LOCAL_WIRE_DATE: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss")

/**
 * Formats a moment the bridge computed itself as a zone-less local wall-clock string.
 *
 * The dates a card or the platform carries pass through unchanged, and the other platform writes
 * the dates it computes in this local zone-less form, so the host parses every such date to a
 * local `DateTime`. An instant written with a trailing `Z` would parse as UTC instead, and a host
 * rendering it without `toLocal()` would show a moment shifted by the device's UTC offset. The
 * observer event's `timestamp` is the deliberate exception: it has always traveled as UTC on this
 * platform and keeps that form.
 */
internal fun Instant.toLocalWireString(): String =
  LOCAL_WIRE_DATE.format(atZone(ZoneId.systemDefault()))
