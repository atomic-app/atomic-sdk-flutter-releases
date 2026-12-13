import 'package:atomic_sdk_flutter/atomic_card_filter.dart';
import 'package:atomic_sdk_flutter/atomic_card_runtime_variable.dart';
import 'package:atomic_sdk_flutter/atomic_session.dart';
import 'package:atomic_sdk_flutter/atomic_stream_container.dart';
import 'package:flutter/widgets.dart';

enum AACTextAppearance { primary, secondary, tertiary }
enum AACHeadlineAppearance { h1, h2, h3 }
enum AACComponentLayoutKind { inline, stacked, external }
enum AACButtonType { primary, secondary }
enum AACCategoryTextRole { main, sub }
enum AACCategoryIconAlignment { top, center }
enum AACIconImageType { svg, raster, auto }
enum AACFileUploadType { staticImage }

/// Parses an enum from its lowercase case name; returns [fallback] if unmatched.
T _enumFromName<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.firstWhere((v) => v.name == name, orElse: () => fallback);

Uri? _uri(Object? s) => (s is String && s.isNotEmpty) ? Uri.tryParse(s) : null;
DateTime? _date(Object? s) => (s is String && s.isNotEmpty) ? DateTime.tryParse(s) : null;
Map<String, dynamic>? _mapOrNull(Object? m) => m == null ? null : (m as Map).cast<String, dynamic>();

@immutable
sealed class AACIconContent {
  const AACIconContent();
  factory AACIconContent.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'image' => AACIconImage(
            url: _uri(j['url'])!,
            imageType: _enumFromName(AACIconImageType.values, j['imageType'], AACIconImageType.auto),
            fallbackFontAwesomeIconName: j['fallbackFontAwesomeIconName'] as String?,
          ),
        'fontAwesome' => AACIconFontAwesome(name: j['name'] as String),
        _ => throw ArgumentError('Unknown icon content kind: ${j['kind']}'),
      };
}

@immutable
class AACIconImage extends AACIconContent {
  const AACIconImage({required this.url, required this.imageType, this.fallbackFontAwesomeIconName});
  final Uri url;
  final AACIconImageType imageType;
  final String? fallbackFontAwesomeIconName;
}

@immutable
class AACIconFontAwesome extends AACIconContent {
  const AACIconFontAwesome({required this.name});
  final String name;
}

@immutable
class AACCustomIcon {
  const AACCustomIcon({required this.content, this.alternativeText});
  factory AACCustomIcon.fromJson(Map<String, dynamic> j) => AACCustomIcon(
        content: AACIconContent.fromJson((j['content'] as Map).cast<String, dynamic>()),
        alternativeText: j['alternativeText'] as String?,
      );
  static AACCustomIcon? tryFromJson(Object? j) =>
      j == null ? null : AACCustomIcon.fromJson((j as Map).cast<String, dynamic>());
  final AACIconContent content;
  final String? alternativeText;

  /// Convenience: the image URL when image-backed, else null.
  Uri? get url => switch (content) { AACIconImage(:final url) => url, AACIconFontAwesome() => null };
  /// Convenience: the FontAwesome name (primary, or image fallback), else null.
  String? get fontAwesomeIconName => switch (content) {
        AACIconImage(:final fallbackFontAwesomeIconName) => fallbackFontAwesomeIconName,
        AACIconFontAwesome(:final name) => name,
      };
}

/// The icon of a text block or of a list item.
///
/// Markdown lists split a text block into several components, such as text blocks and list items.
/// On Android, each paragraph of a text block is also currently a component of its own. Only the
/// first component gets the icon of the text block. Each other component gets
/// [AACTextBlockIconPlaceholder], so that its text aligns with the text of the first component.
@immutable
sealed class AACTextBlockIcon {
  const AACTextBlockIcon();
  factory AACTextBlockIcon.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'custom' => AACTextBlockIconCustom(
            customIcon: AACCustomIcon.fromJson((j['customIcon'] as Map).cast<String, dynamic>()),
          ),
        'placeholder' => const AACTextBlockIconPlaceholder(),
        _ => throw ArgumentError('Unknown text block icon kind: ${j['kind']}'),
      };
  static AACTextBlockIcon? tryFromJson(Object? j) =>
      j == null ? null : AACTextBlockIcon.fromJson((j as Map).cast<String, dynamic>());

  /// The icon of the text block, or `null` for a placeholder.
  AACCustomIcon? get customIcon;
}

/// The icon of the text block.
class AACTextBlockIconCustom extends AACTextBlockIcon {
  const AACTextBlockIconCustom({required this.customIcon});
  @override
  final AACCustomIcon customIcon;
}

/// An empty space of the icon size. It shows no icon.
class AACTextBlockIconPlaceholder extends AACTextBlockIcon {
  const AACTextBlockIconPlaceholder();
  @override
  AACCustomIcon? get customIcon => null;
}

