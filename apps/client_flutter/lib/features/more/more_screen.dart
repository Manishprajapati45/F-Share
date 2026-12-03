import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final incomingCount = appState.incomingLanSessions.length;
    final activeCount = appState.activeTransfers.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        const SectionHeader(
          title: 'More Tools',
          subtitle: 'Receive files, inspect live transfer speeds, QR codes, and settings.',
        ),
        const SizedBox(height: 18),
        _MoreActionCard(
          icon: Icons.download_rounded,
          title: 'Receive Files',
          subtitle: incomingCount > 0
              ? '$incomingCount incoming LAN transfer(s) waiting for your approval'
              : 'Enter a short code, paste a link, or accept LAN transfers',
          badgeText: incomingCount > 0 ? '$incomingCount Pending' : null,
          onTap: () => appState.navigateTo(AppRouteId.receive.index),
        ),
        const SizedBox(height: 12),
        _MoreActionCard(
          icon: Icons.bolt_rounded,
          title: 'Live Sharing & Speed',
          subtitle: activeCount > 0
              ? '$activeCount active transfer(s) running right now'
              : 'View real-time MB/s sharing speed, progress, and route',
          badgeText: activeCount > 0 ? 'Live' : null,
          onTap: () => appState.navigateTo(AppRouteId.transferProgress.index),
        ),
        const SizedBox(height: 12),
        _MoreActionCard(
          icon: Icons.qr_code_2_rounded,
          title: 'QR Code & Share Link',
          subtitle: appState.latestCompletedShare != null
              ? 'View your latest Cloud QR code & 6-char short code'
              : 'Access generated QR codes and expiring Cloud links',
          onTap: () => appState.navigateTo(AppRouteId.qrShare.index),
        ),
        const SizedBox(height: 12),
        _MoreActionCard(
          icon: Icons.tune_rounded,
          title: 'Advanced Send Options',
          subtitle: 'Password protection, manual Cloud/LAN route, or multi-file queue',
          onTap: () => appState.navigateTo(AppRouteId.send.index),
        ),
        const SizedBox(height: 12),
        _MoreActionCard(
          icon: Icons.wifi_tethering_rounded,
          title: 'Nearby LAN Details',
          subtitle: 'View LAN listener port, TLS fingerprint, and peer discovery status',
          onTap: () => appState.navigateTo(AppRouteId.nearby.index),
        ),
        const SizedBox(height: 12),
        _MoreActionCard(
          icon: Icons.settings_rounded,
          title: 'Settings',
          subtitle: 'Device name, Cloud backend URL (${appState.backendUrl}), safety options',
          onTap: () => appState.navigateTo(AppRouteId.settings.index),
        ),
      ],
    );
  }
}

class _MoreActionCard extends StatelessWidget {
  const _MoreActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeText,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(icon, color: AppColors.gold, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ),
                    if (badgeText != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.goldPill,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badgeText!,
                          style: const TextStyle(
                            color: AppColors.gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}
