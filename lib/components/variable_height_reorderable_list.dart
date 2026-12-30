import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Fraction of the neighbor item's half-height added to the dragged item's
/// half-height (`h_drag / 2 + (h_neighbor / 2) * kReorderNeighborHalfFactor`).
const double kReorderNeighborHalfFactor = 0.6;

/// Caps the threshold slack relative to `dragExtent` so that swapping a small
/// item over a much taller item always retains positive hysteresis (`>= 10%` of
/// `dragExtent`) and never oscillates.
const double _kMaxSlackToDragExtentRatio = 0.45;

/// Snapshot of a list item's current visual (target) geometry along the scroll axis.
class ReorderItemLayout {
  const ReorderItemLayout({
    required this.index,
    required this.start,
    required this.extent,
  });

  final int index;
  final double start;
  final double extent;

  double get middle => start + extent / 2;
}

/// Computes the target insertion index by comparing the dragged item's
/// geometric center (`proxyCenter`) against each mounted item's current
/// visual target geometry.
///
/// With [neighborHalfFactor] = `0.6`, crossing a neighbor B requires dragging
/// item A by `h_A / 2 + (h_B / 2) * 0.6` in either direction (with the slack
/// capped at `0.45 * h_A` when B is much taller than A so hysteresis stays
/// strictly positive and oscillation remains impossible).
int computeVariableHeightInsertIndex({
  required int dragIndex,
  required int currentInsertIndex,
  required double proxyCenter,
  required double dragExtent,
  required List<ReorderItemLayout> mountedItems,
  double neighborHalfFactor = kReorderNeighborHalfFactor,
  bool reverse = false,
}) {
  final List<ReorderItemLayout> others = mountedItems
      .where((ReorderItemLayout item) => item.index != dragIndex)
      .toList()
    ..sort((ReorderItemLayout a, ReorderItemLayout b) => a.index.compareTo(b.index));

  if (others.isEmpty) {
    return currentInsertIndex;
  }

  final double slackRatio = ((1.0 - neighborHalfFactor) / 2.0).clamp(0.0, 0.5);
  final double maxSlack = dragExtent * _kMaxSlackToDragExtentRatio;
  int newIndex = currentInsertIndex;

  for (final ReorderItemLayout item in others) {
    if (item.index >= currentInsertIndex) {
      break;
    }
    final double slack = math.min(item.extent * slackRatio, maxSlack);
    final bool crossedBefore = reverse
        ? proxyCenter > item.middle - slack
        : proxyCenter < item.middle + slack;
    if (crossedBefore) {
      newIndex = item.index;
      break;
    }
  }

  if (newIndex == currentInsertIndex) {
    for (final ReorderItemLayout item in others) {
      if (item.index < currentInsertIndex) {
        continue;
      }
      final double slack = math.min(item.extent * slackRatio, maxSlack);
      final bool crossedAfter = reverse
          ? proxyCenter < item.middle + slack
          : proxyCenter > item.middle - slack;
      if (crossedAfter) {
        newIndex = item.index + 1;
      }
    }
  }

  if (newIndex == dragIndex + 1) {
    newIndex = dragIndex;
  }

  return newIndex;
}

/// A reorderable list built to reliably reorder heterogeneous / variable-height
/// items without gap oscillation or skipped targets.
class VariableHeightReorderableList extends StatefulWidget {
  const VariableHeightReorderableList.builder({
    super.key,
    required this.itemBuilder,
    required this.itemCount,
    required this.onReorderItem,
    this.onReorderStart,
    this.onReorderEnd,
    this.proxyDecorator,
    this.padding,
    this.header,
    this.footer,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.scrollController,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.anchor = 0.0,
    this.scrollCacheExtent,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
    this.autoScrollerVelocityScalar,
    this.dragBoundaryProvider,
  }) : assert(itemCount >= 0);

  final IndexedWidgetBuilder itemBuilder;
  final int itemCount;
  final ReorderCallback onReorderItem;
  final void Function(int index)? onReorderStart;
  final void Function(int index)? onReorderEnd;
  final ReorderItemProxyDecorator? proxyDecorator;
  final EdgeInsets? padding;
  final Widget? header;
  final Widget? footer;
  final Axis scrollDirection;
  final bool reverse;
  final ScrollController? scrollController;
  final bool? primary;
  final ScrollPhysics? physics;
  final bool shrinkWrap;
  final double anchor;
  final ScrollCacheExtent? scrollCacheExtent;
  final DragStartBehavior dragStartBehavior;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final String? restorationId;
  final Clip clipBehavior;
  final double? autoScrollerVelocityScalar;
  final ReorderDragBoundaryProvider? dragBoundaryProvider;

  @override
  State<VariableHeightReorderableList> createState() => _VariableHeightReorderableListState();
}

