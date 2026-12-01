import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/models/transfer_models.dart';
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

  @override
  void initState() {
    super.initState();
    _selectedRoute = widget.appState.defaultMode;
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _pickRealFiles() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    for (final picked in result.files) {
      if (picked.path == null) continue;
      widget.appState.stageFile(
        name: picked.name,
        sizeBytes: picked.size,
        localPath: picked.path,
      );
    }
  }

  Future<void> _startUpload() async {
    if (_selectedRoute == TransferMode.local) {
      widget.appState.navigateTo(AppRouteId.nearby.index);
      return;
    }

    if (_requirePassword && _passwordController.text.trim().length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 4 characters long.'),
        ),
      );
      return;
    }

    final completed = await widget.appState.startCloudUpload(
      enableShortCode: _enableShortCode,
      password: _requirePassword ? _passwordController.text.trim() : null,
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

  @override
  Widget build(BuildContext context) {
    final files = widget.appState.stagedSendFiles;
    final totalBytes = files.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    final scheme = Theme.of(context).colorScheme;
    final isBusy = widget.appState.isBusy;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Send Files',
          subtitle:
              'Pick files from your device and upload directly to private storage.',
          trailing: FilledButton.icon(
            onPressed: isBusy ? null : _pickRealFiles,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Pick Files'),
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
                    icon: Icon(Icons.auto_awesome_outlined),
                    label: Text('Hybrid (Auto)'),
                  ),
                  ButtonSegment(
                    value: TransferMode.cloud,
                    icon: Icon(Icons.cloud_upload_outlined),
                    label: Text('Cloud'),
                  ),
                  ButtonSegment(
                    value: TransferMode.local,
                    icon: Icon(Icons.wifi_tethering_rounded),
                    label: Text('Local LAN'),
                  ),
                ],
                selected: {_selectedRoute},
                onSelectionChanged: (selection) {
                  setState(() => _selectedRoute = selection.first);
                },
              ),
              const SizedBox(height: 10),
              Text(
                _routeExplanation(_selectedRoute),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const Divider(height: 24),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _enableShortCode,
                onChanged: (value) => setState(() => _enableShortCode = value),
                title: const Text('Generate short 6-character transfer code'),
                subtitle: const Text(
                  'Short-lived rate-limited code for quick typing on another device.',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _requirePassword,
                onChanged: (value) => setState(() => _requirePassword = value),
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
                'Choose one or more files from your computer or phone to compute SHA-256 and upload via Cloud or Nearby LAN.',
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
                  onPressed: isBusy ? null : _startUpload,
                  icon: isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_rounded),
                  label: Text(
                    isBusy
                        ? 'Uploading...'
                        : (_selectedRoute == TransferMode.local
                            ? 'Choose Nearby Device'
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

  String _routeExplanation(TransferMode mode) {
    switch (mode) {
      case TransferMode.hybrid:
        return 'Prefers direct LAN when a peer is nearby; uses Cloud when remote.';
      case TransferMode.cloud:
        return 'Streams directly to private S3/MinIO storage and generates an expiring link, QR code, and short code.';
      case TransferMode.local:
        return 'Transfers directly over your local Wi-Fi/LAN without sending file bytes to any cloud server (Phase 8-9).';
    }
  }
}
