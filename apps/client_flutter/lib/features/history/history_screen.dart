import 'package:material_ui/material_ui.dart';

import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

enum _HistoryFilter { all, sent, received, cloud, local }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final filtered = widget.appState.transferHistory.where((session) {
      switch (_filter) {
        case _HistoryFilter.all:
          return true;
        case _HistoryFilter.sent:
          return session.direction == TransferDirection.send;
        case _HistoryFilter.received:
          return session.direction == TransferDirection.receive;
        case _HistoryFilter.cloud:
          return session.mode == TransferMode.cloud;
        case _HistoryFilter.local:
          return session.mode == TransferMode.local;
      }
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SectionHeader(
          title: 'Transfer History',
          subtitle: 'Completed, expired, rejected, and cancelled transfers.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in _HistoryFilter.values)
              ChoiceChip(
                label: Text(_labelFor(item)),
                selected: _filter == item,
                onSelected: (_) => setState(() => _filter = item),
              ),
          ],
        ),
        const SizedBox(height: 20),
        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.history_rounded,
            title: 'No transfer history matching this filter',
            description:
                'Completed Cloud and Local transfers with integrity status and expiration timestamps will be logged here.',
          )
        else
          ...filtered.map(
            (session) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    session.direction == TransferDirection.send
                        ? Icons.north_east_rounded
                        : Icons.south_west_rounded,
                  ),
                  title: Text(session.peerName),
                  subtitle: Text(
                    '${session.files.length} files • ${formatBytes(session.totalBytes)}',
                  ),
                  trailing: Text(formatRelativeTime(session.createdAt)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _labelFor(_HistoryFilter filter) {
    switch (filter) {
      case _HistoryFilter.all:
        return 'All';
      case _HistoryFilter.sent:
        return 'Sent';
      case _HistoryFilter.received:
        return 'Received';
      case _HistoryFilter.cloud:
        return 'Cloud';
      case _HistoryFilter.local:
        return 'Local LAN';
    }
  }
}
