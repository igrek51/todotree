import 'dart:io';

import 'package:flutter/services.dart';
import 'package:todotree/services/info_service.dart';
import 'package:todotree/node_model/tree_node.dart';
import 'package:todotree/database/tree_storage.dart';
import 'package:todotree/database/yaml_tree_deserializer.dart';
import 'package:todotree/util/logger.dart';

const Duration _itemEditLocalBackupMinInterval = Duration(seconds: 10);

class TreeTraverser {
  TreeStorage treeStorage;

  TreeNode rootNode = cRootNode;
  TreeNode currentParent = cRootNode;
  bool _unsavedChanges = false;
  bool get unsavedChanges => _unsavedChanges;
  set unsavedChanges(bool value) {
    if (value) {
      _editRevision++;
    }
    _unsavedChanges = value;
  }
  bool unsavedExternalBackups = false;
  bool discardingChanges = false;
  TreeNode? focusNode;
  Set<int> selectedIndexes = {};
  Map<TreeNode, TreeNode> target2link = {}; // history of opened links

  Future<void> _saveQueue = Future.value();
  int _saveRequestId = 0;
  int _editRevision = 0;

  TreeTraverser(this.treeStorage);

  void reset() {
    rootNode = cRootNode;
    currentParent = rootNode;
    unsavedChanges = false;
    _editRevision++;
    unsavedExternalBackups = false;
    focusNode = null;
    selectedIndexes.clear();
    target2link.clear();
  }

  Future<void> load() async {
    final value = await treeStorage.readDbTree();
    reset();
    rootNode = value;
    currentParent = value;
  }

  Future<void> loadFromFile(File file) async {
    final value = await treeStorage.readDbTree(file: file);
    reset();
    rootNode = value;
    currentParent = value;
    unsavedChanges = true;
  }

  Future<void> loadFromString(String content) async {
    final value = YamlTreeDeserializer().deserializeTree(content);
    reset();
    rootNode = value;
    currentParent = value;
    unsavedChanges = true;
  }

  Future<void> save() => _save(includeExternalBackups: true, localBackupMinInterval: null);

  Future<void> saveOnItemEdit() => _save(
        includeExternalBackups: false,
        localBackupMinInterval: _itemEditLocalBackupMinInterval,
      );

  Future<void> _save({required bool includeExternalBackups, Duration? localBackupMinInterval}) async {
    final requestId = ++_saveRequestId;
    final revision = _editRevision;
    final result = _saveQueue.then((_) => treeStorage.writeDbTree(
          rootNode,
          includeExternalBackups: includeExternalBackups,
          localBackupMinInterval: localBackupMinInterval,
        ));
    _saveQueue = result.then<void>((_) {}, onError: (Object _) {});
    await result;
    if (requestId == _saveRequestId && revision == _editRevision) {
      unsavedChanges = false;
      unsavedExternalBackups = !includeExternalBackups;
    }
  }

  Future<void> saveIfChanged() async {
    if (!unsavedChanges && !unsavedExternalBackups) {
      logger.debug('No changes to save');
      return;
    }
    if (discardingChanges) return;
    await save();
  }

  void exitDiscardingChanges() {
    discardingChanges = true;
    SystemNavigator.pop();
  }

  List<TreeNode> get childNodes => currentParent.children;

  bool isPositionBeyond(int position) =>
      position >= currentParent.children.length;

  bool isItemAtPosition(int position) =>
      position >= 0 && position < currentParent.size;

  TreeNode getChild(int position) => currentParent.getChild(position);

  int? getChildIndex(TreeNode item) {
    final index = currentParent.children.indexOf(item);
    if (index == -1) return null;
    return index;
  }

  void addChildToCurrent(TreeNode item, {int? position}) {
    final nPosision = position ?? currentParent.size;
    item.parent = currentParent;
    unsavedChanges = true;
    currentParent.insertAt(nPosision, item);
    focusNode = item;
  }

  void addChildToNode(TreeNode parent, TreeNode child, {int? position}) {
    final nPosision = position ?? parent.size;
    child.parent = parent;
    unsavedChanges = true;
    parent.insertAt(nPosision, child);
    focusNode = child;
  }

  void removeFromCurrent(TreeNode item) {
    currentParent.remove(item);
    item.parent = null;
    unsavedChanges = true;
    focusNode = null;
  }

  void removeFromParent(TreeNode item, TreeNode parent) {
    parent.remove(item);
    item.parent = null;
    unsavedChanges = true;
  }

  void goUp() {
    target2link.remove(currentParent);
    focusNode = currentParent;
    if (currentParent == rootNode) {
      throw NoSuperItemException();
    } else {
      if (currentParent.parent != null) {
        currentParent = currentParent.parent!;
      } else {
        throw ArgumentError('null parent');
      }
    }
  }

  void goBack() { // go back to the previous node, taking links into account
    // if item was reached from link - go back to link parent
    if (target2link.containsKey(currentParent)) {
      final link = target2link[currentParent]!;
      target2link.remove(currentParent);
      var parent = link.parent;
      if (parent != null) {
        focusNode = link;
        goTo(parent);
      }
    } else {
      target2link.remove(currentParent);
      goUp();
    }
  }

  void goInto(int childIndex) {
    final item = currentParent.getChild(childIndex);
    goTo(item);
  }

  void goTo(TreeNode child) {
    currentParent = child;
  }

  void goToRoot() {
    currentParent = rootNode;
    focusNode = null;
    target2link.clear();
  }

  void goToLinkTarget(TreeNode link) {
    final target = findLinkTarget(link.name);
    if (target == null) {
      InfoService.error('Link is broken: ${link.displayTargetPath}');
    } else {
      target2link[target] = link;
      goTo(target);
    }
  }

  void locateLinkTarget(TreeNode link) {
    final target = findLinkTarget(link.name);
    if (target == null) return InfoService.error('Link is broken: ${link.displayTargetPath}');
    final targetParent = target.parent;
    if (targetParent == null) return InfoService.error('Link target has no parent');
    focusNode = target;
    goTo(targetParent);
  }

  bool get selectionMode => selectedIndexes.isNotEmpty;

  void cancelSelection() {
    selectedIndexes.clear();
  }

  void setItemSelected(int position, bool selected) {
    if (selected) {
      selectedIndexes.add(position);
    } else {
      selectedIndexes.remove(position);
    }
  }

  bool isItemSelected(int position) => selectedIndexes.contains(position);

  void toggleItemSelected(int position) {
    setItemSelected(position, !isItemSelected(position));
  }

  void selectAll() {
    selectedIndexes.clear();
    for (var i = 0; i < currentParent.size; i++) {
      selectedIndexes.add(i);
    }
  }

  TreeNode? findLinkTarget(String targetPath) {
    final paths = targetPath.split('\t');
    TreeNode current = rootNode;
    for (final path in paths) {
      final found = current.findChildByName(path, lenient: true);
      if (found == null) return null;
      current = found;
    }
    return current;
  }

  String displayLinkName(TreeNode link) {
    final target = findLinkTarget(link.name);
    if (target == null) {
      return link.displayTargetPath;
    } else {
      return target.name;
    }
  }

  int linkChildrenSize(TreeNode link) {
    final target = findLinkTarget(link.name);
    if (target == null) {
      return 0;
    } else {
      return target.size;
    }
  }
}

class NoSuperItemException implements Exception {
  NoSuperItemException();
}
