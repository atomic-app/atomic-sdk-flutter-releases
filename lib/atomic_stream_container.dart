import 'package:atomic_sdk_flutter/atomic_card_filter.dart';
import 'package:atomic_sdk_flutter/atomic_card_runtime_variable.dart';
import 'package:atomic_sdk_flutter/src/atomic_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Creates an Atomic stream container, rendering a list of cards.
/// You must supply a `containerId` and `configuration` object.
final class AACStreamContainer extends AACView {
  const AACStreamContainer({
    required super.containerId,
    required super.configuration,
    super.key,
    super.runtimeVariableDelegate,
    super.actionDelegate,
    super.eventDelegate,
    super.onViewLoaded,
  });
}

/// Implement this mixin to provide a session delegate that supplies authentication tokens
/// when requested by the SDK.
/// The method [authToken] must be implemented, and is used to supply an authentication token to the SDK.
/// If you do not supply a valid authentication token, API requests within the SDK will fail.
mixin AACSessionDelegate {
  /// Called when the SDK has requested an authentication token.
  Future<String?> authToken();
}

/// Implements logic to resolve runtime variables on cards, when requested by the SDK.
///
mixin AACRuntimeVariableDelegate {
  /// Delegate method that can be implemented when one or more cards include runtime variables.
  /// If the card includes runtime variables to be resolved, the SDK will call this method to ask that you resolve them.
  /// If this method is not implemented, or you do not resolve a given variable, the default values for that variable
  /// will be used (as defined in the Atomic Workbench).
  /// Variables are resolved on each card by calling `resolveRuntimeVariableWithName:value:`.
  ///
  /// - [cardInstances] An array of cards containing runtime variables that need to be resolved.
  Future<List<AACCardInstance>?> requestRuntimeVariables(
    List<AACCardInstance> cardInstances,
  ) async {
    return null;
  }
}

/// Identifies which card element triggered a custom action. (iOS only.)
enum AACCardActionSource {
  /// The action came from a submit button.
  submitButton("submitButton"),

  /// The action came from a link button.
  linkButton("linkButton"),

  /// The action came from an image that is configured to pass a payload to the app.
  image("image");

  const AACCardActionSource(this.stringValue);

  final String stringValue;

  /// Returns the source matching [value], or `null` for an unrecognized or absent value.
  static AACCardActionSource? fromString(String? value) {
    for (final source in values) {
      if (source.stringValue == value) {
        return source;
      }
    }
    return null;
  }
}

/// Represents a custom action triggered by a link button or submit button on a card.
class AACCardCustomAction {
  const AACCardCustomAction({
    required this.cardInstanceId,
    required this.containerId,
    required this.actionPayload,
    this.buttonName,
    this.source,
  });

  /// Creates an action from a channel payload, reading the optional fields when present.
  factory AACCardCustomAction.fromJson(Map<String, dynamic> jsonData) {
    return AACCardCustomAction(
      cardInstanceId: jsonData["cardInstanceId"] as String,
      containerId: jsonData["containerId"] as String,
      actionPayload: (jsonData["actionPayload"] as Map<dynamic, dynamic>)
          .cast<String, dynamic>(),
      buttonName: jsonData["buttonName"] as String?,
      source: AACCardActionSource.fromString(jsonData["source"] as String?),
    );
  }

  /// The instance ID of the card where the action was triggered.
  final String cardInstanceId;

  /// The ID of the stream container that the card is contained within.
  final String containerId;

  /// A custom action payload that is associated with the link/submit button.
  /// Inspect the data in this payload to determine which action to take.
  final Map<String, dynamic> actionPayload;

  /// The name of the submit button that triggered the action, as configured in the
  /// Atomic Workbench. `null` when the platform does not report it. (iOS only.)
  final String? buttonName;

  /// The card element that triggered the action. `null` when the platform does not
  /// report it. (iOS only.)
  final AACCardActionSource? source;
}

/**
 * Represents an instance of a filter that can be applied to a list of cards.
 */

