import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key, required this.appState});

  final AppState appState;

  Future<void> _renameDeviceDialog(BuildContext context) async {
    final controller = TextEditingController(text: appState.deviceName);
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
      appState.setDeviceName(controller.text);
    }
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final devices = appState.savedDevices;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Device Management',
          subtitle: 'Manage this device alias and trusted peer certificates.',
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
                      appState.deviceName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'This device (shown to nearby peers and transfer previews)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _renameDeviceDialog(context),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Rename'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(
          title: 'Trusted & Known Devices',
          subtitle: 'Peers paired over LAN or linked to your account.',
        ),
        const SizedBox(height: 12),
        if (devices.isEmpty)
          const EmptyStateCard(
            icon: Icons.devices_rounded,
            title: 'No paired devices yet',
            description:
                'Devices you verify during Nearby LAN transfers (Phase 8–9) or register with the backend (Phase 4) will appear here.',
          )
        else
          ...devices.map(
            (device) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: ListTile(
                  leading: const Icon(Icons.devices_rounded),
                  title: Text(device.displayName),
                  subtitle: Text('${device.platform} • ${device.address}'),
                  trailing: Switch.adaptive(
                    value: device.isTrusted,
                    onChanged: (_) => appState.toggleDeviceTrust(device.id),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
