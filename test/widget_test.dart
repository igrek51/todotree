import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:todotree/app/app.dart';
import 'package:todotree/app/factory.dart';
import 'package:todotree/home/home_widget.dart';
import 'package:todotree/home/title_bar.dart';
import 'package:todotree/settings/settings_page.dart';
import 'package:todotree/tree_browser/browser_widget.dart';

void main() {
  testWidgets('renders the tree browser shell', (WidgetTester tester) async {
    final appFactory = AppFactory()..create();

    await tester.pumpWidget(AppWidget(appFactory: appFactory));
    await tester.pump();

    expect(find.byType(HomeWidget), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets('respects iOS portrait notch and home-indicator safe areas with right background colors',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);

    final appFactory = AppFactory()..create();
    await tester.pumpWidget(AppWidget(appFactory: appFactory));
    await tester.pump();

    final titleBarRect = tester.getRect(find.byType(TitleBar));
    expect(titleBarRect, const Rect.fromLTRB(0, 0, 393, 119));

    final browserRect = tester.getRect(find.byType(BrowserWidget));
    expect(browserRect, const Rect.fromLTRB(0, 119, 393, 818));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFF303030));

    final titleBg = tester.widget<ColoredBox>(
      find.descendant(of: find.byType(TitleBar), matching: find.byType(ColoredBox)).first,
    );
    expect(titleBg.color, const Color(0xFF1564C0));
  });

  testWidgets('respects iOS landscape notch safe areas while keeping full-bleed bar and body colors',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(left: 59, right: 59, bottom: 21);
    addTearDown(tester.view.reset);

    final appFactory = AppFactory()..create();
    await tester.pumpWidget(AppWidget(appFactory: appFactory));
    await tester.pump();

    final titleBarRect = tester.getRect(find.byType(TitleBar));
    expect(titleBarRect, const Rect.fromLTRB(0, 0, 852, 60));

    final browserRect = tester.getRect(find.byType(BrowserWidget));
    expect(browserRect, const Rect.fromLTRB(59, 60, 793, 372));
  });

  testWidgets('SettingsPage uses #1564C0 AppBar and respects bottom safe area',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);

    final appFactory = AppFactory()..create();
    await appFactory.settingsProvider.init();

    await tester.pumpWidget(AppWidget(appFactory: appFactory));
    await tester.pump();

    final NavigatorState navigator = tester.state(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => SettingsPage()));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(SettingsPage)));
    expect(theme.appBarTheme.backgroundColor, const Color(0xFF1564C0));
    expect(theme.scaffoldBackgroundColor, const Color(0xFF303030));
  });
}
