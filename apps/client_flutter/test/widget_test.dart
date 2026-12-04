import 'package:client_flutter/app/app.dart';
import 'package:client_flutter/app/navigation/app_destinations.dart';
import 'package:client_flutter/core/state/app_state.dart';
import 'package:client_flutter/core/utils/formatters.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('App renders exact F-Share Home and navigates all screens cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(find.text('Select Files'), findsOneWidget);
    expect(find.text('Tap to choose files, photos, or folders'), findsOneWidget);
    expect(find.text('Your Device'), findsOneWidget);
    expect(find.text('Scanned Devices'), findsOneWidget);

    for (final destination in appDestinations) {
      appState.navigateTo(destination.id.index);
      await tester.pumpAndSettle();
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

    appState.setThemeMode(ThemeMode.light);
    await tester.pumpAndSettle();
    expect(appState.themeMode, ThemeMode.light);
  });

  testWidgets('Mobile layout renders 3 bottom tabs (Home, Receive, More)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('History'), findsNothing);
    expect(find.text('Select Files'), findsOneWidget);
    expect(find.text('Cloud'), findsOneWidget);

    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Receive Files'), findsOneWidget);
    expect(find.text('Scan QR Code'), findsOneWidget);
    expect(find.text('Cloud Inbox (Gmail)'), findsOneWidget);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('More Tools'), findsOneWidget);
    expect(find.text('Transfer History'), findsOneWidget);
    expect(find.text('Live Sharing & Speed'), findsNothing);
  });

  testWidgets('Laptop/Desktop hides QR scanner while keeping QR generator', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final appState = AppState();
    await tester.pumpWidget(FileShareApp(appState: appState));
    await tester.pumpAndSettle();

    appState.navigateTo(AppRouteId.receive.index);
    await tester.pumpAndSettle();
    expect(find.text('Receive Files'), findsOneWidget);
    expect(find.text('Scan QR Code'), findsNothing);

    appState.navigateTo(AppRouteId.qrShare.index);
    await tester.pumpAndSettle();
    expect(find.text('QR Code & Link Sharing'), findsOneWidget);
  });

  test('Speed & ETA formatters format transfer throughput cleanly', () {
    expect(formatSpeed(0), '0 B/s');
    expect(formatSpeed(1536), '1.50 KB/s');
    expect(formatSpeed(15 * 1024 * 1024), '15.0 MB/s');
    expect(formatEta(10 * 1024 * 1024, 2 * 1024 * 1024), '~5s left');
  });
}
