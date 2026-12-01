import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class NearbyScreen extends StatelessWidget {
  const NearbyScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final peers = appState.nearbyPeers;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Nearby Devices',
          subtitle: 'Discover devices on the same Wi-Fi/LAN via mDNS / DNS-SD.',
          trailing: StatusBadge(
            label: appState.isLocalDiscoveryActive
                ? 'Scanning LAN'
                : 'Activates in Phase 8',
            icon: Icons.wifi_tethering_rounded,
            color: appState.isLocalDiscoveryActive
                ? scheme.primary
                : scheme.outline,
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.devices_other_rounded,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Visible as "${appState.deviceName}"',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Local transfers stream directly between devices over authenticated HTTPS — zero bytes touch the cloud.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (peers.isEmpty)
          EmptyStateCard(
            icon: Icons.radar_rounded,
            title: 'mDNS Discovery Not Active Yet',
            description:
                'Local network discovery (mDNS/DNS-SD) and OS permission prompts (macOS Local Network, Android Nearby Wi-Fi, Windows Firewall) will be implemented in Phases 8–9 after the Cloud MVP is solid.',
            actionLabel: 'Use Cloud Transfer Instead',
            onAction: () =>
                appState.navigateTo(AppRouteId.cloudTransfer.index),
          )
        else
          ...peers.map(
            (peer) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: ListTile(
                  leading: const Icon(Icons.smartphone_rounded),
                  title: Text(peer.displayName),
                  subtitle: Text('${peer.platform} • ${peer.address}:${peer.port}'),
                  trailing: FilledButton.tonal(
                    onPressed: () {},
                    child: const Text('Send'),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
