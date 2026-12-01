import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';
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
  final TextEditingController _linkOrCodeController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void dispose() {
    _linkOrCodeController.dispose();
    _tokenController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _inspectTransfer() async {
    final session = await widget.appState.inspectIncomingByInput(
      rawInput: _linkOrCodeController.text,
      manualToken: _tokenController.text,
      password: _passwordController.text.trim().isEmpty
          ? null
          : _passwordController.text.trim(),
    );
    if (!mounted) return;
    if (session == null && widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _unlockWithPassword() async {
    final password = _passwordController.text.trim();
    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter the transfer password first.')),
      );
      return;
    }
    final session = await widget.appState.unlockIncomingTransfer(password);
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
    final lanSessions = widget.appState.incomingLanSessions;
    final isBusy = widget.appState.isBusy;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Receive Files',
          subtitle:
              'Accept incoming LAN transfers or inspect a Cloud code/link before downloading.',
        ),
        const SizedBox(height: 20),
        if (lanSessions.isNotEmpty) ...[
          const SectionHeader(
            title: 'Incoming Local Network Transfers',
            subtitle: 'Direct LAN transfers require your explicit Accept.',
          ),
          const SizedBox(height: 12),
          for (final lan in lanSessions) ...[
            AppCard(
              borderColor: scheme.primary.withValues(alpha: 0.4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'LAN Transfer from ${lan.senderName}',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      StatusBadge(
                        label: lan.status.name,
                        icon: Icons.wifi_tethering_rounded,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final f in lan.files) ...[
                    FileItemCard(
                      file: f,
                      showProgress:
                          lan.status == TransferStatus.transferring,
                      warnIfRisky: widget.appState.warnRiskyFileTypes,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (lan.status == TransferStatus.awaitingAcceptance)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        FilledButton.icon(
                          onPressed: () => widget.appState
                              .acceptIncomingLanSession(lan.sessionId),
                          icon: const Icon(Icons.check_rounded),
                          label: const Text('Accept LAN Transfer'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => widget.appState
                              .rejectIncomingLanSession(lan.sessionId),
                          icon: const Icon(Icons.close_rounded),
                          label: const Text('Reject'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Open Short Code, Share Link, or Transfer ID',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkOrCodeController,
                decoration: const InputDecoration(
                  labelText: 'Short Code (e.g. A7K-9M2) or Share Link',
                  hintText: 'A7K-9M2 or http://localhost:8000/t/<uuid>?token=...',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _tokenController,
                decoration: const InputDecoration(
                  labelText: 'Recipient Token (only needed for raw Transfer UUID)',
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
                    icon: const Icon(Icons.qr_code_2_rounded),
                    label: const Text('Share Screen'),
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
                'Enter a 6-character transfer code or paste a share link above to preview files before downloading.',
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
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            inspected.requiresPassword &&
                                    !inspected.passwordVerified
                                ? '${inspected.fileCount} protected file(s)'
                                : '${inspected.files.length} file(s) • ${formatBytes(inspected.totalBytes)}',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: inspected.requiresPassword &&
                              !inspected.passwordVerified
                          ? 'Locked'
                          : inspected.status.name,
                      icon: Icons.lock_outline_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (inspected.requiresPassword && !inspected.passwordVerified) ...[
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Enter Transfer Password to View & Download',
                      prefixIcon: Icon(Icons.lock_open_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: isBusy ? null : _unlockWithPassword,
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('Unlock Transfer'),
                      ),
                      OutlinedButton.icon(
                        onPressed: isBusy ? null : _rejectTransfer,
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Reject'),
                      ),
                    ],
                  ),
                ] else ...[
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
                        label: Text(
                            isBusy ? 'Downloading...' : 'Accept & Download'),
                      ),
                      OutlinedButton.icon(
                        onPressed: isBusy ? null : _rejectTransfer,
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Reject'),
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
