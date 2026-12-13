import 'dart:async';
import 'dart:developer';

import 'package:atomic_sdk_flutter/atomic_card_filter.dart';
import 'package:atomic_sdk_flutter/atomic_data_interface.dart';
import 'package:atomic_sdk_flutter/atomic_embedded_font.dart';
import 'package:atomic_sdk_flutter/atomic_request_policy.dart';
import 'package:atomic_sdk_flutter/atomic_sdk_event.dart';
import 'package:atomic_sdk_flutter/atomic_stream_container.dart';
import 'package:atomic_sdk_flutter/src/atomic_literals.dart';
import 'package:atomic_sdk_flutter/src/atomic_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A time frame in which notifications can be pushed to the user. The frame includes two timestamps: the start and end of the time frame.
/// These times are in the format of 24 hour, the end time must be later than the start time.
class AACUserNotificationTimeframe {
  AACUserNotificationTimeframe({
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
  });
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;

  Map<String, dynamic> toJsonValue() {
    return {
      'startHour': startHour,
      'startMinute': startMinute,
      'endHour': endHour,
      'endMinute': endMinute,
    };
  }
}

enum AACUserNotificationTimeframeWeekdays {
  anyDay,
  monday,
  tuesday,
  wednesday,
  thursday,
  friday,
  saturday,
  sunday
}

extension StringValue on AACUserNotificationTimeframeWeekdays {
  String get stringValue => toString().split('.').last;
}

/// Represents a user setting object, exclusively for the user identified by the authentication token provided by the
/// session delegate that is registered when initiating the SDK. A user setting object is equivalent to those settings
/// in the `Customers` page on the Workbench.
///
/// All properties in `AACUserSettings` are optional.
class AACUserSettings {
  /// An external ID of the user.
  String? externalID;

  /// The name of the user.
  String? name;

  /// The email address of the user.
  String? email;

  /// The phone number of the user.
  String? phone;

  /// The city of the user.
  String? city;

  /// The country of the user.
  String? country;

  /// The region of the user.
  String? region;

  /// Whether push notifications are enabled for this user. Default to true.
  bool notificationsEnabled = true;

  final Map<String, dynamic> _timeframesMap = {};
  final Map<String, String> _customTextFields = {};
  final Map<String, String> _customDateFields = {};

  /// Set up a notification timeframe or timeframes for the user.
  ///
  /// [timeframes] is the array of notification time frames.
  ///
  /// [weekday] is the day of the week when the time frame array apply to.
  void setNotificationTime(
    List<AACUserNotificationTimeframe> timeframes,
    AACUserNotificationTimeframeWeekdays weekday,
  ) {
    _timeframesMap[weekday.stringValue] =
        timeframes.map((e) => e.toJsonValue()).toList();
  }

  /// Assigns the given text to a custom field defined by the given name, which is defined as type 'text' on Atomic Workbench.
  void setTextForCustomField(String text, String customField) {
    _customTextFields[customField] = text;
  }

  /// Assigns the given date to a custom field defined by the given name, which is defined as type 'date' on Atomic Workbench.
  /// Note: custom fields defined as 'date' must be updated by this method.
  void setDateForCustomField(DateTime dateTime, String customField) {
    _customDateFields[customField] = AACUtils.toLocalIsoStr(dateTime);
  }

  /// Checks these settings against the rules the Atomic Platform applies when they are sent.
  ///
  /// Returns `null` when the settings are valid, or a message describing the problem. Calling this
  /// is optional: [AACSession.updateUser] performs the same validation and reports failures through
  /// the error it throws. Use this to surface a problem in your own UI before submitting.
  ///
  /// (iOS only: returns `null` on other platforms, which validate on submission only.)
  Future<String?> validate() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }
    try {
      return await AACSession._sessionChannel
          .invokeMethod<String>('validateUserSettings', [toJsonValue()]);
    } catch (exception) {
      AACSession._reportError(
        exception: exception,
        context: aac_error_validate_user_settings_context,
      );
      rethrow;
    }
  }

  Map<String, dynamic> toJsonValue() {
    final mapData = <String, dynamic>{};
    if (externalID != null) {
      mapData['externalID'] = externalID;
    }
    if (name != null) {
      mapData['name'] = name;
    }
    if (email != null) {
      mapData['email'] = email;
    }
    if (phone != null) {
      mapData['phone'] = phone;
    }
    if (city != null) {
      mapData['city'] = city;
    }
    if (country != null) {
      mapData['country'] = country;
    }
    if (region != null) {
      mapData['region'] = region;
    }
    mapData['notificationsEnabled'] = notificationsEnabled;
    mapData['textCustomFields'] = _customTextFields;
    mapData['dateCustomFields'] = _customDateFields;
    mapData['notificationTimeframes'] = _timeframesMap;
    return mapData;
  }
}

/// Returns card-related metrics for the current user.
class AACUserMetrics {
  AACUserMetrics.fromJson(Map<String, dynamic> json)
      : totalCards = json['totalCards'] as int,
        unseenCards = json['unseenCards'] as int;

  /// The total number of cards available.
  final int totalCards;

  /// The total number of cards unseen for the user.
  final int unseenCards;
}

/// Represents a push notification successfully parsed by the Atomic SDK.
class AACPushNotification {
  AACPushNotification.fromJson(Map<String, dynamic> json)
      : containerId = json["containerId"] as String,
        cardInstanceId = json["cardInstanceId"] as String,
        detail = (json["detail"] as Map).cast<String, dynamic>(),
        atomicPushId = json["atomicPushId"] as String?,
        endUserId = json["endUserId"] as String?,
        organisationId = json["organisationId"] as String?,
        streamContainerIds =
            (json["streamContainerIds"] as List?)?.whereType<String>().toList(),
        ia = json["ia"] as num?,
        sig = json["sig"] as String?;