class _VariableHeightReorderableListState extends State<VariableHeightReorderableList> {
  Widget _itemBuilder(BuildContext context, int index) {
    final Widget item = widget.itemBuilder(context, index);
    assert(() {
      if (item.key == null) {
        throw FlutterError('Every item of VariableHeightReorderableList must have a key.');
      }
      return true;
    }());
    final Key itemGlobalKey = _VariableHeightReorderableListChildGlobalKey(item.key!, this);
    return KeyedSubtree(key: itemGlobalKey, child: item);
  }

  Widget _defaultProxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double animValue = Curves.easeInOut.transform(animation.value);
        final double elevation = lerpDouble(0, 6, animValue)!;
        return Material(elevation: elevation, child: child);
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasOverlay(context));

    final EdgeInsets padding = widget.padding ?? EdgeInsets.zero;
    final double? start = widget.header == null ? null : 0.0;
    final double? end = widget.footer == null ? null : 0.0;
    final (double? leadingZero, double? trailingZero) = widget.reverse ? (end, start) : (start, end);

    final (EdgeInsets startPadding, EdgeInsets endPadding, EdgeInsets listPadding) = switch (widget.scrollDirection) {
      Axis.horizontal ||
      Axis.vertical when (leadingZero ?? trailingZero) == null =>
        (EdgeInsets.zero, EdgeInsets.zero, padding),
      Axis.horizontal => (
        padding.copyWith(left: 0),
        padding.copyWith(right: 0),
        padding.copyWith(left: leadingZero, right: trailingZero),
      ),
      Axis.vertical => (
        padding.copyWith(top: 0),
        padding.copyWith(bottom: 0),
        padding.copyWith(top: leadingZero, bottom: trailingZero),
      ),
    };
    final (EdgeInsets headerPadding, EdgeInsets footerPadding) =
        widget.reverse ? (startPadding, endPadding) : (endPadding, startPadding);

    return CustomScrollView(
      scrollDirection: widget.scrollDirection,
      reverse: widget.reverse,
      controller: widget.scrollController,
      primary: widget.primary,
      physics: widget.physics,
      shrinkWrap: widget.shrinkWrap,
      anchor: widget.anchor,
      scrollCacheExtent: widget.scrollCacheExtent,
      dragStartBehavior: widget.dragStartBehavior,
      keyboardDismissBehavior: widget.keyboardDismissBehavior,
      restorationId: widget.restorationId,
      clipBehavior: widget.clipBehavior,
      slivers: <Widget>[
        if (widget.header != null)
          SliverPadding(
            padding: headerPadding,
            sliver: SliverToBoxAdapter(child: widget.header),
          ),
        SliverPadding(
          padding: listPadding,
          sliver: SliverVariableHeightReorderableList(
            itemBuilder: _itemBuilder,
            itemCount: widget.itemCount,
            onReorderItem: widget.onReorderItem,
            onReorderStart: widget.onReorderStart,
            onReorderEnd: widget.onReorderEnd,
            proxyDecorator: widget.proxyDecorator ?? _defaultProxyDecorator,
            autoScrollerVelocityScalar: widget.autoScrollerVelocityScalar,
            dragBoundaryProvider: widget.dragBoundaryProvider,
          ),
        ),
        if (widget.footer != null)
          SliverPadding(
            padding: footerPadding,
            sliver: SliverToBoxAdapter(child: widget.footer),
          ),
      ],
    );
  }
}

/// Sliver backing [VariableHeightReorderableList].
class SliverVariableHeightReorderableList extends StatefulWidget {
  const SliverVariableHeightReorderableList({
    super.key,
    required this.itemBuilder,
    this.findChildIndexCallback,
    required this.itemCount,
    required this.onReorderItem,
    this.onReorderStart,
    this.onReorderEnd,
    this.proxyDecorator,
    this.dragBoundaryProvider,
    double? autoScrollerVelocityScalar,
  })  : autoScrollerVelocityScalar = autoScrollerVelocityScalar ?? _kDefaultAutoScrollVelocityScalar,
        assert(itemCount >= 0);

  static const double _kDefaultAutoScrollVelocityScalar = 50;

  final IndexedWidgetBuilder itemBuilder;
  final ChildIndexGetter? findChildIndexCallback;
  final int itemCount;
  final ReorderCallback onReorderItem;
  final void Function(int)? onReorderStart;
  final void Function(int)? onReorderEnd;
  final ReorderItemProxyDecorator? proxyDecorator;
  final double autoScrollerVelocityScalar;
  final ReorderDragBoundaryProvider? dragBoundaryProvider;

  @override
  SliverVariableHeightReorderableListState createState() => SliverVariableHeightReorderableListState();

  static SliverVariableHeightReorderableListState of(BuildContext context) {
    final SliverVariableHeightReorderableListState? result =
        context.findAncestorStateOfType<SliverVariableHeightReorderableListState>();
    assert(result != null, 'No SliverVariableHeightReorderableList ancestor found in context.');
    return result!;
  }

