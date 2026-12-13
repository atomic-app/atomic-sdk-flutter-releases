## 26.3.1

- **Breaking Change**: The headless API for API-driven cards has new objects for text blocks and list items. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#reading-card-components) for more information.
- **Breaking Change**: (Android) `AACSession.trackPushNotificationReceived` now completes only after the Atomic Platform accepts the notification receipt, and throws otherwise. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#register-with-the-atomic-platform) for more information.
- **Feature**: Adds `AACSession.flushEvents` and `AACSession.setEventFlushInterval` for HTTP mode analytics. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#flushing-analytics-events) for more information.
- **Feature**: Adds an optional `hostContext` parameter to the SDK initialization and login methods. The supplied key-value data is attached to the `hostContext` object on every analytics event the SDK emits. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#host-context) for more information.
- **Feature**: Push notifications can now be tracked without needing to initialize the SDK or log in. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#register-with-the-atomic-platform) for more information.
- **Feature**: (Android) `AACSession.notificationFromPushPayload` now returns the notification details, as on iOS. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#register-with-the-atomic-platform) for more information.
- **Enhancement**: Upgrades the underlying Atomic iOS SDK to 26.3.1 and the Atomic Android SDK to the Jetpack Compose SDK 26.3.1.
- **Enhancement**: (Android) `AACCardMetadata.expiryDate` now reports when an API-driven card expires.
- **Bugfix**: Fixes an issue where the `AACViewState` methods failed when called before the view was created or after it was disposed.
- **Bugfix**: (Android) Fixes an issue where API-driven cards reported default values for some component properties instead of the values that the card sets.
- **Bugfix**: (Android) Fixes an issue where videos continued to play when the app was placed in the background.
- **Bugfix**: (iOS) Fixes an issue where SDK events from a modal container did not report the modal display mode.
- **Bugfix**: (iOS) Fixes an issue where the `StreamDisplayed` SDK event of a horizontal container reported `0` for `streamLength` and `streamLengthVisible`.
- **Bugfix**: (iOS) Fixes an issue where the app could crash when the SDK requested a new authentication token while the app returned a token for an earlier request.

## 26.1.0

