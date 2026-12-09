import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/models/transfer_models.dart';
import '../../core/services/transfer_engine.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/file_item_card.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  TransferMode _selectedRoute = TransferMode.hybrid;
  bool _requirePassword = false;
  bool _enableShortCode = true;
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _recipientEmailController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedRoute = widget.appState.defaultMode;
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _recipientEmailController.dispose();
    super.dispose();
  }

  Future<void> _pickRealFiles() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    for (final picked in files) {
      final path = picked.path;
      if (path == null) continue;
      final sizeBytes = picked.lengthSync() ?? await picked.length() ?? 0;
      widget.appState.stageFile(
        name: picked.name,
        sizeBytes: sizeBytes,
        localPath: path,
      );
    }
  }

  Future<void> _pickFolder() async {
    final dirUri = await FilePicker.pickDirectory(
      dialogTitle: 'Select folder to send',
    );
    if (dirUri == null) return;
    final dirPath = dirUri.isScheme('file')
        ? dirUri.toFilePath()
        : dirUri.toString();
    if (dirPath.trim().isEmpty) return;
    final res = await widget.appState.stageFolder(dirPath);
    if (!mounted) return;
    if (res.addedCount > 0) {
      final note = res.truncated
          ? 'Added first ${res.addedCount} files from folder.'
          : 'Added ${res.addedCount} file(s) from folder.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    } else if (widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _startCloudFlow() async {
    if (_requirePassword && _passwordController.text.trim().length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 4 characters long.'),
        ),
      );
      return;
    }

    final recipientEmail = _recipientEmailController.text.trim().isEmpty
        ? null
        : _recipientEmailController.text.trim();
    if (recipientEmail != null && !AppState.isValidEmail(recipientEmail)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid Gmail / email (e.g. friend@gmail.com).'),
        ),
      );
      return;
    }

    final completed = await widget.appState.startCloudUpload(
      enableShortCode: _enableShortCode,
      password: _requirePassword ? _passwordController.text.trim() : null,
      recipientEmail: recipientEmail,
    );
    if (!mounted) return;

    if (completed != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Upload verified! Share link & QR code are ready.'),
        ),
      );
      widget.appState.navigateTo(AppRouteId.qrShare.index);
    } else if (widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _startTransfer() async {
    if (_selectedRoute == TransferMode.hybrid) {
      if (_requirePassword && _passwordController.text.trim().length < 4) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password must be at least 4 characters.'),
          ),
        );
        return;
      }
      final recipientEmail = _recipientEmailController.text.trim().isEmpty
          ? null
          : _recipientEmailController.text.trim();
      if (recipientEmail != null && !AppState.isValidEmail(recipientEmail)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Enter a valid Gmail / email (e.g. friend@gmail.com).'),
          ),
        );
        return;
      }
      widget.appState.navigateTo(AppRouteId.transferProgress.index);
      await widget.appState.sendFilesAutomatically(
        enableShortCode: _enableShortCode,
        password: _requirePassword ? _passwordController.text.trim() : null,
        recipientEmail: recipientEmail,
      );
      return;
    }

    final peer = widget.appState.selectedLanPeer;
    final recommended = recommendTransferMode(
      userPreference: _selectedRoute,
      peerReachableOnLan: peer != null,
      cloudAvailable: true,
    );

    if (recommended == TransferMode.local) {
      if (peer == null) {
        widget.appState.navigateTo(AppRouteId.nearby.index);
        return;
      }
      final ok = await widget.appState.startLanUploadToSelectedPeer();
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sent directly to ${peer.displayName} over LAN!'),
          ),
        );
        widget.appState.navigateTo(AppRouteId.history.index);
      } else {
        // Never silently fall back to Cloud; ask user explicitly
        final useCloud = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Direct LAN Transfer Unavailable'),
            content: Text(
              '${widget.appState.lastError ?? "Could not complete direct LAN transfer."}\n\nWould you like to send these files via Cloud Transfer instead?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Stay Local / Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Switch to Cloud'),
              ),
            ],
          ),
        );
        if (useCloud == true && mounted) {
          await _startCloudFlow();
        }
      }
      return;
    }

    await _startCloudFlow();
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.appState.stagedSendFiles;
    final totalBytes = files.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    final scheme = Theme.of(context).colorScheme;
    final isBusy = widget.appState.isBusy;
    final peer = widget.appState.selectedLanPeer;
    final recommended = recommendTransferMode(
      userPreference: _selectedRoute,
      peerReachableOnLan: peer != null,
      cloudAvailable: true,
    );

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Send Files',
          subtitle:
              'Pick files or folders to send directly over LAN or private Cloud.',
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: isBusy ? null : _pickRealFiles,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Files'),
              ),
              OutlinedButton.icon(
                onPressed: isBusy ? null : _pickFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('Folder'),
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
                'Transfer Route & Sharing Options',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<TransferMode>(
                segments: const [
                  ButtonSegment(
                    value: TransferMode.hybrid,
                    icon: Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text('Auto'),
                  ),
                  ButtonSegment(
                    value: TransferMode.cloud,
                    icon: Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text('Cloud'),
                  ),
                  ButtonSegment(
                    value: TransferMode.local,
                    icon: Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text('Wi-Fi LAN'),
                  ),
                ],
                selected: {_selectedRoute},
                onSelectionChanged: (selection) {
                  setState(() => _selectedRoute = selection.first);
                },
              ),
              const SizedBox(height: 10),
              Text(
                _routeExplanation(_selectedRoute, peer),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              if (peer != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      label: 'LAN Peer: ${peer.displayName}',
                      icon: Icons.wifi_tethering_rounded,
                    ),
                    TextButton(
                      onPressed: () => widget.appState.selectLanPeer(null),
                      child: const Text('Clear Peer'),
                    ),
                  ],
                ),
              ],
              if (recommended == TransferMode.cloud) ...[
                const Divider(height: 24),
                TextField(
                  controller: _recipientEmailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Recipient Gmail / Email (optional)',
                    hintText: 'friend@gmail.com',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _enableShortCode,
                  onChanged: (value) =>
                      setState(() => _enableShortCode = value),
                  title: const Text('Generate short 6-character transfer code'),
                  subtitle: const Text(
                    'Short-lived rate-limited code for quick typing on another device.',
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _requirePassword,
                  onChanged: (value) =>
                      setState(() => _requirePassword = value),
                  title: const Text('Protect transfer with a password'),
                  subtitle: const Text(
                    'Hides file names and blocks downloads until the recipient enters the password.',
                  ),
                ),
                if (_requirePassword) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Transfer Password (min 4 characters)',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionHeader(
          title: 'File Queue (${files.length})',
          subtitle: files.isEmpty
              ? 'No files queued yet'
              : 'Total size: ${formatBytes(totalBytes)}',
          trailing: files.isNotEmpty
              ? TextButton(
                  onPressed: isBusy ? null : widget.appState.clearStagedFiles,
                  child: const Text('Clear All'),
                )
              : null,
        ),
        const SizedBox(height: 12),
        if (files.isEmpty)
          EmptyStateCard(
            icon: Icons.folder_open_rounded,
            title: 'Your send queue is empty',
            description:
                'Choose files or an entire folder from your device to verify SHA-256 and send via Cloud or Nearby LAN.',
            actionLabel: 'Pick Files',
            onAction: _pickRealFiles,
          )
        else ...[
          for (final file in files) ...[
            FileItemCard(
              file: file,
              warnIfRisky: widget.appState.warnRiskyFileTypes,
              onRemove: isBusy
                  ? null
                  : () => widget.appState.removeStagedFile(file.id),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isBusy ? null : _startTransfer,
                  icon: isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          recommended == TransferMode.local
                              ? Icons.wifi_tethering_rounded
                              : Icons.cloud_upload_rounded,
                        ),
                  label: Text(
                    isBusy
                        ? 'Transferring...'
                        : (recommended == TransferMode.local
                            ? (peer == null
                                ? 'Choose Nearby Device'
                                : 'Send Directly over LAN to ${peer.displayName}')
                            : 'Upload & Generate Share Link / QR'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _routeExplanation(TransferMode mode, DiscoveredPeer? peer) {
    switch (mode) {
      case TransferMode.hybrid:
        if (peer != null) {
          return 'Hybrid selected Direct LAN to ${peer.displayName} (zero cloud bytes). Will ask before switching to Cloud if unreachable.';
        }
        return 'Hybrid will use Cloud Transfer (no LAN peer selected). Select a peer in Nearby Devices for direct Wi-Fi transfer.';
      case TransferMode.cloud:
        return 'Streams directly to private S3/MinIO storage and generates an expiring link, QR code, and short code.';
      case TransferMode.local:
        return 'Transfers directly over encrypted LAN HTTPS without sending file bytes to any cloud server.';
    }
  }
}
