import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:todotree/database/backup_manager.dart';
import 'package:todotree/database/saf_helper.dart';
import 'package:todotree/database/tree_storage.dart';
import 'package:todotree/node_model/tree_node.dart';
import 'package:todotree/settings/settings_provider.dart';

class _FakePathProviderPlatform extends PathProviderPlatform {
  final String supportPath;

  _FakePathProviderPlatform(this.supportPath);

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

class _CountingBackupManager extends BackupManager {
  int localBackups = 0;
  int externalBackups = 0;

  @override
  Future<void> saveLocalBackup(File srcFile) async {
    localBackups++;
  }

  @override
  Future<void> saveExternalBackup(File srcFile, String content, String location, SafHelper safHelper) async {
    externalBackups++;
  }
}

void main() {
  test('item-edit save throttles local backups and defers external backups', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('todotree_storage_test');
    addTearDown(() => dir.delete(recursive: true));
    PathProviderPlatform.instance = _FakePathProviderPlatform(dir.path);

    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.init();
    settings.externalBackupLocation = '/tmp/external-backup';

    final backupManager = _CountingBackupManager();
    final storage = TreeStorage(backupManager, settings);
    final root = TreeNode.rootNode()..add(TreeNode.textNode('first'));

    await storage.writeDbTree(
      root,
      includeExternalBackups: false,
      localBackupMinInterval: const Duration(seconds: 10),
    );
    await pumpEventQueue();

    final dbFile = File('${dir.path}/todo.yaml');
    expect(dbFile.existsSync(), isTrue);
    expect(dbFile.readAsStringSync(), contains('first'));
    expect(backupManager.localBackups, 1);
    expect(backupManager.externalBackups, 0);

    root.children.first.name = 'second';
    await storage.writeDbTree(
      root,
      includeExternalBackups: false,
      localBackupMinInterval: const Duration(seconds: 10),
    );
    await pumpEventQueue();

    expect(dbFile.readAsStringSync(), contains('second'));
    expect(backupManager.localBackups, 1);
    expect(backupManager.externalBackups, 0);

    root.children.first.name = 'third';
    await storage.writeDbTree(root);
    await pumpEventQueue();

    expect(dbFile.readAsStringSync(), contains('third'));
    expect(backupManager.localBackups, 2);
    expect(backupManager.externalBackups, 1);
  });
}