- **Breaking Change**: (Android) The minimum supported Android API level (`minSdk`) has been raised from 21 to 24, and the SDK now requires a newer Android build toolchain and core-library desugaring. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#installation-android) for the full setup.
- **Breaking Change**: (Android) The plugin no longer ships the Material dependency that resolved the `Theme.MaterialComponents.Light.NoActionBar` theme parent earlier versions asked you to set, so leaving it in place fails the build. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#upgrading-from-25-2-0) for the fix.
- **Breaking Change**: (iOS) The minimum iOS deployment target has been raised to 16.0, required by the upgraded iOS SDK.
- **Breaking Change**: (iOS) The integration now depends on the `AtomicCards` pod instead of `AtomicSDK`, so the pod line in your app's `ios/Podfile` must change. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#cocoapods) for the new line.
- **Breaking Change**: `AACStreamContainerConfiguration.cardMaxWidth` is now an `AACCardMaxWidth` instead of an `int`. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#max-card-width) for the replacement values.
- **Breaking Change**: The API-driven card interface has been rewritten around a new typed card model. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#api-driven-card-containers) for the new interface.
- **Feature**: Introduces a full-screen `AACModalContainerView`. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#displaying-a-modal-container) for details.
- **Feature**: New `AACSession.setRequestPolicy` governs which network requests the SDK may make and which certificates it accepts, enabling certificate pinning. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#network-request-security) for the policy model and pin format.
- **Feature**: (Android) `AACSession.registerEmbeddedFonts` now works. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#using-embedded-fonts-in-themes) for the setup.
- **Feature**: (Android) `AACSession.login` now accepts `requestTokenImmediately`. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#environment-id-and-api-key) for details.
- **Feature**: (iOS) The plugin now supports Swift Package Manager, and it is now the recommended installation method. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#installation-ios) for details.
- **Feature**: (iOS) `AACSession.registerDeviceForNotifications` and `AACSession.deregisterDeviceForNotifications` now accept an optional `AACPushNotificationEnvironment`. See the [Flutter SDK guide](https://documentation.atomic.io/sdks/flutter#push-notifications) for details.
- **Enhancement**: Upgrades the underlying Atomic iOS SDK to 26.2.0 and the Atomic Android SDK to the Jetpack Compose SDK 26.1.1.
- **Enhancement**: (Android) `refresh()` on a stream container or single card view now works, and a reloading single card view holds its height instead of collapsing.
- **Enhancement**: (Android) Error messages now carry the SDK's own failure reason for `userMetrics`, `requestCardCount`, the notification registrations and push tracking. The error codes are unchanged.
- **Bugfix**: Fixes an issue where card-count observers kept running after `AACSession.logout` was called.
- **Bugfix**: (Android) Fixes an issue where the `equalTo` `byVariableNameBool` card filter was silently never applied.
- **Bugfix**: (Android) Fixes an issue where `AACSession.deregisterDeviceForNotifications` completed before the SDK had answered, so failures went unreported.
- **Bugfix**: (Android) Fixes an issue where the `applyFilters` and `updateVariables` futures on a container's view state never resolved.
- **Bugfix**: (iOS) Fixes an issue where the SDK crashed when `AACSession.registerStreamContainersForNotifications` was called with `notificationsEnabled` set, and where it crashed when a camera-permission card event fired.
- **Bugfix**: (iOS) Fixes an issue where a card filter on an integer custom variable (`AACCardFilterValue.byVariableNameInt`) was applied as a boolean filter instead of filtering numerically.

## 25.2.0

- **Enhancement**: Upgrades Android SDK version to 25.2.0.
- **Enhancement**: Upgrades iOS SDK version to 25.2.0.

## 24.2.6

- **Breaking Change**: iOS minimum supported version has been raised from 12.0 to 13.0.
- **Enhancement**: Support the new 16KB memory page size on Android.
- **Enhancement**: Upgrades Android SDK version to 24.2.7.
- **Enhancement**: Upgrades iOS SDK version to 24.2.11.

## 24.2.5

- **Bugfix**: Fixes an iOS issue where long video playback could be interrupted when the card contained script variables.

## 24.2.4

- **Feature**: An update to match version 24.2.5 of Atomic's iOS SDK and version 24.2.4 of Atomic's Android SDK. For more details, see the [Flutter guide](https://documentation.atomic.io/sdks/flutter).
- **Enhancement**: Removes the `meta` package inside `pubspec.yaml`, along with `@internal` annotations.
- **Enhancement**: The Flutter SDK is now a [public repository on github](https://github.com/atomic-app/atomic-sdk-flutter-releases).
- **Bugfix**: Fixes an issue where `NotificationReceived` events weren't being recognized

## 24.2.1

- **Enhancement**: Removes the unused `QUERY_ALL_PACKAGES` permission in `AndroidManifest.xml`.

## 24.2.0

- **Feature:** Updated to match version 24.2.0 of Atomic's iOS SDK and version 24.2.1 of Atomic's Android SDK. For more details, see the [Flutter guide](https://documentation.atomic.io/sdks/flutter).
- **Bugfix**: Fixed occasional unexpected Exceptions in iOS.
- **Bugfix**: Fixed various bugs and added missing parts in the API-driven card containers.
- **Enhancement**: Upgraded Dart to version `>=3.0.0 <4.0.0`.
- **Enhancement**: Added a privacy manifest file to the iOS wrapper.
- **Removal**: The deprecated `sendEvent` method has now been removed.

## 23.4.0

- Updated to match the version 23.4.0 Android and iOS SDKs. For more details, see the [Flutter guide](https://documentation.atomic.io/sdks/flutter).

## 1.0.0

- Introduces WebSockets support and global session delegate.

## 0.2.0

- Native SDK Dependency Updates: Android SDK v0.18.1 and iOS SDK v0.25.1

## 0.0.1

- Initial release.
