import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final TextEditingController _pairCodeController = TextEditingController();
  String? _generatedCode;
  DateTime? _generatedExpiresAt;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    widget.appState.refreshPairings();
  }

  @override
  void dispose() {
    _pairCodeController.dispose();
    super.dispose();
  }

  Future<void> _renameDeviceDialog() async {
    final controller = TextEditingController(text: widget.appState.deviceName);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename This Device'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Visible device alias',
            hintText: 'e.g. Manish MacBook Air',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true) {
      widget.appState.setDeviceName(controller.text);
    }
    controller.dispose();
  }

  Future<void> _generateCode() async {
    setState(() => _isWorking = true);
    final result = await widget.appState.requestDevicePairing();
    if (!mounted) return;
    setState(() {
      _isWorking = false;
      if (result != null) {
        _generatedCode = result.pairingCode;
        _generatedExpiresAt = result.expiresAt;
      }
    });
    if (result == null && widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  Future<void> _pairWithCode() async {
    final code = _pairCodeController.text.trim();
    if (code.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid 6-digit pairing code.')),
      );
      return;
    }
    setState(() => _isWorking = true);
    final paired = await widget.appState.confirmDevicePairing(code);
    if (!mounted) return;
    setState(() => _isWorking = false);
    if (paired != null) {
      _pairCodeController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Paired with ${paired.deviceName}!')),
      );
    } else if (widget.appState.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.appState.lastError!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.appState;
    final paired = state.pairedDevices;
    final localSaved = state.savedDevices;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Device Management',
          subtitle: 'Manage this device alias, TLS pin, and trusted peer pairings.',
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
                  Icons.laptop_mac_rounded,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.deviceName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.hasBackendDevice
                          ? 'Registered • TLS Pin: ${state.lanCertShortFingerprint ?? "Ready"}'
                          : 'Tap Pair or Register below to link across networks',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _renameDeviceDialog,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Rename'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pair Device (6-Digit Code)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Generate a one-time 6-digit code on one device and enter it on the other.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              if (_generatedCode != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _generatedCode!,
                              style: const TextStyle(
                                color: AppColors.gold,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 4,
                              ),
                            ),
                            if (_generatedExpiresAt != null)
                              Text(
                                'Valid for 5 minutes',
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: _generatedCode!),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Pairing code copied.'),
                            ),
                          );
                        },
                        child: const Text('Copy'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _isWorking ? null : _generateCode,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('Generate Pairing Code'),
                  ),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pairCodeController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Enter 6-digit code from peer',
                        hintText: '123456',
                        prefixIcon: Icon(Icons.pin_outlined),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _isWorking ? null : _pairWithCode,
                    child: const Text('Pair'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionHeader(
          title: 'Trusted & Paired Devices',
          subtitle: 'Paired peers pinned with verified device credentials.',
          trailing: IconButton(
            tooltip: 'Refresh Paired Devices',
            onPressed: state.refreshPairings,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ),
        const SizedBox(height: 12),
        if (paired.isEmpty && localSaved.isEmpty)
          const EmptyStateCard(
            icon: Icons.devices_rounded,
            title: 'No paired devices yet',
            description:
                'Generate a 6-digit pairing code above to trust and sync devices seamlessly.',
          )
        else ...[
          for (final device in paired)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: ListTile(
                  leading: Icon(
                    Icons.devices_rounded,
                    color: device.isOnline
                        ? AppColors.onlineGreen
                        : AppColors.textSecondary,
                  ),
                  title: Text(device.deviceName),
                  subtitle: Text(
                    '${device.platform} • ${device.isOnline ? 'Online' : 'Last seen ${formatRelativeTime(device.lastSeenAt)}'}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove pairing',
                    onPressed: () => state.revokePairing(device.pairingId),
                    icon: const Icon(Icons.link_off_rounded),
                  ),
                ),
              ),
            ),
          for (final device in localSaved)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: ListTile(
                  leading: const Icon(Icons.devices_rounded),
                  title: Text(device.displayName),
                  subtitle: Text('${device.platform} • ${device.address}'),
                  trailing: Switch.adaptive(
                    value: device.isTrusted,
                    onChanged: (_) => state.toggleDeviceTrust(device.id),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
