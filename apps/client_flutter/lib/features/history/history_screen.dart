import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';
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

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Transfer History?'),
        content: const Text(
          'This removes local transfer logs and paused checkpoints on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.appState.clearLocalHistory();
    }
  }

  void _openSessionDetails(TransferSession session) {
    final state = widget.appState;
    final canResume = state.hasResumableState(session.id) ||
        session.status == TransferStatus.paused;
    final canRetry = session.status == TransferStatus.failed ||
        session.status == TransferStatus.cancelled;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final count =
            session.files.isNotEmpty ? session.files.length : session.fileCount;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      session.direction == TransferDirection.send
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      color: AppColors.gold,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        session.peerName,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _statusChip(session.status),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${count == 1 ? '1 file' : '$count files'} • ${formatBytes(session.totalBytes)} • ${session.mode == TransferMode.local ? 'Direct Wi-Fi LAN' : 'Cloud'} • ${formatRelativeTime(session.createdAt)}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                if (session.errorMessage != null &&
                    session.errorMessage!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    session.errorMessage!,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: session.files.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final f = session.files[idx];
                      final display =
                          f.relativePath != null && f.relativePath!.isNotEmpty
                              ? f.relativePath!
                              : f.name;
                      return Row(
                        children: [
                          const Icon(
                            Icons.insert_drive_file_outlined,
                            size: 16,
                            color: AppColors.gold,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              display,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatBytes(f.sizeBytes),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (canResume)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          state.resumeTransfer(session.id);
                        },
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Resume'),
                      )
                    else if (canRetry)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          state.retryTransfer(session);
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    if (session.direction == TransferDirection.receive &&
                        session.status == TransferStatus.completed)
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(sheetContext).pop();
                          await state.openDownloadsFolder();
                        },
                        icon: const Icon(Icons.folder_open_rounded),
                        label: const Text('Open Downloads'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusChip(TransferStatus status) {
    final (label, color) = switch (status) {
      TransferStatus.completed => ('Completed', AppColors.onlineGreen),
      TransferStatus.awaitingAcceptance => ('Ready', AppColors.gold),
      TransferStatus.paused => ('Paused', AppColors.gold),
      TransferStatus.failed => ('Failed', const Color(0xFFEF4444)),
      TransferStatus.cancelled => ('Cancelled', AppColors.textSecondary),
      TransferStatus.rejected => ('Rejected', const Color(0xFFEF4444)),
      TransferStatus.expired => ('Expired', AppColors.textSecondary),
      _ => ('Active', AppColors.gold),
    };
    return StatusBadge(
      label: label,
      icon: status == TransferStatus.completed
          ? Icons.check_circle_outline_rounded
          : Icons.info_outline_rounded,
      color: color,
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.appState.transferHistory;
    final filtered = history.where((session) {
      switch (_filter) {
        case _HistoryFilter.all:
          return true;
        case _HistoryFilter.sent:
          return session.direction == TransferDirection.send;
        case _HistoryFilter.received:
          return session.direction == TransferDirection.receive;
        case _HistoryFilter.cloud:
          return session.mode == TransferMode.cloud ||
              session.mode == TransferMode.hybrid;
        case _HistoryFilter.local:
          return session.mode == TransferMode.local;
      }
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SectionHeader(
          title: 'Transfer History',
          subtitle: 'Completed, paused, and interrupted transfers on this device.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Sync History',
                onPressed: widget.appState.syncServerHistory,
                icon: const Icon(Icons.refresh_rounded),
              ),
              if (history.isNotEmpty)
                IconButton(
                  tooltip: 'Clear History',
                  onPressed: _confirmClearHistory,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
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
                selectedColor: AppColors.goldPill,
                checkmarkColor: AppColors.gold,
                labelStyle: TextStyle(
                  color:
                      _filter == item ? AppColors.gold : AppColors.textSecondary,
                  fontWeight:
                      _filter == item ? FontWeight.w700 : FontWeight.w500,
                ),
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
                'Completed Cloud and Local transfers with integrity status and resumable checkpoints will be logged here.',
          )
        else
          ...filtered.map(
            (session) {
              final count = session.files.isNotEmpty
                  ? session.files.length
                  : session.fileCount;
              final countLabel = count == 1 ? '1 file' : '$count files';
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () => _openSessionDetails(session),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      session.direction == TransferDirection.send
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      color: AppColors.gold,
                    ),
                    title: Text(session.peerName),
                    subtitle: Text(
                      '$countLabel • ${formatBytes(session.totalBytes)} • ${formatRelativeTime(session.createdAt)}',
                    ),
                    trailing: _statusChip(session.status),
                  ),
                ),
              );
            },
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
