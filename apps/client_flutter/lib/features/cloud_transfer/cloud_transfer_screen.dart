import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class CloudTransferScreen extends StatelessWidget {
  const CloudTransferScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Cloud Transfer',
          subtitle:
              'Upload directly to private S3/MinIO object storage with expiring links.',
          trailing: StatusBadge(
            label: appState.isCloudBackendConnected
                ? 'Backend Online'
                : 'Backend: Phase 3-5',
            icon: Icons.cloud_queue_rounded,
            color: appState.isCloudBackendConnected
                ? scheme.primary
                : scheme.outline,
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Session Expiration & Download Policy',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: appState.cloudExpiryHours,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Auto-expire files after',
                  prefixIcon: Icon(Icons.timer_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 hour')),
                  DropdownMenuItem(value: 6, child: Text('6 hours')),
                  DropdownMenuItem(value: 24, child: Text('24 hours (Default)')),
                  DropdownMenuItem(value: 72, child: Text('3 days')),
                ],
                onChanged: (value) {
                  if (value != null) appState.setCloudExpiryHours(value);
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: appState.maxDownloads,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Maximum allowed downloads',
                  prefixIcon: Icon(Icons.download_for_offline_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 download (One-time)')),
                  DropdownMenuItem(value: 5, child: Text('5 downloads')),
                  DropdownMenuItem(value: 25, child: Text('25 downloads')),
                ],
                onChanged: (value) {
                  if (value != null) appState.setMaxDownloads(value);
                },
              ),
              const SizedBox(height: 16),
              Text(
                'Backend endpoint: ${appState.backendUrl}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final ok = await appState.refreshBackendHealth();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Backend API is online and healthy.'
                            : 'Backend unreachable at ${appState.backendUrl}',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.health_and_safety_outlined),
                label: const Text('Check Backend Connection'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How Private Cloud Upload Works',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              const _StepBullet(
                number: '1',
                text: 'FastAPI creates a transfer session and issues a short-lived upload URL.',
              ),
              const _StepBullet(
                number: '2',
                text: 'Your device streams chunks directly to private MinIO/S3 (not through the API server).',
              ),
              const _StepBullet(
                number: '3',
                text: 'You receive a high-entropy share link, QR code, and optional short code.',
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () => appState.navigateTo(AppRouteId.qrShare.index),
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Go to QR & Link Sharing'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StepBullet extends StatelessWidget {
  const _StepBullet({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 11,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              number,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
