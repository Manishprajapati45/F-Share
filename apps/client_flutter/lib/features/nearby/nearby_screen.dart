import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/navigation/app_destinations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/services/local_discovery_service.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../receive/qr_scanner_screen.dart';

class NearbyScreen extends StatelessWidget {
  const NearbyScreen({super.key, required this.appState});

  final AppState appState;

  String? _buildLanQrPayload() {
    if (!appState.isLanReceiverRunning) return null;
    final ips = appState.localIpAddresses;
    if (ips.isEmpty) return null;
    final uri = Uri(
      scheme: 'fshare-lan',
      host: 'pair',
      queryParameters: {
        'host': ips.first,
        'port': '${appState.localListenPort}',
        'id': appState.localDeviceId,
        'name': appState.deviceName,
        if (appState.lanCertFingerprint != null)
          'fp': appState.lanCertFingerprint!,
      },
    );
    return uri.toString();
  }

  Future<void> _showMyLanQrDialog(BuildContext context) async {
    final ips = appState.localIpAddresses;
    final primaryIp = ips.isNotEmpty ? ips.first : 'Same Wi-Fi IP';
    final addressText = '$primaryIp:${appState.localListenPort}';
    final qrData = _buildLanQrPayload() ?? addressText;

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Direct Wi-Fi Pairing QR'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.gold, width: 2),
              ),
              child: QrImageView(
                data: qrData,
                version: QrVersions.auto,
                size: 180,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Scan this QR from your phone or enter $addressText in Connect by IP.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: qrData));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied LAN pairing link.')),
              );
            },
            child: const Text('Copy Link'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _connectViaIpDialog(BuildContext context) async {
    final controller = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect via LAN IP'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Peer IP:Port',
            hintText: '192.168.1.25:53318',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Connect'),
          ),
        ],
      ),
    );

    if (submitted != true || !context.mounted) {
      controller.dispose();
      return;
    }

    final raw = controller.text.trim();
    controller.dispose();
    if (raw.startsWith('fshare-lan://')) {
      final uri = Uri.tryParse(raw);
      final host = uri?.queryParameters['host'] ?? '';
      final port = int.tryParse(uri?.queryParameters['port'] ?? '') ?? 53318;
      final peer = await appState.connectLanPeerManually(
        host: host,
        port: port,
        deviceId: uri?.queryParameters['id'],
        displayName: uri?.queryParameters['name'],
        fingerprint: uri?.queryParameters['fp'],
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            peer != null
                ? 'Connected to ${peer.displayName}!'
                : (appState.lastError ?? 'Could not reach LAN peer.'),
          ),
        ),
      );
      return;
    }
    final parts = raw.split(':');
    final host = parts.first.trim();
    final port = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 53318 : 53318;
    final peer = await appState.connectLanPeerManually(host: host, port: port);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          peer != null
              ? 'Connected to ${peer.displayName}!'
              : (appState.lastError ?? 'Could not reach $host:$port.'),
        ),
      ),
    );
  }

  Future<void> _scanLanQr(BuildContext context) async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (!context.mounted || scanned == null || scanned.trim().isEmpty) return;
    final uri = Uri.tryParse(scanned.trim());
    final host = uri?.queryParameters['host'] ?? scanned.split(':').first.trim();
    final port = int.tryParse(uri?.queryParameters['port'] ?? '') ?? 53318;
    final peer = await appState.connectLanPeerManually(
      host: host,
      port: port,
      deviceId: uri?.queryParameters['id'],
      displayName: uri?.queryParameters['name'],
      fingerprint: uri?.queryParameters['fp'],
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          peer != null
              ? 'Connected to ${peer.displayName} over Wi-Fi!'
              : (appState.lastError ?? 'Could not reach peer QR endpoint.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final peers = appState.nearbyPeers;
    final status = appState.localDiscoveryStatus;
    final isActive = status == DiscoveryStatus.active;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Nearby Devices',
          subtitle:
              'Discover devices on the same Wi-Fi/LAN for fast offline transfers.',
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
            if (appState.isLanReceiverRunning)
              OutlinedButton.icon(
                onPressed: () => _showMyLanQrDialog(context),
                icon: const Icon(Icons.qr_code_rounded, size: 18),
                label: const Text('Show LAN QR'),
              ),
            if (QrScannerScreen.isCameraSupported)
              OutlinedButton.icon(
                onPressed: () => _scanLanQr(context),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('Scan QR'),
              ),
            OutlinedButton.icon(
              onPressed: () => _connectViaIpDialog(context),
              icon: const Icon(Icons.lan_outlined, size: 18),
              label: const Text('Connect IP'),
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
                        'Port ${appState.localListenPort} • TLS Pin: ${appState.lanCertShortFingerprint}',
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
                ? 'Make sure both devices are on the same Wi-Fi network without guest/AP isolation, or tap Connect IP / Show LAN QR above.'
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
