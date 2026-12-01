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

  @override
  void initState() {
    super.initState();
    _selectedRoute = widget.appState.defaultMode;
  }

  Future<void> _showStageFileDialog() async {
    final nameController = TextEditingController();
    final sizeController = TextEditingController(text: '1048576');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stage File Metadata (Phase 2)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Native OS file picking activates with cloud upload in Phase 5. You can test queue & safety checks here:',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'File name (e.g. report.pdf or installer.dmg)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: sizeController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Size in bytes',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Add to Queue'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameController.text.trim().isNotEmpty) {
      final size = int.tryParse(sizeController.text.trim()) ?? 0;
      widget.appState.stageFile(
        name: nameController.text.trim(),
        sizeBytes: size.clamp(0, 2147483648),
      );
    }

    nameController.dispose();
    sizeController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.appState.stagedSendFiles;
    final totalBytes = files.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Send Files',
          subtitle: 'Stage files, pick a delivery route, and set safety controls.',
          trailing: FilledButton.icon(
            onPressed: _showStageFileDialog,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add File'),
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Transfer Route',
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
              const Divider(height: 28),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _requirePassword,
                onChanged: (value) => setState(() => _requirePassword = value),
                title: const Text('Protect transfer with optional password'),
                subtitle: const Text(
                  'Recommended when sharing links in public or group channels.',
                ),
              ),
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
                  onPressed: widget.appState.clearStagedFiles,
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
                'Add files to inspect sanitized filenames, executable warnings, and prepare a Cloud or Nearby LAN transfer.',
            actionLabel: 'Stage a File',
            onAction: _showStageFileDialog,
          )
        else ...[
          for (final file in files) ...[
            FileItemCard(
              file: file,
              warnIfRisky: widget.appState.warnRiskyFileTypes,
              onRemove: () => widget.appState.removeStagedFile(file.id),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Cloud upload & LAN streaming connect in Phases 5 and 9. Inspecting Cloud/QR setup next.',
                        ),
                      ),
                    );
                    widget.appState.navigateTo(
                      _selectedRoute == TransferMode.local
                          ? AppRouteId.nearby.index
                          : AppRouteId.cloudTransfer.index,
                    );
                  },
                  icon: const Icon(Icons.rocket_launch_outlined),
                  label: Text(
                    _selectedRoute == TransferMode.local
                        ? 'Choose Nearby Device'
                        : 'Continue to Cloud Upload',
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
        return 'Prefers direct LAN when a peer is nearby; asks you before using Cloud if LAN is unavailable.';
      case TransferMode.cloud:
        return 'Uploads directly to private S3/MinIO storage and generates an expiring link, QR code, and short code.';
      case TransferMode.local:
        return 'Transfers directly over your local Wi-Fi/LAN without sending file bytes to any cloud server.';
    }
  }
}
