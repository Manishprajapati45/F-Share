import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/common_widgets.dart';

class QrShareScreen extends StatelessWidget {
  const QrShareScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'QR Code & Link Sharing',
          subtitle:
              'Generate unguessable share links, QR codes, and short codes in Phase 6.',
          trailing: StatusBadge(
            label: 'Phase 6 Integration',
            icon: Icons.qr_code_2_rounded,
            color: scheme.outline,
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  Container(
                    width: 196,
                    height: 196,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: scheme.outlineVariant,
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 84,
                          color: scheme.primary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'QR rendered on upload',
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'No active share link yet',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Once a cloud upload completes (Phase 5–6), this screen displays the scannable QR code, copyable HTTPS link, and optional expiring short code.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () =>
                        appState.navigateTo(AppRouteId.send.index),
                    icon: const Icon(Icons.upload_file_rounded),
                    label: const Text('Stage Files to Send'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