/// Implement this mixin to provide a delegate that responds to the event of tapping the
/// action button.
mixin AACStreamContainerActionDelegate {
  /// The user tapped on the button in the top left of the stream container.
  ///
  /// This method is only called when the `presentationStyle` of the stream container is set
  /// to [AACPresentationStyle.withActionButton]. (iOS only.)
  void didTapActionButton() {}

  /// The user tapped on a link button, or on an image that is configured to pass a custom
  /// payload to the app, on a card in the Atomic Workbench.
  ///
  /// The [action] object provided here includes a payload - a set of key-value pairs assigned
  /// in the Workbench to the tapped element. Inspect [AACCardCustomAction.source] to tell
  /// whether the tap came from a link button or an image; the source is reported on iOS only.
  /// Use the information in this object to determine which action to take in your app.
  void didTapLinkButton(AACCardCustomAction action) {}

  ///  The user submitted a card from a submit button that is configured with a custom [action] in the Atomic Workbench.
  ///  The [action] object provided here includes a payload - a set of key-value pairs assigned in the Workbench to this submit button.
  ///  Use the information in this object to determine which action to take in your app after the card has been submitted.
  void didTapSubmitButton(AACCardCustomAction action) {}
}

/// Configuration object that allows integrators to tailor the stream container.
class AACStreamContainerConfiguration {
  int pollingInterval = 15;

  /// Ignored on Android, which offers no voting menu of its own.
  @Deprecated('Use the card voting menu configuration in Atomic Workbench instead.')
  AACVotingOption votingOption = AACVotingOption.none;
  AACStreamContainerLaunchColors launchColors =
      AACStreamContainerLaunchColors();
  AACInterfaceStyle interfaceStyle = AACInterfaceStyle.automatic;
  Map<AACCustomString, String> customStrings = {};

  /// How the stream container is being presented, which decides the button in its top left.
  /// (iOS only.)
  AACPresentationStyle presentationStyle = AACPresentationStyle.withoutButton;
  AACUIElement enabledUiElements = AACUIElement.defaultValue;
  int runtimeVariableResolutionTimeout = 5;
  AACFeatureFlags features = AACFeatureFlags();

  /// The width and horizontal alignment of each card in the stream container.
  ///
  /// Defaults to [AACCardMaxWidth.fill]. Use [AACCardMaxWidth.fixed] for a specific width.
  /// This option has no effect in horizontal containers (which use `cardWidth`).
  AACCardMaxWidth cardMaxWidth = const AACCardMaxWidth.fill();

  /// Controls whether the Android SDK should enable its edge-to-edge handler.
  @Deprecated(
    'No platform reads this setting: window insets are handled automatically on Android. '
    'It has no effect and will be removed.',
  )
  bool? enableEdgeToEdgeHandler;

  /// The set of screen edges the container may expand under, ignoring the safe area.
  ///
  /// Defaults to empty (the container does not expand under any edge). Applies to stream
  /// containers and modal containers; has no effect in single card or horizontal views.
  /// (iOS only.)
  Set<AACSafeAreaEdge> ignoresSafeAreaEdges = {};

  /// Filters applied to the card list from the moment the container first loads, so an unfiltered
  /// feed is never shown. Filters are obtained from the constructors on [AACCardFilter].
  ///
  /// Defaults to `null` (no filters). To change filters on an already-visible container, use the
  /// `applyFilters` method on the state passed to `onViewLoaded`, which replaces whatever is set
  /// here.
  List<AACCardFilter>? filters;