  static SliverVariableHeightReorderableListState? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<SliverVariableHeightReorderableListState>();
  }
}

class SliverVariableHeightReorderableListState extends State<SliverVariableHeightReorderableList>
    with TickerProviderStateMixin {
  final Map<int, _ReorderableItemState> _items = <int, _ReorderableItemState>{};

  OverlayEntry? _overlayEntry;
  int? _dragIndex;
  _DragInfo? _dragInfo;
  int? _insertIndex;
  Offset? _finalDropPosition;
  MultiDragGestureRecognizer? _recognizer;
  int? _recognizerPointer;

  EdgeDraggingAutoScroller? _autoScroller;

  late ScrollableState _scrollable;
  Axis get _scrollDirection => axisDirectionToAxis(_scrollable.axisDirection);
  bool get _reverse => axisDirectionIsReversed(_scrollable.axisDirection);

  @protected
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollable = Scrollable.of(context);
    if (_autoScroller?.scrollable != _scrollable) {
      _autoScroller?.stopAutoScroll();
      _autoScroller = EdgeDraggingAutoScroller(
        _scrollable,
        onScrollViewScrolled: _handleScrollableAutoScrolled,
        velocityScalar: widget.autoScrollerVelocityScalar,
      );
    }
  }

  @protected
  @override
  void didUpdateWidget(covariant SliverVariableHeightReorderableList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemCount != oldWidget.itemCount) {
      cancelReorder();
    }

    if (widget.autoScrollerVelocityScalar != oldWidget.autoScrollerVelocityScalar) {
      _autoScroller?.stopAutoScroll();
      _autoScroller = EdgeDraggingAutoScroller(
        _scrollable,
        onScrollViewScrolled: _handleScrollableAutoScrolled,
        velocityScalar: widget.autoScrollerVelocityScalar,
      );
    }
  }

  @protected
  @override
  void dispose() {
    _dragReset();
    _recognizer?.dispose();
    super.dispose();
  }

  void startItemDragReorder({
    required int index,
    required PointerDownEvent event,
    required MultiDragGestureRecognizer recognizer,
  }) {
    assert(0 <= index && index < widget.itemCount);
    setState(() {
      if (_dragInfo != null) {
        cancelReorder();
      } else if (_recognizer != null && _recognizerPointer != event.pointer) {
        _recognizer!.dispose();
        _recognizer = null;
        _recognizerPointer = null;
      }

      if (_items.containsKey(index)) {
        _dragIndex = index;
        _recognizer = recognizer
          ..onStart = _dragStart
          ..addPointer(event);
        _recognizerPointer = event.pointer;
      } else {
        throw Exception('Attempting to start a drag on a non-visible item');
      }
    });
  }

  void cancelReorder() {
    setState(() {
      _dragReset();
    });
  }

  void _registerItem(_ReorderableItemState item) {
    if (_dragInfo != null && _items[item.index] != item) {
      item.updateForGap(
        _dragInfo!.index,
        _insertIndex ?? _dragInfo!.index,
        _dragInfo!.itemExtent,
        false,
        _reverse,
      );
    }
    _items[item.index] = item;
    if (item.index == _dragInfo?.index) {
      item.dragging = true;
      item.rebuild();
    }
  }

  void _unregisterItem(int index, _ReorderableItemState item) {
    final _ReorderableItemState? currentItem = _items[index];
    if (currentItem == item) {
      _items.remove(index);
    }
  }

  Drag? _dragStart(Offset position) {
    assert(_dragInfo == null);
    final _ReorderableItemState item = _items[_dragIndex!]!;
    item.dragging = true;
    widget.onReorderStart?.call(_dragIndex!);
    item.rebuild();

    _insertIndex = item.index;
    _dragInfo = _DragInfo(
      item: item,
      initialPosition: position,
      scrollDirection: _scrollDirection,
      onUpdate: _dragUpdate,
      onCancel: _dragCancel,
      onEnd: _dragEnd,
      onDropCompleted: _dropCompleted,
      proxyDecorator: widget.proxyDecorator,
      tickerProvider: this,
    );
    _dragInfo!.startDrag();

    final OverlayState overlay = Overlay.of(context, debugRequiredFor: widget);
    assert(_overlayEntry == null);
    _overlayEntry = OverlayEntry(builder: _dragInfo!.createProxy);
    overlay.insert(_overlayEntry!);

    for (final _ReorderableItemState childItem in _items.values) {
      if (childItem == item || !childItem.mounted) {
        continue;
      }
      childItem.updateForGap(_insertIndex!, _insertIndex!, _dragInfo!.itemExtent, false, _reverse);
    }
    return _dragInfo;
  }

  void _dragUpdate(_DragInfo item, Offset position, Offset delta) {
    setState(() {
      _overlayEntry?.markNeedsBuild();
      _dragUpdateItems();
      _autoScroller?.startAutoScrollIfNecessary(_autoScrollTargetRect);
    });
  }

  void _dragCancel(_DragInfo item) {
    setState(() {
      _dragReset();
    });
  }

  void _dragEnd(_DragInfo item) {
    setState(() {
      _finalDropPosition = _computeFinalDropPosition(item);
    });
    widget.onReorderEnd?.call(_insertIndex!);
  }

  Offset? _computeFinalDropPosition(_DragInfo item) {
    final int insertIndex = _insertIndex!;
    if (insertIndex == item.index || insertIndex - item.index == 1) {
      if (_items.containsKey(item.index)) {
        return _itemOffsetAt(item.index);
      }
      if (_reverse) {
        if (_items.containsKey(item.index + 1)) {
          return _itemOffsetAt(item.index + 1) + _extentOffset(_itemExtentAt(item.index + 1), _scrollDirection);
        }
        if (_items.containsKey(item.index - 1)) {
          return _itemOffsetAt(item.index - 1) - _extentOffset(item.itemExtent, _scrollDirection);
        }
      } else {
        if (_items.containsKey(item.index + 1)) {
          return _itemOffsetAt(item.index + 1) - _extentOffset(item.itemExtent, _scrollDirection);
        }
        if (_items.containsKey(item.index - 1)) {
          return _itemOffsetAt(item.index - 1) + _extentOffset(_itemExtentAt(item.index - 1), _scrollDirection);
        }
      }
      return null;
    }

    if (_reverse) {
      if (insertIndex >= widget.itemCount) {
        final int lastIndex = widget.itemCount - 1;
        if (_items.containsKey(lastIndex)) {
          return _itemOffsetAt(lastIndex) - _extentOffset(item.itemExtent, _scrollDirection);
        }
        return null;
      }
      if (_items.containsKey(insertIndex)) {
        return _itemOffsetAt(insertIndex) + _extentOffset(_itemExtentAt(insertIndex), _scrollDirection);
      }
      if (_items.containsKey(insertIndex - 1)) {
        return _itemOffsetAt(insertIndex - 1) - _extentOffset(item.itemExtent, _scrollDirection);
      }
      return null;
    }

    if (insertIndex == 0) {
      if (_items.containsKey(0)) {
        return _itemOffsetAt(0) - _extentOffset(item.itemExtent, _scrollDirection);
      }
      return null;
    }
    final int atIndex = insertIndex - 1;
    if (_items.containsKey(atIndex)) {
      return _itemOffsetAt(atIndex) + _extentOffset(_itemExtentAt(atIndex), _scrollDirection);
    }
    if (_items.containsKey(insertIndex)) {
      return _itemOffsetAt(insertIndex) - _extentOffset(item.itemExtent, _scrollDirection);
    }
    return null;
  }

  void _dropCompleted() {
    final int oldIndex = _dragIndex!;
    final int newIndex = _insertIndex!;

    _handleReorderItem(oldIndex, newIndex);

    setState(() {
      _dragReset();
    });
  }

  void _dragReset() {
    if (_dragInfo != null) {
      if (_dragIndex != null && _items.containsKey(_dragIndex)) {
        final _ReorderableItemState dragItem = _items[_dragIndex!]!;
        dragItem._dragging = false;
        dragItem.rebuild();
        _dragIndex = null;
      }
      _dragInfo?.dispose();
      _dragInfo = null;
      _autoScroller?.stopAutoScroll();
      _resetItemGap();
      _recognizer?.dispose();
      _recognizer = null;
      _overlayEntry?.remove();
      _overlayEntry?.dispose();
      _overlayEntry = null;
      _finalDropPosition = null;
    }
  }

  void _resetItemGap() {
    for (final _ReorderableItemState item in _items.values) {
      item.resetGap();
    }
  }

  void _handleReorderItem(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    if (oldIndex != newIndex) {
      widget.onReorderItem(oldIndex, newIndex);
    }
  }

  void _handleScrollableAutoScrolled() {
    if (_dragInfo == null || _finalDropPosition != null) {
      return;
    }
    _dragUpdateItems();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _dragInfo != null && _finalDropPosition == null) {
        _dragUpdateItems();
      }
    });
    _autoScroller?.startAutoScrollIfNecessary(_autoScrollTargetRect);
  }

  void _dragUpdateItems() {
    assert(_dragInfo != null);
    final double gapExtent = _dragInfo!.itemExtent;
    final double proxyItemStart = _offsetExtent(
      _dragInfo!.dragPosition - _dragInfo!.dragOffset,
      _scrollDirection,
    );
    final double proxyCenter = proxyItemStart + gapExtent / 2;

    final List<ReorderItemLayout> mountedItems = <ReorderItemLayout>[];
    for (final _ReorderableItemState item in _items.values) {
      if (!item.mounted || item.index == _dragIndex!) {
        continue;
      }
      final Rect targetRect = item.targetGeometry();
      final double targetStart = _scrollDirection == Axis.vertical ? targetRect.top : targetRect.left;
      final double itemExtent = _scrollDirection == Axis.vertical ? targetRect.height : targetRect.width;
      mountedItems.add(
        ReorderItemLayout(index: item.index, start: targetStart, extent: itemExtent),
      );
    }

    final int newIndex = computeVariableHeightInsertIndex(
      dragIndex: _dragIndex!,
      currentInsertIndex: _insertIndex!,
      proxyCenter: proxyCenter,
      dragExtent: gapExtent,
      mountedItems: mountedItems,
      reverse: _reverse,
    );

    if (newIndex != _insertIndex) {
      _insertIndex = newIndex;
      for (final _ReorderableItemState item in _items.values) {
        if (item.index == _dragIndex! || !item.mounted) {
          continue;
        }
        item.updateForGap(_dragIndex!, newIndex, gapExtent, true, _reverse);
      }
    }
  }

  Rect get _autoScrollTargetRect {
    final Offset proxyOrigin = _dragInfo!.dragPosition - _dragInfo!.dragOffset;
    final Rect proxyRect = Rect.fromLTWH(
      proxyOrigin.dx,
      proxyOrigin.dy,
      _dragInfo!.itemSize.width,
      _dragInfo!.itemSize.height,
    );
    final RenderBox? scrollRenderBox = _scrollable.context.findRenderObject() as RenderBox?;
    if (scrollRenderBox == null || !scrollRenderBox.hasSize) {
      return proxyRect;
    }
    final Size viewportSize = scrollRenderBox.size;
    const double maxAutoScrollBand = 64.0;

    if (_scrollDirection == Axis.vertical) {
      final double maxAllowedHeight = math.min(maxAutoScrollBand, viewportSize.height * 0.25);
      final double targetWidth = math.min(proxyRect.width, viewportSize.width);
      if (proxyRect.height <= maxAllowedHeight && proxyRect.width <= viewportSize.width) {
        return proxyRect;
      }
      final double targetHeight = math.min(proxyRect.height, maxAllowedHeight);
      final double rawTop = _dragInfo!.dragPosition.dy - targetHeight / 2;
      final double clampedTop = rawTop.clamp(proxyRect.top, proxyRect.bottom - targetHeight);
      return Rect.fromLTWH(proxyRect.left, clampedTop, targetWidth, targetHeight);
    } else {
      final double maxAllowedWidth = math.min(maxAutoScrollBand, viewportSize.width * 0.25);
      final double targetHeight = math.min(proxyRect.height, viewportSize.height);
      if (proxyRect.width <= maxAllowedWidth && proxyRect.height <= viewportSize.height) {
        return proxyRect;
      }
      final double targetWidth = math.min(proxyRect.width, maxAllowedWidth);
      final double rawLeft = _dragInfo!.dragPosition.dx - targetWidth / 2;
      final double clampedLeft = rawLeft.clamp(proxyRect.left, proxyRect.right - targetWidth);
      return Rect.fromLTWH(clampedLeft, proxyRect.top, targetWidth, targetHeight);
    }
  }

  Offset _itemOffsetAt(int index) {
    return _items[index]!.targetGeometry().topLeft;
  }

  double _itemExtentAt(int index) {
    return _sizeExtent(_items[index]!.targetGeometry().size, _scrollDirection);
  }

  Widget _itemBuilder(BuildContext context, int index) {
    if (_dragInfo != null && index >= widget.itemCount) {
      return switch (_scrollDirection) {
        Axis.horizontal => SizedBox(width: _dragInfo!.itemExtent),
        Axis.vertical => SizedBox(height: _dragInfo!.itemExtent),
      };
    }
    final Widget child = widget.itemBuilder(context, index);
    assert(child.key != null, 'All list items must have a key');
    final OverlayState overlay = Overlay.of(context, debugRequiredFor: widget);
    return _ReorderableItem(
      key: _ReorderableItemGlobalKey(child.key!, index, this),
      index: index,
      capturedThemes: InheritedTheme.capture(from: context, to: overlay.context),
      child: _wrapWithSemantics(child, index),
    );
  }

  Widget _wrapWithSemantics(Widget child, int index) {
    final semanticsActions = <CustomSemanticsAction, VoidCallback>{};

    void moveToStart() => _handleReorderItem(index, 0);
    void moveToEnd() => _handleReorderItem(index, widget.itemCount);
    void moveBefore() => _handleReorderItem(index, index - 1);
    void moveAfter() => _handleReorderItem(index, index + 2);

    final WidgetsLocalizations localizations = WidgetsLocalizations.of(context);
    final bool isHorizontal = _scrollDirection == Axis.horizontal;
    if (index > 0) {
      semanticsActions[CustomSemanticsAction(label: localizations.reorderItemToStart)] = moveToStart;
      String reorderItemBefore = localizations.reorderItemUp;
      if (isHorizontal) {
        reorderItemBefore = Directionality.of(context) == TextDirection.ltr
            ? localizations.reorderItemLeft
            : localizations.reorderItemRight;
      }
      semanticsActions[CustomSemanticsAction(label: reorderItemBefore)] = moveBefore;
    }

    if (index < widget.itemCount - 1) {
      String reorderItemAfter = localizations.reorderItemDown;
      if (isHorizontal) {
        reorderItemAfter = Directionality.of(context) == TextDirection.ltr
            ? localizations.reorderItemRight
            : localizations.reorderItemLeft;
      }
      semanticsActions[CustomSemanticsAction(label: reorderItemAfter)] = moveAfter;
      semanticsActions[CustomSemanticsAction(label: localizations.reorderItemToEnd)] = moveToEnd;
    }

    return Semantics(container: true, customSemanticsActions: semanticsActions, child: child);
  }

  @protected
  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasOverlay(context));
    final childrenDelegate = SliverChildBuilderDelegate(
      _itemBuilder,
      childCount: widget.itemCount,
      findChildIndexCallback: widget.findChildIndexCallback,
    );
    return SliverList(delegate: childrenDelegate);
  }
}

