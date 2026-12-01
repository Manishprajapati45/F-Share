import 'package:material_ui/material_ui.dart';

import '../core/state/app_state.dart';
import 'navigation/app_shell.dart';
import 'theme/app_theme.dart';

class FileShareApp extends StatelessWidget {
  const FileShareApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return MaterialApp(
          title: 'FileShare',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: appState.themeMode,
          home: AppShell(appState: appState),
        );
      },
    );
  }
}