  Map<String, dynamic> toJson() {
    final jsonValue = <String, dynamic>{
      'pollingInterval': pollingInterval,
      // ignore: deprecated_member_use_from_same_package
      'cardVotingOptions': votingOption.stringValue,
      'launchColors': launchColors,
      'interfaceStyle': interfaceStyle.stringValue,
      'presentationStyle': presentationStyle.stringValue,
      'enabledUiElements': enabledUiElements.toJson,
      'runtimeVariableResolutionTimeout': runtimeVariableResolutionTimeout,
      'runtimeVariableAnalytics': features.runtimeVariableAnalytics,
    };
    // Serialize the sealed cardMaxWidth to the backward-compatible int wire (0 = fill, >0 = fixed)
    // plus an optional alignment; the current Android bridge reads only the int.
    switch (cardMaxWidth) {
      case AACCardMaxWidthFill():
        jsonValue['cardMaxWidth'] = 0;
      case AACCardMaxWidthFixed(:final width, :final alignment):
        jsonValue['cardMaxWidth'] = width.round();
        jsonValue['cardMaxWidthAlignment'] = alignment.stringValue;
    }
    // The deprecated key stays on the wire for hosts still setting it; nothing reads it.
    // ignore: deprecated_member_use_from_same_package
    final enableEdgeToEdgeHandlerValue = enableEdgeToEdgeHandler;
    if (enableEdgeToEdgeHandlerValue != null) {
      jsonValue['enableEdgeToEdgeHandler'] = enableEdgeToEdgeHandlerValue;
    }
    if (ignoresSafeAreaEdges.isNotEmpty) {
      jsonValue['ignoresSafeAreaEdges'] =
          ignoresSafeAreaEdges.map((edge) => edge.stringValue).toList();
    }
    final filtersValue = filters;
    if (filtersValue != null && filtersValue.isNotEmpty) {
      jsonValue['filters'] = AACCardFilter.toJsonList(filtersValue);
    }
    if (customStrings.isNotEmpty) {
      jsonValue['customStrings'] =
          customStrings.map((key, value) => MapEntry(key.stringValue, value));
    }
    return jsonValue;
  }

  /// Assigns the given value to the custom string defined by the given key.
  /// `value` must be non-empty.
  void setValueForCustomString(AACCustomString key, String value) {
    if (value.isEmpty) {
      // Don't allow empty strings.
      return;
    }
    customStrings[key] = value;
  }
}

/// Supported options for card voting.
enum AACVotingOption { none, useful, notUseful, both }

extension VotingOptionSerialised on AACVotingOption {
  String get stringValue {
    switch (this) {
      case AACVotingOption.none:
        return 'none';
      case AACVotingOption.useful:
        return 'useful';
      case AACVotingOption.notUseful:
        return 'notUseful';
      case AACVotingOption.both:
        return 'both';
    }
  }
}

/// Specifies the width and horizontal alignment of each card in a stream container.
///
/// Use [AACCardMaxWidth.fill] to keep automatic sizing with horizontal padding, or
/// [AACCardMaxWidth.fixed] for a specific width and alignment.
///
/// This option has no effect in horizontal containers, which use their own `cardWidth`.
sealed class AACCardMaxWidth {
  const AACCardMaxWidth();

  /// The card fills the container's readable width, keeping the SDK's horizontal padding.
  const factory AACCardMaxWidth.fill() = AACCardMaxWidthFill;

  /// Constrains the card to [width] display points, positioned using [alignment].
  ///
  /// [width] must be greater than 0. On iOS a width below 200 may trigger layout constraint
  /// warnings when content cannot fit.
  const factory AACCardMaxWidth.fixed(
    double width, {
    AACCardMaxWidthAlignment alignment,
  }) = AACCardMaxWidthFixed;
}

/// The card fills the container's readable width.
final class AACCardMaxWidthFill extends AACCardMaxWidth {
  const AACCardMaxWidthFill();
}

/// The card is constrained to a fixed [width] and positioned using [alignment].
final class AACCardMaxWidthFixed extends AACCardMaxWidth {
  const AACCardMaxWidthFixed(
    this.width, {
    this.alignment = AACCardMaxWidthAlignment.center,
  }) : assert(width > 0, 'AACCardMaxWidth.fixed width must be greater than 0.');

  final double width;
  final AACCardMaxWidthAlignment alignment;
}

/// Horizontal alignment of a fixed-width card within its container.
enum AACCardMaxWidthAlignment { leading, center, trailing }

