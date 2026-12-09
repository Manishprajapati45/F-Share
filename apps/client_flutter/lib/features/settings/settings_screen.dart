import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';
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
  late final TextEditingController _deviceNameController;
  late final TextEditingController _backendController;
  late final TextEditingController _emailController;
  final TextEditingController _otpController = TextEditingController();
  bool _testingConnection = false;

  @override
  void initState() {
    super.initState();
    _deviceNameController =
        TextEditingController(text: widget.appState.deviceName);
    _backendController = TextEditingController(text: widget.appState.backendUrl);
    _emailController = TextEditingController(text: widget.appState.userEmail);
  }

  @override
  void dispose() {
    _deviceNameController.dispose();
    _backendController.dispose();
    _emailController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    widget.appState.setBackendUrl(_backendController.text);
    setState(() => _testingConnection = true);
    final ok = await widget.appState.refreshBackendHealth();
    if (!mounted) return;
    setState(() => _testingConnection = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Connected to F-Share server (${widget.appState.backendUrl}).'
              : 'Could not reach F-Share server at ${widget.appState.backendUrl}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.appState;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Settings',
          subtitle: 'Device identity, Cloud verification, route preference, and server URL.',
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Device Name',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _deviceNameController,
                decoration: const InputDecoration(
                  labelText: 'Visible Name on LAN & Cloud',
                  hintText: "e.g. Manish's Phone",
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () {
                  state.setDeviceName(_deviceNameController.text);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Device name updated to "${state.deviceName}".'),
                    ),
                  );
                },
                child: const Text('Save Device Name'),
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
                    icon: Icon(Icons.brightness_auto_outlined, size: 18),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined, size: 18),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined, size: 18),
                    label: Text('Dark'),
                  ),
                ],
                selected: {state.themeMode},
                onSelectionChanged: (selection) =>
                    state.setThemeMode(selection.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Cloud Email (Gmail)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (state.isEmailAuthenticated)
                    const StatusBadge(
                      label: 'Verified',
                      icon: Icons.verified_rounded,
                      color: AppColors.onlineGreen,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                enabled: !state.isEmailAuthenticated,
                decoration: const InputDecoration(
                  labelText: 'Gmail / Email for Cloud Inbox',
                  hintText: 'you@gmail.com',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
              ),
              if (state.isOtpSent && !state.isEmailAuthenticated) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _otpController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '6-digit Verification Code',
                    hintText: 'Enter code',
                    prefixIcon: Icon(Icons.pin_outlined),
                  ),
                ),
                if (state.lastDevOtpHint != null) ...[
                  const SizedBox(height: 6),
                  ActionChip(
                    avatar: const Icon(
                      Icons.auto_fix_high_rounded,
                      size: 16,
                      color: AppColors.gold,
                    ),
                    label: Text('Dev Code: ${state.lastDevOtpHint} (Tap to fill)'),
                    onPressed: () {
                      _otpController.text = state.lastDevOtpHint!;
                    },
                  ),
                ],
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (!state.isEmailAuthenticated) ...[
                    FilledButton.tonal(
                      onPressed: state.isOtpRequestInFlight
                          ? null
                          : () async {
                              final ok = await state.requestEmailOtp(
                                email: _emailController.text,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'Verification code sent.'
                                        : (state.lastError ??
                                            'Could not send verification code.'),
                                  ),
                                ),
                              );
                            },
                      child: Text(
                        state.isOtpSent ? 'Resend Code' : 'Send Code',
                      ),
                    ),
                    if (state.isOtpSent)
                      FilledButton(
                        onPressed: state.isOtpRequestInFlight
                            ? null
                            : () async {
                                final ok = await state.verifyEmailOtp(
                                  email: _emailController.text,
                                  otp: _otpController.text,
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Email verified!'
                                          : (state.lastError ??
                                              'Verification failed.'),
                                    ),
                                  ),
                                );
                              },
                        child: const Text('Verify Email'),
                      ),
                  ] else
                    OutlinedButton.icon(
                      onPressed: () async {
                        await state.logoutCloudEmail();
                        _otpController.clear();
                      },
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Sign Out'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Verify your Gmail once with a one-time code to unlock your encrypted Cloud Inbox.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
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
                    label: Text('Auto'),
                  ),
                  ButtonSegment(
                    value: TransferMode.cloud,
                    label: Text('Cloud'),
                  ),
                  ButtonSegment(
                    value: TransferMode.local,
                    label: Text('Wi-Fi LAN'),
                  ),
                ],
                selected: {state.defaultMode},
                onSelectionChanged: (selection) =>
                    state.setDefaultMode(selection.first),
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
                value: state.requireManualAccept,
                onChanged: state.setRequireManualAccept,
                title: const Text('Always ask before accepting incoming files'),
                subtitle: const Text(
                  'Recommended: prevents unsolicited downloads onto your device.',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: state.warnRiskyFileTypes,
                onChanged: state.setWarnRiskyFileTypes,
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Cloud Backend API',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  StatusBadge(
                    label: state.isCloudBackendConnected ? 'Online' : 'Offline',
                    icon: state.isCloudBackendConnected
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    color: state.isCloudBackendConnected
                        ? AppColors.onlineGreen
                        : scheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _backendController,
                decoration: const InputDecoration(
                  labelText: 'FastAPI Base URL',
                  hintText: 'http://192.168.1.10:8000',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.tonal(
                    onPressed: () {
                      state.setBackendUrl(_backendController.text);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Backend URL updated.')),
                      );
                    },
                    child: const Text('Save URL'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _testingConnection ? null : _testConnection,
                    icon: _testingConnection
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check_rounded, size: 18),
                    label: const Text('Test Connection'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'No storage credentials are ever stored in the client.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