class _ReorderableItem extends StatefulWidget {
  const _ReorderableItem({
    required Key super.key,
    required this.index,
    required this.child,
    required this.capturedThemes,
  });

  final int index;
  final Widget child;
  final CapturedThemes capturedThemes;

  @override
  _ReorderableItemState createState() => _ReorderableItemState();
}

class _ReorderableItemState extends State<_ReorderableItem> {
  late SliverVariableHeightReorderableListState _listState;

  Offset _startOffset = Offset.zero;
  Offset _targetOffset = Offset.zero;
  AnimationController? _offsetAnimation;

  Key get key => widget.key!;
  int get index => widget.index;

  bool get dragging => _dragging;
  set dragging(bool dragging) {
    if (mounted) {
      setState(() {
        _dragging = dragging;
      });
    }
  }

  bool _dragging = false;

  @override
  void initState() {
    _listState = SliverVariableHeightReorderableList.of(context);
    _listState._registerItem(this);
    super.initState();
  }

  @override
  void dispose() {
    _offsetAnimation?.dispose();
    _listState._unregisterItem(index, this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _ReorderableItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _listState._unregisterItem(oldWidget.index, this);
      _listState._registerItem(this);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dragging) {
      final Size size = _extentSize(_listState._dragInfo!.itemExtent, _listState._scrollDirection);
      return SizedBox.fromSize(size: size);
    }
    _listState._registerItem(this);
    return Transform.translate(offset: offset, child: widget.child);
  }

