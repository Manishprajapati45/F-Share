import 'package:client_flutter/app/app.dart';
import 'package:client_flutter/app/navigation/app_destinations.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('App renders Home and navigates all 10 screens cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(
      find.text('Send files effortlessly across any network or directly over Wi-Fi.'),
      findsOneWidget,
    );

    for (final destination in appDestinations) {
      appState.navigateTo(destination.id.index);
      await tester.pumpAndSettle();
      expect(find.text(destination.label), findsWidgets);
    }
  });

  testWidgets('Staging a risky file displays warning badge and theme toggles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    appState.stageFile(name: 'installer.dmg', sizeBytes: 2048);
    appState.navigateTo(AppRouteId.send.index);

    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(find.text('installer.dmg'), findsOneWidget);
    expect(find.text('Executable / Risky'), findsOneWidget);

    appState.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(appState.themeMode, ThemeMode.dark);
  });

  testWidgets('Responsive mobile layout renders bottom NavigationBar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final destination in appDestinations) {
      appState.navigateTo(destination.id.index);
      await tester.pumpAndSettle();
    }
  });
}