@immutable
class AACClickToExpand {
  const AACClickToExpand({
    required this.maxDisplayLines, required this.showTextLabel, required this.hideTextLabel,
    required this.textBlockId, required this.index, required this.totalCount,
  });
  factory AACClickToExpand.fromJson(Map<String, dynamic> j) => AACClickToExpand(
        maxDisplayLines: j['maxDisplayLines'] as int,
        showTextLabel: j['showTextLabel'] as String,
        hideTextLabel: j['hideTextLabel'] as String,
        textBlockId: j['textBlockId'] as String?,
        index: j['index'] as int,
        totalCount: j['totalCount'] as int,
      );
  static AACClickToExpand? tryFromJson(Object? j) =>
      j == null ? null : AACClickToExpand.fromJson((j as Map).cast<String, dynamic>());
  final int maxDisplayLines;
  final int index;
  final int totalCount;
  final String showTextLabel;
  final String hideTextLabel;

  /// The identity of the text block these components were expanded from; components sharing it
  /// expand and collapse together. `null` when the platform does not report it. (iOS only.)
  final String? textBlockId;
  bool get isLastInGroup => index == totalCount - 1;
}

@immutable
sealed class AACCategoryIconDisplay {
  const AACCategoryIconDisplay();
  factory AACCategoryIconDisplay.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'matchHeaderHeight' => const AACCategoryIconDisplayMatchHeaderHeight(),
        'matchTextBlockHeight' => const AACCategoryIconDisplayMatchTextBlockHeight(),
        'fixedSize' => AACCategoryIconDisplayFixedSize(
            alignment: _enumFromName(AACCategoryIconAlignment.values, j['alignment'], AACCategoryIconAlignment.center),
            iconDimensionHeight: (j['iconDimensionHeight'] as num).toDouble(),
          ),
        _ => const AACCategoryIconDisplayMatchHeaderHeight(),
      };
}
class AACCategoryIconDisplayMatchHeaderHeight extends AACCategoryIconDisplay { const AACCategoryIconDisplayMatchHeaderHeight(); }
class AACCategoryIconDisplayMatchTextBlockHeight extends AACCategoryIconDisplay { const AACCategoryIconDisplayMatchTextBlockHeight(); }
class AACCategoryIconDisplayFixedSize extends AACCategoryIconDisplay {
  const AACCategoryIconDisplayFixedSize({required this.alignment, required this.iconDimensionHeight});
  final AACCategoryIconAlignment alignment;
  final double iconDimensionHeight;
}

@immutable
sealed class AACListItemStyle {
  const AACListItemStyle();
  factory AACListItemStyle.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'ordered' => AACListItemStyleOrdered(
            sequenceNumber: j['sequenceNumber'] as int,
            indentIndicator: j['indentIndicator'] as String,
          ),
        _ => const AACListItemStyleUnordered(),
      };
}
class AACListItemStyleOrdered extends AACListItemStyle {
  const AACListItemStyleOrdered({required this.sequenceNumber, required this.indentIndicator});
  final int sequenceNumber; final String indentIndicator;
}
class AACListItemStyleUnordered extends AACListItemStyle { const AACListItemStyleUnordered(); }

@immutable
sealed class AACMediaLayout {
  const AACMediaLayout();
  factory AACMediaLayout.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'banner' => const AACMediaLayoutBanner(),
        'text' => AACMediaLayoutText(label: j['label'] as String?),
        'thumbnail' => AACMediaLayoutThumbnail(label: j['label'] as String?, description: j['description'] as String?),
        _ => const AACMediaLayoutInline(),
      };
}
class AACMediaLayoutInline extends AACMediaLayout { const AACMediaLayoutInline(); }
class AACMediaLayoutBanner extends AACMediaLayout { const AACMediaLayoutBanner(); }
class AACMediaLayoutText extends AACMediaLayout { const AACMediaLayoutText({this.label}); final String? label; }
class AACMediaLayoutThumbnail extends AACMediaLayout {
  const AACMediaLayoutThumbnail({this.label, this.description}); final String? label; final String? description;
}

@immutable
sealed class AACImageAction {
  const AACImageAction();
  factory AACImageAction.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'openSourceImage' => AACImageActionOpenSourceImage(url: _uri(j['url'])),
        'toLink' => AACImageActionToLink(url: _uri(j['url'])),
        'passPayload' => AACImageActionPassPayload(payload: _mapOrNull(j['payload'])),
        'toSubview' => AACImageActionToSubview(subviewId: j['subviewId'] as String?),
        _ => const AACImageActionDoNothing(),
      };
}
class AACImageActionDoNothing extends AACImageAction { const AACImageActionDoNothing(); }
class AACImageActionOpenSourceImage extends AACImageAction { const AACImageActionOpenSourceImage({this.url}); final Uri? url; }
class AACImageActionToLink extends AACImageAction { const AACImageActionToLink({this.url}); final Uri? url; }
class AACImageActionPassPayload extends AACImageAction { const AACImageActionPassPayload({this.payload}); final Map<String, dynamic>? payload; }
class AACImageActionToSubview extends AACImageAction { const AACImageActionToSubview({this.subviewId}); final String? subviewId; }