  @override
  void deactivate() {
    _listState._unregisterItem(index, this);
    super.deactivate();
  }

  Offset get offset {
    if (_offsetAnimation != null) {
      final double animValue = Curves.easeInOut.transform(_offsetAnimation!.value);
      return Offset.lerp(_startOffset, _targetOffset, animValue)!;
    }
    return _targetOffset;
  }

  void updateForGap(int dragIndex, int gapIndex, double gapExtent, bool animate, bool reverse) {
    final Offset newTargetOffset;
    if (gapIndex < dragIndex && index < dragIndex && index >= gapIndex) {
      newTargetOffset = _extentOffset(
        reverse ? -gapExtent : gapExtent,
        _listState._scrollDirection,
      );
    } else if (gapIndex > dragIndex && index > dragIndex && index < gapIndex) {
      newTargetOffset = _extentOffset(
        reverse ? gapExtent : -gapExtent,
        _listState._scrollDirection,
      );
    } else {
      newTargetOffset = Offset.zero;
    }
    if (newTargetOffset != _targetOffset) {
      final Offset previousTarget = _targetOffset;
      _targetOffset = newTargetOffset;
      if (animate) {
        if (_offsetAnimation == null) {
          _offsetAnimation =
              AnimationController(vsync: _listState, duration: const Duration(milliseconds: 250))
                ..addListener(rebuild)
                ..addStatusListener((AnimationStatus status) {
                  if (status.isCompleted) {
                    _startOffset = _targetOffset;
                    _offsetAnimation!.dispose();
                    _offsetAnimation = null;
                  }
                })
                ..forward();
        } else {
          final double currentAnimValue = Curves.easeInOut.transform(_offsetAnimation!.value);
          final Offset currentPosition = Offset.lerp(
            _startOffset,
            previousTarget,
            currentAnimValue,
          )!;
          _startOffset = currentPosition;
          _offsetAnimation!.forward(from: 0.0);
        }
      } else {
        if (_offsetAnimation != null) {
          _offsetAnimation!.dispose();
          _offsetAnimation = null;
        }
        _startOffset = _targetOffset;
      }
      rebuild();
    }
  }

