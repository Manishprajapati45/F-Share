import 'package:material_ui/material_ui.dart';

enum AppRouteId {
  home,
  send,
  receive,
  nearby,
  cloudTransfer,
  qrShare,
  transferProgress,
  history,
  devices,
  settings,
  more,
}

class AppDestination {
  const AppDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.isPrimaryMobile,
  });

  final AppRouteId id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool isPrimaryMobile;
}

const List<AppDestination> appDestinations = [
  AppDestination(
    id: AppRouteId.home,
    label: 'Home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    isPrimaryMobile: true,
  ),
  AppDestination(
    id: AppRouteId.send,
    label: 'Send',
    icon: Icons.upload_file_outlined,
    selectedIcon: Icons.upload_file_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.receive,
    label: 'Receive',
    icon: Icons.download_outlined,
    selectedIcon: Icons.download_rounded,
    isPrimaryMobile: true,
  ),
  AppDestination(
    id: AppRouteId.nearby,
    label: 'Nearby',
    icon: Icons.wifi_tethering_outlined,
    selectedIcon: Icons.wifi_tethering_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.cloudTransfer,
    label: 'Cloud',
    icon: Icons.cloud_upload_outlined,
    selectedIcon: Icons.cloud_upload_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.qrShare,
    label: 'QR Share',
    icon: Icons.qr_code_2_outlined,
    selectedIcon: Icons.qr_code_2_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.transferProgress,
    label: 'Sharing',
    icon: Icons.bolt_outlined,
    selectedIcon: Icons.bolt_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.history,
    label: 'History',
    icon: Icons.history_outlined,
    selectedIcon: Icons.history_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.devices,
    label: 'Devices',
    icon: Icons.devices_outlined,
    selectedIcon: Icons.devices_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.settings,
    label: 'Settings',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
    isPrimaryMobile: false,
  ),
  AppDestination(
    id: AppRouteId.more,
    label: 'More',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
    isPrimaryMobile: true,
  ),
];