@immutable
sealed class AACMediaKind {
  const AACMediaKind();
  factory AACMediaKind.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'video' => AACMediaKindVideo(url: _uri(j['url'])),
        'image' => AACMediaKindImage(
            action: j['action'] == null
                ? const AACImageActionDoNothing()
                : AACImageAction.fromJson((j['action'] as Map).cast<String, dynamic>()),
          ),
        _ => const AACMediaKindImage(action: AACImageActionDoNothing()),
      };
}
class AACMediaKindImage extends AACMediaKind { const AACMediaKindImage({required this.action}); final AACImageAction action; }
class AACMediaKindVideo extends AACMediaKind { const AACMediaKindVideo({this.url}); final Uri? url; }

@immutable
sealed class AACSubmitPostAction {
  const AACSubmitPostAction();
  factory AACSubmitPostAction.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'url' => AACSubmitPostActionUrl(url: _uri(j['url'])!),
        _ => AACSubmitPostActionPayload(payload: _mapOrNull(j['payload'])),
      };
}
class AACSubmitPostActionPayload extends AACSubmitPostAction { const AACSubmitPostActionPayload({this.payload}); final Map<String, dynamic>? payload; }
class AACSubmitPostActionUrl extends AACSubmitPostAction { const AACSubmitPostActionUrl({required this.url}); final Uri url; }

@immutable
sealed class AACButtonAction {
  const AACButtonAction();
  factory AACButtonAction.fromJson(Map<String, dynamic> j) => switch (j['kind']) {
        'toLink' => AACButtonActionToLink(url: _uri(j['url'])!),
        'passPayload' => AACButtonActionPassPayload(payload: _mapOrNull(j['payload']) ?? const {}),
        'toSubview' => AACButtonActionToSubview(subviewId: j['subviewId'] as String),
        'submit' => AACButtonActionSubmit(
            buttonName: j['buttonName'] as String,
            serverPayload: _mapOrNull(j['serverPayload']),
            postAction: j['postAction'] == null ? null : AACSubmitPostAction.fromJson((j['postAction'] as Map).cast<String, dynamic>()),
          ),
        'snooze' => AACButtonActionSnooze(snoozeDate: _date(j['snoozeDate'])),
        'dismiss' => const AACButtonActionDismiss(),
        'voteUp' => const AACButtonActionVoteUp(),
        'voteDown' => const AACButtonActionVoteDown(),
        _ => const AACButtonActionDoNothing(),
      };
}
class AACButtonActionDoNothing extends AACButtonAction { const AACButtonActionDoNothing(); }
class AACButtonActionToLink extends AACButtonAction { const AACButtonActionToLink({required this.url}); final Uri url; }
class AACButtonActionPassPayload extends AACButtonAction { const AACButtonActionPassPayload({required this.payload}); final Map<String, dynamic> payload; }
class AACButtonActionToSubview extends AACButtonAction { const AACButtonActionToSubview({required this.subviewId}); final String subviewId; }
class AACButtonActionSubmit extends AACButtonAction {
  const AACButtonActionSubmit({required this.buttonName, this.serverPayload, this.postAction});
  final String buttonName; final Map<String, dynamic>? serverPayload; final AACSubmitPostAction? postAction;
}
class AACButtonActionSnooze extends AACButtonAction {
  const AACButtonActionSnooze({this.snoozeDate});

  /// When the snoozed card returns. `null` when the length of the snooze cannot be read.
  final DateTime? snoozeDate;
}
class AACButtonActionDismiss extends AACButtonAction { const AACButtonActionDismiss(); }
class AACButtonActionVoteUp extends AACButtonAction { const AACButtonActionVoteUp(); }
class AACButtonActionVoteDown extends AACButtonAction { const AACButtonActionVoteDown(); }

@immutable
class AACCategoryTextItem {
  const AACCategoryTextItem({required this.role, required this.text});
  factory AACCategoryTextItem.fromJson(Map<String, dynamic> j) => AACCategoryTextItem(
        role: _enumFromName(AACCategoryTextRole.values, j['role'], AACCategoryTextRole.main),
        text: j['text'] as String,
      );
  final AACCategoryTextRole role; final String text;
}

@immutable
class AACDropdownItem {
  const AACDropdownItem({required this.title, required this.value});
  factory AACDropdownItem.fromJson(Map<String, dynamic> j) => AACDropdownItem(title: j['title'] as String, value: j['value'] as String);
  final String title;
  final String value;
}

@immutable
class AACCheckboxItem {
  const AACCheckboxItem({required this.id, required this.label, required this.index, required this.totalItemCount});
  factory AACCheckboxItem.fromJson(Map<String, dynamic> j) => AACCheckboxItem(
        id: j['id'] as String,
        label: j['label'] as String,
        index: j['index'] as int,
        totalItemCount: j['totalItemCount'] as int,
      );
  final String id;
  final String label;
  final int index;
  final int totalItemCount;
}

@immutable
class AACButton {
  const AACButton({required this.text, required this.type, required this.action, this.icon});
  factory AACButton.fromJson(Map<String, dynamic> j) => AACButton(
        text: j['text'] as String,
        icon: AACCustomIcon.tryFromJson(j['icon']),
        type: _enumFromName(AACButtonType.values, j['type'], AACButtonType.primary),
        action: AACButtonAction.fromJson((j['action'] as Map).cast<String, dynamic>()),
      );
  final String text; final AACCustomIcon? icon; final AACButtonType type; final AACButtonAction action;
}

