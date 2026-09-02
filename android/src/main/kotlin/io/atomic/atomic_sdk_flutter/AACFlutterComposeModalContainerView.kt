package io.atomic.atomic_sdk_flutter

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import io.atomic.actioncards.publicinterface.ModalStreamContainer
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.actioncards.publicinterface.StreamContainerHandlers
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterComposeContainerSettings
import io.flutter.plugin.common.BinaryMessenger

/**
 * The modal-container platform view: an anchor keeping the card engine's modal container
 * composed. The engine renders nothing here. While the container has cards it attaches
 * its scrim and card feed to the Activity's content view, and its toasts attach the same
 * way, so this view's only job is to exist, hold the composition alive, and carry the
 * per-view channel. The host layer gives the anchor a one-point frame; it reports no
 * size.
 */
internal class AACFlutterComposeModalContainerView(
  context: Context,
  viewId: Int,
  binaryMessenger: BinaryMessenger,
  settings: AACFlutterComposeContainerSettings,
  cardEvents: AACFlutterCoreCardEvents
) : AACFlutterComposeHostView(
  context,
  "io.atomic.sdk.modalContainer",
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
    // The empty modifier is deliberate: the engine applies it to the content of the
    // Activity-level overlay it attaches, not to anything in this composition.
    ModalStreamContainer(
      modifier = Modifier,
      containerId = containerId,
      configuration = configuration,
      handlers = handlers,
      key = composableKey
    )
  }
}