  void resetGap() {
    if (_offsetAnimation != null) {
      _offsetAnimation!.dispose();
      _offsetAnimation = null;
    }
    _startOffset = Offset.zero;
    _targetOffset = Offset.zero;
    rebuild();
  }

  Rect targetGeometry() {
    final itemRenderBox = context.findRenderObject()! as RenderBox;
    final Offset itemPosition = itemRenderBox.localToGlobal(Offset.zero) + _targetOffset;
    return itemPosition & itemRenderBox.size;
  }

  void rebuild() {
    if (mounted) {
      setState(() {});
    }
  }
}

/// Immediate drag-start listener for [SliverVariableHeightReorderableList].
class VariableHeightReorderableDragStartListener extends StatelessWidget {
  const VariableHeightReorderableDragStartListener({
    super.key,
    required this.child,
    required this.index,
    this.enabled = true,
  });

  final Widget child;
  final int index;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: enabled ? (PointerDownEvent event) => _startDragging(context, event) : null,
      child: child,
    );
  }

  @protected
  MultiDragGestureRecognizer createRecognizer() {
    return ImmediateMultiDragGestureRecognizer(debugOwner: this);
  }

  void _startDragging(BuildContext context, PointerDownEvent event) {
    final DeviceGestureSettings? gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    final SliverVariableHeightReorderableListState? list =
        SliverVariableHeightReorderableList.maybeOf(context);
    list?.startItemDragReorder(
      index: index,
      event: event,
      recognizer: createRecognizer()..gestureSettings = gestureSettings,
    );
  }
}

