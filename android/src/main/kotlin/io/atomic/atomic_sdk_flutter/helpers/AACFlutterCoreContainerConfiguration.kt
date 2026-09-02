package io.atomic.atomic_sdk_flutter.helpers

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import io.atomic.aaccore.model.publicApi.InterfaceStyle
import io.atomic.actioncards.publicinterface.CardMaxWidthStrategy
import io.atomic.actioncards.publicinterface.HorizontalEmptyStyle
import io.atomic.actioncards.publicinterface.HorizontalLastCardAlignment
import io.atomic.actioncards.publicinterface.HorizontalScrollMode
import io.atomic.actioncards.publicinterface.HorizontalTitleAlignment
import io.atomic.actioncards.publicinterface.ModalContainerPosition
import io.atomic.actioncards.publicinterface.StreamContainerConfiguration
import io.atomic.atomic_sdk_flutter.utils.asListOfType
import io.atomic.atomic_sdk_flutter.utils.asStringMap
import io.atomic.atomic_sdk_flutter.utils.asStringMapOfType
import io.atomic.atomic_sdk_flutter.utils.toMap
import org.json.JSONObject

/** The container identity and configuration a card-view platform view is created with. */
internal data class AACFlutterComposeContainerSettings(
  val containerId: String,
  val configuration: StreamContainerConfiguration
)

/**
 * Converts the creation dictionary the Dart layer sends into the configuration the card
 * engine's containers take.
 *
 * Every key keeps the meaning the wire has always given it. A key with no equivalent on
 * this engine is not read at all.
 */
internal object AACFlutterCoreContainerConfiguration {

  /**
   * Reads the creation dictionary, or throws [IllegalArgumentException] when the container
   * id or the configuration is missing, which is how view creation has always reported an
   * unusable dictionary.
   */
  fun settingsFrom(creationParams: JSONObject): AACFlutterComposeContainerSettings {
    val params = creationParams.toMap()
    val containerId = params["containerId"] as? String
      ?: throw IllegalArgumentException(
        "You must provide a stream container ID when creating a stream container."
      )
    val configurationJson = (params["configuration"] as? Map<*, *>)?.asStringMap()
      ?: throw IllegalArgumentException(
        "You must supply a Map when passing settings to the stream container."
      )
    return AACFlutterComposeContainerSettings(
      containerId,
      streamContainerConfigurationFrom(configurationJson)
    )
  }