/// A single typed component of a card's layout, as authored in the Atomic
/// Workbench card editor. Cards expose a flat, ordered component list; switch
/// over the sealed subclasses to render each kind.
@immutable
sealed class AACCardComponent {
  const AACCardComponent();

  static AACCardComponent fromJson(Map<String, dynamic> j) {
    late final icon = AACCustomIcon.tryFromJson(j['icon']);
    return switch (j['type']) {
      'textBlock' => AACTextBlock(
          text: j['text'] as String,
          icon: AACTextBlockIcon.tryFromJson(j['icon']),
          appearance: _enumFromName(AACTextAppearance.values, j['appearance'], AACTextAppearance.primary),
          clickToExpand: AACClickToExpand.tryFromJson(j['clickToExpand']),
        ),
      'headline' => AACHeadline(
          text: j['text'] as String,
          icon: icon,
          appearance: _enumFromName(AACHeadlineAppearance.values, j['appearance'], AACHeadlineAppearance.h1),
        ),
      'category' => AACCategory(
          textItems: [
            for (final t in (j['textItems'] as List))
              AACCategoryTextItem.fromJson((t as Map).cast<String, dynamic>()),
          ],
          icon: icon,
          iconDisplay: AACCategoryIconDisplay.fromJson((j['iconDisplay'] as Map).cast<String, dynamic>()),
        ),
      'listItem' => AACListItem(
          text: j['text'] as String,
          icon: AACTextBlockIcon.tryFromJson(j['icon']),
          style: AACListItemStyle.fromJson((j['style'] as Map).cast<String, dynamic>()),
          isFirstItem: j['isFirstItem'] as bool,
          isLastItem: j['isLastItem'] as bool,
          appearance: _enumFromName(AACTextAppearance.values, j['appearance'], AACTextAppearance.primary),
          clickToExpand: AACClickToExpand.tryFromJson(j['clickToExpand']),
          iconOwnerIsList: j['iconOwnerIsList'] as bool,
        ),
      'media' => AACMedia(
          layout: AACMediaLayout.fromJson((j['layout'] as Map).cast<String, dynamic>()),
          kind: AACMediaKind.fromJson((j['kind'] as Map).cast<String, dynamic>()),
          thumbnailUrl: _uri(j['thumbnailUrl']),
          alternateText: j['alternateText'] as String?,
          thumbnailAlternateText: j['thumbnailAlternateText'] as String?,
          displayHeight: (j['displayHeight'] as num?)?.toDouble(),
        ),
      'buttonContainer' => AACButtonContainer(
          buttons: [
            for (final b in (j['buttons'] as List)) AACButton.fromJson((b as Map).cast<String, dynamic>()),
          ],
        ),
      'textInput' => AACTextInput(
          editorName: j['editorName'] as String,
          label: j['label'] as String?,
          placeholder: j['placeholder'] as String?,
          defaultValue: j['defaultValue'] as String?,
          numberOfLines: j['numberOfLines'] as int,
          format: _enumFromName(AACComponentLayoutKind.values, j['format'], AACComponentLayoutKind.inline),
          icon: icon,
        ),
      'numberInput' => AACNumberInput(
          editorName: j['editorName'] as String,
          label: j['label'] as String?,
          placeholder: j['placeholder'] as String?,
          defaultValue: j['defaultValue'] as String?,
          numberOfLines: j['numberOfLines'] as int,
          format: _enumFromName(AACComponentLayoutKind.values, j['format'], AACComponentLayoutKind.inline),
          icon: icon,
        ),
      'switch' => AACSwitch(
          editorName: j['editorName'] as String,
          label: j['label'] as String,
          defaultValue: j['defaultValue'] as bool?,
          icon: icon,
        ),
      'stepper' => AACStepper(
          editorName: j['editorName'] as String,
          label: j['label'] as String,
          defaultValue: (j['defaultValue'] as num?)?.toDouble(),
          minimumValue: (j['minimumValue'] as num).toDouble(),
          maximumValue: (j['maximumValue'] as num).toDouble(),
          stepValue: (j['stepValue'] as num).toDouble(),
          icon: icon,
        ),
      'checkboxGroup' => AACCheckboxGroup(
          editorName: j['editorName'] as String,
          defaultValue: (j['defaultValue'] as Map?)?.cast<String, bool>(),
          items: [
            for (final i in (j['items'] as List)) AACCheckboxItem.fromJson((i as Map).cast<String, dynamic>()),
          ],
        ),
      'dropdown' => AACDropdown(
          editorName: j['editorName'] as String,
          label: j['label'] as String,
          placeholder: j['placeholder'] as String?,
          defaultValue: j['defaultValue'] == null
              ? null
              : AACDropdownItem.fromJson((j['defaultValue'] as Map).cast<String, dynamic>()),
          items: [
            for (final i in (j['items'] as List)) AACDropdownItem.fromJson((i as Map).cast<String, dynamic>()),
          ],
          format: _enumFromName(AACComponentLayoutKind.values, j['format'], AACComponentLayoutKind.inline),
          icon: icon,
        ),
      'datePicker' => AACDatePicker(
          editorName: j['editorName'] as String,
          label: j['label'] as String,
          placeholder: j['placeholder'] as String?,
          defaultValue: _date(j['defaultValue']),
          minimumDate: _date(j['minimumDate']),
          maximumDate: _date(j['maximumDate']),
          format: _enumFromName(AACComponentLayoutKind.values, j['format'], AACComponentLayoutKind.inline),
          icon: icon,
        ),
      'fileUpload' => AACFileUpload(
          editorName: j['editorName'] as String,
          bucketId: j['bucketId'] as String,
          allowedTypes: {
            for (final t in (j['allowedTypes'] as List))
              _enumFromName(AACFileUploadType.values, t, AACFileUploadType.staticImage),
          },
          displayThumbnailPlaceholder: j['displayThumbnailPlaceholder'] as bool,
          format: _enumFromName(AACComponentLayoutKind.values, j['format'], AACComponentLayoutKind.inline),
        ),
      _ => throw ArgumentError('Unknown component type: ${j['type']}'),
    };
  }
}

