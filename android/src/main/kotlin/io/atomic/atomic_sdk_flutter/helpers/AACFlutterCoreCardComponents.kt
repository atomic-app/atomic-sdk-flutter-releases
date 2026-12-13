package io.atomic.atomic_sdk_flutter.helpers

import io.atomic.aaccore.model.publicApi.ButtonAction
import io.atomic.aaccore.model.publicApi.ButtonNode
import io.atomic.aaccore.model.publicApi.CategoryIconAlignment
import io.atomic.aaccore.model.publicApi.CategoryIconDisplaySize
import io.atomic.aaccore.model.publicApi.CategoryTextRole
import io.atomic.aaccore.model.publicApi.CheckboxItemNode
import io.atomic.aaccore.model.publicApi.Component
import io.atomic.aaccore.model.publicApi.CustomIcon
import io.atomic.aaccore.model.publicApi.DropdownItem
import io.atomic.aaccore.model.publicApi.HeadlineAppearance
import io.atomic.aaccore.model.publicApi.ImageAction
import io.atomic.aaccore.model.publicApi.InputFormat
import io.atomic.aaccore.model.publicApi.ListItemNode
import io.atomic.aaccore.model.publicApi.ListStyle
import io.atomic.aaccore.model.publicApi.MediaKind
import io.atomic.aaccore.model.publicApi.MediaLayout
import io.atomic.aaccore.model.publicApi.MediaNode
import io.atomic.aaccore.model.publicApi.StepperNode
import io.atomic.aaccore.model.publicApi.SubmitPostActionType
import io.atomic.aaccore.model.publicApi.TextAppearance
import io.atomic.aaccore.model.publicApi.toAnyValue
import io.atomic.atomic_sdk_flutter.AACFlutterLogger
import io.atomic.atomic_sdk_flutter.utils.toLocalWireString
import java.time.Instant
import kotlinx.serialization.json.JsonElement
import kotlin.time.Duration

/**
 * Serializes one component of a card's layout, and the objects a component is built from, into the
 * tagged form the Dart card model parses.
 *
 * A component is tagged by its `type`, and each union inside one by its `kind`. Every value the
 * Dart model requires is always sent; a value it treats as optional is left out when the card does
 * not carry it, since the model reads an absent key and a null one alike.
 *
 * Where the engine's model holds less than the wire describes, the value the platform itself
 * applies is sent, so a card renders the same on both platforms: a stepper is completed from the
 * range the platform has always applied to one that does not state its own.
 *
 * Stateless, so the one card wire can be built from any thread.
 */
internal object AACFlutterCoreCardComponents {

  private val logger = AACFlutterLogger()

  /**
   * Returns the wire form of [component], or null for a component with no form on this wire.
   *
   * [serializedAt] is the moment the card is being serialized, which a button snoozing for a length
   * of time is measured from. [clickToExpand] and [iconRole] are supplied by the text block a
   * component was expanded from, and describe the group it belongs to rather than the component
   * itself, so they reach only the two kinds a text block produces.
   */
  fun wireComponentFrom(
    component: Component,
    serializedAt: Instant,
    clickToExpand: Map<String, Any?>? = null,
    iconRole: TextBlockIconRole = TextBlockIconRole.OWN
  ): Map<String, Any?>? = when (component) {
    is Component.Text -> wireTextBlockFrom(component, clickToExpand, iconRole)
    is Component.ListItem -> wireListItemFrom(component.listItemNode, clickToExpand, iconRole)
    is Component.Headline -> wireHeadlineFrom(component)
    is Component.Category -> wireCategoryFrom(component)
    is Component.Media -> wireMediaFrom(component.mediaNode)
    is Component.ButtonContainer ->
      wireButtonContainerFrom(component.buttonNode.buttons, serializedAt)

    // The engine collects every button of a card into the one container above, so a button of its
    // own does not reach here. It is carried as a container of one rather than lost, so a card whose
    // buttons the engine stops collecting still reports them.
    is Component.Button -> wireButtonContainerFrom(listOf(component.buttonNode), serializedAt)

    is Component.TextEditor -> wireTextInputFrom(component)
    is Component.NumberEditor -> wireNumberInputFrom(component)
    is Component.Switch -> wireSwitchFrom(component)
    is Component.Stepper -> wireStepperFrom(component.stepperNode)
    is Component.CheckboxGroup -> wireCheckboxGroupFrom(component)
    is Component.Dropdown -> wireDropdownFrom(component)
    is Component.DatePicker -> wireDatePickerFrom(component)

    // A text block is a group of components rather than one of its own, and the caller expands it
    // into the components it holds. Reaching here means it was not expanded.
    is Component.TextContainer -> {
      logger.warn("A card's text block was not expanded into its own components, so it was omitted.")
      null
    }
  }

