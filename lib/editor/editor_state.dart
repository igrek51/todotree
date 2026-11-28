import 'package:material_ui/material_ui.dart';

import 'package:todotree/node_model/tree_node.dart';

class EditorState extends ChangeNotifier {

  TextEditingController editTextController = TextEditingController();
  FocusNode textEditFocus = FocusNode();
  TreeNode? editedNode;
  int? newItemPosition;
  bool numericKeyboard = false;

  void notify() {
    notifyListeners();
  }
}