@immutable
class AACTextBlock extends AACCardComponent {
  const AACTextBlock({required this.text, required this.appearance, this.icon, this.clickToExpand});

  /// The text to render. On iOS this may carry markdown syntax as authored in the Atomic
  /// Workbench; on Android it is plain text with the formatting, including link destinations,
  /// removed. This applies to every text-bearing component in the card model.
  final String text;
  final AACTextBlockIcon? icon;
  final AACTextAppearance appearance;
  final AACClickToExpand? clickToExpand;
}

@immutable
class AACHeadline extends AACCardComponent {
  const AACHeadline({required this.text, required this.appearance, this.icon});
  final String text;
  final AACCustomIcon? icon;
  final AACHeadlineAppearance appearance;
}

@immutable
class AACCategory extends AACCardComponent {
  const AACCategory({required this.textItems, required this.iconDisplay, this.icon});
  final List<AACCategoryTextItem> textItems;
  final AACCustomIcon? icon;
  final AACCategoryIconDisplay iconDisplay;
}

@immutable
class AACListItem extends AACCardComponent {
  const AACListItem({
    required this.text,
    required this.style,
    required this.isFirstItem,
    required this.isLastItem,
    required this.appearance,
    required this.iconOwnerIsList,
    this.icon,
    this.clickToExpand,
  });
  final String text;
  final AACTextBlockIcon? icon;
  final AACListItemStyle style;
  final bool isFirstItem;
  final bool isLastItem;
  final AACTextAppearance appearance;
  final AACClickToExpand? clickToExpand;
  final bool iconOwnerIsList;
}

@immutable
class AACMedia extends AACCardComponent {
  const AACMedia({required this.layout, required this.kind, this.thumbnailUrl, this.alternateText, this.thumbnailAlternateText, this.displayHeight});
  final AACMediaLayout layout; final AACMediaKind kind; final Uri? thumbnailUrl;
  final String? alternateText; final String? thumbnailAlternateText; final double? displayHeight;
}

@immutable
class AACButtonContainer extends AACCardComponent {
  const AACButtonContainer({required this.buttons});
  final List<AACButton> buttons;
}

@immutable
class AACTextInput extends AACCardComponent {
  const AACTextInput({
    required this.editorName,
    required this.numberOfLines,
    required this.format,
    this.label,
    this.placeholder,
    this.defaultValue,
    this.icon,
  });
  final String editorName;
  final String? label;
  final String? placeholder;
  final String? defaultValue;
  final int numberOfLines;
  final AACComponentLayoutKind format;
  final AACCustomIcon? icon;
}

@immutable
class AACNumberInput extends AACCardComponent {
  const AACNumberInput({
    required this.editorName,
    required this.numberOfLines,
    required this.format,
    this.label,
    this.placeholder,
    this.defaultValue,
    this.icon,
  });
  final String editorName;
  final String? label;
  final String? placeholder;
  final String? defaultValue;
  final int numberOfLines;
  final AACComponentLayoutKind format;
  final AACCustomIcon? icon;
}

@immutable
class AACSwitch extends AACCardComponent {
  const AACSwitch({required this.editorName, required this.label, this.defaultValue, this.icon});
  final String editorName;
  final String label;
  final bool? defaultValue;
  final AACCustomIcon? icon;
}

@immutable
class AACStepper extends AACCardComponent {
  const AACStepper({
    required this.editorName,
    required this.label,
    required this.minimumValue,
    required this.maximumValue,
    required this.stepValue,
    this.defaultValue,
    this.icon,
  });
  final String editorName;
  final String label;
  final double? defaultValue;
  final double minimumValue;
  final double maximumValue;
  final double stepValue;
  final AACCustomIcon? icon;
}

@immutable
class AACCheckboxGroup extends AACCardComponent {
  const AACCheckboxGroup({required this.editorName, required this.items, this.defaultValue});
  final String editorName;
  final Map<String, bool>? defaultValue;
  final List<AACCheckboxItem> items;
}

