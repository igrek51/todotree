import 'dart:io';
import 'dart:ui';

import 'package:window_manager/window_manager.dart';
import 'package:todotree/util/logger.dart';

Future<void> initializeWindowManager() async {
  try {
    if (Platform.isLinux) {
      final window = WindowManager.instance.getCurrent();
      window?.setSize(const Size(450, 800).toNative(), false);
    }
  } catch (e) {
    logger.debug('Window manager not available: $e');
  }
}
