import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:todotree/app/app_lifecycle.dart';
import 'package:todotree/database/backup_manager.dart';
import 'package:todotree/database/tree_storage.dart';
import 'package:todotree/editor/editor_controller.dart';
import 'package:todotree/editor/editor_state.dart';
import 'package:todotree/home/home_state.dart';
import 'package:todotree/node_model/tree_node.dart';
import 'package:todotree/services/clipboard_manager.dart';
import 'package:todotree/services/remote_service.dart';
import 'package:todotree/services/tree_traverser.dart';
import 'package:todotree/settings/settings_provider.dart';
import 'package:todotree/tree_browser/browser_controller.dart';
import 'package:todotree/tree_browser/browser_state.dart';

class _SaveCall {
  final bool includeExternalBackups;
  final Duration? localBackupMinInterval;

  _SaveCall(this.includeExternalBackups, this.localBackupMinInterval);
}

class _CountingTreeStorage extends TreeStorage {
  int saveCount = 0;
  final List<_SaveCall> calls = [];

  _CountingTreeStorage(super.backupManager, super.settingsProvider);

  @override
  Future<void> writeDbTree(
    TreeNode root, {
    bool includeExternalBackups = true,
    Duration? localBackupMinInterval,
  }) async {
    saveCount++;
    calls.add(_SaveCall(includeExternalBackups, localBackupMinInterval));
  }
}

class _TestApp {
  final SettingsProvider settings;
  final _CountingTreeStorage storage;
  final TreeTraverser traverser;
  final EditorState editorState;
  final BrowserController browser;
  final EditorController editor;

  _TestApp(this.settings, this.storage, this.traverser, this.editorState, this.browser, this.editor);
}

Future<_TestApp> _createTestApp({required bool saveOnEveryItemEdit}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsProvider();
  await settings.init();
  settings.saveOnEveryItemEdit = saveOnEveryItemEdit;

  final storage = _CountingTreeStorage(BackupManager(), settings);
  final traverser = TreeTraverser(storage);
  final root = TreeNode.rootNode();
  traverser.rootNode = root;
  traverser.currentParent = root;
  final homeState = HomeState();
  final browserState = BrowserState();
  final editorState = EditorState();
  final clipboard = ClipboardManager();
  final remoteService = RemoteService(settings, traverser);
  final lifecycle = AppLifecycle(storage, traverser);
  final browser = BrowserController(
      homeState, browserState, traverser, clipboard, lifecycle, settings, remoteService);
  final editor = EditorController(homeState, editorState, traverser, clipboard, remoteService, settings);
  editor.browserController = browser;
  browser.editorController = editor;
  return _TestApp(settings, storage, traverser, editorState, browser, editor);
}

void main() {
  test('saveOnEveryItemEdit is disabled by default', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.init();

    expect(settings.saveOnEveryItemEdit, isFalse);
  });

  test('does not persist on Save & Next when the setting is disabled', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: false);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'first';
    app.editor.saveAndAddNext();
    await pumpEventQueue();

    expect(app.traverser.rootNode.children.single.name, 'first');
    expect(app.traverser.unsavedChanges, isTrue);
    expect(app.storage.saveCount, 0);
  });

  test('persists after each confirmed single item edit when enabled', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: true);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'first';
    app.editor.saveAndAddNext();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);
    expect(app.storage.calls.single.includeExternalBackups, isFalse);
    expect(app.storage.calls.single.localBackupMinInterval, const Duration(seconds: 10));
    expect(app.traverser.unsavedChanges, isFalse);
    expect(app.traverser.unsavedExternalBackups, isTrue);

    app.editorState.editTextController.text = 'second';
    app.editor.saveAndAddNext();
    await pumpEventQueue();
    expect(app.storage.saveCount, 2);
    expect(app.traverser.rootNode.children.map((e) => e.name).toList(), ['first', 'second']);
    expect(app.traverser.unsavedChanges, isFalse);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'third';
    app.editor.saveAndEnter();
    await pumpEventQueue();
    expect(app.storage.saveCount, 3);
    expect(app.traverser.rootNode.children.first.name, 'third');
  });

  test('full save flushes deferred external backups after item-edit save', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: true);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'first';
    app.editor.saveAndAddNext();
    await pumpEventQueue();
    expect(app.traverser.unsavedChanges, isFalse);
    expect(app.traverser.unsavedExternalBackups, isTrue);

    await app.traverser.saveIfChanged();
    await pumpEventQueue();

    expect(app.storage.saveCount, 2);
    expect(app.storage.calls.last.includeExternalBackups, isTrue);
    expect(app.traverser.unsavedChanges, isFalse);
    expect(app.traverser.unsavedExternalBackups, isFalse);
  });

  test('persists and marks dirty when saving an edited node with Save & Next', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: true);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'original';
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);
    final node = app.traverser.rootNode.children.single;

    app.editorState.newItemPosition = null;
    app.editorState.editedNode = node;
    app.editorState.editTextController.text = 'renamed';
    app.editor.saveAndAddNext();

    expect(node.name, 'renamed');
    expect(app.traverser.unsavedChanges, isTrue);
    await pumpEventQueue();
    expect(app.storage.saveCount, 2);
    expect(app.traverser.unsavedChanges, isFalse);
  });

  test('skips auto-save when editor confirmation changes nothing', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: true);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'original';
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);
    final node = app.traverser.rootNode.children.single;

    app.editorState.newItemPosition = null;
    app.editorState.editedNode = node;
    app.editorState.editTextController.text = 'original';
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);

    app.editorState.newItemPosition = null;
    app.editorState.editedNode = node;
    app.editorState.editTextController.text = 'original';
    app.editor.saveAndAddNext();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);

    app.editor.addNodeAt(0);
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);

    app.editor.addNodeAt(0);
    app.editor.saveAndAddNext();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);
  });

  test('persists blank-name deletion and its undo when enabled', () async {
    final app = await _createTestApp(saveOnEveryItemEdit: true);

    app.editor.addNodeAt(0);
    app.editorState.editTextController.text = 'original';
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.storage.saveCount, 1);
    final node = app.traverser.rootNode.children.single;

    app.editorState.newItemPosition = null;
    app.editorState.editedNode = node;
    app.editorState.editTextController.text = '   ';
    app.editor.saveNode();
    await pumpEventQueue();
    expect(app.traverser.rootNode.children, isEmpty);
    expect(app.storage.saveCount, 2);

    app.browser.undoLastOperation();
    await pumpEventQueue();
    expect(app.traverser.rootNode.children.single.name, 'original');
    expect(app.storage.saveCount, 3);
  });
}