  private fun streamContainerConfigurationFrom(
    json: Map<String, *>
  ): StreamContainerConfiguration {
    val configuration = StreamContainerConfiguration()

    (json["pollingInterval"] as? Number)?.let {
      // The engine reads this interval in the seconds the wire sends; the wire documents a
      // floor of one second.
      configuration.cardListRefreshInterval = it.toInt().coerceAtLeast(1)
    }
    (json["runtimeVariableResolutionTimeout"] as? Number)?.let {
      // The wire sends seconds and the engine reads milliseconds.
      configuration.runtimeVariableResolutionTimeout = it.toLong() * 1000
    }
    (json["runtimeVariableAnalytics"] as? Boolean)?.let {
      configuration.runtimeVariableAnalyticsEnabled = it
    }
    (json["interfaceStyle"] as? String)?.let {
      configuration.interfaceStyle = when (it) {
        "light" -> InterfaceStyle.Light
        "dark" -> InterfaceStyle.Dark
        else -> InterfaceStyle.Automatic
      }
    }

    (json["launchColors"] as? Map<*, *>)?.let { launchColors ->
      // The wire sends each color as one ARGB integer. A value whose alpha is 0x80 or more
      // does not fit a signed 32-bit integer and arrives as Long while the rest arrive as
      // Int, so both are read through Number.
      colorFrom(launchColors["background"])?.let { configuration.launchBackgroundColor = it }
      colorFrom(launchColors["loadingIndicator"])?.let { configuration.launchLoadingColor = it }
      colorFrom(launchColors["button"])?.let { configuration.launchButtonColor = it }
      colorFrom(launchColors["text"])?.let { configuration.launchTextColor = it }
    }

    json["enabledUiElements"]?.asListOfType<String>()?.let {
      configuration.cardListHeaderEnabled = it.contains("cardListHeader")
      configuration.toastMessagesEnabled = it.contains("cardListToast")
    }

    (json["cardMaxWidth"] as? Number)?.toInt()?.takeIf { it > 0 }?.let { width ->
      // Zero is the wire's fill sentinel, so only a positive width becomes a fixed
      // strategy; absent and zero both leave the engine's default fill behavior.
      val alignment = when (json["cardMaxWidthAlignment"] as? String) {
        "leading" -> CardMaxWidthStrategy.Alignment.Leading
        "trailing" -> CardMaxWidthStrategy.Alignment.Trailing
        else -> CardMaxWidthStrategy.Alignment.Center
      }
      configuration.cardMaxWidth = CardMaxWidthStrategy.Fixed(width.dp, alignment)
    }

    // The horizontal options: an unrecognized value falls to the engine default the
    // Dart enum documents. The engine consults these fields only in its horizontal
    // feed, so reading them for every view type is inert elsewhere.
    (json["emptyStyle"] as? String)?.let {
      configuration.horizontalEmptyStyle =
        if (it == "shrink") HorizontalEmptyStyle.Shrinking else HorizontalEmptyStyle.Standard
    }
    (json["headerAlignment"] as? String)?.let {
      configuration.horizontalTitleAlignment =
        if (it == "left") HorizontalTitleAlignment.Leading else HorizontalTitleAlignment.Center
    }
    (json["lastCardAlignment"] as? String)?.let {
      configuration.horizontalLastCardAlignment = when (it) {
        "center" -> HorizontalLastCardAlignment.Center
        "scaleToFill" -> HorizontalLastCardAlignment.ScaleToFill
        else -> HorizontalLastCardAlignment.Leading
      }
    }
    // Snap is expressible on every supported Android version, so both known values map
    // directly; anything else is left unset, which is the engine's own default (snap).
    when (json["scrollMode"] as? String) {
      "snap" -> configuration.horizontalScrollMode = HorizontalScrollMode.Snap
      "free" -> configuration.horizontalScrollMode = HorizontalScrollMode.Free
    }

    (json["modalContainerPosition"] as? Map<*, *>)?.let { position ->
      // A missing offset means flush with the edge; the engine clamps negatives to
      // zero. An unrecognized type falls to the engine default (center). The engine
      // consults this field only in its modal scrim, so it is inert elsewhere.
      val offset = ((position["offset"] as? Number)?.toDouble() ?: 0.0).dp
      configuration.modalContainerPosition = when (position["type"]) {
        "top" -> ModalContainerPosition.Top(offset)
        "bottom" -> ModalContainerPosition.Bottom(offset)
        else -> ModalContainerPosition.Center
      }
    }

    (json["filters"] as? List<*>)?.asListOfType<Map<String, *>>()?.let { filtersJson ->
      AACFlutterCoreCardFilters.cardListFiltersFrom(filtersJson)
        .takeIf { it.isNotEmpty() }
        ?.let { configuration.filters = it }
    }

    (json["customStrings"] as? Map<*, *>)?.asStringMapOfType<String>()?.let { customStrings ->
      customStrings["cardListTitle"]?.let { configuration.cardListTitle = it }
      customStrings["cardSnoozeTitle"]?.let { configuration.cardSnoozeTitle = it }
      customStrings["cardDismissTitle"]?.let { configuration.cardDismissTitle = it }
      customStrings["allCardsCompleted"]?.let { configuration.allCardsCompleted = it }
      customStrings["votingUseful"]?.let { configuration.votingUsefulTitle = it }
      customStrings["votingNotUseful"]?.let { configuration.votingNotUsefulTitle = it }
      customStrings["votingFeedbackTitle"]?.let { configuration.votingFeedbackTitle = it }
      customStrings["votingFeedbackValidationMessage"]?.let {
        configuration.votingFeedbackValidationMessage = it
      }
      customStrings["noInternetConnectionMessage"]?.let { configuration.noInternetMessage = it }
      customStrings["tryAgainTitle"]?.let { configuration.tryAgainButtonTitle = it }
      customStrings["toastCardDismissedMessage"]?.let {
        configuration.toastCardDismissMessage = it
      }
      customStrings["toastCardCompletedMessage"]?.let {
        configuration.toastCardCompletedMessage = it
      }
      customStrings["toastCardSnoozeMessage"]?.let { configuration.toastCardSnoozeMessage = it }
      customStrings["toastCardFeedbackMessage"]?.let {
        configuration.toastCardFeedbackMessage = it
      }
      customStrings["thumbnailImageActionLinkTitle"]?.let {
        configuration.thumbnailImageActionLinkText = it
      }
      customStrings["thumbnailVideoActionLinkTitle"]?.let {
        configuration.thumbnailVideoActionLinkText = it
      }
    }

    return configuration
  }

  private fun colorFrom(value: Any?): Color? =
    (value as? Number)?.let { Color(it.toLong().toInt()) }
}
