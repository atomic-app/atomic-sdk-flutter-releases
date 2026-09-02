import 'package:atomic_sdk_flutter/atomic_stream_container.dart';
import 'package:atomic_sdk_flutter/src/atomic_view.dart';
import 'package:flutter/widgets.dart';

/// Wraps [child] in a modal container for a given stream container, identified by its ID
/// in the Workbench.
///
/// While this widget is in the tree, the first card in the stream container is displayed
/// full-screen over your app whenever the container has cards. The card is displayed and
/// removed by the SDK: it appears as soon as the container has a card, and is removed when
/// the last card is actioned or the user logs out. There is no method to dismiss it, so keep
/// the widget mounted for as long as the modal container should be able to appear. Removing
/// it from the tree stops a new card being displayed.
///
/// [child] renders exactly as it would without this widget; nothing is drawn inline. Mount
/// only one modal container at a time. If a second one is mounted, it stays inactive until
/// the first is removed from the tree. While inactive, it renders [child] alone and does not
/// call [AACView.onViewLoaded], since no platform view is created for it; that callback fires
/// if and when this widget becomes the active one. Ownership goes to whichever anchor mounted
/// first: pushing a new screen on top of one that already owns the platform view does not
/// transfer ownership to the new screen's anchor, because the route underneath stays mounted.
///
/// (iOS and Android only.) On other platforms this widget renders [child] unchanged.
final class AACModalContainerView
    extends AACView<AACModalContainerConfiguration> {
  const AACModalContainerView({
    required super.containerId,
    required super.configuration,
    required this.child,
    super.key,
    super.runtimeVariableDelegate,
    super.actionDelegate,
    super.eventDelegate,
    super.onViewLoaded,
  });

  /// The content the modal container is attached to. It is laid out with the constraints
  /// this widget receives, so wrapping it does not change how it renders.
  final Widget child;
}

/// Specialized configuration object for use with a modal container.
class AACModalContainerConfiguration extends AACStreamContainerConfiguration {
  /// The vertical position of the card within the modal container.
  /// Defaults to [AACModalContainerPosition.center].
  AACModalContainerPosition position = const AACModalContainerPosition.center();

  @override
  Map<String, dynamic> toJson() {
    final jsonValue = super.toJson();
    jsonValue['modalContainerPosition'] = switch (position) {
      AACModalContainerPositionCenter() => <String, dynamic>{'type': 'center'},
      AACModalContainerPositionTop(:final offset) => <String, dynamic>{
          'type': 'top',
          'offset': offset,
        },
      AACModalContainerPositionBottom(:final offset) => <String, dynamic>{
          'type': 'bottom',
          'offset': offset,
        },
    };
    return jsonValue;
  }
}

/// The vertical position of the card within a modal container.
///
/// Offsets are in display points and move the card inward from the chosen edge; an offset of
/// 0 places it flush with the edge, and a negative offset behaves as 0. A card taller than the
/// available height ignores the position and scrolls from the top.
///
/// By default the card is positioned inside the safe area, so an offset of 0 sits below a
/// notch or above a home indicator rather than against the screen edge itself. To position
/// against the screen edge instead, add that edge to
/// [AACStreamContainerConfiguration.ignoresSafeAreaEdges] on the container's configuration;
/// the offset is then measured from the screen edge. (iOS only.)
sealed class AACModalContainerPosition {
  const AACModalContainerPosition();

  /// The card sits at the top of the screen, inset by [offset] display points.
  const factory AACModalContainerPosition.top(double offset) =
      AACModalContainerPositionTop;

  /// The card is centered vertically on screen.
  const factory AACModalContainerPosition.center() =
      AACModalContainerPositionCenter;

  /// The card sits at the bottom of the screen, inset by [offset] display points.
  const factory AACModalContainerPosition.bottom(double offset) =
      AACModalContainerPositionBottom;
}

/// The card sits at the top of the screen, inset by [offset] display points.
final class AACModalContainerPositionTop extends AACModalContainerPosition {
  const AACModalContainerPositionTop(this.offset);

  /// Display points between the top edge and the card. Negative values behave as 0.
  final double offset;
}

/// The card is centered vertically on screen.
final class AACModalContainerPositionCenter extends AACModalContainerPosition {
  const AACModalContainerPositionCenter();
}

/// The card sits at the bottom of the screen, inset by [offset] display points.
final class AACModalContainerPositionBottom extends AACModalContainerPosition {
  const AACModalContainerPositionBottom(this.offset);

  /// Display points between the bottom edge and the card. Negative values behave as 0.
  final double offset;
}
