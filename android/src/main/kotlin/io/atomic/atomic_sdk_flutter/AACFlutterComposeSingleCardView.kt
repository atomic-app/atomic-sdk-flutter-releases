package io.atomic.atomic_sdk_flutter

import android.content.Context
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import io.atomic.actioncards.publicinterface.SingleCardView
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.actioncards.publicinterface.StreamContainerHandlers
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterComposeContainerSettings
import io.flutter.plugin.common.BinaryMessenger

/**
 * The single-card platform view: the card engine's single card on the Compose host base,
 * reporting its content size so the host framework can size the view to the card.
 */
internal class AACFlutterComposeSingleCardView(
  context: Context,
  viewId: Int,
  binaryMessenger: BinaryMessenger,
  settings: AACFlutterComposeContainerSettings,
  cardEvents: AACFlutterCoreCardEvents
) : AACFlutterComposeHostView(
  context,
  "io.atomic.sdk.singleCard",
  viewId,
  binaryMessenger,
  settings,
  cardEvents
) {

  private val sizeReporter = AACFlutterContentSizeReporter(::reportSizeChanged)

  @Composable
  override fun Content(
    configuration: StreamContainerConfiguration,
    handlers: StreamContainerHandlers
  ) {
    sizeReporter.MeasuredContent {
      SingleCardView(
        modifier = Modifier.fillMaxWidth(),
        containerId = containerId,
        configuration = configuration,
        handlers = handlers,
        key = composableKey
      )
    }
  }
}
