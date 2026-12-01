import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/services/transfer_realtime_client.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class QrShareScreen extends StatelessWidget {
  const QrShareScreen({super.key, required this.appState});

  final AppState appState;

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard.')),
    );
  }

  String _formatShortCode(String code) {
    if (code.length == 6) {
      return '${code.substring(0, 3)}-${code.substring(3)}';
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final latest = appState.latestCompletedShare;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'QR Code & Link Sharing',
          subtitle:
              'Scan the QR code, share the expiring link, or read out the short transfer code.',
          trailing: StatusBadge(
            label: latest != null ? 'Share Active' : 'Waiting for Upload',
            icon: Icons.qr_code_2_rounded,
            color: latest != null ? scheme.primary : scheme.outline,
          ),
        ),
        const SizedBox(height: 20),
        if (latest == null)
          AppCard(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    Container(
                      width: 196,
                      height: 196,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: scheme.outlineVariant,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            size: 84,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'QR rendered on upload',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'No active share link yet',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Upload one or more files from Send Files to generate a scannable QR code, unguessable link, and short transfer code.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () =>
                          appState.navigateTo(AppRouteId.send.index),
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Pick Files to Send'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    StatusBadge(
                      label:
                          '${latest.files.length} file(s) • ${formatBytes(latest.totalBytes)}',
                      icon: Icons.folder_zip_outlined,
                    ),
                    StatusBadge(
                      label: switch (appState.realtimeMode) {
                        RealtimeTransportMode.websocket => 'Live: WebSocket',
                        RealtimeTransportMode.polling => 'Live: Polling Fallback',
                        RealtimeTransportMode.disconnected => 'Live: Offline',
                      },
                      icon: appState.realtimeMode ==
                              RealtimeTransportMode.websocket
                          ? Icons.bolt_rounded
                          : Icons.sync_rounded,
                      color: appState.realtimeMode ==
                              RealtimeTransportMode.disconnected
                          ? scheme.outline
                          : scheme.primary,
                    ),
                    if (appState.liveStatusSummary != null)
                      StatusBadge(
                        label: 'Status: ${appState.liveStatusSummary}',
                        icon: Icons.notifications_active_outlined,
                        color: scheme.secondary,
                      ),
                    if (latest.requiresPassword)
                      StatusBadge(
                        label: 'Password Protected',
                        icon: Icons.lock_outline_rounded,
                        color: scheme.tertiary,
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                if (latest.shareUrl != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: QrImageView(
                      data: latest.shareUrl!,
                      version: QrVersions.auto,
                      size: 210,
                      backgroundColor: Colors.white,
                    ),
                  ),
                if (latest.shortCode != null) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Short Transfer Code',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _formatShortCode(latest.shortCode!),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 4,
                        ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _copy(
                      context,
                      'Short code',
                      latest.shortCode!,
                    ),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy Short Code'),
                  ),
                ],
                const SizedBox(height: 20),
                if (latest.shareUrl != null) ...[
                  SelectableText(
                    latest.shareUrl!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _copy(
                          context,
                          'Share link',
                          latest.shareUrl!,
                        ),
                        icon: const Icon(Icons.link_rounded),
                        label: const Text('Copy Share Link'),
                      ),
                      OutlinedButton.icon(
                        onPressed: appState.isBusy
                            ? null
                            : () async {
                                final ok = await appState.revokeLatestShare();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Transfer revoked and deleted from storage.'
                                          : 'Could not revoke transfer.',
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Revoke Link'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
