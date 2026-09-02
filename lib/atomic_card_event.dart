/// Card events that the SDK can communicate back to the host app.
enum AACCardEventKind {
  /// A card was successfully submitted.
  submitted,

  /// A card was successfully dismissed.
  dismissed,

  /// A card was successfully snoozed.
  snoozed,

  /// A card was voted as useful.
  votedUseful,

  /// A card was voted as not useful.
  votedNotUseful,

  /// A card failed to submit, either due to an API error or lack of network connectivity.
  submitFailed,

  /// A card failed to dismiss, either due to an API error or lack of network connectivity.
  dismissFailed,

  /// A card failed to snooze, either due to an API error or lack of network connectivity.
  snoozeFailed,

  /// The user has denied the app permission to use the camera. (iOS only.)
  cameraDenied,

  /// Device policy restricts the app from using the camera. (iOS only.)
  cameraRestricted
}

extension AACCardEventKindSerialzed on AACCardEventKind {
  String get stringValue {
    switch (this) {
      case AACCardEventKind.submitted:
        return "cardSubmitted";
      case AACCardEventKind.dismissed:
        return "cardDismissed";
      case AACCardEventKind.snoozed:
        return "cardSnoozed";
      case AACCardEventKind.votedUseful:
        return "cardVotedUseful";
      case AACCardEventKind.votedNotUseful:
        return "cardVotedNotUseful";
      case AACCardEventKind.submitFailed:
        return "cardSubmitFailed";
      case AACCardEventKind.dismissFailed:
        return "cardDismissFailed";
      case AACCardEventKind.snoozeFailed:
        return "cardSnoozeFailed";
      case AACCardEventKind.cameraDenied:
        return "cameraDenied";
      case AACCardEventKind.cameraRestricted:
        return "cameraRestricted";
    }
  }
}

/// An event pertaining to a card, such as when a card is submitted,
/// dismissed, snoozed or voted on.
class AACCardEvent {
  AACCardEvent.fromJson(Map<String, dynamic> jsonData)
      : kind = AACCardEventKind.values
            .firstWhere((element) => element.stringValue == jsonData["kind"]),
        cardInstanceId = jsonData["cardInstanceId"] as String?,
        buttonName = jsonData["buttonName"] as String?;

  /// The kind of event that occurred.
  final AACCardEventKind kind;

  /// The instance ID of the card the event relates to. `null` when the platform does
  /// not report it.
  final String? cardInstanceId;

  /// The name of the submit button that submitted the card, as configured in the
  /// Atomic Workbench. Populated for [AACCardEventKind.submitted]; `null` when the
  /// platform does not report it.
  final String? buttonName;

  /// Parses an event from a channel payload, or returns `null` when the payload's kind
  /// is not recognized, so that future event kinds cannot break parsing.
  static AACCardEvent? tryFromJson(Map<String, dynamic> jsonData) {
    final hasKnownKind = AACCardEventKind.values
        .any((element) => element.stringValue == jsonData["kind"]);
    return hasKnownKind ? AACCardEvent.fromJson(jsonData) : null;
  }
}

mixin AACCardEventDelegate {
  void didTriggerCardEvent(AACCardEvent event);
}
