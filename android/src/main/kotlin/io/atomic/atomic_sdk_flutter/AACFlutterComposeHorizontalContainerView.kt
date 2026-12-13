package io.atomic.atomic_sdk_flutter

import android.content.Context
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import io.atomic.actioncards.publicinterface.HorizontalStreamContainer
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.actioncards.publicinterface.StreamContainerHandlers
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterComposeContainerSettings
import io.flutter.plugin.common.BinaryMessenger

/**
 * The horizontal-container platform view: the card engine's horizontal card list on the
 * Compose host base, reporting its content size so the host framework can size the view
 * to the tallest card. The engine determines that height itself from the cards, never
 * from the incoming bounds, which is what makes the unbounded measured wrapper safe
 * here for the same reason it is safe for the single card.
 */
internal class AACFlutterComposeHorizontalContainerView(
  context: Context,
  viewId: Int,
  binaryMessenger: BinaryMessenger,
  settings: AACFlutterComposeContainerSettings,
  cardEvents: AACFlutterCoreCardEvents,
  private val cardWidth: Dp
) : AACFlutterComposeHostView(
  context,
  "io.atomic.sdk.horizontalContainer",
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
      HorizontalStreamContainer(
        modifier = Modifier.fillMaxWidth(),
        containerId = containerId,
        cardWidth = cardWidth,
        configuration = configuration,
        handlers = handlers,
        key = composableKey
      )
    }
  }
}
