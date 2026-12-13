import 'dart:async';

import 'package:atomic_sdk_flutter/atomic_card_event.dart';
import 'package:atomic_sdk_flutter/atomic_card_filter.dart';
import 'package:atomic_sdk_flutter/atomic_card_runtime_variable.dart';
import 'package:atomic_sdk_flutter/atomic_horizontal_container_view.dart';
import 'package:atomic_sdk_flutter/atomic_modal_container_view.dart';
import 'package:atomic_sdk_flutter/atomic_single_card_view.dart';
import 'package:atomic_sdk_flutter/atomic_stream_container.dart';
import 'package:atomic_sdk_flutter/src/atomic_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Side length of the modal container's platform view, in logical pixels. The hosted
/// content is a zero-size clear anchor and the card is displayed in an SDK-owned overlay
/// above the app (a separate window on iOS; a view attached to the Activity on Android),
/// so the platform view only has to exist and be attached. A zero-size platform view is
/// not guaranteed to be created, so it is given the smallest size that is.
const double _modalAnchorSize = 1;

/// Whether this platform displays the modal container. On both supported platforms the
/// SDK draws the card in its own overlay above the app, and the anchor platform view
/// exists to keep that machinery alive.
bool get _modalAnchorSupported =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.android;

/// Answers a native call to a disposed view with an empty result. A cleared handler would
/// leave the call unanswered.
Future<Object?> _answerCallToDisposedView(MethodCall call) async => null;

/// Tracks the mounted modal container anchors so only one owns a platform view at a time.
///
/// The card is displayed in an SDK-owned overlay of its own, so two live anchors would each try to
/// display one. The first anchor to mount owns the platform view; later anchors render their
/// child alone until it is removed from the tree, at which point the next one is promoted.
abstract final class _AACModalAnchorRegistry {
  static final List<AACViewState> _anchors = <AACViewState>[];

  static bool isActive(AACViewState state) =>
      _anchors.isNotEmpty && identical(_anchors.first, state);

  static void register(AACViewState state) {
    if (_anchors.any((anchor) => identical(anchor, state))) {
      return;
    }
    _anchors.add(state);
    if (_anchors.length > 1) {
      assert(
        () {
          debugPrint(
            'AACModalContainerView: another modal container is already mounted. This one '
            'stays inactive until that one is removed from the tree.',
          );
          return true;
        }(),
        'condition is always true; this assert exists only to run its debug-only side effect',
      );
    }
  }

  static void unregister(AACViewState state) {
    final wasActive = isActive(state);
    _anchors.removeWhere((anchor) => identical(anchor, state));
    if (wasActive && _anchors.isNotEmpty) {
      _anchors.first._promoteToActiveAnchor();
    }
  }
}

/// An [AACViewState] instance can be retrieved from one of the Atomic views' `onViewLoaded`
/// callback:
/// - [AACStreamContainer.onViewLoaded]
/// - [AACSingleCardView.onViewLoaded]
/// - [AACHorizontalContainerView.onViewLoaded]
/// - [AACModalContainerView.onViewLoaded]
///
/// [AACModalContainerView] reports `onViewLoaded` on iOS and Android only, since it renders
/// no platform view elsewhere.
///
/// [refresh], [updateVariables], [applyFilter] and [applyFilters] send a command to the
/// platform view of the Atomic view. A call before the platform view is created waits until
/// it is created, and then sends the command. A call after the Atomic view is disposed
/// completes and has no effect. A waiting call also completes with no effect when the Atomic
/// view is disposed before its platform view is created. If the platform view is never
/// created, for example for a modal container that is not active, the call waits until the
/// Atomic view is disposed.
final class AACViewState extends State<AACView> {
  late final String _viewType;
  late final Map<String, dynamic> _creationParams;
  MethodChannel? _channel;
  Completer<MethodChannel?>? _channelWaiter;
  AndroidViewController? _androidController;
  double _viewHeight = 1;
  bool _warnedUnsupportedPlatform = false;

  @override
  void initState() {
    _initCreationParams();
    _initViewType();
    if (widget is AACModalContainerView && _modalAnchorSupported) {
      _AACModalAnchorRegistry.register(this);
    }
    super.initState();
  }

  @override
  void dispose() {
    if (widget is AACModalContainerView && _modalAnchorSupported) {
      _AACModalAnchorRegistry.unregister(this);
    }
    _channel?.setMethodCallHandler(_answerCallToDisposedView);
    _channelWaiter?.complete(null);
    _channelWaiter = null;
    _androidController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentWidget = widget;
    if (currentWidget is AACModalContainerView) {
      return _buildModalAnchor(currentWidget);
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return SizedBox(
          width: double.infinity,
          height: widget is AACSizeChangingView ? _viewHeight : null,
          child: _buildAndroidPlatformView(
            gestureRecognizers: <Factory<PanGestureRecognizer>>{}..add(
                const Factory<PanGestureRecognizer>(
                  PanGestureRecognizer.new,
                ),
              ),
            hitTestBehavior: PlatformViewHitTestBehavior.opaque,
          ),
        );
      case TargetPlatform.iOS:
        return SizedBox(
          width: double.infinity,
          height: widget is AACSizeChangingView ? _viewHeight : null,
          child: UiKitView(
            viewType: _viewType,
            layoutDirection: TextDirection.ltr,
            creationParams: _creationParams,
            gestureRecognizers: <Factory<PanGestureRecognizer>>{}..add(
                const Factory<PanGestureRecognizer>(
                  PanGestureRecognizer.new,
                ),
              ),
            onPlatformViewCreated: _createMethodChannel,
            creationParamsCodec: const JSONMessageCodec(),
          ),
        );
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        throw UnsupportedError(
          'The Atomic SDK Flutter wrapper supports iOS and Android only.',
        );
    }
  }