extension CardMaxWidthAlignmentSerialised on AACCardMaxWidthAlignment {
  String get stringValue {
    switch (this) {
      case AACCardMaxWidthAlignment.leading:
        return 'leading';
      case AACCardMaxWidthAlignment.center:
        return 'center';
      case AACCardMaxWidthAlignment.trailing:
        return 'trailing';
    }
  }
}

/// Screen edges a stream container may expand under, ignoring the safe area. (iOS only.)
enum AACSafeAreaEdge { top, leading, bottom, trailing }

extension SafeAreaEdgeSerialised on AACSafeAreaEdge {
  String get stringValue {
    switch (this) {
      case AACSafeAreaEdge.top:
        return 'top';
      case AACSafeAreaEdge.leading:
        return 'leading';
      case AACSafeAreaEdge.bottom:
        return 'bottom';
      case AACSafeAreaEdge.trailing:
        return 'trailing';
    }
  }
}

/// Object that stores customisable colours for first time launch, before a
/// theme has been loaded.
class AACStreamContainerLaunchColors {
  Color background = const Color.fromRGBO(255, 255, 255, 1);
  Color loadingIndicator = const Color.fromRGBO(0, 0, 0, 1);
  Color button = const Color.fromRGBO(0, 0, 0, 1);
  Color text = const Color.fromRGBO(0, 0, 0, 0.5);

  @Deprecated('No platform reads this color. It has no effect and will be removed.')
  Color statusBarBackground = const Color.fromRGBO(0, 0, 0, 1);

  // TODO(sdk): Switch to `toARGB32()` when the minimum supported Flutter
  // version is raised to >= 3.35.0.
  Map<String, dynamic> toJson() {
    return {
      'background': _serializeColor(background),
      'loadingIndicator': _serializeColor(loadingIndicator),
      'button': _serializeColor(button),
      'text': _serializeColor(text),
      // The deprecated key stays on the wire for hosts still setting it; nothing reads it.
      // ignore: deprecated_member_use_from_same_package
      "statusBarBackground": _serializeColor(statusBarBackground),
    };
  }

  static int _serializeColor(Color color) {
    // ignore: deprecated_member_use, kept for Flutter < 3.35.0 compatibility until the minimum supported version is raised.
    return color.value;
  }
}

/// Supported flags for interface style.
enum AACInterfaceStyle { automatic, light, dark }

extension InterfaceStyleSerialised on AACInterfaceStyle {
  String get stringValue {
    switch (this) {
      case AACInterfaceStyle.automatic:
        return "automatic";
      case AACInterfaceStyle.dark:
        return "dark";
      case AACInterfaceStyle.light:
        return "light";
    }
  }
}

enum AACCustomString {
  /// The title to display at the top of the card list.
  /// Defaults to `Cards`.
  cardListTitle,

  /// The title to display for the card snooze functionality.
  /// Defaults to `Remind me`.
  cardSnoozeTitle,

  /// The message displayed over the card list, when the user has never received a card before.
  /// Defaults to `Cards will appear here when there’s something to action.`. (iOS only.)
  awaitingFirstCard,

  /// The message displayed when the user has received at least one card before, and there are no cards to show.
  /// Defaults to `All caught up`.
  allCardsCompleted,

  /// The title to display for the action a user taps when they flag a card as useful.
  /// Defaults to `This is useful`.
  votingUseful,

  /// The title to display for the action a user taps when they flag a card as not useful.
  /// Defaults to `This isn't useful`.
  votingNotUseful,

  /// The title to display at the top of the screen allowing a user to provide feedback on why
  /// they didn't find a card useful.
  /// Defaults to `Send feedback`.
  votingFeedbackTitle,

  /// Message to display below the last card in the card list, if there is at least 1 card present.
  /// Has no effect in single card view, or if `cardListFooterMessageEnabled` is set to `false`.
  /// Defaults to an empty string. (iOS only.)
  cardListFooterMessage,

  /// Message to display on the first load screen and card list when there is no internet connection.
  /// Defaults to `No internet connection`.
  noInternetConnectionMessage,

