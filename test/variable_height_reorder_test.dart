import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:todotree/app/app.dart';
import 'package:todotree/app/factory.dart';
import 'package:todotree/components/variable_height_reorderable_list.dart';
import 'package:todotree/node_model/tree_node.dart';
import 'package:todotree/tree_browser/plus_item.dart';

Widget _buildTestList({
  required List<(String id, double height)> items,
  required void Function(int oldIndex, int newIndex) onReorderItem,
  Widget? footer,
}) {
  return MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          return VariableHeightReorderableList.builder(
            itemCount: items.length,
            onReorderItem: (int oldIndex, int newIndex) {
              onReorderItem(oldIndex, newIndex);
              setState(() {
                final moved = items.removeAt(oldIndex);
                items.insert(newIndex, moved);
              });
            },
            footer: footer,
            itemBuilder: (BuildContext context, int index) {
              final (id, height) = items[index];
              return SizedBox(
                key: ValueKey<String>(id),
                height: height,
                child: Row(
                  children: [
                    VariableHeightReorderableDragStartListener(
                      index: index,
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Icon(Icons.unfold_more, key: Key('handle-$id')),
                        ),
                      ),
                    ),
                    Expanded(child: Text(id)),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

List<ReorderItemLayout> _simulateVisualLayouts({
  required List<double> heights,
  required int dragIndex,
  required int insertIndex,
}) {
  final double dragHeight = heights[dragIndex];
  final layouts = <ReorderItemLayout>[];
  double y = 0;
  for (int i = 0; i < heights.length; i++) {
    final double baseStart = y;
    y += heights[i];
    if (i == dragIndex) continue;
    double shift = 0;
    if (insertIndex < dragIndex && i < dragIndex && i >= insertIndex) {
      shift = dragHeight;
    } else if (insertIndex > dragIndex && i > dragIndex && i < insertIndex) {
      shift = -dragHeight;
    }
    layouts.add(ReorderItemLayout(index: i, start: baseStart + shift, extent: heights[i]));
  }
  return layouts;
}

void main() {
  group('computeVariableHeightInsertIndex', () {
    test('swaps upward monotonically at exact h_A/2 + h_B/2 * 0.6 thresholds with zero oscillation', () {
      const heights = <double>[48, 48, 240, 48];
      const int dragIndex = 2;
      int currentInsert = dragIndex;

      // Initial center of item 2 is 96 + 120 = 216.
      // Item 1: [48, 96] (mid 72, slack 9.6) -> threshold 81.6 (dy = 134.4 = 120 + 24 * 0.6).
      // Item 0: [0, 48] (mid 24, slack 9.6) -> threshold 33.6 (dy = 182.4).
      for (double proxyCenter = 216; proxyCenter >= -50; proxyCenter -= 1) {
        final mounted = _simulateVisualLayouts(
          heights: heights,
          dragIndex: dragIndex,
          insertIndex: currentInsert,
        );
        final int next = computeVariableHeightInsertIndex(
          dragIndex: dragIndex,
          currentInsertIndex: currentInsert,
          proxyCenter: proxyCenter,
          dragExtent: heights[dragIndex],
          mountedItems: mounted,
        );
        expect(next, lessThanOrEqualTo(currentInsert), reason: 'Must not flip back at proxyCenter=$proxyCenter');
        if (proxyCenter < 33.6) {
          expect(next, 0);
        } else if (proxyCenter < 81.6) {
          expect(next, 1);
        } else {
          expect(next, 2);
        }
        currentInsert = next;
      }
    });

    test('maintains hysteresis after tall item swaps above small item', () {
      // A: [0, 48] (mid 24, slack 9.6 -> 33.6), B: [48, 288] (h=240, mid 168)
      const heights = <double>[48, 240];
      const int dragIndex = 1;

      // Before swap: crossing 33.6 (dy = 134.4) moves B to index 0
      final int insert = computeVariableHeightInsertIndex(
        dragIndex: dragIndex,
        currentInsertIndex: 1,
        proxyCenter: 33,
        dragExtent: 240,
        mountedItems: _simulateVisualLayouts(heights: heights, dragIndex: dragIndex, insertIndex: 1),
      );
      expect(insert, 0);

      // After swap, A is visually at [240, 288] (mid 264, downward threshold 254.4).
      // Moving back down anywhere up to 254.4 keeps B at index 0.
      final shiftedLayouts = _simulateVisualLayouts(heights: heights, dragIndex: dragIndex, insertIndex: 0);
      for (final double center in <double>[34, 120, 200, 254]) {
        expect(
          computeVariableHeightInsertIndex(
            dragIndex: dragIndex,
            currentInsertIndex: 0,
            proxyCenter: center,
            dragExtent: 240,
            mountedItems: shiftedLayouts,
          ),
          0,
          reason: 'Should stay at 0 within hysteresis band at proxyCenter=$center',
        );
      }

      // Crossing A's shifted downward threshold (254.4) swaps B back to index 1.
      expect(
        computeVariableHeightInsertIndex(
          dragIndex: dragIndex,
          currentInsertIndex: 0,
          proxyCenter: 255,
          dragExtent: 240,
          mountedItems: shiftedLayouts,
        ),
        1,
      );
    });

    test('never oscillates when dragging a small item slowly over a much taller item', () {
      // Small item (48px) dragged over a very tall item (400px, > 8x taller).
      const heights = <double>[400, 48];
      const int dragIndex = 1;
      int currentInsert = 1;
      int transitions = 0;

      for (double proxyCenter = 424; proxyCenter >= 0; proxyCenter -= 1) {
        final mounted = _simulateVisualLayouts(
          heights: heights,
          dragIndex: dragIndex,
          insertIndex: currentInsert,
        );
        final int next = computeVariableHeightInsertIndex(
          dragIndex: dragIndex,
          currentInsertIndex: currentInsert,
          proxyCenter: proxyCenter,
          dragExtent: heights[dragIndex],
          mountedItems: mounted,
        );
        expect(next, lessThanOrEqualTo(currentInsert), reason: 'Oscillation at proxyCenter=$proxyCenter');
        if (next != currentInsert) {
          transitions++;
          currentInsert = next;
        }
      }
      expect(transitions, 1);
      expect(currentInsert, 0);
    });

    test('swaps downward symmetrically at h_A/2 + h_B/2 * 0.6 and handles brisk jumps', () {
      // Dragged: [0, 240] (mid 120), C: [240, 288] (mid 264, slack 9.6 -> 254.4), D: [288, 336] (mid 312 -> 302.4)
      const mounted = <ReorderItemLayout>[
        ReorderItemLayout(index: 1, start: 240, extent: 48),
        ReorderItemLayout(index: 2, start: 288, extent: 48),
      ];

      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 0,
          currentInsertIndex: 0,
          proxyCenter: 253, // dy = 133 < 134.4
          dragExtent: 240,
          mountedItems: mounted,
        ),
        0,
      );
      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 0,
          currentInsertIndex: 0,
          proxyCenter: 256, // dy = 136 > 134.4 (and < 139.2)
          dragExtent: 240,
          mountedItems: mounted,
        ),
        2,
      );
      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 0,
          currentInsertIndex: 0,
          proxyCenter: 320, // brisk jump past both C and D
          dragExtent: 240,
          mountedItems: mounted,
        ),
        3,
      );
    });

    test('canonicalizes dragIndex + 1 back to dragIndex when returning from below', () {
      // B (dragIndex 0, h=240) moved past C (index 1, h=48), so currentInsertIndex = 2.
      // C is visually shifted to [0, 48] (mid 24, threshold 28.8).
      const mounted = <ReorderItemLayout>[
        ReorderItemLayout(index: 1, start: 0, extent: 48),
        ReorderItemLayout(index: 2, start: 288, extent: 48),
      ];

      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 0,
          currentInsertIndex: 2,
          proxyCenter: 25,
          dragExtent: 240,
          mountedItems: mounted,
        ),
        0,
      );
    });

    test('supports reversed lists with loosened thresholds', () {
      // Reversed vertical: index 0 is at bottom [352, 400] (mid 376, threshold 366.4),
      // index 1 is [304, 352] (mid 328, threshold 318.4), dragIndex 2 is [64, 304] (mid 184).
      const mounted = <ReorderItemLayout>[
        ReorderItemLayout(index: 0, start: 352, extent: 48),
        ReorderItemLayout(index: 1, start: 304, extent: 48),
      ];

      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 2,
          currentInsertIndex: 2,
          proxyCenter: 317,
          dragExtent: 240,
          mountedItems: mounted,
          reverse: true,
        ),
        2,
      );
      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 2,
          currentInsertIndex: 2,
          proxyCenter: 320,
          dragExtent: 240,
          mountedItems: mounted,
          reverse: true,
        ),
        1,
      );
      expect(
        computeVariableHeightInsertIndex(
          dragIndex: 2,
          currentInsertIndex: 2,
          proxyCenter: 368,
          dragExtent: 240,
          mountedItems: mounted,
          reverse: true,
        ),
        0,
      );
    });
  });

  group('VariableHeightReorderableList widget', () {
    testWidgets('requires dragging by h_drag/2 + h_neighbor/2 * 0.6 upward and downward',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('A', 48.0),
        ('B', 240.0),
        ('C', 48.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      // Upward threshold = 240/2 + (48/2) * 0.6 = 134.4px.
      // Drag up 130px (< 134.4px): must NOT swap A and B.
      var bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      var gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -130));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['A', 'B', 'C']);

      // Drag up 136px (> 134.4px, and < 139.2px): MUST swap B above A.
      bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -136));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['B', 'A', 'C']);

      // Drag B down by 130px (< 134.4px): must NOT swap B below A.
      bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 130));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['B', 'A', 'C']);

      // Drag B down by 136px (> 134.4px, and < 139.2px): MUST swap B below A.
      bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 136));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['A', 'B', 'C']);
    });

    testWidgets('hysteresis keeps tall item above small item when relaxing back into the top gap',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('A', 48.0),
        ('B', 240.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      final bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      final gesture = await tester.startGesture(bHandle);
      await tester.pump();

      // Drag B up by 150px (> 144px) so A shifts down to [240, 288] (mid 264).
      await gesture.moveBy(const Offset(0, -150));
      await tester.pump(const Duration(milliseconds: 300));

      // Relax B back down by 100px (proxyCenter ~ 118, well below 264): B must stay at index 0.
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 300));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.map((e) => e.$1).toList(), ['B', 'A']);
    });

    testWidgets('equal-height items swap after dragging h_A/2 + h_B/2 * 0.6 (38.4px for 48px rows)',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('A', 48.0),
        ('B', 48.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      // Drag up 35px (< 38.4px): stays [A, B]
      var bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      var gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -35));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['A', 'B']);

      // Drag up 40px (> 38.4px, and < 43.2px): swaps to [B, A]
      bHandle = tester.getCenter(find.byKey(const Key('handle-B')));
      gesture = await tester.startGesture(bHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['B', 'A']);
    });

    testWidgets('dragging a tall item slowly up over smaller items does not oscillate and drops at index 0',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('small-0', 48.0),
        ('small-1', 48.0),
        ('tall-2', 240.0),
      ];
      final reorderEvents = <(int, int)>[];

      await tester.pumpWidget(
        _buildTestList(
          items: items,
          onReorderItem: (oldIndex, newIndex) => reorderEvents.add((oldIndex, newIndex)),
        ),
      );
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-2')));
      final small0StartTop = tester.getTopLeft(find.byKey(const ValueKey('small-0'))).dy;
      final small1StartTop = tester.getTopLeft(find.byKey(const ValueKey('small-1'))).dy;

      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();

      int small1Transitions = 0;
      int small0Transitions = 0;
      bool prevSmall1Shifted = false;
      bool prevSmall0Shifted = false;

      // tall-2 center starts at 216; small-1 center=72 (dy=-144), small-0 center=24 (dy=-192).
      // Drag up 210px in 5px steps (proxyCenter goes from 216 down to 6).
      for (int step = 1; step <= 42; step++) {
        await gesture.moveBy(const Offset(0, -5));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final s0Shifted = tester.getTopLeft(find.byKey(const ValueKey('small-0'))).dy > small0StartTop + 10;
        final s1Shifted = tester.getTopLeft(find.byKey(const ValueKey('small-1'))).dy > small1StartTop + 10;
        if (s0Shifted != prevSmall0Shifted) {
          small0Transitions++;
          prevSmall0Shifted = s0Shifted;
        }
        if (s1Shifted != prevSmall1Shifted) {
          small1Transitions++;
          prevSmall1Shifted = s1Shifted;
        }
      }

      expect(small1Transitions, 1, reason: 'small-1 should shift down once with zero oscillation');
      expect(small0Transitions, 1, reason: 'small-0 should shift down once with zero oscillation');
      expect(prevSmall0Shifted, isTrue);
      expect(prevSmall1Shifted, isTrue);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(reorderEvents, [(2, 0)]);
      expect(items.map((e) => e.$1).toList(), ['tall-2', 'small-0', 'small-1']);
    });

    testWidgets('dragging a tall item up between two smaller items drops accurately at index 1',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('small-0', 48.0),
        ('small-1', 48.0),
        ('tall-2', 240.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-2')));
      // Move up 160px: proxyCenter moves from 216 to 56 (between small-0 mid 24 and small-1 mid 72)
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -160));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.map((e) => e.$1).toList(), ['small-0', 'tall-2', 'small-1']);
    });

    testWidgets('brisk upward drag of a tall item past smaller items reorders to index 0',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('small-0', 48.0),
        ('small-1', 48.0),
        ('tall-2', 240.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-2')));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      // Single brisk jump up 205px (proxyCenter 216 -> 11 < small-0 mid 24)
      await gesture.moveBy(const Offset(0, -205));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.map((e) => e.$1).toList(), ['tall-2', 'small-0', 'small-1']);
    });

    testWidgets('brisk downward drag of a tall item past smaller items reorders to last index',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('tall-0', 240.0),
        ('small-1', 48.0),
        ('small-2', 48.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-0')));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      // Single brisk jump down 200px (proxyCenter 120 -> 320 > small-2 mid 312)
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.map((e) => e.$1).toList(), ['small-1', 'small-2', 'tall-0']);
    });

    testWidgets('dragging a small item up and down across a tall item uses h_B/2 + h_A/2',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('tall-0', 240.0),
        ('small-1', 48.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      // Required distance = 240/2 + 48/2 = 144px
      var handleCenter = tester.getCenter(find.byKey(const Key('handle-small-1')));
      var gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -150));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['small-1', 'tall-0']);

      // Drag small-1 back down past tall-0's center (48 + 120 = 168; start center 24 -> dy > 144)
      handleCenter = tester.getCenter(find.byKey(const Key('handle-small-1')));
      gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(items.map((e) => e.$1).toList(), ['tall-0', 'small-1']);
    });

    testWidgets('dragging an item down past a neighbor and back up past its shifted center returns home',
        (WidgetTester tester) async {
      final items = <(String id, double height)>[
        ('tall-0', 200.0),
        ('small-1', 48.0),
        ('small-2', 48.0),
      ];
      final reorderEvents = <(int, int)>[];

      await tester.pumpWidget(
        _buildTestList(
          items: items,
          onReorderItem: (oldIndex, newIndex) => reorderEvents.add((oldIndex, newIndex)),
        ),
      );
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-0')));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      // tall-0 center 100 -> 230 (> small-1 mid 224), small-1 shifts up to [0, 48] (mid 24).
      await gesture.moveBy(const Offset(0, 130));
      await tester.pump(const Duration(milliseconds: 100));
      // Drag back up past small-1's new mid (24): proxyCenter 230 -> 20 (< 24).
      await gesture.moveBy(const Offset(0, -210));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(reorderEvents, isEmpty);
      expect(items.map((e) => e.$1).toList(), ['tall-0', 'small-1', 'small-2']);
    });

    testWidgets('dragging an item taller than the viewport succeeds without auto-scroller assertion error',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(450, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final items = <(String id, double height)>[
        ('small-0', 48.0),
        ('giant-1', 700.0),
      ];

      await tester.pumpWidget(
        _buildTestList(items: items, onReorderItem: (_, _) {}),
      );
      await tester.pumpAndSettle();

      // giant-1 center = 48 + 350 = 398, small-0 center = 24 -> dy = -380 crosses 24.
      final handleCenter = tester.getCenter(find.byKey(const Key('handle-giant-1')));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -380));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.map((e) => e.$1).toList(), ['giant-1', 'small-0']);
    });

    testWidgets('auto-scrolls upward when dragging a tall item from the bottom of a long scrollable list',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(450, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      final items = <(String id, double height)>[
        for (int i = 0; i < 12; i++) ('small-$i', 50.0),
        ('tall-12', 200.0),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return VariableHeightReorderableList.builder(
                  scrollController: scrollController,
                  itemCount: items.length,
                  onReorderItem: (int oldIndex, int newIndex) {
                    setState(() {
                      final moved = items.removeAt(oldIndex);
                      items.insert(newIndex, moved);
                    });
                  },
                  itemBuilder: (BuildContext context, int index) {
                    final (id, height) = items[index];
                    return SizedBox(
                      key: ValueKey<String>(id),
                      height: height,
                      child: Row(
                        children: [
                          VariableHeightReorderableDragStartListener(
                            index: index,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Icon(Icons.unfold_more, key: Key('handle-$id')),
                              ),
                            ),
                          ),
                          Expanded(child: Text(id)),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();

      final handleCenter = tester.getCenter(find.byKey(const Key('handle-tall-12')));
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();

      // Drag handle near the top edge of the 400px viewport to trigger upward auto-scroll
      await gesture.moveTo(const Offset(24, 5));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await gesture.up();
      await tester.pumpAndSettle();

      expect(items.first.$1, 'tall-12');
    });
  });

  group('ToDo Tree AppWidget variable-height reordering', () {
    testWidgets('dragging a tall multi-line TreeNode upward past shorter node centers reorders it to the top',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final appFactory = AppFactory()..create();
      await appFactory.settingsProvider.init();

      final root = TreeNode.rootNode();
      final short1 = TreeNode.textNode('Short 1');
      final short2 = TreeNode.textNode('Short 2');
      final tall = TreeNode.textNode(
        'Tall item line 1\nline 2\nline 3\nline 4\nline 5\nline 6\nline 7\nline 8\nline 9\nline 10',
      );
      root.add(short1);
      root.add(short2);
      root.add(tall);
      appFactory.treeTraverser.rootNode = root;
      appFactory.treeTraverser.currentParent = root;
      appFactory.browserController.renderAll();

      tester.view.physicalSize = const Size(450, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(AppWidget(appFactory: appFactory));
      await tester.pumpAndSettle();

      final handles = find.byIcon(Icons.unfold_more);
      final tallHandle = tester.getCenter(handles.at(2));
      final short1Handle = tester.getCenter(handles.at(0));

      final gesture = await tester.startGesture(tallHandle);
      await tester.pump();
      const int steps = 20;
      // Move just past short1's center (short1Handle.dy - 5)
      final double totalDy = (short1Handle.dy - 5) - tallHandle.dy;
      for (int i = 1; i <= steps; i++) {
        await gesture.moveBy(Offset(0, totalDy / steps));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        appFactory.treeTraverser.currentParent.children.map((n) => n.name.split('\n').first).toList(),
        ['Tall item line 1', 'Short 1', 'Short 2'],
      );
      expect(appFactory.treeTraverser.unsavedChanges, isTrue);
    });

    testWidgets('dragging a node downward keeps PlusItemWidget fixed below the list',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final appFactory = AppFactory()..create();
      await appFactory.settingsProvider.init();

      final root = TreeNode.rootNode();
      final first = TreeNode.textNode('First\nline 2\nline 3\nline 4\nline 5');
      final second = TreeNode.textNode('Second');
      root.add(first);
      root.add(second);
      appFactory.treeTraverser.rootNode = root;
      appFactory.treeTraverser.currentParent = root;
      appFactory.browserController.renderAll();

      tester.view.physicalSize = const Size(450, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(AppWidget(appFactory: appFactory));
      await tester.pumpAndSettle();

      final plusTopBefore = tester.getTopLeft(find.byType(PlusItemWidget)).dy;
      final handles = find.byIcon(Icons.unfold_more);
      final firstHandle = tester.getCenter(handles.at(0));
      final secondHandle = tester.getCenter(handles.at(1));

      final gesture = await tester.startGesture(firstHandle);
      await tester.pump();
      await gesture.moveBy(Offset(0, (secondHandle.dy + 5) - firstHandle.dy));
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.getTopLeft(find.byType(PlusItemWidget)).dy, plusTopBefore);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        appFactory.treeTraverser.currentParent.children.map((n) => n.name.split('\n').first).toList(),
        ['Second', 'First'],
      );
    });

    testWidgets('multi-selection drag reordering works with variable-height nodes',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final appFactory = AppFactory()..create();
      await appFactory.settingsProvider.init();

      final root = TreeNode.rootNode();
      final a = TreeNode.textNode('A');
      final b = TreeNode.textNode('B\n2\n3\n4\n5\n6');
      final c = TreeNode.textNode('C');
      root.add(a);
      root.add(b);
      root.add(c);
      appFactory.treeTraverser.rootNode = root;
      appFactory.treeTraverser.currentParent = root;
      appFactory.browserController.onToggleSelectedNode(1);
      appFactory.browserController.onToggleSelectedNode(2);
      appFactory.browserController.renderAll();

      tester.view.physicalSize = const Size(450, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(AppWidget(appFactory: appFactory));
      await tester.pumpAndSettle();

      final checkboxes = find.byType(Checkbox);
      final bCheckbox = tester.getCenter(checkboxes.at(1));
      final aCheckbox = tester.getCenter(checkboxes.at(0));

      final gesture = await tester.startGesture(bCheckbox);
      await tester.pump();
      await gesture.moveBy(Offset(0, (aCheckbox.dy - 5) - bCheckbox.dy));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        appFactory.treeTraverser.currentParent.children.map((n) => n.name.split('\n').first).toList(),
        ['B', 'C', 'A'],
      );
      expect(appFactory.treeTraverser.selectionMode, isFalse);
    });
  });
}
