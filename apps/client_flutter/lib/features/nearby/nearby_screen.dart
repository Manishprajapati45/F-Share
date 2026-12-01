import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/services/local_discovery_service.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class NearbyScreen extends StatelessWidget {
  const NearbyScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final peers = appState.nearbyPeers;
    final status = appState.localDiscoveryStatus;
    final isActive = status == DiscoveryStatus.active;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Nearby Devices',
          subtitle:
              'Discover devices on the same Wi-Fi/LAN via mDNS / DNS-SD ($kMdnsServiceType).',
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusBadge(
              label: switch (status) {
                DiscoveryStatus.active => 'Scanning LAN',
                DiscoveryStatus.starting => 'Starting...',
                DiscoveryStatus.unsupported => 'Unsupported OS',
                DiscoveryStatus.error => 'Permission / Net Error',
                DiscoveryStatus.stopped => 'Discovery Paused',
              },
              icon: isActive
                  ? Icons.wifi_tethering_rounded
                  : Icons.wifi_tethering_off_rounded,
              color: isActive
                  ? scheme.primary
                  : (status == DiscoveryStatus.error
                      ? scheme.error
                      : scheme.outline),
            ),
            FilledButton.tonalIcon(
              onPressed: isActive
                  ? appState.stopLocalDiscovery
                  : () => appState.startLocalDiscovery(),
              icon: Icon(
                isActive ? Icons.stop_rounded : Icons.radar_rounded,
              ),
              label: Text(isActive ? 'Stop Scan' : 'Start Scan'),
            ),
          ],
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
                      appState.localDiscoveryDetail ??
                          'Tap Start Scan to advertise your device and discover nearby peers without sending file bytes to the cloud.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    if (appState.isLanReceiverRunning &&
                        appState.lanCertShortFingerprint != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'LAN HTTPS Listener Port ${appState.localListenPort} • TLS Pin: ${appState.lanCertShortFingerprint}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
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
            title: isActive
                ? 'Listening for nearby devices...'
                : 'No nearby devices discovered yet',
            description: isActive
                ? 'Make sure both devices are on the same Wi-Fi network without guest/AP client isolation, and allow Local Network permissions if prompted.'
                : 'Start scanning to discover nearby devices on your local network, or use Cloud Transfer across separate networks.',
            actionLabel: isActive ? 'Use Cloud Transfer' : 'Start LAN Discovery',
            onAction: isActive
                ? () => appState.navigateTo(AppRouteId.cloudTransfer.index)
                : () => appState.startLocalDiscovery(),
          )
        else
          ...peers.map(
            (peer) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.secondaryContainer,
                    child: Icon(
                      _iconForPlatform(peer.platform),
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                  title: Text(
                    peer.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${peer.platform} • ${peer.address}:${peer.port} • ${formatRelativeTime(peer.lastSeen)}',
                  ),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () {
                      appState.selectLanPeer(peer);
                      appState.navigateTo(AppRouteId.send.index);
                    },
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Select Peer'),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  IconData _iconForPlatform(String platform) {
    final p = platform.toLowerCase();
    if (p.contains('android') || p.contains('ios')) {
      return Icons.smartphone_rounded;
    }
    if (p.contains('macos') || p.contains('windows') || p.contains('linux')) {
      return Icons.laptop_mac_rounded;
    }
    return Icons.devices_rounded;
  }
}
