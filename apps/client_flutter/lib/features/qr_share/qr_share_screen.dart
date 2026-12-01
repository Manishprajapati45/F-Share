import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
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
              'Share your high-entropy transfer link or recipient token.',
          trailing: StatusBadge(
            label: latest != null ? 'Link Ready' : 'QR UI: Phase 6',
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
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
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
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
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
                      'Upload a file from Send Files to generate a share link and recipient token (QR rendering & short codes follow in Phase 6).',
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Transfer Ready (${latest.files.length} file(s), ${formatBytes(latest.totalBytes)})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                if (latest.shareUrl != null) ...[
                  SelectableText(latest.shareUrl!),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () =>
                        _copy(context, 'Share link', latest.shareUrl!),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy Share Link'),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Transfer ID: ${latest.id}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (latest.recipientToken != null)
                  Text(
                    'Recipient Token: ${latest.recipientToken}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
