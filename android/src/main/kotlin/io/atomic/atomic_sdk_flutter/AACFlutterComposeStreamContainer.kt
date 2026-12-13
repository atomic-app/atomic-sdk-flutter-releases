package io.atomic.atomic_sdk_flutter

import android.content.Context
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import io.atomic.actioncards.publicinterface.StreamContainer
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.actioncards.publicinterface.StreamContainerHandlers
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterComposeContainerSettings
import io.flutter.plugin.common.BinaryMessenger

/**
 * The stream container platform view: the card engine's vertical card list on the
 * Compose host base. The list fills whatever bounds the host framework gives the
 * platform view; the container manages its own scrolling inside them.
 */
internal class AACFlutterComposeStreamContainer(
  context: Context,
  viewId: Int,
  binaryMessenger: BinaryMessenger,
  settings: AACFlutterComposeContainerSettings,
  cardEvents: AACFlutterCoreCardEvents
) : AACFlutterComposeHostView(
  context,
  "io.atomic.sdk.streamContainer",
  viewId,
  binaryMessenger,
  settings,
  cardEvents
) {

  @Composable
  override fun Content(
    configuration: StreamContainerConfiguration,
    handlers: StreamContainerHandlers
  ) {
    StreamContainer(
      modifier = Modifier.fillMaxSize(),
      containerId = containerId,
      configuration = configuration,
      handlers = handlers,
      key = composableKey
    )
  }
}
