import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:todotree/editor/editor_widget.dart';
import 'package:todotree/home/home_controller.dart';
import 'package:todotree/home/home_state.dart';
import 'package:todotree/home/title_bar.dart';
import 'package:todotree/tree_browser/browser_widget.dart';

class HomeWidget extends StatelessWidget {
  const HomeWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final homeState = context.watch<HomeState>();
    final aHomeController = Provider.of<HomeController>(context, listen: false);
    Widget bodyContent;
    if (homeState.pageView == HomePageView.treeBrowser) {
      bodyContent = BrowserWidget();
    } else {
      bodyContent = EditorWidget();
    }

    const bodyBackgroundColor = Color(0xFF303030);
    final statusBarColor = Theme.of(context).colorScheme.primary;

    final scaffold = Scaffold(
      backgroundColor: bodyBackgroundColor,
      body: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TitleBar(),
          Expanded(
            child: ColoredBox(
              color: bodyBackgroundColor,
              child: SafeArea(
                top: false,
                child: bodyContent,
              ),
            ),
          ),
        ],
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        await aHomeController.goBackOrExit();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: statusBarColor,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: bodyBackgroundColor,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
        child: scaffold,
      ),
    );
  }
}
