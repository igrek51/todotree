import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:todotree/app/starter.dart';
import 'package:todotree/app/app.dart';
import 'package:todotree/app/factory.dart';
import 'package:todotree/util/errors.dart';

void main() async {
  runZonedGuarded(() async {
    final appFactory = AppFactory()..create();
    await startupApp(appFactory);
    runApp(AppWidget(appFactory: appFactory));

  }, (error, stackTrace) {
    reportError(error, stackTrace, 'Uncaught exception');
  });
}