  /// Message to display on the first load screen and card list when data fails to load.
  /// Defaults to `Couldn't load data`. (iOS only.)
  dataLoadFailedMessage,

  /// The title for the button on the first load screen and card list, allowing the user to retry the request.
  /// Defaults to `Try again`.
  tryAgainTitle,

  /// Customised toast message for when the user dismisses a card - defaults to "Card dismissed".
  toastCardDismissedMessage,

  /// Customised toast message for when the user completes a card - defaults to "Card completed".
  toastCardCompletedMessage,

  /// Customised toast messages for when the user snoozes a card - defaults to "Snoozed until X" where X is the time the user dismissed the card until.
  toastCardSnoozeMessage,

  /// Customised toast message for when the user sends feedback (votes) for a card - defaults to "Feedback received".
  toastCardFeedbackMessage,

  /// The message displayed on the upload processing overlay during file upload.
  /// Defaults to "Sending, please wait...". (iOS only.)
  processingStateMessage,

  /// The text displayed on the cancel button in the upload overlay during file upload.
  /// Defaults to "Cancel process". (iOS only.)
  processingStateCancelButtonTitle,

  /// Customised toast message shown when file(s) fail to upload during card submission.
  /// Defaults to "Couldn't upload file(s)".
  /// (iOS only)
  toastFileUploadFailedMessage,

  /// Customised message shown when requesting camera access from the user.
  /// Defaults to "Access to your camera is required to take photos. Please enable camera access in your device settings".
  /// (iOS only.)
  requestCameraAccessMessage,

  /// The title for the button in the camera access toast, which navigates to the Settings app.
  /// Defaults to "Settings". (iOS only.)
  requestCameraAccessSettingsTitle,

  /// The call-to-action text displayed at the bottom of a thumbnail image element.
  /// Defaults to "View".
  thumbnailImageActionLinkTitle,

  /// The call-to-action text displayed at the bottom of a thumbnail video element.
  /// Defaults to "Watch".
  thumbnailVideoActionLinkTitle,

  /// The title for the dismiss menu item in the card overflow menu.
  /// Defaults to "Dismiss".
  cardDismissTitle,

  /// Validation message shown when feedback reaches the 280 character limit.
  /// Defaults to "Feedback is limited to 280 characters".
  votingFeedbackValidationMessage
}

extension CustomStringSerialised on AACCustomString {
  String get stringValue {
    switch (this) {
      case AACCustomString.cardListTitle:
        return "cardListTitle";
      case AACCustomString.cardSnoozeTitle:
        return "cardSnoozeTitle";
      case AACCustomString.awaitingFirstCard:
        return "awaitingFirstCard";
      case AACCustomString.allCardsCompleted:
        return "allCardsCompleted";
      case AACCustomString.votingUseful:
        return "votingUseful";
      case AACCustomString.votingNotUseful:
        return "votingNotUseful";
      case AACCustomString.votingFeedbackTitle:
        return "votingFeedbackTitle";
      case AACCustomString.cardListFooterMessage:
        return "cardListFooterMessage";
      case AACCustomString.noInternetConnectionMessage:
        return "noInternetConnectionMessage";
      case AACCustomString.dataLoadFailedMessage:
        return "dataLoadFailedMessage";
      case AACCustomString.tryAgainTitle:
        return "tryAgainTitle";
      case AACCustomString.toastCardDismissedMessage:
        return "toastCardDismissedMessage";
      case AACCustomString.toastCardCompletedMessage:
        return "toastCardCompletedMessage";
      case AACCustomString.toastCardSnoozeMessage:
        return "toastCardSnoozeMessage";
      case AACCustomString.toastCardFeedbackMessage:
        return "toastCardFeedbackMessage";
      case AACCustomString.processingStateMessage:
        return "processingStateMessage";
      case AACCustomString.processingStateCancelButtonTitle:
        return "processingStateCancelButtonTitle";
      case AACCustomString.toastFileUploadFailedMessage:
        return "toastFileUploadFailedMessage";
      case AACCustomString.requestCameraAccessMessage:
        return "requestCameraAccessMessage";
      case AACCustomString.requestCameraAccessSettingsTitle:
        return "requestCameraAccessSettingsTitle";
      case AACCustomString.thumbnailImageActionLinkTitle:
        return "thumbnailImageActionLinkTitle";
      case AACCustomString.thumbnailVideoActionLinkTitle:
        return "thumbnailVideoActionLinkTitle";
      case AACCustomString.cardDismissTitle:
        return "cardDismissTitle";
      case AACCustomString.votingFeedbackValidationMessage:
        return "votingFeedbackValidationMessage";
    }
  }
}

