import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _HeroBanner(appState: appState),
        const SizedBox(height: 24),
        SectionHeader(
          title: 'Quick Actions',
          subtitle: 'Choose how you want to share or receive files.',
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 700;
            final cards = [
              _QuickActionTile(
                icon: Icons.upload_file_rounded,
                title: 'Send Files',
                subtitle: 'Queue files for Cloud or Nearby LAN',
                accent: scheme.primary,
                onTap: () => appState.navigateTo(AppRouteId.send.index),
              ),
              _QuickActionTile(
                icon: Icons.download_rounded,
                title: 'Receive Files',
                subtitle: 'Enter a link, short code, or scan QR',
                accent: scheme.secondary,
                onTap: () => appState.navigateTo(AppRouteId.receive.index),
              ),
              _QuickActionTile(
                icon: Icons.wifi_tethering_rounded,
                title: 'Nearby Devices',
                subtitle: 'Direct LAN transfer without cloud bytes',
                accent: scheme.tertiary,
                onTap: () => appState.navigateTo(AppRouteId.nearby.index),
              ),
              _QuickActionTile(
                icon: Icons.qr_code_2_rounded,
                title: 'QR & Links',
                subtitle: 'Generate expiring links & QR codes',
                accent: scheme.primary,
                onTap: () => appState.navigateTo(AppRouteId.qrShare.index),
              ),
            ];

            if (!isWide) {
              return Column(
                children: [
                  for (final card in cards) ...[
                    card,
                    const SizedBox(height: 12),
                  ],
                ],
              );
            }

            return GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 2.7,
              children: cards,
            );
          },
        ),
        const SizedBox(height: 24),
        SectionHeader(
          title: 'System Readiness',
          subtitle: 'Live transport modules & current build stage.',
          trailing: TextButton(
            onPressed: () => appState.navigateTo(AppRouteId.settings.index),
            child: const Text('Configure'),
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatusBadge(
                    label: 'Device: ${appState.deviceName}',
                    icon: Icons.laptop_mac_rounded,
                    color: scheme.primary,
                  ),
                  StatusBadge(
                    label:
                        'Default Route: ${appState.defaultMode.name.toUpperCase()}',
                    icon: Icons.alt_route_rounded,
                    color: scheme.secondary,
                  ),
                  StatusBadge(
                    label: appState.isCloudBackendConnected
                        ? 'Cloud API Connected'
                        : 'Cloud API: Ready for Phase 5',
                    icon: Icons.cloud_outlined,
                    color: scheme.outline,
                  ),
                  StatusBadge(
                    label: appState.isLocalDiscoveryActive
                        ? 'LAN Discovery Active'
                        : 'LAN mDNS: Ready for Phase 8',
                    icon: Icons.wifi_tethering_outlined,
                    color: scheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Manual recipient approval is ${appState.requireManualAccept ? "enabled" : "disabled"} and risky executable warnings are ${appState.warnRiskyFileTypes ? "active" : "off"}.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        SectionHeader(
          title: 'Recent Activity',
          trailing: TextButton(
            onPressed: () => appState.navigateTo(AppRouteId.history.index),
            child: const Text('View History'),
          ),
        ),
        const SizedBox(height: 12),
        if (appState.transferHistory.isEmpty)
          EmptyStateCard(
            icon: Icons.swap_horiz_rounded,
            title: 'No transfers yet',
            description:
                'When you send or receive files over Cloud or Nearby LAN, verified transfer summaries will appear here.',
            actionLabel: 'Prepare a Transfer',
            onAction: () => appState.navigateTo(AppRouteId.send.index),
          )
        else
          ...appState.transferHistory.take(3).map(
                (session) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        session.direction == TransferDirection.send
                            ? Icons.north_east_rounded
                            : Icons.south_west_rounded,
                      ),
                      title: Text(session.peerName),
                      subtitle: Text(
                        '${session.files.length} files • ${formatBytes(session.totalBytes)}',
                      ),
                      trailing: Text(formatRelativeTime(session.createdAt)),
                    ),
                  ),
                ),
              ),
      ],
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            scheme.primaryContainer,
            scheme.secondaryContainer.withValues(alpha: 0.75),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusBadge(
            label: 'Hybrid Cloud + Local File Sharing',
            icon: Icons.shield_outlined,
            color: scheme.onPrimaryContainer,
          ),
          const SizedBox(height: 14),
          Text(
            'Send files effortlessly across any network or directly over Wi-Fi.',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: scheme.onPrimaryContainer,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Private object storage for remote transfers. Direct encrypted LAN streams when you are on the same network.',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () => appState.navigateTo(AppRouteId.send.index),
                icon: const Icon(Icons.send_rounded),
                label: const Text('Send Files'),
              ),
              OutlinedButton.icon(
                onPressed: () => appState.navigateTo(AppRouteId.receive.index),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Receive with Code / Link'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