  /** How a component of a text block shows the icon of the block. */
  enum class TextBlockIconRole { OWN, PLACEHOLDER, NONE }

  /** Whether [component] holds the icon of its text block, with something to render. */
  fun holdsTextBlockIcon(component: Component): Boolean {
    val icon = when (component) {
      is Component.Text -> component.icon
      is Component.ListItem -> component.listItemNode.icon
      else -> null
    } ?: return false
    return !icon.isSpacer &&
      (!icon.url.isNullOrBlank() || !icon.fontAwesomeIconName.isNullOrBlank())
  }

  private fun wireTextBlockFrom(
    component: Component.Text,
    clickToExpand: Map<String, Any?>?,
    iconRole: TextBlockIconRole
  ): Map<String, Any?> = buildMap {
    put("type", "textBlock")
    put("text", component.attributedText.text)
    put("appearance", wireTextAppearanceFrom(component.appearance))
    wireTextBlockIconFrom(component.icon, iconRole)?.let { put("icon", it) }
    clickToExpand?.let { put("clickToExpand", it) }
  }

  private fun wireListItemFrom(
    node: ListItemNode,
    clickToExpand: Map<String, Any?>?,
    iconRole: TextBlockIconRole
  ): Map<String, Any?> = buildMap {
    put("type", "listItem")
    put("text", node.attributedText.text)
    put("style", wireListStyleFrom(node.style))
    put("isFirstItem", node.isFirstItem)
    put("isLastItem", node.isLastItem)
    put("appearance", wireTextAppearanceFrom(node.appearance))
    // The engine also flags a text block whose icon has no content, which reports no icon here.
    put("iconOwnerIsList", node.iconOwnerIsList && iconRole != TextBlockIconRole.NONE)
    wireTextBlockIconFrom(node.icon, iconRole)?.let { put("icon", it) }
    clickToExpand?.let { put("clickToExpand", it) }
    // The hint that this item follows another element of the same text block is a spacing detail
    // with no field on this wire.
  }

  private fun wireHeadlineFrom(component: Component.Headline): Map<String, Any?> = buildMap {
    put("type", "headline")
    put("text", component.text)
    put("appearance", wireHeadlineAppearanceFrom(component.appearance))
    wireIconFrom(component.icon)?.let { put("icon", it) }
  }

  /** A card's category line, with only the text items that hold text. */
  private fun wireCategoryFrom(component: Component.Category): Map<String, Any?> = buildMap {
    put("type", "category")
    put(
      "textItems",
      component.textOrder.mapNotNull { role ->
        when (role) {
          is CategoryTextRole.Text -> component.text.takeIf { it.isNotEmpty() }
            ?.let { mapOf("role" to "main", "text" to it) }
          is CategoryTextRole.SubText -> component.subText?.takeIf { it.isNotEmpty() }
            ?.let { mapOf("role" to "sub", "text" to it) }
        }
      }
    )
    put("iconDisplay", wireCategoryIconDisplayFrom(component.iconDisplaySize))
    wireIconFrom(component.icon)?.let { put("icon", it) }
  }