  /// The identifier of the stream container the notification's card belongs to.
  final String containerId;

  /// The instance ID of the card the notification relates to.
  final String cardInstanceId;

  /// The notification's payload.
  final Map<String, dynamic> detail;

  /// The Atomic Platform's identifier for this push notification.
  final String? atomicPushId;

  /// The ID of the user the notification was sent to.
  final String? endUserId;

  /// The identifier of the organisation the notification belongs to.
  final String? organisationId;

  /// Every stream container the notification applies to. [containerId] carries the container the
  /// card itself belongs to.
  final List<String>? streamContainerIds;

  /// An internal attribute of the notification, passed through unchanged.
  final num? ia;

  /// The signature accompanying the notification, passed through unchanged for verification
  /// against the Atomic Platform.
  final String? sig;
}

/// The reason why the receipt of a push notification could not be tracked.
enum AACPushTrackingFailureReason {
  /// The payload is not a valid Atomic push notification.
  invalidPayload,

  /// The receipt could not reach the Atomic Platform. For example, the device is offline, the
  /// connection failed, or the request policy set with [AACSession.setRequestPolicy] blocked the
  /// request.
  networkError,

  /// The receipt was not tracked for a reason that is not an invalid payload or a network failure.
  /// For example, the Atomic Platform did not accept the receipt, or an error occurred in the SDK.
  receiptFailed,
}

/// The error that [AACSession.trackPushNotificationReceived] throws when the receipt of a push
/// notification could not be tracked.
///
/// This error is a [PlatformException], so an `on PlatformException` handler also catches it.
class AACPushTrackingException extends PlatformException {
  AACPushTrackingException({
    required super.code,
    required this.reason,
    this.statusCode,
    super.message,
    super.details,
    super.stacktrace,
  });

  /// The reason why the receipt could not be tracked.
  final AACPushTrackingFailureReason reason;

  /// The HTTP status code that the Atomic Platform sent when it did not accept the receipt, or
  /// null if there is no status code. It is 401 when the Atomic Platform rejects the signature of
  /// the notification, and 400 when it rejects the request. It is null when [reason] is not
  /// [AACPushTrackingFailureReason.receiptFailed].
  ///
  /// Currently always null on iOS.
  final int? statusCode;

  @override
  String toString() =>
      'AACPushTrackingException(${reason.name}, $statusCode, $code, $message, $details)';
}

PlatformException _pushTrackingException(PlatformException exception) {
  final wireDetails = exception.details;
  if (wireDetails is! Map) {
    return exception;
  }
  final reason =
      AACPushTrackingFailureReason.values.asNameMap()[wireDetails['reason']];
  if (reason == null) {
    return exception;
  }
  return AACPushTrackingException(
    code: exception.code,
    message: exception.message,
    details: wireDetails['details'],
    stacktrace: exception.stacktrace,
    reason: reason,
    statusCode: wireDetails['statusCode'] as int?,
  );
}

/// The reason why [AACSession.flushEvents] could not send the queued analytics events.
enum AACFlushEventsFailureReason {
  /// The events could not reach the Atomic Platform. For example, the device is offline, the
  /// connection failed, or the request policy set with [AACSession.setRequestPolicy] blocked the
  /// request.
  networkError,

  /// The events were not sent for a reason that is not a network failure. For example, the Atomic
  /// Platform did not accept the events, the SDK could not get an authentication token, or no
  /// session delegate is set.
  dataError,

  /// The queue holds events of a user, but none of them belong to the user of the current
  /// authentication token, so the SDK sent none of them. The SDK sends the events of a user only
  /// for that user, and the events of the other user stay in the queue. For example, a push
  /// notification for a user who logged out can queue such an event. The SDK still sends the
  /// events that have no user ID.
  ///
  /// Currently not reported on Android, where the same flush completes without an error.
  otherUserEvents,
}

/// The error that [AACSession.flushEvents] throws when it could not send all of the queued
/// analytics events. The events that were not sent stay in the queue.
///
/// This error is a [PlatformException], so an `on PlatformException` handler also catches it.
class AACFlushEventsException extends PlatformException {
  AACFlushEventsException({
    required super.code,
    required this.reason,
    this.statusCode,
    super.message,
    super.details,
    super.stacktrace,
  });

  /// The reason why the events could not be sent.
  final AACFlushEventsFailureReason reason;

  /// The HTTP status code that the Atomic Platform sent when it did not accept the events, or null
  /// if there is no status code. It is null when [reason] is not
  /// [AACFlushEventsFailureReason.dataError].
  ///
  /// Currently always null on iOS.
  final int? statusCode;

  @override
  String toString() =>
      'AACFlushEventsException(${reason.name}, $statusCode, $code, $message, $details)';
}

PlatformException _flushEventsException(PlatformException exception) {
  final wireDetails = exception.details;
  if (wireDetails is! Map) {
    return exception;
  }
  final reason =
      AACFlushEventsFailureReason.values.asNameMap()[wireDetails['reason']];
  if (reason == null) {
    return exception;
  }
  return AACFlushEventsException(
    code: exception.code,
    message: exception.message,
    details: wireDetails['details'],
    stacktrace: exception.stacktrace,
    reason: reason,
    statusCode: wireDetails['statusCode'] as int?,
  );
}

/// Supported network protocol types in the SDK.
enum AACApiProtocol {
  /// Represents the WebSockets protocol
  webSockets("webSockets"),

  /// Represents the HTTP protocol
  http("http");

  const AACApiProtocol(this.stringValue);
  final String stringValue;
}