  /// Builds the modal container's anchor.
  ///
  /// The anchor is a pointer-transparent platform view pinned to the top left at
  /// [_modalAnchorSize] square, positioned so it contributes nothing to the stack's size.
  /// `StackFit.passthrough` hands this widget's own constraints to the child unchanged, so
  /// wrapping does not alter how the child lays out. An inactive anchor builds the same stack
  /// without the platform view, so the child keeps its state when the anchor becomes active.
  Widget _buildModalAnchor(AACModalContainerView modalWidget) {
    if (!_modalAnchorSupported) {
      // Warns once per widget, not once per build. The flag is only read and written inside
      // the assert so release builds carry neither the check nor the write.
      assert(
        () {
          if (!_warnedUnsupportedPlatform) {
            _warnedUnsupportedPlatform = true;
            debugPrint(
              'AACModalContainerView is available on iOS and Android only. Its child is '
              'rendered unchanged on $defaultTargetPlatform and no card is displayed.',
            );
          }
          return true;
        }(),
        'condition is always true; this assert exists only to run its debug-only side effect',
      );
      return modalWidget.child;
    }
    return Stack(
      fit: StackFit.passthrough,
      // `Stack`'s default alignment needs an ambient `Directionality`, which may not exist if
      // an integrator wraps this widget above `MaterialApp`/`CupertinoApp`. The anchor below is
      // a fully specified `Positioned` child, and under `StackFit.passthrough` the
      // non-positioned child (the wrapped content) is always offset zero regardless of
      // alignment, so the alignment is never actually used. Pinning it to `ltr` removes the
      // dependency on ambient directionality; it also matches the `layoutDirection: ltr`
      // already passed to the `UiKitView` below.
      textDirection: TextDirection.ltr,
      // The default `Clip.hardEdge` would clip the positioned anchor if the wrapped child
      // resolves to zero size, making this stack 0x0. That would clip away the 1x1 anchor
      // entirely, defeating the reason it is 1x1 rather than 0x0 in the first place.
      clipBehavior: Clip.none,
      children: [
        modalWidget.child,
        if (_AACModalAnchorRegistry.isActive(this))
          Positioned(
            left: 0,
            top: 0,
            width: _modalAnchorSize,
            height: _modalAnchorSize,
            child: IgnorePointer(
              child: _buildAnchorPlatformView(),
            ),
          ),
      ],
    );
  }

