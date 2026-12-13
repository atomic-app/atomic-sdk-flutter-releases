package io.atomic.atomic_sdk_flutter

import android.content.Context
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreContainerConfiguration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.JSONMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

/** Factory that generates Atomic stream containers for use in Flutter. */
class AACFlutterStreamContainerFactory(
  private val binaryMessenger: BinaryMessenger,
  private val cardEvents: AACFlutterCoreCardEvents
) : PlatformViewFactory(JSONMessageCodec.INSTANCE) {

  private val flutterLogger = AACFlutterLogger()

  override fun create(context: Context?, viewId: Int, args: Any?): PlatformView {
    try {
      val settings = AACFlutterCoreContainerConfiguration.settingsFrom(args as JSONObject)
      return AACFlutterComposeStreamContainer(
        context!!,
        viewId,
        binaryMessenger,
        settings,
        cardEvents
      )
    } catch (e: Exception) {
      flutterLogger.error(e)
      // The cause's own message travels with the rethrow, so a real reason (a missing
      // container id, a Context without an Activity) is not hidden behind a fixed
      // sentence. View creation has always thrown here, so the host-facing effect is
      // unchanged.
      throw Exception("Cannot create AACStreamContainer: ${e.message}", e)
    }
  }
}