  private fun wireCategoryIconDisplayFrom(size: CategoryIconDisplaySize): Map<String, Any?> =
    when (size) {
      is CategoryIconDisplaySize.MatchHeaderHeight -> mapOf("kind" to "matchHeaderHeight")
      is CategoryIconDisplaySize.MatchTextBlockHeight -> mapOf("kind" to "matchTextBlockHeight")
      is CategoryIconDisplaySize.FixedSize -> mapOf(
        "kind" to "fixedSize",
        "alignment" to when (size.alignment) {
          CategoryIconAlignment.TOP -> "top"
          CategoryIconAlignment.CENTER -> "center"
        },
        "iconDimensionHeight" to size.heightDp.toDouble()
      )
    }

  private fun wireTextAppearanceFrom(appearance: TextAppearance): String = when (appearance) {
    TextAppearance.PRIMARY -> "primary"
    TextAppearance.SECONDARY -> "secondary"
    TextAppearance.TERTIARY -> "tertiary"
  }

  private fun wireHeadlineAppearanceFrom(appearance: HeadlineAppearance): String =
    when (appearance) {
      HeadlineAppearance.H1 -> "h1"
      HeadlineAppearance.H2 -> "h2"
      HeadlineAppearance.H3 -> "h3"
    }

  private fun wireMediaFrom(node: MediaNode): Map<String, Any?> = buildMap {
    put("type", "media")
    put("layout", wireMediaLayoutFrom(node.layout))
    put("kind", wireMediaKindFrom(node.kind))
    node.thumbnailURL?.takeIf { it.isNotBlank() }?.let { put("thumbnailUrl", it) }
    node.alternateText?.let { put("alternateText", it) }
    node.thumbnailAlternateText?.let { put("thumbnailAlternateText", it) }
    node.displayHeight?.let { put("displayHeight", it.toDouble()) }
    // The address of the source media, the original dimensions and the layout's own node id have no
    // field on this wire; the layout carries what a host needs to lay the media out.
  }

  private fun wireButtonContainerFrom(
    buttons: List<ButtonNode>,
    serializedAt: Instant
  ): Map<String, Any?> = mapOf(
    "type" to "buttonContainer",
    "buttons" to buttons.map { wireButtonFrom(it, serializedAt) }
  )