/// The push-notification environment that a device token is registered against.
/// Selects the notification environment on iOS; the value is ignored on Android.
/// (iOS only.)
enum AACPushNotificationEnvironment {
  /// Registers the token against the sandbox environment.
  sandbox("sandbox"),

  /// Registers the token against the production environment.
  production("production"),

  /// Registers the token against both environments. If only one environment exists,
  /// that one is still used.
  both("both");

  const AACPushNotificationEnvironment(this.stringValue);
  final String stringValue;
}

/// Static methods used to initialise and configure global SDK properties.
class AACSession {
  static final MethodChannel _sessionChannel = const MethodChannel(
    'io.atomic.sdk.session',
  )..setMethodCallHandler((call) async {
      final args = (call.arguments as Map?)?.cast<String, dynamic>();
      switch (call.method) {
        case 'onSDKEvent':
          if (_sdkEventObserver == null || args == null) {
            break;
          }
          final sdkEventJsonArg = args['sdkEventJson'] as Map?;
          if (sdkEventJsonArg == null) {
            _reportError(
              context: acc_error_observe_sdk_event,
              exception:
                  "Method ${call.method} does not contain an `sdkEventJson` argument",
            );
            break;
          }
          AACSDKEvent? sdkEvent;
          try {
            sdkEvent = AACSDKEvent.tryParseFromJson(
              sdkEventJsonArg.cast<String, dynamic>(),
            );
          } on Object catch (error) {
            _reportError(
              context: acc_error_observe_sdk_event,
              exception:
                  "Method ${call.method} couldn't parse the sdkEventJsonArg to an AACSDKEvent object. sdkEventJsonArg: $sdkEventJsonArg. Error: $error.",
            );
            break;
          }
          if (sdkEvent == null) {
            _reportError(
              context: acc_error_observe_sdk_event,
              exception:
                  "Method ${call.method}'s `sdkEventJson` argument can't be parsed into an AACSDKEvent object.",
            );
            break;
          }
          _sdkEventObserver?.call(sdkEvent);
        case 'cardCountChanged':
          if (args == null) {
            break;
          }
          final identifier = args['identifier'] as String?;
          if (identifier == null) {
            _reportError(
              context: acc_error_observe_card_count_changed,
              exception:
                  "Method ${call.method} does not contain an `identifier` argument",
            );
            break;
          }
          _cardCountObservers[identifier]?.call(args['cardCount'] as int);
        case 'onStreamContainerObserved':
          if (args == null) {
            break;
          }
          final token = args['identifier'] as String?;
          if (token == null || token.isEmpty) {
            _reportError(
              context: "while observing a stream container",
              exception:
                  "Method ${call.method} does not contain a `token` argument: $token",
            );
            break;
          }
          final cardsJsonList =
              (args['cards'] as List?)?.cast<Map<dynamic, dynamic>>();
          final List<AACCard>? cards;
          if (cardsJsonList == null) {
            cards = null;
          } else {
            cards = [];
            if (kDebugMode) {
              log("observeStreamContainer-flutter cardsJsonList: $cardsJsonList");
            }

            try {
              for (final cardJson in cardsJsonList) {
                final card = AACCard.fromJson(cardJson.cast<String, dynamic>());
                cards.add(card);
              }
            } on Object catch (e, st) {
              _reportError(
                context: "while observing a stream container",
                exception: "Error: $e. Stacktrace: $st",
              );
            }
          }

          _streamContainerObservers[token]?.call(cards);
        case 'authTokenRequested':
          if (args == null) {
            break;
          }
          final identifier = args['identifier'] as String?;
          if (identifier == null) {
            _reportError(
              exception:
                  "Method ${call.method} does not contain an `identifier` argument",
              context: aac_error_auth_token_context,
            );
          }
          if (_sessionDelegate == null) {
            _reportError(
              exception:
                  'An authentication token was requested by the Atomic SDK but no session delegate has been configured. Ensure you have called `AACSession.setSessionDelegate`, providing a delegate that extends AACSessionDelegate and resolves to a JWT.',
              context: aac_error_auth_token_context,
            );
          }
          try {
            final token = await _sessionDelegate?.authToken();
            if (token != null) {
              unawaited(
                _sessionChannel
                    .invokeMethod('onAuthTokenReceived', [token, identifier]),
              );
            } else {
              unawaited(
                _sessionChannel
                    .invokeMethod('onAuthTokenReceived', ["", identifier]),
              );
              _reportError(
                exception:
                    "Failed to get authentication token. Null token returned.",
                context: aac_error_auth_token_context,
              );
            }
          } on Object catch (error) {
            unawaited(
              _sessionChannel
                  .invokeMethod('onAuthTokenReceived', ["", identifier]),
            );
            _reportError(
              exception: error,
              context: aac_error_auth_token_context,
            );
          }
        default:
          throw MissingPluginException("No handler for method ${call.method}");
      }
    });
  static final Map<String, void Function(int)> _cardCountObservers = {};
  static final Map<String, void Function(List<AACCard>? cards)>
      _streamContainerObservers = {};

  static void Function(AACSDKEvent)? _sdkEventObserver;
  static AACSessionDelegate? _sessionDelegate;

  static bool _isInitialised = false;

