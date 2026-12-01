import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final TextEditingController _codeOrLinkController = TextEditingController();

  @override
  void dispose() {
    _codeOrLinkController.dispose();
    super.dispose();
  }

  void _inspectLinkOrCode() {
    final input = _codeOrLinkController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Paste a share link or enter a short code first.')),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Transfer token lookup & explicit Accept/Reject flow connects to FastAPI in Phase 6.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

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
                'Open a Share Link or Transfer Code',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeOrLinkController,
                decoration: const InputDecoration(
                  hintText: 'https://.../t/... or 6-character code',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: _inspectLinkOrCode,
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('Inspect Transfer'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        widget.appState.navigateTo(AppRouteId.qrShare.index),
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
        EmptyStateCard(
          icon: Icons.inbox_outlined,
          title: 'No pending incoming transfers',
          description:
              'Incoming Cloud links and Nearby LAN requests requiring your Accept/Reject decision will appear right here.',
          actionLabel: 'Check Nearby Devices',
          onAction: () => widget.appState.navigateTo(AppRouteId.nearby.index),
        ),
      ],
    );
  }
}
