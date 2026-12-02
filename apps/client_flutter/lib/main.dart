import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/state/app_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState();
  unawaited(appState.startLocalDiscovery());
  runApp(FileShareApp(appState: appState));
}
