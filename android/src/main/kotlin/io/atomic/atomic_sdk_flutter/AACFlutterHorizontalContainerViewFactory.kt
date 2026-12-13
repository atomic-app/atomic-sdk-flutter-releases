package io.atomic.atomic_sdk_flutter

import android.content.Context
import androidx.compose.ui.unit.dp
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreContainerConfiguration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.JSONMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

/** Factory that generates Atomic horizontal container views for use in Flutter. */
class AACFlutterHorizontalContainerViewFactory(
  private val binaryMessenger: BinaryMessenger,
  private val cardEvents: AACFlutterCoreCardEvents
) : PlatformViewFactory(JSONMessageCodec.INSTANCE) {

  private val flutterLogger = AACFlutterLogger()

  override fun create(context: Context?, viewId: Int, args: Any?): PlatformView {
    try {
      val creationParams = args as JSONObject
      val settings = AACFlutterCoreContainerConfiguration.settingsFrom(creationParams)
      // The card width is a parameter of the engine's horizontal container rather than
      // a configuration field, so it is read here rather than by the shared
      // configuration mapper. The Dart layer requires it and the value passes through
      // unmodified, matching the sibling platform.
      val cardWidth =
        (creationParams.optJSONObject("configuration")?.opt("cardWidth") as? Number)
          ?.toDouble() ?: 0.0
      return AACFlutterComposeHorizontalContainerView(
        context!!,
        viewId,
        binaryMessenger,
        settings,
        cardEvents,
        cardWidth.dp
      )
    } catch (e: Exception) {
      flutterLogger.error(e)
      // The cause's own message travels with the rethrow, so a real reason is not hidden
      // behind a fixed sentence, matching the other view factories.
      throw Exception("Cannot create AACHorizontalContainerView: ${e.message}", e)
    }
  }
}
