import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/navigation/app_destinations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/transfer_models.dart';
import '../../core/services/local_lan_server.dart';
import '../../core/services/transfer_realtime_client.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class TransferProgressScreen extends StatelessWidget {
  const TransferProgressScreen({super.key, required this.appState});

  final AppState appState;

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = appState.activeTransfers;
    final incomingLan = appState.incomingLanSessions;
    final latestShare = appState.latestCompletedShare;
    final routeNote = appState.autoRouteNote;
    final lastError = appState.lastError;
    final latestHistory = appState.transferHistory.isNotEmpty
        ? appState.transferHistory.first
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        SectionHeader(
          title: 'Sharing',
          subtitle:
              'Auto-selects Wi-Fi LAN on same network or Cloud across networks.',
          trailing: StatusBadge(
            label: switch (appState.realtimeMode) {
              RealtimeTransportMode.websocket => 'Live WS',
              RealtimeTransportMode.polling => 'Live Sync',
              RealtimeTransportMode.disconnected =>
                active.isNotEmpty ? 'Active' : 'Ready',
            },
            icon: Icons.bolt_rounded,
            color: AppColors.gold,
          ),
        ),
        if (routeNote != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.goldPill.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.gold,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    routeNote,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (lastError != null && active.isEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF2B1315),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.5),
              ),
            ),
            child: Text(
              lastError,
              style: const TextStyle(
                color: Color(0xFFFCA5A5),
                fontSize: 13,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        for (final lan in incomingLan) ...[
          _IncomingLanSpeedCard(appState: appState, lan: lan),
          const SizedBox(height: 16),
        ],
        if (active.isNotEmpty) ...[
          for (final session in active) ...[
            _ActiveSharingSpeedCard(
              session: session,
              onPause: () => appState.pauseActiveTransfer(session.id),
              onCancel: () => appState.cancelActiveTransfer(session.id),
            ),
            const SizedBox(height: 16),
          ],
        ] else if (latestShare != null) ...[
          _CompletedCloudShareCard(
            session: latestShare,
            onCopy: (label, val) => _copy(context, label, val),
            onSendMore: () => appState.navigateTo(AppRouteId.home.index),
          ),
        ] else if (latestHistory != null &&
            (latestHistory.status == TransferStatus.paused ||
                latestHistory.status == TransferStatus.failed) &&
            appState.hasResumableState(latestHistory.id)) ...[
          _PausedOrInterruptedCard(
            session: latestHistory,
            isPaused: latestHistory.status == TransferStatus.paused,
            onResume: () => appState.resumeTransfer(latestHistory.id),
            onBackHome: () => appState.navigateTo(AppRouteId.home.index),
          ),
        ] else if (latestHistory != null &&
            latestHistory.status == TransferStatus.completed) ...[
          _CompletedTransferSummaryCard(
            session: latestHistory,
            onBackHome: () => appState.navigateTo(AppRouteId.home.index),
          ),
        ] else ...[
          EmptyStateCard(
            icon: Icons.bolt_rounded,
            title: 'Ready to share',
            description:
                'Tap Select Files on Home or Connect on any nearby device to stream with live speed monitoring.',
            actionLabel: 'Go to Home',
            onAction: () => appState.navigateTo(AppRouteId.home.index),
          ),
        ],
      ],
    );
  }
}

class _ActiveSharingSpeedCard extends StatelessWidget {
  const _ActiveSharingSpeedCard({
    required this.session,
    required this.onPause,
    required this.onCancel,
  });

