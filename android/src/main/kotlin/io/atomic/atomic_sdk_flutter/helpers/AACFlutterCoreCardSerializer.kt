package io.atomic.atomic_sdk_flutter.helpers

import io.atomic.aaccore.model.publicApi.CardActionTypeOverflow
import io.atomic.aaccore.model.publicApi.CardInstance
import io.atomic.aaccore.model.publicApi.CardOverFlowMenuOption
import io.atomic.aaccore.model.publicApi.Component
import io.atomic.aaccore.model.publicApi.TextContainerNode
import io.atomic.atomic_sdk_flutter.AACFlutterLogger
import io.atomic.atomic_sdk_flutter.helpers.AACFlutterCoreCardComponents.TextBlockIconRole
import io.atomic.atomic_sdk_flutter.utils.toLocalWireString
import java.time.Instant

/**
 * Serializes a card the engine reports into the card wire the Dart card model parses.
 *
 * A card reaches the host as its identity, the values of its runtime variables, the flat ordered
 * list of components making up its default view, the same for each of its subviews, the information
 * about the card instance, and the actions the card offers.
 *
 * The Dart model requires several of these to be present and readable, and one card it cannot read
 * costs the host the rest of the feed, so nothing here throws: a part of a card that cannot be read
 * is reported empty and logged, and the card still reaches the host with everything else it has.
 *
 * Stateless, so one card wire can be built from any thread and for any consumer of the feed.
 */
internal object AACFlutterCoreCardSerializer {

  private val logger = AACFlutterLogger()

  /**
   * Returns the wire form of [card].
   *
   * [hostRuntimeVariables] are the values the host resolved for this container's runtime variables,
   * or null when it resolved none. The engine substitutes resolved values into the card's own text
   * before it reports the card, and leaves the card's list of variables at the values it was
   * authored with, so the wire's map of variables reports the host's value for a variable it
   * resolved and the authored value for the rest.
   */
  fun wireCardFrom(
    card: CardInstance,
    hostRuntimeVariables: Map<String, String>?
  ): Map<String, Any?> {
    // The one moment this card is measured from, so everything it reports relative to now agrees.
    val serializedAt = Instant.now()
    val instance = card.instance
    return try {
      mapOf(
        "id" to instance.id,
        "lifecycleId" to instance.lifecycleId,
        "status" to instance.status,
        "runtimeVariables" to wireRuntimeVariablesFrom(card, hostRuntimeVariables),
        "components" to wireComponentsFrom(
          components = topLevelComponentsFrom(card),
          cardId = instance.id,
          serializedAt = serializedAt
        ),
        "subviews" to wireSubviewsFrom(card, serializedAt),
        "metadata" to wireMetadataFrom(card, serializedAt),
        "actions" to wireActionsFrom(card)
      )
    } catch (e: Exception) {
      // The last resort, reached only if reading a card's own fields fails: the card is still
      // reported, so the cards beside it in the feed still reach the host.
      logger.error(e)
      logger.warn("The card ${instance.id} could not be read, so it is reported without content.")
      mapOf(
        "id" to instance.id,
        "lifecycleId" to instance.lifecycleId,
        "status" to instance.status,
        "runtimeVariables" to emptyMap<String, Any?>(),
        "components" to emptyList<Map<String, Any?>>(),
        "subviews" to emptyMap<String, Any?>(),
        "metadata" to mapOf(
          "receivedAt" to serializedAt.toLocalWireString(),
          "priority" to DEFAULT_PRIORITY
        ),
        "actions" to NO_ACTIONS
      )
    }
  }

  private fun wireRuntimeVariablesFrom(
    card: CardInstance,
    hostRuntimeVariables: Map<String, String>?
  ): Map<String, Any?> {
    val runtimeVariables = card.runtimeVariables ?: return emptyMap()
    return try {
      runtimeVariables.associate { runtimeVariable ->
        runtimeVariable.name to
          (hostRuntimeVariables?.get(runtimeVariable.name) ?: runtimeVariable.defaultValue)
      }
    } catch (e: Exception) {
      // The host's own values arrive as the wire typed them, and a value that is not text is not a
      // runtime variable value. Reporting none of them keeps the rest of the card.
      logger.error(e)
      logger.warn(
        "The runtime variables of card ${card.instance.id} could not be read, so none of their " +
          "values are reported."
      )
      emptyMap()
    }
  }