typedef _DragItemUpdate = void Function(_DragInfo item, Offset position, Offset delta);
typedef _DragItemCallback = void Function(_DragInfo item);

class _DragInfo extends Drag {
  _DragInfo({
    required _ReorderableItemState item,
    Offset initialPosition = Offset.zero,
    this.scrollDirection = Axis.vertical,
    this.onUpdate,
    this.onEnd,
    this.onCancel,
    this.onDropCompleted,
    this.proxyDecorator,
    required this.tickerProvider,
  }) {
    final itemRenderBox = item.context.findRenderObject()! as RenderBox;
    listState = item._listState;
    index = item.index;
    child = item.widget.child;
    capturedThemes = item.widget.capturedThemes;
    dragOffset = itemRenderBox.globalToLocal(initialPosition);
    itemSize = item.context.size!;
    _rawDragPosition = initialPosition;
    if (listState.widget.dragBoundaryProvider != null) {
      boundary = listState.widget.dragBoundaryProvider!.call(listState.context);
    } else {
      boundary = DragBoundary.forRectMaybeOf(listState.context);
    }
    dragPosition = _adjustedDragOffset(initialPosition);
    itemExtent = _sizeExtent(itemSize, scrollDirection);
    itemLayoutConstraints = itemRenderBox.constraints;
    scrollable = Scrollable.of(item.context);
  }

  final Axis scrollDirection;
  final _DragItemUpdate? onUpdate;
  final _DragItemCallback? onEnd;
  final _DragItemCallback? onCancel;
  final VoidCallback? onDropCompleted;
  final ReorderItemProxyDecorator? proxyDecorator;
  final TickerProvider tickerProvider;

  late DragBoundaryDelegate<Rect>? boundary;
  late SliverVariableHeightReorderableListState listState;
  late int index;
  late Widget child;
  late Offset dragPosition;
  late Offset dragOffset;
  late Size itemSize;
  late BoxConstraints itemLayoutConstraints;
  late double itemExtent;
  late CapturedThemes capturedThemes;
  ScrollableState? scrollable;
  AnimationController? _proxyAnimation;
  late Offset _rawDragPosition;

  void dispose() {
    _proxyAnimation?.dispose();
  }

  void startDrag() {
    _proxyAnimation =
        AnimationController(vsync: tickerProvider, duration: const Duration(milliseconds: 250))
          ..addStatusListener((AnimationStatus status) {
            if (status.isDismissed) {
              _dropCompleted();
            }
          })
          ..forward();
  }

  @override
  void update(DragUpdateDetails details) {
    final Offset delta = _restrictAxis(details.delta, scrollDirection);
    _rawDragPosition += delta;
    dragPosition = _adjustedDragOffset(_rawDragPosition);
    onUpdate?.call(this, dragPosition, details.delta);
  }

  @override
  void end(DragEndDetails details) {
    _proxyAnimation!.reverse();
    onEnd?.call(this);
  }

  @override
  void cancel() {
    _proxyAnimation?.dispose();
    _proxyAnimation = null;
    onCancel?.call(this);
  }

