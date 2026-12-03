import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../features/cloud_transfer/cloud_transfer_screen.dart';
import '../../features/devices/devices_screen.dart';
import '../../features/history/history_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/more/more_screen.dart';
import '../../features/nearby/nearby_screen.dart';
import '../../features/qr_share/qr_share_screen.dart';
import '../../features/receive/receive_screen.dart';
import '../../features/send/send_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/transfer_progress/transfer_progress_screen.dart';
import '../theme/app_theme.dart';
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
      case AppRouteId.more:
        return MoreScreen(key: const ValueKey('more'), appState: appState);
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
        final isPrimaryMobileTab = currentDestination.isPrimaryMobile;

        final content = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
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
                  const VerticalDivider(width: 1, color: AppColors.border),
                  Expanded(child: content),
                ],
              ),
            ),
          );
        }

        final primaryDestinations =
            appDestinations.where((d) => d.isPrimaryMobile).toList();

        return Scaffold(
          appBar: isPrimaryMobileTab
              ? null
              : AppBar(
                  leading: IconButton(
                    tooltip: 'Back to Home',
                    onPressed: () =>
                        appState.navigateTo(AppRouteId.home.index),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  title: Text(currentDestination.label),
                  actions: [
                    IconButton(
                      tooltip: 'Settings',
                      onPressed: () =>
                          appState.navigateTo(AppRouteId.settings.index),
                      icon: const Icon(Icons.settings_rounded),
                    ),
                  ],
                ),
          body: SafeArea(child: content),
          bottomNavigationBar: _FShareBottomNavBar(
            destinations: primaryDestinations,
            currentRoute: currentDestination.id,
            onSelect: (routeId) => appState.navigateTo(routeId.index),
          ),
        );
      },
    );
  }
}

class _FShareBottomNavBar extends StatelessWidget {
  const _FShareBottomNavBar({
    required this.destinations,
    required this.currentRoute,
    required this.onSelect,
  });

  final List<AppDestination> destinations;
  final AppRouteId currentRoute;
  final void Function(AppRouteId) onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF131315),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (final item in destinations)
              Expanded(
                child: InkWell(
                  onTap: () => onSelect(item.id),
                  borderRadius: BorderRadius.circular(24),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: currentRoute == item.id
                          ? AppColors.goldPill
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          currentRoute == item.id
                              ? item.selectedIcon
                              : item.icon,
                          color: currentRoute == item.id
                              ? AppColors.gold
                              : AppColors.textSecondary,
                          size: 22,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.label,
                          style: TextStyle(
                            color: currentRoute == item.id
                                ? AppColors.gold
                                : AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: currentRoute == item.id
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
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
    return Material(
      color: const Color(0xFF121214),
      child: SizedBox(
        width: 240,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: AppColors.border),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'F',
                      style: TextStyle(
                        color: AppColors.gold,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'serif',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'F-Share',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Secure and Fast',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 16, color: AppColors.border),
            Expanded(
              child: ListView.builder(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: appDestinations.length,
                itemBuilder: (context, index) {
                  final item = appDestinations[index];
                  final selected = index == selectedIndex;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      selected: selected,
                      selectedTileColor: AppColors.goldPill,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      leading: Icon(
                        selected ? item.selectedIcon : item.icon,
                        color: selected
                            ? AppColors.gold
                            : AppColors.textSecondary,
                      ),
                      title: Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? AppColors.gold
                              : AppColors.textPrimary,
                        ),
                      ),
                      onTap: () => appState.navigateTo(index),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