  private fun wireTextInputFrom(component: Component.TextEditor): Map<String, Any?> {
    val node = component.textEditorNode
    return buildMap {
      put("type", "textInput")
      put("editorName", node.editorName)
      put("numberOfLines", node.numberOfLines)
      put("format", wireInputFormatFrom(node.format))
      node.label?.let { put("label", it) }
      node.placeholder?.let { put("placeholder", it) }
      node.defaultValue?.let { put("defaultValue", it) }
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  /**
   * A number input. The engine does not carry how many lines one occupies, so it reports the same
   * value the engine itself applies to a text input that does not state one, and its default value
   * is a number where the wire carries the text of one, written as briefly as it can be without
   * changing the number.
   */
  private fun wireNumberInputFrom(component: Component.NumberEditor): Map<String, Any?> {
    val node = component.numberEditorNode
    return buildMap {
      put("type", "numberInput")
      put("editorName", node.editorName)
      put("numberOfLines", NUMBER_INPUT_LINES)
      put("format", wireInputFormatFrom(node.format))
      node.label?.let { put("label", it) }
      node.placeholder?.let { put("placeholder", it) }
      node.defaultValue?.let { put("defaultValue", wireNumberTextFrom(it)) }
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  private fun wireSwitchFrom(component: Component.Switch): Map<String, Any?> {
    val node = component.switchNode
    return buildMap {
      put("type", "switch")
      put("editorName", node.editorName)
      put("label", node.label)
      node.defaultValue?.let { put("defaultValue", it) }
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  /**
   * A stepper. The engine leaves the range and the step of a stepper unset when the card does not
   * state them, and leaves the value it starts at unset when the card states none or states one the
   * range does not hold, while the wire carries all three of the former and both platforms show a
   * starting value. The values a stepper is completed with are the ones this platform has applied to
   * an under-specified stepper since it first supported one, so it steps identically on both.
   */
  private fun wireStepperFrom(node: StepperNode): Map<String, Any?> {
    val minimumValue = node.minimumValue ?: STEPPER_MINIMUM
    val maximumValue = node.maximumValue ?: STEPPER_MAXIMUM
    // A step of zero would never move the stepper, and a negative one would move it backwards.
    val stepValue = (node.stepValue ?: STEPPER_STEP).takeIf { it > 0 } ?: STEPPER_STEP
    val defaultValue =
      node.defaultValue?.takeIf { it >= minimumValue && it <= maximumValue } ?: minimumValue

    if (node.minimumValue == null || node.maximumValue == null || node.stepValue == null) {
      logger.warn(
        "The stepper '${node.editorName}' does not state its whole range, so the platform's own " +
          "values are used for the rest of it."
      )
    }
    if (node.defaultValue != null && node.defaultValue != defaultValue) {
      logger.warn(
        "The stepper '${node.editorName}' starts at a value its range does not hold, so it starts " +
          "at its minimum instead."
      )
    }

    return buildMap {
      put("type", "stepper")
      put("editorName", node.editorName)
      put("label", node.label)
      put("defaultValue", defaultValue)
      put("minimumValue", minimumValue)
      put("maximumValue", maximumValue)
      put("stepValue", stepValue)
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  private fun wireCheckboxGroupFrom(component: Component.CheckboxGroup): Map<String, Any?> {
    val node = component.checkboxGroupNode
    return mapOf(
      "type" to "checkboxGroup",
      "editorName" to node.editorName,
      "defaultValue" to node.defaultValue,
      "items" to node.items.map { wireCheckboxItemFrom(it) }
    )
  }

  private fun wireCheckboxItemFrom(item: CheckboxItemNode): Map<String, Any?> = mapOf(
    "id" to item.id,
    "label" to item.label.text,
    "index" to item.index,
    "totalItemCount" to item.totalItemCount
  )

  private fun wireDropdownFrom(component: Component.Dropdown): Map<String, Any?> {
    val node = component.dropdownNode
    return buildMap {
      put("type", "dropdown")
      put("editorName", node.editorName)
      put("label", node.label)
      put("placeholder", node.placeholder)
      put("items", node.items.map { wireDropdownItemFrom(it) })
      put("format", wireInputFormatFrom(node.format))
      wireDropdownDefaultFrom(node.defaultValue, node.items)?.let { put("defaultValue", it) }
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  /**
   * The item a dropdown starts on. The engine names it by a single string while the wire carries a
   * whole item, so the string is taken as an item's value, then as an item's title, and failing both
   * is carried as an item of its own so that the value a card was authored with is not lost.
   */
  private fun wireDropdownDefaultFrom(
    defaultValue: String?,
    items: List<DropdownItem>
  ): Map<String, Any?>? {
    val value = defaultValue ?: return null
    val item = items.firstOrNull { it.value == value } ?: items.firstOrNull { it.name == value }
    if (item != null) {
      return wireDropdownItemFrom(item)
    }
    logger.warn("A dropdown starts on a value none of its options carries, so it is used as one.")
    return mapOf("title" to value, "value" to value)
  }

  private fun wireDropdownItemFrom(item: DropdownItem): Map<String, Any?> =
    mapOf("title" to item.name, "value" to item.value)

  private fun wireDatePickerFrom(component: Component.DatePicker): Map<String, Any?> {
    val node = component.datePickerNode
    return buildMap {
      put("type", "datePicker")
      put("editorName", node.editorName)
      put("label", node.label)
      put("placeholder", node.placeholder)
      put("format", wireInputFormatFrom(node.format))
      node.defaultValue?.let { put("defaultValue", it) }
      node.minDate?.let { put("minimumDate", it) }
      node.maxDate?.let { put("maximumDate", it) }
      wireIconFrom(node.icon)?.let { put("icon", it) }
    }
  }

  /** The icon of a component that a text block produces. */
  private fun wireTextBlockIconFrom(
    icon: CustomIcon?,
    iconRole: TextBlockIconRole
  ): Map<String, Any?>? = when (iconRole) {
    TextBlockIconRole.OWN -> icon?.takeUnless { it.isSpacer }?.let { wireIconFrom(it) }
      ?.let { mapOf("kind" to "custom", "customIcon" to it) }
    TextBlockIconRole.PLACEHOLDER -> mapOf("kind" to "placeholder")
    TextBlockIconRole.NONE -> null
  }

  /**
   * An icon rendered beside a component, or null for one with nothing to render.
   *
   * An icon is an image when it carries one, and a FontAwesome icon otherwise, with an image
   * carrying a name reporting that name as what to render if the image cannot be.
   */
  private fun wireIconFrom(icon: CustomIcon?): Map<String, Any?>? {
    if (icon == null) {
      return null
    }
    val url = icon.url?.takeIf { it.isNotBlank() }
    val fontAwesomeIconName = icon.fontAwesomeIconName?.takeIf { it.isNotBlank() }
    val content: Map<String, Any?> = when {
      url != null -> buildMap {
        put("kind", "image")
        put("url", url)
        put("imageType", iconImageTypeFrom(url))
        fontAwesomeIconName?.let { put("fallbackFontAwesomeIconName", it) }
      }

      fontAwesomeIconName != null -> mapOf("kind" to "fontAwesome", "name" to fontAwesomeIconName)

      else -> {
        logger.warn(
          "An icon carrying neither an image nor a FontAwesome icon name was omitted from a card."
        )
        return null
      }
    }
    return buildMap {
      put("content", content)
      icon.alternativeText?.let { put("alternativeText", it) }
    }
  }

  /**
   * Reports which image format [url] is recognized as rendering, from its file extension, which is
   * the same rule the other platform applies. An address whose extension names neither an SVG nor a
   * known raster format is left for the host to read from the image itself.
   */
  private fun iconImageTypeFrom(url: String): String {
    val extension = url
      .substringBefore('?')
      .substringBefore('#')
      .substringAfterLast('/', "")
      .substringAfterLast('.', "")
      .lowercase()
    return when {
      extension == SVG_IMAGE_EXTENSION -> "svg"
      extension in RASTER_IMAGE_EXTENSIONS -> "raster"
      else -> "auto"
    }
  }

  private fun wireListStyleFrom(style: ListStyle): Map<String, Any?> = when (style) {
    is ListStyle.Ordered -> mapOf(
      "kind" to "ordered",
      "sequenceNumber" to style.sequenceNumber,
      "indentIndicator" to style.indentIndicator
    )

    is ListStyle.Unordered -> mapOf("kind" to "unordered")
  }

  private fun wireMediaLayoutFrom(layout: MediaLayout): Map<String, Any?> = when (layout) {
    is MediaLayout.Inline -> mapOf("kind" to "inline")
    is MediaLayout.Banner -> mapOf("kind" to "banner")
    is MediaLayout.Text -> buildMap {
      put("kind", "text")
      layout.label?.let { put("label", it) }
    }

    is MediaLayout.Thumbnail -> buildMap {
      put("kind", "thumbnail")
      layout.label?.let { put("label", it) }
      layout.descriptionLabel?.let { put("description", it) }
    }
  }

  private fun wireMediaKindFrom(kind: MediaKind): Map<String, Any?> = when (kind) {
    is MediaKind.Image -> mapOf("kind" to "image", "action" to wireImageActionFrom(kind.imageAction))
    is MediaKind.Video -> buildMap {
      put("kind", "video")
      kind.url?.takeIf { it.isNotBlank() }?.let { put("url", it) }
    }
  }

  private fun wireImageActionFrom(action: ImageAction): Map<String, Any?> = when (action) {
    is ImageAction.DoNothing -> DO_NOTHING
    is ImageAction.OpenSourceImage -> buildMap {
      put("kind", "openSourceImage")
      action.url?.takeIf { it.isNotBlank() }?.let { put("url", it) }
    }

    is ImageAction.ToLink -> buildMap {
      put("kind", "toLink")
      action.url?.takeIf { it.isNotBlank() }?.let { put("url", it) }
    }

    is ImageAction.PassPayload -> buildMap {
      put("kind", "passPayload")
      wirePayloadFrom(action.payload)?.let { put("payload", it) }
    }

    is ImageAction.ToSubview -> buildMap {
      put("kind", "toSubview")
      action.subviewId?.let { put("subviewId", it) }
    }
  }

  private fun wireButtonFrom(node: ButtonNode, serializedAt: Instant): Map<String, Any?> = buildMap {
    put("text", node.text)
    put("type", wireButtonTypeFrom(node.type))
    put("action", wireButtonActionFrom(node.action, serializedAt))
    wireIconFrom(node.icon)?.let { put("icon", it) }
  }

  private fun wireButtonTypeFrom(type: ButtonNode.Type): String = when (type) {
    is ButtonNode.Type.Primary -> "primary"
    is ButtonNode.Type.Secondary -> "secondary"
  }

  private fun wireButtonActionFrom(
    action: ButtonAction,
    serializedAt: Instant
  ): Map<String, Any?> = when (action) {
    is ButtonAction.DoNothing -> DO_NOTHING

    is ButtonAction.ToLink -> {
      val url = action.url.takeIf { it.isNotBlank() }
      if (url == null) {
        // The host reads the address as an address, so a button without one has to report that it
        // does nothing rather than an address the host cannot read.
        logger.warn("A link button carries no address, so it reports that it does nothing.")
        DO_NOTHING
      } else {
        mapOf("kind" to "toLink", "url" to url)
      }
    }

    is ButtonAction.PassPayload -> mapOf(
      "kind" to "passPayload",
      // A button passing a payload always has one, empty though it may be.
      "payload" to (wirePayloadFrom(action.payload) ?: emptyMap<String, Any?>())
    )

    is ButtonAction.ToSubview -> mapOf("kind" to "toSubview", "subviewId" to action.subviewId)

    is ButtonAction.Submit -> buildMap {
      put("kind", "submit")
      put("buttonName", action.buttonName)
      wirePayloadFrom(action.serverPayload)?.let { put("serverPayload", it) }
      action.postAction
        ?.let { wireSubmitPostActionFrom(it) }
        ?.let { put("postAction", it) }
    }

    is ButtonAction.Snooze -> buildMap {
      put("kind", "snooze")
      wireSnoozeDateFrom(action.periodString, serializedAt)?.let { put("snoozeDate", it) }
    }

    is ButtonAction.Dismiss -> mapOf("kind" to "dismiss")
    is ButtonAction.VoteUp -> mapOf("kind" to "voteUp")
    is ButtonAction.VoteDown -> mapOf("kind" to "voteDown")
  }

  private fun wireSubmitPostActionFrom(action: SubmitPostActionType): Map<String, Any?>? =
    when (action) {
      is SubmitPostActionType.Payload -> buildMap {
        put("kind", "payload")
        wirePayloadFrom(action.sdkPayload)?.let { put("payload", it) }
      }

      is SubmitPostActionType.Url -> {
        val url = action.url.takeIf { it.isNotBlank() }
        if (url == null) {
          // Nothing else can be reported here: the host reads the address as an address, and the
          // other thing a submission can do afterwards is carry a payload this one does not have.
          logger.warn(
            "A submit button opens an address it does not carry, so what it opens is omitted."
          )
          null
        } else {
          mapOf("kind" to "url", "url" to url)
        }
      }
    }

  /**
   * When a card snoozed by a button comes back.
   *
   * The button carries how long it snoozes for while the wire carries the moment the card returns,
   * so the moment is [serializedAt] plus that length, which is how the platform itself turns one
   * into the other. A length that cannot be read leaves the moment out rather than guessing at it.
   */
  private fun wireSnoozeDateFrom(periodString: String?, serializedAt: Instant): String? {
    val duration = periodString?.let { Duration.parseIsoStringOrNull(it) }
    if (duration == null) {
      logger.warn(
        "Cannot read how long a snooze button snoozes a card for, so when the card returns is " +
          "omitted."
      )
      return null
    }
    return serializedAt.plusMillis(duration.inWholeMilliseconds).toLocalWireString()
  }

  private fun wireInputFormatFrom(format: InputFormat): String = when (format) {
    is InputFormat.Inline -> "inline"
    is InputFormat.Stacked -> "stacked"
    is InputFormat.External -> "external"
  }

  /**
   * Writes a number as briefly as it can be without changing it, so that a whole number reads as the
   * card authored it rather than gaining a fractional part the card never stated.
   */
  private fun wireNumberTextFrom(value: Double): String {
    val wholeValue = value.toLong()
    return if (wholeValue.toDouble() == value) wholeValue.toString() else value.toString()
  }

  /**
   * The wire form of a payload a card carries for its host, or null when it carries none.
   *
   * A payload comes from the card's own JSON, so it holds only what JSON can hold, but not always in
   * the form the channel to the host can carry: some of it arrives as the JSON values the engine
   * parsed it into. Those are read through the engine's own conversion, and anything left that the
   * channel cannot carry is reported and left out, since the channel refuses a whole message over
   * one value it does not know.
   */
  private fun wirePayloadFrom(payload: Map<String, Any?>?): Map<String, Any?>? {
    if (payload == null) {
      return null
    }
    return wireMapFrom(payload)
  }

  private fun wireMapFrom(payload: Map<*, *>): Map<String, Any?> = buildMap {
    payload.forEach { (key, value) ->
      val wireValue = wireValueFrom(value)
      if (wireValue === UNSUPPORTED) {
        logger.warn(
          "A card payload entry was omitted: its value is a " +
            "${value?.javaClass?.simpleName} the host cannot be sent."
        )
      } else {
        // A key is written as text, which is how the host reads every key of a payload.
        put(key.toString(), wireValue)
      }
    }
  }

  /**
   * One value of a payload in the form the channel carries, or [UNSUPPORTED] for a value it cannot.
   */
  private fun wireValueFrom(value: Any?): Any? = when (value) {
    null -> null
    is String, is Boolean, is Int, is Long, is Double -> value
    // The engine hands some payloads over as the JSON values it parsed them into, which its own
    // conversion turns into the text, numbers, truths, lists and maps they hold.
    is JsonElement -> wireValueFrom(value.toAnyValue())
    is Float -> value.toDouble()
    is Short -> value.toInt()
    is Byte -> value.toInt()
    is Map<*, *> -> wireMapFrom(value)
    is Iterable<*> -> wireListFrom(value)
    is Array<*> -> wireListFrom(value.asList())
    else -> UNSUPPORTED
  }

  /** A payload's list of values, keeping the values it holds that hold nothing. */
  private fun wireListFrom(values: Iterable<*>): List<Any?> = buildList {
    values.forEach { value ->
      val wireValue = wireValueFrom(value)
      if (wireValue === UNSUPPORTED) {
        logger.warn(
          "A card payload list entry was omitted: it is a " +
            "${value?.javaClass?.simpleName} the host cannot be sent."
        )
      } else {
        add(wireValue)
      }
    }
  }

  /** An action that does nothing, which several kinds of action degrade to. */
  private val DO_NOTHING: Map<String, Any?> = mapOf("kind" to "doNothing")

  /** Stands for a payload value the channel to the host cannot carry. */
  private val UNSUPPORTED = Any()

  /**
   * The image formats an icon address is recognized as rendering, by its file extension. An address
   * ending in neither is reported as read from the image itself, since the extension is all either
   * platform has to go on.
   */
  private const val SVG_IMAGE_EXTENSION = "svg"
  private val RASTER_IMAGE_EXTENSIONS =
    setOf("png", "apng", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff")

  /**
   * The lines a number input occupies. The engine does not carry one for a number input, and this is
   * the value it applies to a text input that states none.
   */
  private const val NUMBER_INPUT_LINES = 0

  /** The range and step a stepper takes when the card it belongs to states none of its own. */
  private const val STEPPER_MINIMUM = 0.0
  private const val STEPPER_MAXIMUM = 100.0
  private const val STEPPER_STEP = 1.0
}
