import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/file_hasher.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/file_item_card.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final TextEditingController _linkOrIdController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();

  @override
  void dispose() {
    _linkOrIdController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _inspectTransfer() async {
    final parsed = parseShareInput(
      _linkOrIdController.text,
      fallbackToken: _tokenController.text,
    );
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Paste a share link (?token=...) or enter Transfer ID + Recipient Token.',
          ),
        ),
      );
      return;
    }

    final session = await widget.appState.inspectIncomingTransfer(
      transferId: parsed.transferId,
      token: parsed.token,
    );
    if (!mounted) return;
    if (session == null && widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _acceptAndDownload() async {
    final ok = await widget.appState.acceptAndDownloadIncomingTransfer();
    if (!mounted) return;
    if (ok) {
      final dir = widget.appState.lastSavedDirectory ?? 'Downloads/FileShare';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download & SHA-256 verified! Saved to $dir')),
      );
      widget.appState.navigateTo(AppRouteId.history.index);
    } else if (widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _rejectTransfer() async {
    final ok = await widget.appState.rejectIncomingTransfer();
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transfer rejected.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inspected = widget.appState.inspectedIncomingTransfer;
    final isBusy = widget.appState.isBusy;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Receive Files',
          subtitle:
              'Inspect sender details and verify file names before accepting any download.',
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Open a Share Link or Transfer ID',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkOrIdController,
                decoration: const InputDecoration(
                  labelText: 'Share Link or Transfer UUID',
                  hintText: 'http://localhost:8000/t/<uuid>?token=...',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _tokenController,
                decoration: const InputDecoration(
                  labelText: 'Recipient Token (optional if included in link)',
                  prefixIcon: Icon(Icons.key_outlined),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: isBusy ? null : _inspectTransfer,
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('Inspect Transfer'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        widget.appState.navigateTo(AppRouteId.qrShare.index),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('QR Share'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          borderColor: scheme.primary.withValues(alpha: 0.3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_outlined, color: scheme.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recipient Safety Guarantee',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Nothing is downloaded until you explicitly click Accept. All completed downloads are verified with SHA-256 and are never opened or executed automatically.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
        if (inspected == null)
          EmptyStateCard(
            icon: Icons.inbox_outlined,
            title: 'No transfer loaded yet',
            description:
                'Paste a share link or Transfer ID + Recipient Token above to preview files before downloading.',
            actionLabel: 'Check Nearby Devices',
            onAction: () => widget.appState.navigateTo(AppRouteId.nearby.index),
          )
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'From: ${inspected.peerName}',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${inspected.files.length} file(s) • ${formatBytes(inspected.totalBytes)}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: inspected.status.name,
                      icon: Icons.lock_outline_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                for (final f in inspected.files) ...[
                  FileItemCard(
                    file: f,
                    warnIfRisky: widget.appState.warnRiskyFileTypes,
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: isBusy ? null : _acceptAndDownload,
                      icon: const Icon(Icons.download_done_rounded),
                      label: Text(isBusy ? 'Downloading...' : 'Accept & Download'),
                    ),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : _rejectTransfer,
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Reject'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