enum AACPresentationStyle {
  /// The stream container should not display a button in its top left.
  /// It is your responsibility to ensure that the stream container is presented
  /// in a way that allows the user to navigate away from it.
  withoutButton,

  /// The stream container should display an action (overflow) button in its
  /// top left. When tapped, you will be notified via the action delegate, at which
  /// point you can perform your own custom action.
  withActionButton,

  /// The stream container is being presented with a Close button in its top left.
  @Deprecated(
    'This value now behaves as withoutButton. Present the stream container with your '
    'own dismissal affordance (for example a navigation bar Close button).',
  )
  withContextualButton
}

extension PresentationStyleSerialised on AACPresentationStyle {
  String get stringValue {
    switch (this) {
      case AACPresentationStyle.withActionButton:
        return "withActionButton";
      // ignore: deprecated_member_use_from_same_package
      case AACPresentationStyle.withContextualButton:
        return "withContextualButton";
      case AACPresentationStyle.withoutButton:
        return "withoutButton";
    }
  }
}

/// Bitmask of user interface elements that should be enabled in the stream container.
/// The default value enables toast messages, the card list header, and the camera-access
/// request toast.
class AACUIElement {
  const AACUIElement(this.index);
  final int index;

  /// Value indicating that none of the listed UI elements should be shown.
  static const AACUIElement none = AACUIElement(0);

  /// Value indicating that toast messages should shown over the card list.   *
  static const AACUIElement cardListToast = AACUIElement(1 << 0);

  /// Value indicating that the footer message should be shown beneath the last card in the list.
  /// (iOS only.)
  static const AACUIElement cardListFooterMessage = AACUIElement(1 << 1);

  /// Value indicating that the header should be shown at the top of the card list.   *
  static const AACUIElement cardListHeader = AACUIElement(1 << 2);

  /// Value indicating that a toast requesting camera access should be shown when a card needs the
  /// camera and permission has been denied. (iOS only.)
  static const AACUIElement requestCameraUsage = AACUIElement(1 << 3);

  static final AACUIElement defaultValue =
      AACUIElement.cardListHeader |
      AACUIElement.cardListToast |
      AACUIElement.requestCameraUsage;

  AACUIElement operator |(AACUIElement other) =>
      AACUIElement(other.index | index);

  AACUIElement operator &(AACUIElement other) =>
      AACUIElement(other.index & index);

  AACUIElement operator ~() => AACUIElement(~index);

  bool contains(AACUIElement other) => (this & other).index == other.index;

  List<String> get toJson {
    final values = <String>[];
    if (contains(cardListToast)) {
      values.add('cardListToast');
    }
    if (contains(cardListFooterMessage)) {
      values.add('cardListFooterMessage');
    }
    if (contains(cardListHeader)) {
      values.add('cardListHeader');
    }
    if (contains(requestCameraUsage)) {
      values.add('requestCameraUsage');
    }
    return values;
  }
}

/// Represents features that can be turned on or off in the Atomic SDK.
class AACFeatureFlags {
  /// Whether the `runtime-vars-updated` analytics event, which includes resolved values of each
  /// runtime variable, should be sent when runtime variables are resolved. Defaults to `false`.
  ///
  /// When setting this flag to `true`, ensure that the resolved values of your runtime variables
  /// do not include any sensitive information that should not appear in analytics.
  bool runtimeVariableAnalytics = false;
}