  /**
   * The components of the card's default view, or none when its layout cannot be read.
   *
   * The engine builds the typed components from the card's layout on request, and a layout it does
   * not expect can fail that, which costs this card its content rather than the whole feed.
   */
  private fun topLevelComponentsFrom(card: CardInstance): List<Component> = try {
    card.typedTopLevelComponents()
  } catch (e: Exception) {
    logger.error(e)
    logger.warn(
      "The layout of card ${card.instance.id} could not be read, so it is reported without " +
        "components."
    )
    emptyList()
  }

  /** The components of one subview, on the same terms as [topLevelComponentsFrom]. */
  private fun subviewComponentsFrom(card: CardInstance, subviewId: String): List<Component> = try {
    card.typedSubviewComponents(subviewId) ?: emptyList()
  } catch (e: Exception) {
    logger.error(e)
    logger.warn(
      "The layout of a subview of card ${card.instance.id} could not be read, so the subview is " +
        "reported without components."
    )
    emptyList()
  }

  private fun wireSubviewsFrom(card: CardInstance, serializedAt: Instant): Map<String, Any?> =
    buildMap {
      card.subviews.forEach { (subviewId, subview) ->
        put(
          subviewId,
          mapOf(
            "title" to subview.title,
            "components" to wireComponentsFrom(
              components = subviewComponentsFrom(card, subviewId),
              cardId = card.instance.id,
              serializedAt = serializedAt
            )
          )
        )
      }
    }

  /**
   * Serializes a view's components in the order the engine reports them.
   *
   * A text block is a group of components rather than one of its own, so it is replaced by the
   * components it holds, each carrying the group's click-to-expand behavior. A component that cannot
   * be read is left out, keeping the rest of the view.
   */
  private fun wireComponentsFrom(
    components: List<Component>,
    cardId: String,
    serializedAt: Instant
  ): List<Map<String, Any?>> {
    val wireComponents = mutableListOf<Map<String, Any?>>()
    components.forEach { component ->
      try {
        if (component is Component.TextContainer) {
          wireComponents += wireTextBlockComponentsFrom(
            node = component.textContainerNode,
            serializedAt = serializedAt
          )
        } else {
          AACFlutterCoreCardComponents.wireComponentFrom(component, serializedAt)
            ?.let { wireComponents += it }
        }
      } catch (e: Exception) {
        logger.error(e)
        logger.warn("A component of card $cardId could not be read, so it was omitted.")
      }
    }
    return wireComponents
  }

  /**
   * Expands one text block into the components it holds, in order.
   *
   * A text block holds the paragraphs and list items its text was written as, and the wire carries
   * them as components of the view with the block itself expressed through what they share: their
   * place in it and how many there are, which is what a host needs to expand and collapse the
   * block as one. The identifier a card gives its text blocks is dropped by the engine before it
   * reaches this layer, so the wire names no block and the host reads none on this platform. The
   * description is attached only when the block can be collapsed, matching the platform that
   * carries none for a block that cannot.
   */
  private fun wireTextBlockComponentsFrom(
    node: TextContainerNode,
    serializedAt: Instant
  ): List<Map<String, Any?>> {
    val children = node.children
    val iconOwner = children.firstOrNull(AACFlutterCoreCardComponents::holdsTextBlockIcon)
    return children.mapIndexedNotNull { index, child ->
      val clickToExpand = if (node.clickToExpandEnabled) {
        mapOf(
          "maxDisplayLines" to node.maxDisplayLines,
          "showTextLabel" to node.showTextLabel,
          "hideTextLabel" to node.hideTextLabel,
          "index" to index,
          "totalCount" to children.size
        )
      } else {
        null
      }
      AACFlutterCoreCardComponents.wireComponentFrom(
        component = child,
        serializedAt = serializedAt,
        clickToExpand = clickToExpand,
        iconRole = when {
          iconOwner == null -> TextBlockIconRole.NONE
          child === iconOwner -> TextBlockIconRole.OWN
          else -> TextBlockIconRole.PLACEHOLDER
        }
      )
    }
  }

  private fun wireMetadataFrom(card: CardInstance, serializedAt: Instant): Map<String, Any?> =
    buildMap {
      put("receivedAt", receivedAtFrom(card, serializedAt))
      put("priority", card.metadata.priority ?: DEFAULT_PRIORITY)
      // The host reads these three as dates it may not have, so each travels exactly as the card
      // carries it: one it cannot read costs the one value rather than anything around it.
      card.metadata.lastCardActiveTime?.takeIf { it.isNotBlank() }
        ?.let { put("lastCardActiveTime", it) }
      card.instance.created.takeIf { it.isNotBlank() }?.let { put("createdDate", it) }
      card.metadata.expires?.takeIf { it.isNotBlank() }?.let { put("expiryDate", it) }
      // The engine does not carry the payload metadata.
    }