  static void _reportError({
    required Object exception,
    required String context,
  }) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: exception,
        library: aac_framework_name,
        context: ErrorSummary(context),
      ),
    );
  }

  /// Sets the timeout interval (in seconds) between retries to get a JSON Web Token from the session delegate if it
  /// returns a null token. The SDK will not request a new token sooner than this interval after a failed attempt.
  /// The interval must not be smaller than zero. If this method is not called, the default retry
  /// interval is 0 seconds on iOS and 5 seconds on Android. An interval of 0 means the SDK retries
  /// immediately on iOS; on Android it keeps the 5-second default.
  ///
  /// For cross-platform consistency, pass whole-second values. Android stores
  /// this interval in whole seconds, so any fractional component is discarded.
  static Future<void> setTokenRetryInterval(double retryInterval) async {
    await _sessionChannel
        .invokeMethod('setSessionDelegateRetryInterval', [retryInterval]);
  }

  /// Sets the time interval used to determine whether the authentication token has expired. If the interval between the
  /// current time and the token's `exp` field is smaller than [expiryInterval], the token is considered to be expired.
  /// The interval must not be smaller than zero.
  /// If this method is not called, the default expiry interval is 60 seconds.
  ///
  /// (iOS only: on Android the value is accepted and logged but has no effect - token expiry is
  /// judged from the token's own `exp` and `iat` claims there.)
  static Future<void> setTokenExpiryInterval(double expiryInterval) async {
    await _sessionChannel
        .invokeMethod('setSessionDelegateExpiryInterval', [expiryInterval]);
  }

  /// Sets whether the SDK asks the session delegate for a token as soon as a session starts.
  ///
  /// Only meaningful while a session is being established, so [login] sends it as part of that
  /// sequence rather than exposing it as a setting a host would have to time correctly. Platforms
  /// without the setting ignore it.
  static Future<void> _setRequestTokenImmediately(bool requestImmediately) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    await _sessionChannel.invokeMethod(
      'setSessionDelegateRequestTokenImmediately',
      [requestImmediately],
    );
  }

  /// Sets a custom field name in the JWT for the user ID used by the Atomic Platform.
  /// You must first configure this field in the Atomic Workbench for the relevant SDK API Key.
  ///
  /// This setting should be treated as session-scoped configuration. If you call
  /// `logout()` and later authenticate another user who still relies on a custom
  /// claim, call this method again before or during that login flow.
  ///
  /// If this method is not called, the SDK will look for the user ID in the following JWT fields,
  /// in order: `atomic_sub`, `atomic_id`, `sub`, `id`.
  static Future<void> setTokenUserIdAttribute(String userIdAttribute) async {
    await _sessionChannel
        .invokeMethod('setSessionDelegateTokenUserIdAttribute', [userIdAttribute]);
  }

  /// Configures the Atomic SDK to use the provided base URL when making API requests.
  /// The base URL can be found in the Atomic Workbench.
  static Future<void> setApiBaseUrl(String url) async {
    try {
      await _sessionChannel.invokeMethod('setApiBaseUrl', [url]);
    } catch (e) {
      _reportError(exception: e, context: aac_error_set_api_base_url_context);
      rethrow;
    }
  }

  /// Set up a [sessionDelegate] used by the SDK to acquire an authentication token.
  /// The token is requested once by the SDK, and provided that the token is valid and contains a user ID, the
  /// token is retained in memory by the SDK until it is due to expire - at which point, a new token is requested.
  static Future<void> setSessionDelegate(
    AACSessionDelegate sessionDelegate,
  ) async {
    _sessionDelegate = sessionDelegate;
    try {
      await _sessionChannel.invokeMethod('setSessionDelegate', <dynamic>[]);
    } catch (e) {
      _reportError(exception: e, context: aac_error_session_delegate_context);
      rethrow;
    }
  }

  /// Initialises the Atomic SDK with the provided environment ID and API key.
  /// You must call this before attempting to use any Atomic SDK functionality.
  ///
  /// Pass [hostContext] to attach your own key/value data to the session. The SDK sends the map on
  /// each analytics event of the session, in the top-level `hostContext` object of the event. It
  /// also sends the map on the card response, dismiss and snooze requests, so that the Atomic
  /// Platform can attach it to the events that it makes from those actions.
  ///
  /// Each value must be a [String], a finite [num] or a [bool]. The SDK drops an entry with a value
  /// of another type or with a blank key, and logs each dropped entry in debug builds. The Atomic
  /// Platform accepts up to 20 keys. Each key can contain up to 128 characters, and each value can
  /// contain up to 1,024 characters. Do not include personally identifiable information.
  ///
  /// The SDK reads the map when you call this method, so a later change to your map has no effect.
  /// The host context stays set until you call this method or [login] again, or until you call
  /// [logout]. If you call this method without [hostContext], the SDK clears the host context.
  ///
  /// On Android, the SDK currently starts the session again when you change or clear the host
  /// context of a running session, and the containers on the screen load their cards again.
  static Future<void> initialise(
    String environmentId,
    String apiKey, {
    Map<String, Object>? hostContext,
  }) =>
      _initialise(
        environmentId,
        apiKey,
        hostContext: hostContext,
        loginFollows: false,
      );

  static Future<void> _initialise(
    String environmentId,
    String apiKey, {
    required Map<String, Object>? hostContext,
    required bool loginFollows,
  }) async {
    try {
      await _sessionChannel.invokeMethod('initialise', [
        environmentId,
        apiKey,
        if (hostContext == null) null else _supportedHostContext(hostContext),
        loginFollows,
      ]);
      if (!_isInitialised) {
        _isInitialised = true;
      }
    } catch (e) {
      _reportError(exception: e, context: aac_error_initialise_context);
      rethrow;
    }
  }

  static Map<String, Object> _supportedHostContext(
    Map<String, Object> hostContext,
  ) {
    final supported = <String, Object>{};
    for (final MapEntry(:key, :value) in hostContext.entries) {
      final String? dropped;
      if (key.trim().isEmpty) {
        dropped = 'AACSession: a host context entry with a blank key was dropped.';
      } else if (value is String ||
          value is bool ||
          (value is num && value.isFinite)) {
        dropped = null;
        supported[key] = value;
      } else {
        dropped =
            'AACSession: the host context value for the key "$key" is not a string, a finite '
            'number or a boolean, and was dropped.';
      }
      if (dropped != null) {
        assert(
          () {
            debugPrint(dropped);
            return true;
          }(),
          'condition is always true; this assert exists only to run its debug-only side effect',
        );
      }
    }
    return supported;
  }

  /// Sets the debug logging level within the SDK. This can be useful in debug
  /// builds when integrating the SDK. Defaults to `0`, which means no logs. Setting this takes immediate effect.
  /// - [level] The logging message level that controls the details of logging information.
  /// Must be one of the following values: 0, 1, 2, 3.
  static Future<void> enableDebugMode(int level) async {
    await _sessionChannel.invokeMethod('enableDebugMode', [level]);
  }

  /// Purges all cached card data stored by the SDK. Call this method when a user logs out of your app
  /// or the active user changes.
  /// If the registration does not succeed, this method has no effect and throws out an error.
  ///
  /// Pass [deregisterNotifications] to also deregister this device from Atomic push notifications
  /// as part of logging out, so notifications stop arriving for the user who signed out. Without
  /// it, the device token outlives the session and notifications keep being delivered.
  ///
  /// A deregistration failure does not fail the logout, and is not reported here: the SDK logs it
  /// and carries on. Call [deregisterDeviceForNotifications] yourself beforehand if you need to
  /// know whether it succeeded. On iOS, deregistering this way covers both the sandbox and
  /// production notification environments, whichever one the token was registered against.
  ///
  /// This method can still throw for reasons unrelated to push. On iOS that includes pending
  /// analytics failing to upload, and the SDK already being logged out or part-way through a
  /// logout; on Android it throws only when the logout cannot start at all, so an analytics
  /// upload that fails during logout is not reported there.
  static Future<void> logout({bool deregisterNotifications = false}) async {
    try {
      if (deregisterNotifications) {
        await _sessionChannel
            .invokeMethod('logoutWithNotificationsDeregistered', <dynamic>[]);
      } else {
        await _sessionChannel.invokeMethod('logout', <dynamic>[]);
      }
      if (_isInitialised) {
        _isInitialised = false;
      }
      unawaited(setSDKEventObserver(null));
    } catch (exception) {
      _reportError(exception: exception, context: aac_error_logout_context);
      rethrow;
    }
  }

  /// Sets the policy deciding which network requests the SDK may make, and which certificates it
  /// will accept for them. Pass `null` to remove a previously set policy.
  ///
  /// Because the SDK consults the policy as each request is made, set it before the requests you
  /// intend to govern - during app startup, ahead of [initialise]. The policy is not tied to a
  /// session and survives [logout].
  static Future<void> setRequestPolicy(AACRequestPolicy? policy) async {
    try {
      await _sessionChannel.invokeMethod('setRequestPolicy', [policy?.toJson()]);
    } catch (e) {
      _reportError(exception: e, context: aac_error_set_request_policy_context);
      rethrow;
    }
  }

  /// Sets up the network protocol used by the SDK to acquire cards. Calling it takes immediate effect.
  static Future<void> setApiProtocol(AACApiProtocol protocol) async {
    await _sessionChannel
        .invokeMethod('setApiProtocol', [protocol.stringValue]);
  }

  /// Sets the interval, in [seconds], at which the SDK sends the queued analytics events to the
  /// Atomic Platform when it uses the HTTP protocol. The default is 30 seconds.
  ///
  /// The interval has no effect on the WebSockets protocol, because the SDK then sends each event
  /// when it occurs. A value below 5 seconds is clamped to 5 seconds. On Android, a value above
  /// 86,400 seconds (one day) is also clamped to 86,400 seconds.
  ///
  /// You can call this method before or after you initialise the SDK. The interval stays set after
  /// a logout.
  static Future<void> setEventFlushInterval(int seconds) async {
    await _sessionChannel.invokeMethod('setEventFlushInterval', [seconds]);
  }

  /// Asks the SDK to register the currently logged in user for push notifications on the stream container IDs in the provided
  /// array with notifications enabled or disabled.
  /// Push notifications will not be delivered to a user unless they have registered for push notifications first.
  /// However, the registration of device token and registration of stream container IDs can occur in either order.
  ///
  /// If the registration does not success, this method has no effect and throws out an error.
  ///
  /// The [notificationsEnabled] parameter is optional and will set the user's preference in the Atomic Platform to true or false accordingly.
  static Future<void> registerStreamContainersForNotifications(
    List<String> containerIds, {
    bool? notificationsEnabled,
  }) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` calling `registerStreamContainersForNotifications`.",
        );
      }
      if (notificationsEnabled == null) {
        await _sessionChannel.invokeMethod(
          'registerStreamContainersForNotifications',
          [containerIds],
        );
      } else {
        await _sessionChannel.invokeMethod(
          'registerStreamContainersForNotificationsEnabled',
          [containerIds, notificationsEnabled],
        );
      }
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_register_stream_container_push_notifications_context,
      );
      rethrow;
    }
  }

  /// Asks the SDK to register the given device token against the currently logged in user identified by the authentication token returned by the
  /// session delegate that is registered when initiating the SDK.
  /// If the registration does not succeed, this method has no effect and throws out an error.
  ///
  /// The optional [environment] selects the notification environment on iOS and is
  /// ignored on Android. (iOS only.)
  static Future<void> registerDeviceForNotifications(
    String pushToken, {
    AACPushNotificationEnvironment environment =
        AACPushNotificationEnvironment.both,
  }) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `registerDeviceForNotifications`.",
        );
      }
      await _sessionChannel.invokeMethod(
        'registerDeviceForNotifications',
        [pushToken, environment.stringValue],
      );
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_register_device_push_notifications_context,
      );
      rethrow;
    }
  }

  /// Asks the SDK to deregister the current device for Atomic push notifications, within the current app.
  /// If the deregistration fails, it throws out an error.
  ///
  /// The optional [environment] selects the notification environment on iOS and is
  /// ignored on Android. (iOS only.)
  static Future<void> deregisterDeviceForNotifications({
    AACPushNotificationEnvironment environment =
        AACPushNotificationEnvironment.both,
  }) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` calling `deregisterDeviceForNotifications`.",
        );
      }
      await _sessionChannel.invokeMethod(
        'deregisterDeviceForNotifications',
        [environment.stringValue],
      );
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_deregister_device_push_notifications_context,
      );
      rethrow;
    }
  }

  /// This helper method checks if the value of a key is another `Map<Object?, Object?>`. If so, it calls the castMap() function
  /// recursively to cast the nested map to `Map<String, dynamic>` as well.
  /// This will ensure that all nested maps are properly cast to the desired type.
  static Map<String, dynamic> _castMap(Map<Object?, Object?> originalMap) {
    return originalMap.map<String, dynamic>((key, value) {
      if (value is Map<Object?, Object?>) {
        return MapEntry<String, dynamic>(key! as String, _castMap(value));
      }
      return MapEntry<String, dynamic>(key! as String, value);
    });
  }

  /// Determines whether the given push notification payload is for a push notification sent by the Atomic Platform.
  /// If the push payload is for an Atomic push notification, this method returns an instance of [AACPushNotification] populated with
  /// details of the notification. Otherwise, it returns null.
  ///
  /// This method does not send a notification receipt to the Atomic Platform. To track the receipt,
  /// call [trackPushNotificationReceived].
  static Future<AACPushNotification?> notificationFromPushPayload(
    Map<String, dynamic> payload,
  ) async {
    final rawData = await _sessionChannel.invokeMethod<Map<dynamic, dynamic>>(
      'notificationFromPushPayload',
      [payload],
    );
    if (rawData == null) {
      return null;
    }
    final castedData = _castMap(rawData);
    if (castedData.isNotEmpty) {
      return AACPushNotification.fromJson(castedData);
    } else {
      return null;
    }
  }

  /// Sets the `Function(AACSDKEvent)? sdkEventObserver` callback to listen to all important SDK events.
  /// The [AACSDKEvent] paramter in the callback holds all the relevant sdk event information.
  /// To remove the observer, simply set it to `null`.
  ///
  /// Set the observer before calling [login] to receive [AACSDKEventType.SdkInitialized]: the
  /// event fires as the session starts and is not replayed to an observer registered afterwards.
  static Future<void> setSDKEventObserver(
    void Function(AACSDKEvent)? sdkEventObserver,
  ) async {
    if (sdkEventObserver == null) {
      await _sessionChannel.invokeMethod('stopObservingSDKEvents', <dynamic>[]);
    } else {
      await _sessionChannel
          .invokeMethod('startObservingSDKEvents', <dynamic>[]);
    }
    _sdkEventObserver = sdkEventObserver;
  }

  /// Asks the SDK to observe the card count for the given stream container on the frequency of the [pollingInterval], calling the [callback] every time
  /// calling the [callback] every time the count changes.
  /// The [pollingInterval] must be at least 1 second, otherwise it defaults to 1 second.
  /// You can provide a list of [AACCardFilter]s to the observer, optionally.
  /// The SDK returns a [String] observer token to distinguish card count observers.
  static Future<String> observeCardCount({
    required String containerId,
    required void Function(int cardCount) callback,
    Duration pollingInterval = const Duration(seconds: 1),
    List<AACCardFilter>? filters,
  }) async {
    if (!_isInitialised) {
      throw Exception(
        "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before observing card count.",
      );
    }
    var filtersJsonList = <Map<String, dynamic>>[];
    if (filters != null) {
      filters.removeWhere((f) => f.toJson["byCardInstanceId"] != null);
      filtersJsonList = AACCardFilter.toJsonList(filters);
    }
    final observerToken = await _sessionChannel.invokeMethod<String>(
      'observeCardCount',
      [
        containerId,
        pollingInterval.inMilliseconds,
        filtersJsonList,
      ],
    );
    if (observerToken == null) {
      throw Exception(
        "observerToken, from session channel call 'observeCardCount', is null",
      );
    }
    _cardCountObservers[observerToken] = callback;
    return observerToken;
  }

  /// Asks the SDK to stop observing card count for the given token, which was returned from a call to
  /// [observeCardCount]. If the token does not correspond to an existing card count observer, this method does nothing.
  static Future<void> stopObservingCardCount(String observerToken) async {
    await _sessionChannel
        .invokeMethod('stopObservingCardCount', [observerToken]);
    _cardCountObservers.remove(observerToken);
  }

  /// Tracks that a push notification, with the given payload, was received by this device.
  ///
  /// This method sends a notification receipt to the Atomic Platform. The future completes when the
  /// Atomic Platform accepts the receipt.
  /// You can call this method before [initialise] or [login], for example when a push notification
  /// starts your app. The Atomic Platform uses the signature in the payload to accept the receipt.
  /// If the payload is not a valid Atomic push notification, or the receipt could not be tracked,
  /// this method throws an [AACPushTrackingException]. Its [AACPushTrackingException.reason] gives
  /// the cause. Unlike the other errors of this method, a
  /// [AACPushTrackingFailureReason.networkError] is not reported to [FlutterError.onError].
  /// It is the responsibility of the integrator to ensure that this method is called at the correct location to ensure accurate tracking.
  static Future<void> trackPushNotificationReceived(
    Map<String, dynamic> payload,
  ) async {
    try {
      await _sessionChannel
          .invokeMethod('trackPushNotificationReceived', [payload]);
    } on PlatformException catch (exception, stackTrace) {
      final trackingException = _pushTrackingException(exception);
      // An offline device is an expected condition.
      final isNetworkError = trackingException is AACPushTrackingException &&
          trackingException.reason == AACPushTrackingFailureReason.networkError;
      if (!isNetworkError) {
        _reportError(
          exception: trackingException,
          context: aac_error_track_pushNotification_received_context,
        );
      }
      Error.throwWithStackTrace(trackingException, stackTrace);
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_track_pushNotification_received_context,
      );
      rethrow;
    }
  }

  /// Asks the SDK to return the number of cards for the given stream container.
  ///
  /// - [containerId] represents the stream container ID to retrieve the card count for.
  ///
  /// The function throws if the card count is not available for this stream container (the user may not have access or the internet connection
  /// may be unavailable).
  static Future<int> requestCardCount(String containerId) async {
    if (!_isInitialised) {
      throw Exception(
        "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `requestCardCount`.",
      );
    }
    var count = await _sessionChannel
        .invokeMethod<int>('requestCardCount', [containerId]);
    return count ??= 0;
  }

  /// Retrieves user metrics for the user identified by by the authentication token returned by the
  /// session delegate that is registered when initiating the SDK.
  /// User metrics provide a count of the total number of cards visible to a user,as well as the total number not yet seen by the user.
  ///
  /// Pass a [streamContainerId] to get user metrics for a specific stream container, or an empty string
  /// to retrieve metrics across all containers.
  ///
  /// Use the returned [AACUserMetrics] object to obtain these values.

  static Future<AACUserMetrics> userMetrics(String streamContainerId) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `userMetrics`.",
        );
      }
      var result = (await _sessionChannel
          .invokeMethod('userMetrics', [streamContainerId])) as Map?;
      result ??= {};
      return AACUserMetrics.fromJson(result.cast<String, dynamic>());
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_user_metrics_context,
      );
      rethrow;
    }
  }

  /// Registers the specified local fonts with the SDK. The fonts are defined in the theme created in the Atomic Workbench
  /// and integrated locally with the app.
  ///
  /// Pass an empty [fontList] to clear the embedded fonts being used. (iOS only: registered fonts
  /// cannot be unregistered on other platforms, where an empty list has no effect.)
  static Future<void> registerEmbeddedFonts(
    List<AACEmbeddedFont> fontList,
  ) async {
    final fontListJson = <Map<String, dynamic>>[];
    for (final font in fontList) {
      fontListJson.add(font.toJson());
    }
    await _sessionChannel.invokeMethod('registerEmbeddedFonts', [fontListJson]);
  }

  /// Send out a custom event to the Atomic Platform, exclusively for the user identified by the authentication token provided by the
  /// session delegate that is registered when initiating the SDK. The [eventProperties] is optional,
  /// which is a dictionary of key-value pairs to provide to the event.
  ///
  /// Property values may be strings, numbers or booleans, and are sent with their type preserved.
  ///
  /// Custom events are handled in the Atomic Platform.
  static Future<void> sendCustomEvent(
    String eventName, {
    Map<String, Object>? eventProperties,
  }) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` calling `sendCustomEvent`.",
        );
      }
      await _sessionChannel
          .invokeMethod("sendCustomEvent", [eventName, eventProperties]);
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_custom_event_context,
      );
      rethrow;
    }
  }

  /// Sends the queued analytics events to the Atomic Platform now, instead of at the next event
  /// flush interval. The next automatic send then occurs one full interval later. See
  /// [setEventFlushInterval].
  ///
  /// This method has an effect only when the SDK uses the HTTP protocol. With the WebSockets
  /// protocol, the SDK sends each event when it occurs. The queue is then usually empty, and the
  /// future completes immediately. Thus you can call this method with each protocol.
  ///
  /// Call this method at important moments. For example, call it after you send a custom event
  /// that starts an Action Flow, before the app goes to the background, or before you call
  /// [userMetrics], so that the unseen card counts include the cards that the user has just seen.
  /// Do not call it after each event, because the SDK then makes one request for each event.
  ///
  /// If the SDK has not been initialised, this method throws an [Exception]. If the events could
  /// not be sent, this method throws an [AACFlushEventsException]. Unlike the other errors of this
  /// method, an [AACFlushEventsFailureReason.networkError] and an
  /// [AACFlushEventsFailureReason.otherUserEvents] are not reported to [FlutterError.onError].
  static Future<void> flushEvents() async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `flushEvents`.",
        );
      }
      await _sessionChannel.invokeMethod('flushEvents', <dynamic>[]);
    } on PlatformException catch (exception, stackTrace) {
      final flushException = _flushEventsException(exception);
      // Expected conditions that the app cannot fix.
      final isExpected = flushException is AACFlushEventsException &&
          (flushException.reason == AACFlushEventsFailureReason.networkError ||
              flushException.reason ==
                  AACFlushEventsFailureReason.otherUserEvents);
      if (!isExpected) {
        _reportError(
          exception: flushException,
          context: aac_error_flush_events_context,
        );
      }
      Error.throwWithStackTrace(flushException, stackTrace);
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_flush_events_context,
      );
      rethrow;
    }
  }

  /// Update the user profile and preferences on the Atomic Platform, exclusively for the user identified by the authentication token provided by the
  /// session delegate that is registered when initiating the SDK.
  static Future<void> updateUser(AACUserSettings userSettings) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `updateUser`.",
        );
      }
      await _sessionChannel
          .invokeMethod('updateUser', [userSettings.toJsonValue()]);
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_update_user_context,
      );
      rethrow;
    }
  }

  /// Set the current version of your app. An app version is used with analytics to make it easy to track issues between app versions
  /// and general analytics around versions.
  ///
  /// If you do not call this method, the client app version defaults to `unknown`.
  ///
  /// Strings longer than 128 characters will be trimmed to that length.
  static Future<void> setClientAppVersion(String clientAppVersion) async {
    var clientAppVersionTrimmed = clientAppVersion;
    if (clientAppVersion.length > 128) {
      clientAppVersionTrimmed = clientAppVersionTrimmed.substring(0, 128);
    }
    await _sessionChannel
        .invokeMethod('setClientAppVersion', [clientAppVersionTrimmed]);
  }

  /// Login to the Atomic SDK with credentials. It's the equivalent of calling [initialise], [setSessionDelegate]
  /// and [setApiBaseUrl] in sequence.
  ///
  /// (Android only: ignored on other platforms.) Pass [requestTokenImmediately] to have the SDK ask
  /// the session delegate for an authentication token as soon as the session starts, instead of
  /// waiting until it first needs one. This surfaces a delegate that cannot supply a token at login
  /// rather than at the first card request, at the cost of one token the SDK may not use. Defaults
  /// to `false`.
  ///
  /// The setting applies only while a session is being established, which is why it belongs to this
  /// method rather than being set separately.
  ///
  /// Pass [hostContext] to attach your own key/value data to the session. See [initialise] for the
  /// values that the SDK accepts. If you call this method without [hostContext], the SDK clears
  /// the host context.
  static Future<void> login(
    String environmentId,
    String apiKey,
    AACSessionDelegate sessionDelegate,
    String apiBaseUrl, {
    bool requestTokenImmediately = false,
    Map<String, Object>? hostContext,
  }) async {
    try {
      await _initialise(
        environmentId,
        apiKey,
        hostContext: hostContext,
        loginFollows: true,
      );
      await setSessionDelegate(sessionDelegate);
      // Sent before the last of the credentials, so the SDK holds the setting by the time it has
      // everything it needs to start the session.
      await _setRequestTokenImmediately(requestTokenImmediately);
      await setApiBaseUrl(apiBaseUrl);
    } catch (exception) {
      _reportError(
        exception: exception,
        context: aac_error_login_context,
      );
      rethrow;
    }
  }

  /// Asks the SDK to monitor changes in a stream container, invoking the specified [callback] whenever there are updates.
  /// This method can be used to track changes of the card feed within the stream container.
  /// @param [containerId] The identifier of the stream container to be observed.
  /// @param [config] A configuration object for defining behaviour of the stream container observer.
  /// @param [callback] The callback handler that is invoked whenever there is a change in the stream container.
  /// The handler receives updated information, or `null` if the data is not accessible (due to reasons like lack of user access or network issues).
  /// @return A `String` token which can be used to cease monitoring changes by passing it to the [stopObservingStreamContainer] method.
  static Future<String> observeStreamContainer({
    required String containerId,
    required void Function(List<AACCard>? cards) callback,
    AACStreamContainerObserverConfiguration? config,
  }) async {
    if (!_isInitialised) {
      throw Exception(
        "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `observeStreamContainer`.",
      );
    }
    config ??= AACStreamContainerObserverConfiguration();
    final observerToken = await _sessionChannel.invokeMethod<String>(
      "observeStreamContainer",
      [containerId, config.toJson()],
    );
    if (observerToken == null) {
      throw Exception(
        "observerToken, from session channel call 'observeStreamContainer', is null",
      );
    }
    _streamContainerObservers[observerToken] = callback;
    return observerToken;
  }

  /// Requests the SDK to cease monitoring changes in the stream container associated with the given token.
  /// This method stops the updates that were being sent to the handler registered via [observeStreamContainer].
  /// If the provided token does not correspond to an active stream container observer, this method has no effect.
  /// @param [observerToken] The `String` token obtained from [observeStreamContainer]. This token identifies the specific monitoring process to be stopped.
  static Future<void> stopObservingStreamContainer(String observerToken) async {
    await _sessionChannel.invokeMethod(
      'stopObservingStreamContainer',
      [observerToken],
    );
    _streamContainerObservers.remove(observerToken);
  }

  /// Internal method for creating a custom card action.
  /// Executes the specified card action and calls the completion handler upon completion.
  /// Card actions include dismissing, snoozing or submitting a card.
  /// @param [containerId] The ID of the stream container that the card is contained within.
  /// @param [cardId] The instance ID of the card that triggered the action.
  /// @param [action] The object representing a card action.
  /// @param [callback] The callback after the action is completed. Android reports
  /// [AACCardActionResult.DataError] for every failed action, since it does not
  /// distinguish a failure caused by the device being unable to reach the Atomic
  /// Platform from any other failure.
  static Future<void> executeCardAction(
    String containerId,
    String cardId,
    AACCardAction action,
    void Function(AACCardActionResult result) callback,
  ) async {
    try {
      if (!_isInitialised) {
        throw Exception(
          "The Atomic SDK has not been initialised. Please call `AACSession.initialise` or `AACSession.login` before calling `executeCardAction`.",
        );
      }
      final resultString = await _sessionChannel.invokeMethod<String>(
        'executeCardAction',
        [containerId, cardId, action.type.name, action.arg],
      );
      if (resultString == null) {
        throw Exception("The result is null.");
      }
      callback(AACCardActionResult.fromString(resultString));
    } on Object catch (exception) {
      _reportError(
        exception: exception,
        context: "while executing a card action (${action.type})",
      );
    }
  }
}
