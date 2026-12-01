import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class TransferProgressScreen extends StatelessWidget {
  const TransferProgressScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final active = appState.activeTransfers;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Transfer Progress',
          subtitle:
              'Real-time byte-accurate upload/download progress and SHA-256 verification.',
        ),
        const SizedBox(height: 20),
        if (active.isEmpty)
          EmptyStateCard(
            icon: Icons.sync_rounded,
            title: 'No active transfers running',
            description:
                'Live byte progress, cancellation, and SHA-256 verification states stream here while files upload or download.',
            actionLabel: 'Go to Send Files',
            onAction: () => appState.navigateTo(AppRouteId.send.index),
          )
        else
          ...active.map(
            (session) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            session.peerName,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        StatusBadge(
                          label: session.status.name,
                          icon: Icons.bolt_rounded,
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Cancel transfer',
                          onPressed: () =>
                              appState.cancelActiveTransfer(session.id),
                          icon: const Icon(Icons.cancel_outlined),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: session.overallProgress,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${formatBytes(session.transferredBytes)} / ${formatBytes(session.totalBytes)}',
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
