import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/file_item_card.dart';
import 'qr_scanner_screen.dart';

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
  late final TextEditingController _myEmailController;

  @override
  void initState() {
    super.initState();
    _myEmailController =
        TextEditingController(text: widget.appState.userEmail);
    if (widget.appState.userEmail.isNotEmpty) {
      widget.appState.refreshEmailInbox();
    }
  }

  @override
  void dispose() {
    _linkOrCodeController.dispose();
    _tokenController.dispose();
    _passwordController.dispose();
    _myEmailController.dispose();
    super.dispose();
  }

  Future<void> _scanQrCode() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const QrScannerScreen(),
      ),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    _linkOrCodeController.text = scanned.trim();
    _tokenController.clear();
    await _inspectTransfer();
  }

  Future<void> _saveInboxEmail() async {
    final ok = await widget.appState.setUserEmail(_myEmailController.text);
    if (!mounted) return;
    if (!ok && widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          widget.appState.userEmail.isEmpty
              ? 'Cloud email cleared.'
              : 'Checking Cloud Inbox for ${widget.appState.userEmail}',
        ),
      ),
    );
  }

  String _friendlyStatus(TransferStatus status) {
    switch (status) {
      case TransferStatus.awaitingAcceptance:
        return 'Ready to Download';
      case TransferStatus.transferring:
        return 'Transferring';
      case TransferStatus.verifyingHash:
        return 'Verifying';
      case TransferStatus.completed:
        return 'Completed';
      case TransferStatus.rejected:
        return 'Rejected';
      case TransferStatus.cancelled:
        return 'Cancelled';
      case TransferStatus.expired:
        return 'Expired';
      case TransferStatus.failed:
        return 'Failed';
      case TransferStatus.draft:
        return 'Preparing';
    }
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
    final inboxItems = widget.appState.emailInboxTransfers;
    final isInboxLoading = widget.appState.isInboxLoading;
    final isBusy = widget.appState.isBusy;

    if (_myEmailController.text.isEmpty &&
        widget.appState.userEmail.isNotEmpty) {
      _myEmailController.text = widget.appState.userEmail;
    }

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
                  labelText: 'Short Code (e.g. WEWV54) or Share Link',
                  hintText: 'WEWV54 or http://.../t/<uuid>?token=...',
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
                  if (QrScannerScreen.isCameraSupported)
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : _scanQrCode,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('Scan QR Code'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.alternate_email_rounded,
                    color: AppColors.gold,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cloud Inbox (Gmail)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh Cloud Inbox',
                    onPressed: isInboxLoading ||
                            widget.appState.userEmail.isEmpty
                        ? null
                        : () => widget.appState.refreshEmailInbox(),
                    icon: isInboxLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Receive files sent directly to your Gmail / Email over Cloud.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _myEmailController,
                      keyboardType: TextInputType.emailAddress,
                      onSubmitted: (_) => _saveInboxEmail(),
                      decoration: const InputDecoration(
                        labelText: 'Your Gmail / Email',
                        hintText: 'you@gmail.com',
                        prefixIcon: Icon(Icons.mail_outline_rounded),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonal(
                    onPressed: isInboxLoading ? null : _saveInboxEmail,
                    child: const Text('Save'),
                  ),
                ],
              ),
              if (widget.appState.userEmail.isNotEmpty) ...[
                const SizedBox(height: 14),
                if (inboxItems.isEmpty)
                  Text(
                    isInboxLoading
                        ? 'Checking Cloud Inbox...'
                        : 'No incoming Cloud files for ${widget.appState.userEmail} yet.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  )
                else
                  for (final item in inboxItems) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.senderEmail != null
                                      ? '${item.senderLabel} (${item.senderEmail})'
                                      : item.senderLabel,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              if (item.requiresPassword)
                                const Icon(
                                  Icons.lock_rounded,
                                  size: 16,
                                  color: AppColors.gold,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.files.isNotEmpty
                                ? '${item.fileCount} file(s) • ${formatBytes(item.totalBytes)} • ${item.files.map((f) => f.name).join(', ')}'
                                : '${item.fileCount} protected file(s) • ${formatBytes(item.totalBytes)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: isBusy
                                    ? null
                                    : () => widget.appState
                                        .openEmailInboxTransfer(item),
                                icon: const Icon(Icons.visibility_rounded, size: 18),
                                label: const Text('Inspect & Accept'),
                              ),
                              OutlinedButton(
                                onPressed: isBusy
                                    ? null
                                    : () => widget.appState
                                        .rejectEmailInboxTransfer(item),
                                child: const Text('Reject'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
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
                          : _friendlyStatus(inspected.status),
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
