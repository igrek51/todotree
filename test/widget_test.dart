import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:todotree/app/app.dart';
import 'package:todotree/app/factory.dart';
import 'package:todotree/home/home_widget.dart';

void main() {
  testWidgets('renders the tree browser shell', (WidgetTester tester) async {
    final appFactory = AppFactory()..create();

    await tester.pumpWidget(AppWidget(appFactory: appFactory));
    await tester.pump();

    expect(find.byType(HomeWidget), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });
}
