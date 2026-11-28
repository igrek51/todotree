import 'package:material_ui/material_ui.dart';

class CursorState extends ChangeNotifier {
  bool cursorNavigator = false;
  bool cursorNavigatorCollapsed = true;

  void notify() {
    notifyListeners();
  }
}
