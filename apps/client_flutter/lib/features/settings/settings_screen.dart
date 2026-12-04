import 'package:material_ui/material_ui.dart';

import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _backendController;
  late final TextEditingController _emailController;

  @override
  void initState() {
    super.initState();
    _backendController = TextEditingController(text: widget.appState.backendUrl);
    _emailController = TextEditingController(text: widget.appState.userEmail);
  }

  @override
  void dispose() {
    _backendController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Settings',
          subtitle: 'Appearance, default transfer route, security, and server URL.',
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: Text('Dark'),
                  ),
                ],
                selected: {widget.appState.themeMode},
                onSelectionChanged: (selection) =>
                    widget.appState.setThemeMode(selection.first),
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
                'Your Cloud Email (Gmail)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Gmail / Email for Cloud Inbox',
                  hintText: 'you@gmail.com',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.tonal(
                    onPressed: () async {
                      final ok =
                          await widget.appState.setUserEmail(_emailController.text);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Cloud email updated.'
                                : (widget.appState.lastError ??
                                    'Enter a valid email address.'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Save Email'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Used to receive Blip-style Cloud files sent to your email.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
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
                'Default Transfer Preference',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<TransferMode>(
                segments: const [
                  ButtonSegment(
                    value: TransferMode.hybrid,
                    label: Text('Hybrid'),
                  ),
                  ButtonSegment(
                    value: TransferMode.cloud,
                    label: Text('Cloud'),
                  ),
                  ButtonSegment(
                    value: TransferMode.local,
                    label: Text('Local LAN'),
                  ),
                ],
                selected: {widget.appState.defaultMode},
                onSelectionChanged: (selection) =>
                    widget.appState.setDefaultMode(selection.first),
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
                'Your Cloud Email (Gmail)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Gmail / Email for Cloud Inbox',
                  hintText: 'you@gmail.com',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.tonal(
                    onPressed: () async {
                      final ok =
                          await widget.appState.setUserEmail(_emailController.text);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Cloud email updated.'
                                : (widget.appState.lastError ??
                                    'Enter a valid email address.'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Save Email'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Used to receive Blip-style Cloud files sent to your email.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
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
                'Security & Safety',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: widget.appState.requireManualAccept,
                onChanged: widget.appState.setRequireManualAccept,
                title: const Text('Always ask before accepting incoming files'),
                subtitle: const Text(
                  'Recommended: prevents unsolicited downloads onto your device.',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: widget.appState.warnRiskyFileTypes,
                onChanged: widget.appState.setWarnRiskyFileTypes,
                title: const Text('Warn on executable & installer file types'),
                subtitle: const Text(
                  'Downloaded files are never executed automatically.',
                ),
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
                'Your Cloud Email (Gmail)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Gmail / Email for Cloud Inbox',
                  hintText: 'you@gmail.com',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.tonal(
                    onPressed: () async {
                      final ok =
                          await widget.appState.setUserEmail(_emailController.text);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Cloud email updated.'
                                : (widget.appState.lastError ??
                                    'Enter a valid email address.'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Save Email'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Used to receive Blip-style Cloud files sent to your email.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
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
                'Cloud Backend API',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _backendController,
                decoration: const InputDecoration(
                  labelText: 'FastAPI Base URL',
                  hintText: 'https://files.example.com',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.tonal(
                    onPressed: () {
                      widget.appState.setBackendUrl(_backendController.text);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Backend URL updated.')),
                      );
                    },
                    child: const Text('Save URL'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No storage credentials are ever stored in the client.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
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