  /// The anchor's platform view. Both platforms host the SDK's modal machinery in a
  /// one-point view: the card itself is drawn by the SDK in its own overlay above the
  /// app, so the view only has to exist and stay attached.
  Widget _buildAnchorPlatformView() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      // The anchor is pointer-transparent and never scrolls, so no gesture recognizers are
      // claimed for it.
      return _buildAndroidPlatformView(
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      );
    }
    return UiKitView(
      viewType: _viewType,
      layoutDirection: TextDirection.ltr,
      creationParams: _creationParams,
      onPlatformViewCreated: _createMethodChannel,
      creationParamsCodec: const JSONMessageCodec(),
    );
  }

  /// Builds the Android platform view through hybrid composition.
  ///
  /// Every Android view is constructed the same way; what differs per caller is how it
  /// participates in pointer handling: the card views claim pan gestures and consume the taps
  /// that hit them, while the modal anchor claims nothing and lets every pointer through.
  Widget _buildAndroidPlatformView({
    required Set<Factory<OneSequenceGestureRecognizer>> gestureRecognizers,
    required PlatformViewHitTestBehavior hitTestBehavior,
  }) {
    return PlatformViewLink(
      viewType: _viewType,
      surfaceFactory: (BuildContext context, PlatformViewController controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: gestureRecognizers,
          hitTestBehavior: hitTestBehavior,
        );
      },
      onCreatePlatformView: (PlatformViewCreationParams params) {
        return _androidController =
            PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: _viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: _creationParams,
          creationParamsCodec: const JSONMessageCodec(),
        )
              ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
              ..addOnPlatformViewCreatedListener(_createMethodChannel);
      },
    );
  }

  /// Rebuilds this anchor once it becomes the active one. The rebuild is deferred to after
  /// the current frame because promotion happens while the previous anchor is being disposed,
  /// which can fall inside a build or layout pass.
  void _promoteToActiveAnchor() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (!mounted) {
      return null;
    }
    final args = (call.arguments as Map?)?.cast<String, dynamic>();
    switch (call.method) {
      case 'viewLoaded':
        // Indicate that the native container has been completely loaded
        widget.onViewLoaded?.call(this);
      case 'didTapActionButton':
        widget.actionDelegate?.didTapActionButton();
      case 'sizeChanged':
        if (args
            case {
              "width": final num width,
              "height": final num height,
            } when widget is AACSizeChangingView) {
          setState(() {
            _viewHeight = height.toDouble();
          });
          (widget as AACSizeChangingView)
              .onSizeChanged
              ?.call(width.toDouble(), _viewHeight);
        }
      case 'didTapLinkButton':
        if (args
            case {
              "cardInstanceId": String _,
              "containerId": String _,
              "actionPayload": Map<dynamic, dynamic> _,
            } when widget.actionDelegate != null) {
          widget.actionDelegate!
              .didTapLinkButton(AACCardCustomAction.fromJson(args));
        }
      case 'didTapSubmitButton':
        if (args
            case {
              "cardInstanceId": String _,
              "containerId": String _,
              "actionPayload": Map<dynamic, dynamic> _,
            } when widget.actionDelegate != null) {
          widget.actionDelegate!
              .didTapSubmitButton(AACCardCustomAction.fromJson(args));
        }
      case 'requestRuntimeVariables':
        if (args
            case {"cardsToResolve": final List<dynamic> cardsToResolveRaw}) {
          final cards = <AACCardInstance>[];
          for (final cardJson
              in cardsToResolveRaw.cast<Map<dynamic, dynamic>>()) {
            final card = AACCardInstance.fromJson(
              cardJson.cast<String, dynamic>(),
            );
            cards.add(card);
          }
          final results = await widget.runtimeVariableDelegate
                  ?.requestRuntimeVariables(cards) ??
              cards;
          return results.map((e) => e.toJson()).toList();
        }
      case 'didTriggerCardEvent':
        if (args case {"cardEvent": final Map<dynamic, dynamic> cardEvent}
            when widget.eventDelegate != null) {
          final event = AACCardEvent.tryFromJson(
            cardEvent.cast<String, dynamic>(),
          );
          if (event != null) {
            widget.eventDelegate!.didTriggerCardEvent(event);
          }
        }
    }
  }

  void _createMethodChannel(int viewId) {
    final channel = MethodChannel("$_viewType/$viewId")
      ..setMethodCallHandler(_handleMethodCall);
    _channel = channel;
    _channelWaiter?.complete(channel);
    _channelWaiter = null;
  }

  /// Sends [method] to the platform view, after it is created. Does nothing after dispose.
  Future<void> _invokeOnPlatformView(String method, [Object? arguments]) async {
    if (!mounted) {
      return;
    }
    final channel = _channel ??
        await (_channelWaiter ??= Completer<MethodChannel?>()).future;
    await channel?.invokeMethod(method, arguments);
  }

  /// Reloads the cards of this view.
  ///
  /// See [AACViewState] for a call before the platform view is created or after dispose.
  Future<void> refresh() => _invokeOnPlatformView("refresh");

  /// Reloads the cards of this view and requests their runtime variables again.
  ///
  /// See [AACViewState] for a call before the platform view is created or after dispose.
  Future<void> updateVariables() => _invokeOnPlatformView("updateVariables");

  /// Applies [filter] to the cards of this view, so the view shows only the cards that match it.
  ///
  /// Each call replaces the filters of the previous call. To apply more than one filter, use
  /// [applyFilters]. To remove all filters, pass `null`.
  ///
  /// See [AACViewState] for a call before the platform view is created or after dispose.
  Future<void> applyFilter(AACCardFilter? filter) =>
      applyFilters(filter == null ? null : [filter]);

  /// Applies [filters] to the cards of this view, so the view shows only the cards that match
  /// them.
  ///
  /// Each call replaces the filters of the previous call. To remove all filters, pass `null` or
  /// an empty list.
  ///
  /// See [AACViewState] for a call before the platform view is created or after dispose.
  Future<void> applyFilters(List<AACCardFilter>? filters) =>
      _invokeOnPlatformView(
        "applyFilters",
        // The arguments are a list so that later arguments can follow the filters.
        [AACCardFilter.toJsonList(filters ?? [])],
      );

  void _initCreationParams() {
    _creationParams = <String, dynamic>{
      "containerId": widget.containerId,
      "configuration": widget.configuration,
    };
  }

  void _initViewType() {
    const prefix = "io.atomic.sdk.";
    final String suffix;
    if (widget is AACHorizontalContainerView) {
      suffix = "horizontalContainer";
    } else if (widget is AACModalContainerView) {
      suffix = "modalContainer";
    } else if (widget is AACSingleCardView) {
      suffix = "singleCard";
    } else if (widget is AACStreamContainer) {
      suffix = "streamContainer";
    } else {
      throw Exception("Unsupported ACCView subclass: ${widget.runtimeType}");
    }
    _viewType = prefix + suffix;
  }
}