  /**
   * When the card was received onto the device.
   *
   * This is the one date the host reads as a date it must have, so the closest date the card carries
   * is reported when the card does not say: the time it was created, and failing that the time it was
   * serialized, which is the earliest the device can be sure it held the card.
   */
  private fun receivedAtFrom(card: CardInstance, serializedAt: Instant): String {
    readableDateOrNull(card.metadata.receivedAt)?.let { return it }
    readableDateOrNull(card.instance.created)?.let {
      logger.warn(
        "The card ${card.instance.id} does not say when it was received, so the time it was " +
          "created is reported instead."
      )
      return it
    }
    logger.warn(
      "The card ${card.instance.id} says neither when it was received nor when it was created in a " +
        "form this platform can read, so the current time is reported instead."
    )
    return serializedAt.toLocalWireString()
  }

  /**
   * Returns [value] when it holds a date the host can read, else null.
   *
   * Readability is decided against the host parser's own grammar, mirrored in
   * [HOST_DATE_PATTERN], rather than against this platform's ISO parsers: the two disagree at the
   * edges (this platform accepts a UTC offset stated with seconds, which the host refuses), and
   * this is checked only where the host reads a date as one it must have, so a value it refuses
   * costs the whole feed rather than the one value.
   */
  private fun readableDateOrNull(value: String?): String? {
    val date = value?.takeIf { it.isNotBlank() } ?: return null
    return date.takeIf { HOST_DATE_PATTERN.matches(it) }
  }

  private fun wireActionsFrom(card: CardInstance): Map<String, Any?> {
    val actions = card.actions
    return mapOf(
      "dismiss" to mapOf(
        "overflow" to actions.dismiss.overflow,
        "swipe" to actions.dismiss.swipe
      ),
      "snooze" to mapOf(
        "overflow" to actions.snooze.overflow,
        "swipe" to actions.snooze.swipe
      ),
      "voteUp" to wireVoteActionFrom(actions.voteUp),
      "voteDown" to wireVoteActionFrom(actions.voteDown),
      // What the card's own menu opens as, and whether it can be swiped at all, are decided by the
      // card as a whole rather than by the actions above.
      "overflowMenuStyle" to when (card.cardOverflowMenuOptions()) {
        is CardOverFlowMenuOption.Overflow -> "overflow"
        is CardOverFlowMenuOption.Dismiss -> "dismiss"
        is CardOverFlowMenuOption.None -> "hidden"
      },
      "isSwipeEnabled" to card.isSwipeable()
    )
  }

  private fun wireVoteActionFrom(action: CardActionTypeOverflow): Map<String, Any?> = mapOf(
    "overflow" to action.overflow,
    "feedbackEnabled" to action.feedback,
    "feedbackLabel" to action.feedbackLabel
  )

  /**
   * The date-and-time grammar the host's parser accepts: a signed year of four to six digits, a
   * month and a day, then optionally a time of hours down to fractional seconds, ending in an
   * optional UTC marker or an offset stating hours and optionally minutes. Notably the offset
   * cannot state seconds, and the dashes and colons are each optional where the host makes them so.
   */
  private val HOST_DATE_PATTERN = Regex(
    """[+-]?\d{4,6}-?\d\d-?\d\d(?:[ T]\d\d(?::?\d\d(?::?\d\d(?:[.,]\d+)?)?)?(?: ?[zZ]| ?[-+]\d\d(?::?\d\d)?)?)?"""
  )

  /** The priority a card has when it states none, which is the documented default. */
  private const val DEFAULT_PRIORITY = 5

  /**
   * The actions of a card whose own action flags could not be read. Nothing is offered, so a card
   * cannot be dismissed, snoozed or voted on through an action it never stated.
   */
  private val NO_ACTIONS: Map<String, Any?> = mapOf(
    "dismiss" to mapOf("overflow" to false, "swipe" to false),
    "snooze" to mapOf("overflow" to false, "swipe" to false),
    "voteUp" to mapOf("overflow" to false, "feedbackEnabled" to false, "feedbackLabel" to null),
    "voteDown" to mapOf("overflow" to false, "feedbackEnabled" to false, "feedbackLabel" to null),
    "overflowMenuStyle" to "hidden",
    "isSwipeEnabled" to false
  )
}