  Offset _adjustedDragOffset(Offset offset) {
    if (boundary == null) {
      return offset;
    }
    final Offset adjOffset = boundary!
        .nearestPositionWithinBoundary((offset - dragOffset) & itemSize)
        .shift(dragOffset)
        .topLeft;
    return adjOffset;
  }

  void _dropCompleted() {
    _proxyAnimation?.dispose();
    _proxyAnimation = null;
    onDropCompleted?.call();
  }

  Widget createProxy(BuildContext context) {
    return capturedThemes.wrap(
      _DragItemProxy(
        listState: listState,
        index: index,
        size: itemSize,
        constraints: itemLayoutConstraints,
        animation: _proxyAnimation!,
        position: dragPosition - dragOffset - _overlayOrigin(context),
        proxyDecorator: proxyDecorator,
        child: child,
      ),
    );
  }
}

Offset _overlayOrigin(BuildContext context) {
  final OverlayState overlay = Overlay.of(context, debugRequiredFor: context.widget);
  final overlayBox = overlay.context.findRenderObject()! as RenderBox;
  return overlayBox.localToGlobal(Offset.zero);
}

class _DragItemProxy extends StatelessWidget {
  const _DragItemProxy({
    required this.listState,
    required this.index,
    required this.child,
    required this.position,
    required this.size,
    required this.constraints,
    required this.animation,
    required this.proxyDecorator,
  });

  final SliverVariableHeightReorderableListState listState;
  final int index;
  final Widget child;
  final Offset position;
  final Size size;
  final BoxConstraints constraints;
  final AnimationController animation;
  final ReorderItemProxyDecorator? proxyDecorator;

  @override
  Widget build(BuildContext context) {
    final Widget proxyChild = proxyDecorator?.call(child, index, animation.view) ?? child;
    final Offset overlayOrigin = _overlayOrigin(context);

    return MediaQuery(
      data: MediaQuery.of(context).removePadding(removeTop: true),
      child: AnimatedBuilder(
        animation: animation,
        builder: (BuildContext context, Widget? child) {
          Offset effectivePosition = position;
          final Offset? dropPosition = listState._finalDropPosition;
          if (dropPosition != null) {
            effectivePosition = Offset.lerp(
              dropPosition - overlayOrigin,
              effectivePosition,
              Curves.easeOut.transform(animation.value),
            )!;
          }
          return Positioned(
            left: effectivePosition.dx,
            top: effectivePosition.dy,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: OverflowBox(
                minWidth: constraints.minWidth,
                minHeight: constraints.minHeight,
                maxWidth: constraints.maxWidth,
                maxHeight: constraints.maxHeight,
                alignment: listState._scrollDirection == Axis.horizontal
                    ? Alignment.centerLeft
                    : Alignment.topCenter,
                child: child,
              ),
            ),
          );
        },
        child: proxyChild,
      ),
    );
  }
}

double _sizeExtent(Size size, Axis scrollDirection) {
  return switch (scrollDirection) {
    Axis.horizontal => size.width,
    Axis.vertical => size.height,
  };
}

Size _extentSize(double extent, Axis scrollDirection) {
  return switch (scrollDirection) {
    Axis.horizontal => Size(extent, 0),
    Axis.vertical => Size(0, extent),
  };
}

double _offsetExtent(Offset offset, Axis scrollDirection) {
  return switch (scrollDirection) {
    Axis.horizontal => offset.dx,
    Axis.vertical => offset.dy,
  };
}

Offset _extentOffset(double extent, Axis scrollDirection) {
  return switch (scrollDirection) {
    Axis.horizontal => Offset(extent, 0.0),
    Axis.vertical => Offset(0.0, extent),
  };
}

Offset _restrictAxis(Offset offset, Axis scrollDirection) {
  return switch (scrollDirection) {
    Axis.horizontal => Offset(offset.dx, 0.0),
    Axis.vertical => Offset(0.0, offset.dy),
  };
}

@optionalTypeArgs
class _ReorderableItemGlobalKey extends GlobalObjectKey {
  const _ReorderableItemGlobalKey(this.subKey, this.index, this.state) : super(subKey);

  final Key subKey;
  final int index;
  final SliverVariableHeightReorderableListState state;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is _ReorderableItemGlobalKey &&
        other.subKey == subKey &&
        other.index == index &&
        other.state == state;
  }

  @override
  int get hashCode => Object.hash(subKey, index, state);
}

@optionalTypeArgs
class _VariableHeightReorderableListChildGlobalKey extends GlobalObjectKey {
  const _VariableHeightReorderableListChildGlobalKey(this.subKey, this.state) : super(subKey);

  final Key subKey;
  final State state;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is _VariableHeightReorderableListChildGlobalKey &&
        other.subKey == subKey &&
        other.state == state;
  }

  @override
  int get hashCode => Object.hash(subKey, state);
}
