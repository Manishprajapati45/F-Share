import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/navigation/app_destinations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/transfer_models.dart';
import '../../core/state/app_state.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.appState});

  final AppState appState;

  Future<void> _pickAndSendFiles(
    BuildContext context, {
    DiscoveredPeer? preferredPeer,
    String? recipientEmail,
  }) async {
    if (preferredPeer != null) {
      appState.selectLanPeer(preferredPeer);
    }

    var filesToSend =
        appState.stagedSendFiles.where((f) => f.localPath != null).toList();
    if (filesToSend.isEmpty) {
      final picked = await FilePicker.pickFiles();
      if (picked.isEmpty) return;
      for (final file in picked) {
        final path = file.path;
        if (path == null) continue;
        final sizeBytes = file.lengthSync() ?? await file.length() ?? 0;
        appState.stageFile(
          name: file.name,
          sizeBytes: sizeBytes,
          localPath: path,
        );
      }
      filesToSend =
          appState.stagedSendFiles.where((f) => f.localPath != null).toList();
      if (filesToSend.isEmpty) return;
    }

    appState.navigateTo(AppRouteId.transferProgress.index);
    unawaited(
      appState.sendFilesAutomatically(
        preferredPeer: preferredPeer,
        recipientEmail: recipientEmail,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final peers = appState.nearbyPeers;
    final isOnline =
        appState.isLanReceiverRunning || appState.isLocalDiscoveryActive;
    final isDesktop =
        Platform.isMacOS || Platform.isWindows || Platform.isLinux;
    final incomingCount = appState.incomingLanSessions.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        _FShareHeaderBar(
          incomingCount: incomingCount,
          onSettingsTap: () => appState.navigateTo(AppRouteId.settings.index),
          onActionTap: () => appState.navigateTo(AppRouteId.receive.index),
        ),
        const SizedBox(height: 18),
        _SelectFilesHeroCard(
          onTap: () => _pickAndSendFiles(context),
        ),
        const SizedBox(height: 18),
        _YourDeviceCard(
          deviceName: appState.deviceName,
          platformLabel: _platformLabel(Platform.operatingSystem),
          isDesktop: isDesktop,
          isOnline: isOnline,
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Icon(
              Icons.wifi_tethering_rounded,
              color: AppColors.gold,
              size: 20,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Scanned Devices',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Scan Devices',
              onPressed: () => appState.startLocalDiscovery(),
              icon: const Icon(
                Icons.refresh_rounded,
                color: AppColors.textPrimary,
                size: 22,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (peers.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceElevated,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.radar_rounded,
                    color: AppColors.gold,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Searching same Wi-Fi...',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Select Files anytime — uses Cloud automatically if not on same network.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          for (final peer in peers) ...[
            _ScannedDeviceTile(
              peer: peer,
              isSelected: appState.selectedLanPeer?.id == peer.id,
              onConnect: () => _pickAndSendFiles(context, preferredPeer: peer),
            ),
            const SizedBox(height: 10),
          ],
        const SizedBox(height: 20),
        _CloudEmailSection(
          appState: appState,
          onSendToEmail: (email) => _pickAndSendFiles(
            context,
            recipientEmail: email,
          ),
        ),
      ],
    );
  }
}

class _FShareHeaderBar extends StatelessWidget {
  const _FShareHeaderBar({
    required this.incomingCount,
    required this.onSettingsTap,
    required this.onActionTap,
  });

  final int incomingCount;
  final VoidCallback onSettingsTap;
  final VoidCallback onActionTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Image.asset(
            'assets/images/fshare_logo.png',
            width: 42,
            height: 42,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RichText(
                text: const TextSpan(
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                  children: [
                    TextSpan(
                      text: 'F',
                      style: TextStyle(color: AppColors.gold),
                    ),
                    TextSpan(
                      text: '-Share',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
              const Text(
                'Secure and Fast',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        _CircleHeaderIcon(
          icon: Icons.settings_rounded,
          tooltip: 'Settings',
          onTap: onSettingsTap,
        ),
        const SizedBox(width: 10),
        Stack(
          clipBehavior: Clip.none,
          children: [
            _CircleHeaderIcon(
              icon: Icons.volume_up_rounded,
              tooltip: 'Receive / Incoming',
              onTap: onActionTap,
            ),
            if (incomingCount > 0)
              Positioned(
                right: 2,
                top: 2,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.gold,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CircleHeaderIcon extends StatelessWidget {
  const _CircleHeaderIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.border),
          ),
          child: Icon(icon, color: AppColors.textPrimary, size: 20),
        ),
      ),
    );
  }
}

class _SelectFilesHeroCard extends StatelessWidget {
  const _SelectFilesHeroCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF141416),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 224,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFF342A10)),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _GoldWavePainter()),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF1A1710).withValues(alpha: 0.72),
                        border: Border.all(color: AppColors.gold, width: 1.8),
                      ),
                      child: const Icon(
                        Icons.perm_media_rounded,
                        color: AppColors.textPrimary,
                        size: 38,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Select Files',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tap to choose files, photos, or folders',
                      style: TextStyle(
                        color: Color(0xFFBDBDC4),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoldWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final topLeftPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.56, 0)
      ..cubicTo(
        size.width * 0.40,
        size.height * 0.14,
        size.width * 0.28,
        size.height * 0.58,
        0,
        size.height * 0.84,
      )
      ..close();

    final topLeftPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.gold.withValues(alpha: 0.92),
          AppColors.goldDeep.withValues(alpha: 0.25),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width * 0.6, size.height * 0.85));
    canvas.drawPath(topLeftPath, topLeftPaint);

    final subtleTopCurve = Path()
      ..moveTo(size.width * 0.15, 0)
      ..lineTo(size.width * 0.74, 0)
      ..cubicTo(
        size.width * 0.55,
        size.height * 0.22,
        size.width * 0.26,
        size.height * 0.42,
        0,
        size.height * 0.56,
      )
      ..close();
    canvas.drawPath(
      subtleTopCurve,
      Paint()..color = AppColors.goldWarm.withValues(alpha: 0.16),
    );

    final bottomRightPath = Path()
      ..moveTo(size.width, size.height * 0.30)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.50, size.height)
      ..cubicTo(
        size.width * 0.62,
        size.height * 0.72,
        size.width * 0.78,
        size.height * 0.46,
        size.width,
        size.height * 0.30,
      )
      ..close();

    final bottomRightPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomRight,
        colors: [
          AppColors.gold.withValues(alpha: 0.88),
          AppColors.goldDeep.withValues(alpha: 0.30),
        ],
      ).createShader(
        Rect.fromLTWH(
          size.width * 0.45,
          size.height * 0.3,
          size.width * 0.55,
          size.height * 0.7,
        ),
      );
    canvas.drawPath(bottomRightPath, bottomRightPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _YourDeviceCard extends StatelessWidget {
  const _YourDeviceCard({
    required this.deviceName,
    required this.platformLabel,
    required this.isDesktop,
    required this.isOnline,
  });

  final String deviceName;
  final String platformLabel;
  final bool isDesktop;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                isDesktop ? Icons.laptop_mac_rounded : Icons.smartphone_rounded,
                color: AppColors.gold,
                size: 18,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Your Device',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isOnline
                      ? AppColors.onlineBg
                      : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isOnline
                        ? AppColors.onlineBorder
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: isOnline
                            ? AppColors.onlineGreen
                            : AppColors.textSecondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOnline ? 'Online' : 'Standby',
                      style: TextStyle(
                        color: isOnline
                            ? const Color(0xFF4ADE80)
                            : AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: Color(0xFF141416),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isDesktop
                        ? Icons.laptop_mac_rounded
                        : Icons.smartphone_rounded,
                    color: AppColors.gold,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        deviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$platformLabel • F-Share v1.0',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.wifi_rounded,
                  color: AppColors.gold,
                  size: 22,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannedDeviceTile extends StatelessWidget {
  const _ScannedDeviceTile({
    required this.peer,
    required this.isSelected,
    required this.onConnect,
  });

  final DiscoveredPeer peer;
  final bool isSelected;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final lower = peer.platform.toLowerCase();
    final isLaptop = lower.contains('mac') ||
        lower.contains('win') ||
        lower.contains('linux');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSelected
              ? AppColors.gold.withValues(alpha: 0.65)
              : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.surfaceElevated,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isLaptop ? Icons.laptop_mac_rounded : Icons.smartphone_rounded,
              color: AppColors.gold,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  peer.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_platformLabel(peer.platform)} • ${isSelected ? 'Selected' : 'Available'}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: AppColors.gold,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: onConnect,
              borderRadius: BorderRadius.circular(999),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      color: AppColors.background,
                      size: 8,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Connect',
                      style: TextStyle(
                        color: AppColors.background,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _platformLabel(String raw) {
  switch (raw.toLowerCase()) {
    case 'macos':
      return 'macOS';
    case 'android':
      return 'Android';
    case 'ios':
      return 'iOS';
    case 'windows':
      return 'Windows';
    case 'linux':
      return 'Linux';
    default:
      return raw.isEmpty ? 'Device' : raw;
  }
}

class _CloudEmailSection extends StatefulWidget {
  const _CloudEmailSection({
    required this.appState,
    required this.onSendToEmail,
  });

  final AppState appState;
  final Future<void> Function(String email) onSendToEmail;

  @override
  State<_CloudEmailSection> createState() => _CloudEmailSectionState();
}

class _CloudEmailSectionState extends State<_CloudEmailSection> {
  final TextEditingController _emailController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submitEmail([String? overrideEmail]) async {
    final candidate = (overrideEmail ?? _emailController.text).trim().toLowerCase();
    if (!AppState.isValidEmail(candidate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid Gmail / email (e.g. friend@gmail.com).'),
        ),
      );
      return;
    }
    if (overrideEmail == null) {
      _emailController.text = candidate;
    }
    await widget.onSendToEmail(candidate);
  }

  @override
  Widget build(BuildContext context) {
    final recents = widget.appState.recentRecipientEmails;
    final myEmail = widget.appState.userEmail;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.cloud_upload_rounded,
              color: AppColors.gold,
              size: 20,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Cloud',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (myEmail.isNotEmpty)
              Flexible(
                child: Text(
                  myEmail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Send to someone by Gmail / Email anywhere across networks',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submitEmail(),
                      decoration: const InputDecoration(
                        hintText: 'friend@gmail.com',
                        prefixIcon: Icon(
                          Icons.alternate_email_rounded,
                          color: AppColors.gold,
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Material(
                    color: AppColors.gold,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: _submitEmail,
                      borderRadius: BorderRadius.circular(999),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Text(
                          'Send',
                          style: TextStyle(
                            color: AppColors.background,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (recents.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Recent Cloud Contacts',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final email in recents.take(4)) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: Color(0xFF141416),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person_rounded,
                            color: AppColors.gold,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => _submitEmail(email),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.gold,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Send',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