@immutable
class AACDropdown extends AACCardComponent {
  const AACDropdown({
    required this.editorName,
    required this.label,
    required this.items,
    required this.format,
    this.placeholder,
    this.defaultValue,
    this.icon,
  });
  final String editorName;
  final String label;
  final String? placeholder;
  final AACDropdownItem? defaultValue;
  final List<AACDropdownItem> items;
  final AACComponentLayoutKind format;
  final AACCustomIcon? icon;
}

@immutable
class AACDatePicker extends AACCardComponent {
  const AACDatePicker({
    required this.editorName,
    required this.label,
    required this.format,
    this.placeholder,
    this.defaultValue,
    this.minimumDate,
    this.maximumDate,
    this.icon,
  });
  final String editorName;
  final String label;
  final String? placeholder;
  final DateTime? defaultValue;
  final DateTime? minimumDate;
  final DateTime? maximumDate;
  final AACComponentLayoutKind format;
  final AACCustomIcon? icon;
}

@immutable
class AACFileUpload extends AACCardComponent {
  const AACFileUpload({
    required this.editorName,
    required this.bucketId,
    required this.allowedTypes,
    required this.displayThumbnailPlaceholder,
    required this.format,
  });
  final String editorName;
  final String bucketId;
  final Set<AACFileUploadType> allowedTypes;
  final bool displayThumbnailPlaceholder;
  final AACComponentLayoutKind format;
}

/// Supports configuration of stream container behaviors.
class AACStreamContainerObserverConfiguration {
  AACStreamContainerObserverConfiguration({
    this.runtimeVariables,
    this.filters,
    bool runtimeVariableAnalytics = false,
    int? runtimeVariableResolutionTimeout,
    int? pollingInterval,
  }) {
    this.runtimeVariableAnalytics = runtimeVariableAnalytics;
    if (runtimeVariableResolutionTimeout != null) {
      this.runtimeVariableResolutionTimeout = runtimeVariableResolutionTimeout;
    }
    if (pollingInterval != null) {
      this.pollingInterval = pollingInterval;
    }
  }
  final AACStreamContainerConfiguration _streamConfig =
      AACStreamContainerConfiguration();

  /// Optional runtime variables that resolves for the cards.
  final Map<String, String>? runtimeVariables;

  /// Optional filters applied when fetching cards of the stream container, or `null` to observe without filters.
  /// Filters are obtained from static methods on [AACCardFilter].
  final List<AACCardFilter>? filters;

  ///  Whether the `runtime-vars-updated` analytics event, which includes resolved values of each
  ///  runtime variable, should be sent when runtime variables are resolved.
  ///  Defaults to `false`. When setting this flag to `true`, ensure that the resolved values of your runtime variables
  ///  do not include any sensitive information that should not appear in analytics.
  bool get runtimeVariableAnalytics =>
      _streamConfig.features.runtimeVariableAnalytics;
  set runtimeVariableAnalytics(bool value) =>
      _streamConfig.features.runtimeVariableAnalytics = value;

  ///  The maximum amount of time allocated when resolving variables in the delegate
  ///  If the tasks inside of the delegate method take longer than this timeout, or the completionHandler is
  ///  not called in this time, default values will be used for all runtime variables.
  ///  Defaults to 5 seconds, and cannot be negative.
  int get runtimeVariableResolutionTimeout =>
      _streamConfig.runtimeVariableResolutionTimeout;
  set runtimeVariableResolutionTimeout(int value) =>
      _streamConfig.runtimeVariableResolutionTimeout = value;

  ///  The frequency at which updates are checked when WebSockets service is not available.
  ///  Defaults to 15 seconds if unspecified.
  ///  Must be at least 1 second. If less than 1 second is specified, it defaults to 1 second.
  int get pollingInterval => _streamConfig.pollingInterval;
  set pollingInterval(int value) => _streamConfig.pollingInterval = value;

  Map<String, dynamic> toJson() {
    return {
      "runtimeVariables": runtimeVariables,
      "filters": filters == null ? null : AACCardFilter.toJsonList(filters!),
      "runtimeVariableAnalytics": runtimeVariableAnalytics,
      "runtimeVariableResolutionTimeout": runtimeVariableResolutionTimeout,
      "pollingInterval": pollingInterval,
    };
  }
}

/// Represents an individual card displayed to the end user.
@immutable
class AACCard {
  const AACCard({
    required this.id,
    required this.lifecycleId,
    required this.status,
    required this.runtimeVariables,
    required this.components,
    required this.subviews,
    required this.metadata,
    required this.actions,
  });

  factory AACCard.fromJson(Map<String, dynamic> j) {
    final runtimeVariables = <AACCardRuntimeVariable>[];
    (j['runtimeVariables'] as Map).cast<String, dynamic>().forEach((name, value) {
      runtimeVariables.add(
        AACCardRuntimeVariable.fromJson(<String, dynamic>{'name': name, 'defaultValue': value}),
      );
    });
    final subviews = <String, AACCardSubview>{};
    (j['subviews'] as Map).cast<String, dynamic>().forEach((key, sv) {
      subviews[key] = AACCardSubview._fromJson((sv as Map).cast<String, dynamic>());
    });
    return AACCard(
      id: j['id'] as String,
      lifecycleId: j['lifecycleId'] as String,
      status: j['status'] as String,
      runtimeVariables: runtimeVariables,
      components: [
        for (final c in (j['components'] as List)) AACCardComponent.fromJson((c as Map).cast<String, dynamic>()),
      ],
      subviews: subviews,
      metadata: AACCardMetadata._fromJson((j['metadata'] as Map).cast<String, dynamic>()),
      actions: AACCardActions._fromJson((j['actions'] as Map).cast<String, dynamic>()),
    );
  }

