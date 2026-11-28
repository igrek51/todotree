import 'package:material_ui/material_ui.dart';

class HomeState extends ChangeNotifier {

  HomePageView pageView = HomePageView.treeBrowser;

  void notify() {
    notifyListeners();
  }
}

enum HomePageView { treeBrowser, itemEditor }