  final TransferSession session;
  final VoidCallback onPause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final pct = (session.overallProgress * 100).round();
    final remaining =
        (session.totalBytes - session.transferredBytes).clamp(0, session.totalBytes);
    final isLan = session.mode == TransferMode.local;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.goldPill,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isLan
                          ? Icons.wifi_tethering_rounded
                          : Icons.cloud_upload_rounded,
                      color: AppColors.gold,
                      size: 15,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isLan ? 'Direct Wi-Fi LAN' : 'Cloud Transfer',
                      style: const TextStyle(
                        color: AppColors.gold,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                session.status == TransferStatus.awaitingAcceptance
                    ? 'Waiting Accept'
                    : '$pct%',
                style: const TextStyle(
                  color: AppColors.gold,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            session.peerName,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _MetricBlock(
                        label: 'Sharing Speed',
                        value: formatSpeed(session.bytesPerSecond),
                        highlight: true,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 32,
                      color: AppColors.border,
                    ),
                    Expanded(
                      child: _MetricBlock(
                        label: 'Transferred',
                        value:
                            '${formatBytes(session.transferredBytes)} / ${formatBytes(session.totalBytes)}',
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 32,
                      color: AppColors.border,
                    ),
                    Expanded(
                      child: _MetricBlock(
                        label: 'Remaining',
                        value: formatEta(remaining, session.bytesPerSecond),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: session.overallProgress,
                    minHeight: 8,
                    color: AppColors.gold,
                    backgroundColor: const Color(0xFF2D2D34),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final file in session.files) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.insert_drive_file_rounded,
                    color: AppColors.gold,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      file.relativePath != null &&
                              file.relativePath!.isNotEmpty
                          ? file.relativePath!
                          : file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${formatBytes(file.bytesTransferred)} / ${formatBytes(file.sizeBytes)}',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onPause,
                  icon: const Icon(Icons.pause_rounded, size: 18),
                  label: const Text('Pause'),
                ),
                OutlinedButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomingLanSpeedCard extends StatelessWidget {
  const _IncomingLanSpeedCard({
    required this.appState,
    required this.lan,
  });

  final AppState appState;
  final IncomingLanSession lan;

  @override
  Widget build(BuildContext context) {
    final total = lan.totalBytes;
    final done = lan.transferredBytes;
    final progress = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.download_rounded,
                color: AppColors.gold,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Incoming from ${lan.senderName}',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                formatSpeed(lan.bytesPerSecond),
                style: const TextStyle(
                  color: AppColors.gold,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final f in lan.files)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${f.relativePath != null && f.relativePath!.isNotEmpty ? f.relativePath! : f.name} (${formatBytes(f.sizeBytes)})',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          if (lan.status == TransferStatus.paused) ...[
            const SizedBox(height: 6),
            const Text(
              'Paused by sender — partial bytes kept for resume.',
              style: TextStyle(color: AppColors.gold, fontSize: 12),
            ),
          ],
          if (lan.status == TransferStatus.transferring) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                color: AppColors.gold,
                backgroundColor: AppColors.surfaceElevated,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${formatBytes(done)} / ${formatBytes(total)} • ${formatSpeed(lan.bytesPerSecond)}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
          if (lan.status == TransferStatus.awaitingAcceptance) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: () =>
                      appState.acceptIncomingLanSession(lan.sessionId),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Accept LAN Transfer'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      appState.rejectIncomingLanSession(lan.sessionId),
                  child: const Text('Reject'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CompletedCloudShareCard extends StatelessWidget {
  const _CompletedCloudShareCard({
    required this.session,
    required this.onCopy,
    required this.onSendMore,
  });

  final TransferSession session;
  final void Function(String label, String value) onCopy;
  final VoidCallback onSendMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.onlineGreen,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Uploaded to Cloud — Ready to Share',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (session.shareUrl != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.gold, width: 2),
              ),
              child: QrImageView(
                data: session.shareUrl!,
                version: QrVersions.auto,
                size: 190,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (session.shortCode != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Text(
                    'Short Code: ',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  Expanded(
                    child: Text(
                      session.shortCode!,
                      style: const TextStyle(
                        color: AppColors.gold,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        onCopy('Short Code', session.shortCode!),
                    child: const Text('Copy'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (session.shareUrl != null)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => onCopy('Share Link', session.shareUrl!),
                icon: const Icon(Icons.link_rounded),
                label: const Text('Copy Share Link'),
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onSendMore,
              child: const Text('Done / Send More'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PausedOrInterruptedCard extends StatelessWidget {
  const _PausedOrInterruptedCard({
    required this.session,
    required this.isPaused,
    required this.onResume,
    required this.onBackHome,
  });

  final TransferSession session;
  final bool isPaused;
  final VoidCallback onResume;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    final pct = (session.overallProgress * 100).round();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isPaused
                    ? Icons.pause_circle_outline_rounded
                    : Icons.refresh_rounded,
                color: AppColors.gold,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isPaused
                      ? 'Paused (${session.peerName})'
                      : 'Interrupted (${session.peerName})',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: const TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${formatBytes(session.transferredBytes)} / ${formatBytes(session.totalBytes)} saved — resume seamlessly from last checkpoint.',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: onResume,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Resume Transfer'),
              ),
              OutlinedButton(
                onPressed: onBackHome,
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompletedTransferSummaryCard extends StatelessWidget {
  const _CompletedTransferSummaryCard({
    required this.session,
    required this.onBackHome,
  });

  final TransferSession session;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.onlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.onlineGreen,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Completed with ${session.peerName}',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${session.files.length} file(s) • ${formatBytes(session.totalBytes)} • ${session.mode == TransferMode.local ? 'Direct Wi-Fi LAN' : 'Cloud'}',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onBackHome,
              child: const Text('Back to Home'),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricBlock extends StatelessWidget {
  const _MetricBlock({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: highlight ? AppColors.gold : AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