  /// The card's instance id.
  final String id;

  /// The lifecycle ID sent with the event that created this card.
  final String lifecycleId;

  /// The card's current status.
  final String status;

  /// All runtime variables in use by this card, with resolved values applied.
  final List<AACCardRuntimeVariable> runtimeVariables;

  /// The flat, ordered list of components that make up this card's default view.
  final List<AACCardComponent> components;

  /// The subviews inside this [AACCard]. The `key` is the subview id.
  final Map<String, AACCardSubview> subviews;

  /// Additional information relating to the card instance.
  final AACCardMetadata metadata;

  /// An object encapsulating the action flags of a particular card, including
  /// the flags indicating the displaying of dismissing, snoozing and voting menus.
  final AACCardActions actions;
}

/// A card's subview: a titled, flat list of components shown when the user
/// navigates to it (for example, via a button's `toSubview` action).
@immutable
class AACCardSubview {
  const AACCardSubview({required this.title, required this.components});

  factory AACCardSubview._fromJson(Map<String, dynamic> j) => AACCardSubview(
        title: j['title'] as String,
        components: [
          for (final c in (j['components'] as List)) AACCardComponent.fromJson((c as Map).cast<String, dynamic>()),
        ],
      );

  /// The subview's display title.
  final String title;

  /// The flat, ordered list of components that make up this subview.
  final List<AACCardComponent> components;
}

/// Additional information relating to a card instance.
@immutable
class AACCardMetadata {
  const AACCardMetadata({
    required this.receivedAt,
    required this.priority,
    this.lastCardActiveTime,
    this.createdDate,
    this.expiryDate,
    this.payloadMetadata,
  });

  factory AACCardMetadata._fromJson(Map<String, dynamic> j) => AACCardMetadata(
        receivedAt: DateTime.parse(j['receivedAt'] as String),
        priority: j['priority'] as int,
        lastCardActiveTime: _date(j['lastCardActiveTime']),
        createdDate: _date(j['createdDate']),
        expiryDate: _date(j['expiryDate']),
        payloadMetadata: _mapOrNull(j['payloadMetadata']),
      );

  /// When this card was received onto the device.
  final DateTime receivedAt;

  /// The priority of the card, the value of which can be any number from 1 - 10, with 1 being the highest priority,
  /// and 10 being the lowest priority. Cards with higher priority appear higher in the card feed.
  /// For example a card with priority 3 will be ordered above a card with priority 4.
  /// If no priority is supplied, the default priority is 5.
  final int priority;

  /// The last active time of the card, or `null` if the card has not yet been actioned.
  final DateTime? lastCardActiveTime;

  /// When the card was created, or `null` if not supplied.
  final DateTime? createdDate;

  /// When the card expires, or `null` if it does not expire.
  final DateTime? expiryDate;

  /// Arbitrary metadata supplied with the card's payload, or `null` if none was supplied.
  /// Currently `null` on Android.
  final Map<String, dynamic>? payloadMetadata;
}

/// The action flags shared by the dismiss and snooze menus.
@immutable
class AACSwipeableActionProperties {
  const AACSwipeableActionProperties({required this.overflow, required this.swipe});

  /// Whether this action should be displayed in the card's overflow menu.
  final bool overflow;

  /// Whether this action should be triggered by a swipe gesture.
  final bool swipe;
}

/// The action flags for the voteUp and voteDown menus.
@immutable
class AACVoteActionProperties {
  const AACVoteActionProperties({required this.overflow, required this.feedbackEnabled, this.feedbackLabel});

  /// Whether this action should be displayed in the card's overflow menu.
  final bool overflow;

  /// Whether the user should be prompted for feedback text after voting.
  final bool feedbackEnabled;

  /// The label shown alongside the feedback prompt, or `null` if feedback is not enabled.
  final String? feedbackLabel;
}

/// How a card presents the menu affordance that opens its actions.
enum AACOverflowMenuStyle {
  /// The card shows an overflow menu button, opening the list of enabled actions.
  overflow,

  /// The card shows a dismiss button in place of the overflow menu.
  dismiss,

  /// The card shows no menu affordance.
  hidden,
}

/// An object encapsulating the action flags of a particular card, including
/// the flags indicating the displaying of dismissing, snoozing and voting menus.
@immutable
class AACCardActions {
  const AACCardActions({
    required this.dismiss,
    required this.snooze,
    required this.voteUp,
    required this.voteDown,
    this.overflowMenuStyle = AACOverflowMenuStyle.overflow,
    this.isSwipeEnabled = true,
  });

