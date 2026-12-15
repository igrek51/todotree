import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todotree/database/backup_manager.dart';
import 'package:todotree/database/tree_storage.dart';
import 'package:todotree/services/tree_traverser.dart';
import 'package:todotree/settings/settings_provider.dart';

void main() {
  test('loadFromFile loads the selected file instead of the local database', () async {
    final dir = await Directory.systemTemp.createTemp('todotree_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/backup.yaml');
    await file.writeAsString('name: /\nitems:\n  - name: restored from file\n');

    final storage = TreeStorage(BackupManager(), SettingsProvider());
    final traverser = TreeTraverser(storage);

    await traverser.loadFromFile(file);

    expect(traverser.rootNode.children, hasLength(1));
    expect(traverser.rootNode.children.single.name, 'restored from file');
    expect(traverser.unsavedChanges, isTrue);
  });

  test('a failed file load keeps the current tree', () async {
    final dir = await Directory.systemTemp.createTemp('todotree_test');
    addTearDown(() => dir.delete(recursive: true));
    final invalidFile = File('${dir.path}/invalid.yaml');
    await invalidFile.writeAsString('not: [valid');

    final storage = TreeStorage(BackupManager(), SettingsProvider());
    final traverser = TreeTraverser(storage);
    await traverser.loadFromString('name: /\nitems:\n  - name: current tree\n');

    await expectLater(traverser.loadFromFile(invalidFile), throwsA(anything));

    expect(traverser.rootNode.children.single.name, 'current tree');
  });
}
