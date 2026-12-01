import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../features/cloud_transfer/cloud_transfer_screen.dart';
import '../../features/devices/devices_screen.dart';
import '../../features/history/history_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/nearby/nearby_screen.dart';
import '../../features/qr_share/qr_share_screen.dart';
import '../../features/receive/receive_screen.dart';
import '../../features/send/send_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/transfer_progress/transfer_progress_screen.dart';
import 'app_destinations.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.appState});

  final AppState appState;

  Widget _buildBodyForIndex(int index) {
    final route = AppRouteId.values[index];
    switch (route) {
      case AppRouteId.home:
        return HomeScreen(key: const ValueKey('home'), appState: appState);
      case AppRouteId.send:
        return SendScreen(key: const ValueKey('send'), appState: appState);
      case AppRouteId.receive:
        return ReceiveScreen(key: const ValueKey('receive'), appState: appState);
      case AppRouteId.nearby:
        return NearbyScreen(key: const ValueKey('nearby'), appState: appState);
      case AppRouteId.cloudTransfer:
        return CloudTransferScreen(
          key: const ValueKey('cloud'),
          appState: appState,
        );
      case AppRouteId.qrShare:
        return QrShareScreen(key: const ValueKey('qr'), appState: appState);
      case AppRouteId.transferProgress:
        return TransferProgressScreen(
          key: const ValueKey('progress'),
          appState: appState,
        );
      case AppRouteId.history:
        return HistoryScreen(key: const ValueKey('history'), appState: appState);
      case AppRouteId.devices:
        return DevicesScreen(key: const ValueKey('devices'), appState: appState);
      case AppRouteId.settings:
        return SettingsScreen(
          key: const ValueKey('settings'),
          appState: appState,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final selectedIndex = appState.selectedDestinationIndex;
        final isWide = MediaQuery.sizeOf(context).width >= 900;
        final currentDestination = appDestinations[selectedIndex];

        final content = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1020),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _buildBodyForIndex(selectedIndex),
            ),
          ),
        );

        if (isWide) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  _DesktopSidebar(
                    appState: appState,
                    selectedIndex: selectedIndex,
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              ),
            ),
          );
        }

        final primaryDestinations =
            appDestinations.where((d) => d.isPrimaryMobile).toList();
        final primaryBarIndex = primaryDestinations.indexWhere(
          (d) => d.id == currentDestination.id,
        );

        return Scaffold(
          appBar: AppBar(
            title: Text(currentDestination.label),
            actions: [
              IconButton(
                tooltip: 'QR Share',
                onPressed: () =>
                    appState.navigateTo(AppRouteId.qrShare.index),
                icon: const Icon(Icons.qr_code_2_rounded),
              ),
              IconButton(
                tooltip: 'Settings',
                onPressed: () =>
                    appState.navigateTo(AppRouteId.settings.index),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: _SidebarMenuList(
                appState: appState,
                selectedIndex: selectedIndex,
                closeDrawerOnTap: true,
              ),
            ),
          ),
          body: content,
          bottomNavigationBar: NavigationBar(
            selectedIndex: primaryBarIndex >= 0 ? primaryBarIndex : 0,
            onDestinationSelected: (barIdx) {
              final target = primaryDestinations[barIdx];
              appState.navigateTo(target.id.index);
            },
            destinations: [
              for (final item in primaryDestinations)
                NavigationDestination(
                  icon: Icon(item.icon),
                  selectedIcon: Icon(item.selectedIcon),
                  label: item.label,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.appState,
    required this.selectedIndex,
  });

  final AppState appState;
  final int selectedIndex;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: 248,
        child: _SidebarMenuList(
          appState: appState,
          selectedIndex: selectedIndex,
          closeDrawerOnTap: false,
        ),
      ),
    );
  }
}

class _SidebarMenuList extends StatelessWidget {
  const _SidebarMenuList({
    required this.appState,
    required this.selectedIndex,
    required this.closeDrawerOnTap,
  });

  final AppState appState;
  final int selectedIndex;
  final bool closeDrawerOnTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.bolt_rounded,
                  color: scheme.onPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FileShare',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Cloud + LAN',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 16),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            itemCount: appDestinations.length,
            itemBuilder: (context, index) {
              final item = appDestinations[index];
              final selected = index == selectedIndex;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ListTile(
                  selected: selected,
                  selectedTileColor:
                      scheme.primaryContainer.withValues(alpha: 0.65),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Icon(
                    selected ? item.selectedIcon : item.icon,
                    color: selected
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  title: Text(
                    item.label,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                  onTap: () {
                    appState.navigateTo(index);
                    if (closeDrawerOnTap) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