  factory AACCardActions._fromJson(Map<String, dynamic> j) {
    AACSwipeableActionProperties swipeable(Map<String, dynamic> m) => AACSwipeableActionProperties(
          overflow: m['overflow'] as bool,
          swipe: m['swipe'] as bool,
        );
    AACVoteActionProperties vote(Map<String, dynamic> m) => AACVoteActionProperties(
          overflow: m['overflow'] as bool,
          feedbackEnabled: m['feedbackEnabled'] as bool,
          feedbackLabel: m['feedbackLabel'] as String?,
        );
    return AACCardActions(
      dismiss: swipeable((j['dismiss'] as Map).cast<String, dynamic>()),
      snooze: swipeable((j['snooze'] as Map).cast<String, dynamic>()),
      voteUp: vote((j['voteUp'] as Map).cast<String, dynamic>()),
      voteDown: vote((j['voteDown'] as Map).cast<String, dynamic>()),
      // Defaulted rather than required: platforms that do not report these send neither key.
      overflowMenuStyle: _enumFromName(
        AACOverflowMenuStyle.values,
        j['overflowMenuStyle'],
        AACOverflowMenuStyle.overflow,
      ),
      isSwipeEnabled: j['isSwipeEnabled'] as bool? ?? true,
    );
  }

  final AACSwipeableActionProperties dismiss;
  final AACSwipeableActionProperties snooze;
  final AACVoteActionProperties voteUp;
  final AACVoteActionProperties voteDown;

  /// How the card presents the menu affordance that opens its actions.
  final AACOverflowMenuStyle overflowMenuStyle;

  /// Whether the card supports swipe gestures at all. When `false`, the per-action `swipe` flags on
  /// [dismiss] and [snooze] have no effect.
  final bool isSwipeEnabled;
}

@immutable
sealed class AACCardAction {
  /// A custom action payload that is associated with the action.
  dynamic get arg;

  AACCardActionType get type;

  /// An [AACCardAction] for Dismissing a card with [AACSession.executeCardAction].
  /// The [arg] property is not applicable for this type of [AACCardAction], and will always return `null`.
  // ignore: prefer_constructors_over_static_methods
  static AACDismissCardAction dismiss() => AACDismissCardAction();

  /// An [AACCardAction] for Submitting a card with [AACSession.executeCardAction].
  /// The [arg] property contains the submitted values that are associated with a link button.
  // ignore: prefer_constructors_over_static_methods
  static AACSubmitCardAction submit(
    String buttonName,
    Map<String, Object> submittedValues,
  ) =>
      AACSubmitCardAction(
        buttonName: buttonName,
        submittedValues: submittedValues,
      );

  /// An [AACCardAction] for Snoozing a card with [AACSession.executeCardAction].
  /// The [arg] property contains the snooze interval.
  // ignore: prefer_constructors_over_static_methods
  static AACSnoozeCardAction snooze(int snoozeInterval) =>
      AACSnoozeCardAction(snoozeInterval: snoozeInterval);
}

enum AACCardActionType {
  Dismiss,
  Snooze,
  Submit,
}

/// The outcome of a card action requested with [AACSession.executeCardAction].
enum AACCardActionResult {
  /// The action was performed.
  Success,

  /// The action could not be performed.
  /// On Android this is reported for every failed action, including one that
  /// failed because the device could not reach the Atomic Platform.
  DataError,

  /// The action could not be performed because the device could not reach the
  /// Atomic Platform. (iOS only.)
  /// Android does not report this result; a failure of this kind arrives as
  /// [DataError] there.
  NetworkError;

  factory AACCardActionResult.fromString(String resultString) {
    return AACCardActionResult.values
        .firstWhere((element) => element.name == resultString);
  }
}

/// An [AACCardAction] for Dismissing a card with [AACSession.executeCardAction].
/// The [arg] property is not applicable for this type of [AACCardAction], and will always return `null`.
@immutable
class AACDismissCardAction extends AACCardAction {
  AACDismissCardAction();

  @override
  AACCardActionType get type {
    return AACCardActionType.Dismiss;
  }

  /// There is no arg for this type of card action. This will return `null`
  @override
  Object? get arg {
    return null;
  }
}

/// An [AACCardAction] for Submitting a card with [AACSession.executeCardAction].
/// The [arg] property contains the submitted values that are associated with a link button.
@immutable
class AACSubmitCardAction extends AACCardAction {
  AACSubmitCardAction({
    required String buttonName,
    required Map<String, Object> submittedValues,
  }) {
    _buttonName = buttonName;
    _submittedValues = submittedValues;
  }
  late final String _buttonName;
  late final Map<String, dynamic> _submittedValues;

  @override
  AACCardActionType get type {
    return AACCardActionType.Submit;
  }

  /// The submitted values that are associated with the link button.
  @override
  List<dynamic> get arg {
    return [_buttonName, _submittedValues];
  }
}

/// An [AACCardAction] for Snoozing a card with [AACSession.executeCardAction].
/// The [arg] property contains the snooze interval.
@immutable
class AACSnoozeCardAction extends AACCardAction {
  AACSnoozeCardAction({
    required int snoozeInterval,
  }) {
    _snoozeInterval = snoozeInterval;
  }
  late final int _snoozeInterval;

  @override
  AACCardActionType get type {
    return AACCardActionType.Snooze;
  }

  /// The snooze interval that is associated with the link button.
  @override
  int get arg {
    return _snoozeInterval;
  }
}
