import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/transfer_models.dart';
import '../services/cloud_api_client.dart';
import '../services/lan_tls_identity.dart';
import '../services/local_discovery_service.dart';
import '../services/local_lan_client.dart';
import '../services/local_lan_server.dart';
import '../services/transfer_realtime_client.dart';
import '../utils/file_hasher.dart';
import '../utils/formatters.dart';

const String _defaultApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://localhost:8000',
);

String _resolveDefaultDeviceName() {
  try {
    final host = Platform.localHostname
        .replaceFirst(RegExp(r'\.local\.?$'), '')
        .trim();
    if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
      return host;
    }
    switch (Platform.operatingSystem) {
      case 'android':
        return 'Android Phone';
      case 'ios':
        return 'iPhone';
      case 'macos':
        return 'Mac';
      case 'windows':
        return 'Windows PC';
      case 'linux':
        return 'Linux PC';
      default:
        return 'FileShare Device';
    }
  } catch (_) {
    return 'FileShare Device';
  }
}

class AppState extends ChangeNotifier {
  AppState({
    CloudApiClient? cloudClient,
    TransferRealtimeClient? realtimeClient,
    LocalDiscoveryService? localDiscovery,
    LocalLanClient? lanClient,
  })  : _cloudClient =
            cloudClient ?? CloudApiClient(baseUrl: _defaultApiBaseUrl) {
    _backendUrl = _cloudClient.baseUrl;
    final deviceId =
        localDiscovery?.localDeviceId ?? 'dev_${DateTime.now().microsecondsSinceEpoch}';
    _realtimeClient =
        realtimeClient ?? TransferRealtimeClient(apiClient: _cloudClient);
    _localDiscovery = localDiscovery ??
        LocalDiscoveryService(localDeviceId: deviceId);
    _lanClient = lanClient ?? LocalLanClient(localDeviceId: deviceId);
    unawaited(_loadPersistedPrefs());
  }

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static bool isValidEmail(String raw) =>
      _emailRegex.hasMatch(raw.trim().toLowerCase());

  final CloudApiClient _cloudClient;
  late final TransferRealtimeClient _realtimeClient;
  late final LocalDiscoveryService _localDiscovery;
  late final LocalLanClient _lanClient;
  LanTlsIdentity? _lanIdentity;
  LocalLanServer? _lanServer;
  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<List<IncomingLanSession>>? _lanSessionsSub;
  DiscoveredPeer? _selectedLanPeer;
  final List<IncomingLanSession> _incomingLanSessions = [];

  ThemeMode _themeMode = ThemeMode.dark;
  TransferMode _defaultMode = TransferMode.hybrid;
  String _deviceName = _resolveDefaultDeviceName();
  String _backendUrl = _defaultApiBaseUrl;
  String _userEmail = '';
  bool _isInboxLoading = false;
  bool _requireManualAccept = true;
  bool _warnRiskyFileTypes = true;
  int _cloudExpiryHours = 24;
  int _maxDownloads = 5;
  int _selectedDestinationIndex = 0;

  bool _isCloudBackendConnected = false;
  bool _isBusy = false;
  String? _lastError;
  String? _autoRouteNote;

  TransferSession? _latestCompletedShare;
  TransferSession? _inspectedIncomingTransfer;
  String? _incomingPassword;
  String? _lastSavedDirectory;

  RealtimeTransportMode _realtimeMode = RealtimeTransportMode.disconnected;
  String? _liveStatusSummary;
  double? _livePeerProgress;
  DateTime _lastProgressReportAt = DateTime.fromMillisecondsSinceEpoch(0);

  final List<TransferFileItem> _stagedSendFiles = [];
  final List<TransferSession> _activeTransfers = [];
  final List<TransferSession> _transferHistory = [];
  final List<DiscoveredPeer> _nearbyPeers = [];
  final List<DiscoveredPeer> _savedDevices = [];
  final List<String> _recentRecipientEmails = [];
  final List<EmailInboxTransfer> _emailInboxTransfers = [];
  final Map<String, TransferCancelToken> _cancelTokens = {};
  final Map<String, _SpeedSample> _speedSamples = {};

  // Getters
  ThemeMode get themeMode => _themeMode;
  TransferMode get defaultMode => _defaultMode;
  String get deviceName => _deviceName;
  String get backendUrl => _backendUrl;
  String get userEmail => _userEmail;
  bool get isInboxLoading => _isInboxLoading;
  List<String> get recentRecipientEmails =>
      List.unmodifiable(_recentRecipientEmails);
  List<EmailInboxTransfer> get emailInboxTransfers =>
      List.unmodifiable(_emailInboxTransfers);
  bool get requireManualAccept => _requireManualAccept;
  bool get warnRiskyFileTypes => _warnRiskyFileTypes;
  int get cloudExpiryHours => _cloudExpiryHours;
  int get maxDownloads => _maxDownloads;
  int get selectedDestinationIndex => _selectedDestinationIndex;
  bool get isCloudBackendConnected => _isCloudBackendConnected;
  bool get isLocalDiscoveryActive =>
      _localDiscovery.status == DiscoveryStatus.active;
  DiscoveryStatus get localDiscoveryStatus => _localDiscovery.status;
  String? get localDiscoveryDetail => _localDiscovery.statusDetail;
  DiscoveredPeer? get selectedLanPeer => _selectedLanPeer;
  int get localListenPort => _lanServer?.boundPort ?? 53318;
  bool get isLanReceiverRunning => _lanServer?.isRunning ?? false;
  String? get lanCertShortFingerprint => _lanIdentity?.shortFingerprint;
  List<IncomingLanSession> get incomingLanSessions =>
      List.unmodifiable(_incomingLanSessions);
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;
  String? get autoRouteNote => _autoRouteNote;
  TransferSession? get latestCompletedShare => _latestCompletedShare;
  TransferSession? get inspectedIncomingTransfer => _inspectedIncomingTransfer;
  String? get lastSavedDirectory => _lastSavedDirectory;
  RealtimeTransportMode get realtimeMode => _realtimeMode;
  String? get liveStatusSummary => _liveStatusSummary;
  double? get livePeerProgress => _livePeerProgress;

  List<TransferFileItem> get stagedSendFiles =>
      List.unmodifiable(_stagedSendFiles);
  List<TransferSession> get activeTransfers =>
      List.unmodifiable(_activeTransfers);
  List<TransferSession> get transferHistory =>
      List.unmodifiable(_transferHistory);
  List<DiscoveredPeer> get nearbyPeers => List.unmodifiable(_nearbyPeers);
  List<DiscoveredPeer> get savedDevices => List.unmodifiable(_savedDevices);

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  void navigateTo(int index) {
    if (index == _selectedDestinationIndex) return;
    _selectedDestinationIndex = index;
    notifyListeners();
    if (index == 2 && _userEmail.isNotEmpty) {
      unawaited(refreshEmailInbox());
    }
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    unawaited(_savePersistedPrefs());
  }

  void setDefaultMode(TransferMode mode) {
    if (_defaultMode == mode) return;
    _defaultMode = mode;
    notifyListeners();
  }

  void setDeviceName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _deviceName) return;
    _deviceName = trimmed;
    notifyListeners();
    unawaited(_savePersistedPrefs());
  }

  void setBackendUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed == _backendUrl) return;
    _backendUrl = trimmed;
    _cloudClient.updateBaseUrl(trimmed);
    notifyListeners();
    unawaited(_savePersistedPrefs());
  }

  Future<bool> setUserEmail(
    String email, {
    bool refreshInbox = true,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty) {
      _userEmail = '';
      _emailInboxTransfers.clear();
      notifyListeners();
      await _savePersistedPrefs();
      return true;
    }
    if (!isValidEmail(normalized)) {
      _lastError = 'Enter a valid email address (for example name@gmail.com).';
      notifyListeners();
      return false;
    }
    _userEmail = normalized;
    _lastError = null;
    notifyListeners();
    await _savePersistedPrefs();
    if (refreshInbox) {
      await refreshEmailInbox();
    }
    return true;
  }

  void addRecentRecipientEmail(String email) {
    final normalized = email.trim().toLowerCase();
    if (!isValidEmail(normalized)) return;
    _recentRecipientEmails.remove(normalized);
    _recentRecipientEmails.insert(0, normalized);
    if (_recentRecipientEmails.length > 8) {
      _recentRecipientEmails.removeRange(8, _recentRecipientEmails.length);
    }
    notifyListeners();
    unawaited(_savePersistedPrefs());
  }

  Future<void> refreshEmailInbox({String? overrideEmail}) async {
    final target = (overrideEmail ?? _userEmail).trim().toLowerCase();
    if (target.isEmpty || !isValidEmail(target)) return;
    _isInboxLoading = true;
    notifyListeners();
    try {
      final items = await _cloudClient.fetchEmailInbox(target);
      _isCloudBackendConnected = true;
      _emailInboxTransfers
        ..clear()
        ..addAll(items);
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isInboxLoading = false;
      notifyListeners();
    }
  }

  Future<TransferSession?> openEmailInboxTransfer(
    EmailInboxTransfer item, {
    String? password,
  }) async {
    final session = await inspectIncomingTransfer(
      transferId: item.transferId,
      token: item.recipientToken,
      password: password,
    );
    return session;
  }

  Future<bool> rejectEmailInboxTransfer(EmailInboxTransfer item) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await _cloudClient.rejectTransfer(
        transferId: item.transferId,
        recipientToken: item.recipientToken,
      );
      _emailInboxTransfers.removeWhere((t) => t.transferId == item.transferId);
      if (_inspectedIncomingTransfer?.id == item.transferId) {
        _inspectedIncomingTransfer = null;
      }
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> _loadPersistedPrefs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}fshare_prefs.json');
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return;

      var changed = false;
      final savedBackend = decoded['backendUrl'] as String?;
      if (savedBackend != null &&
          savedBackend.trim().isNotEmpty &&
          savedBackend.trim() != _backendUrl) {
        _backendUrl = savedBackend.trim();
        _cloudClient.updateBaseUrl(_backendUrl);
        changed = true;
      }
      final savedName = decoded['deviceName'] as String?;
      if (savedName != null && savedName.trim().isNotEmpty) {
        _deviceName = savedName.trim();
        changed = true;
      }
      final savedEmail = decoded['userEmail'] as String?;
      if (savedEmail != null && isValidEmail(savedEmail)) {
        _userEmail = savedEmail.trim().toLowerCase();
        changed = true;
      }
      final savedContacts = decoded['recentRecipientEmails'] as List<dynamic>?;
      if (savedContacts != null) {
        _recentRecipientEmails
          ..clear()
          ..addAll(
            savedContacts
                .whereType<String>()
                .map((e) => e.trim().toLowerCase())
                .where(isValidEmail)
                .take(8),
          );
        changed = true;
      }
      final savedTheme = decoded['themeMode'] as String?;
      if (savedTheme != null) {
        for (final m in ThemeMode.values) {
          if (m.name == savedTheme && m != _themeMode) {
            _themeMode = m;
            changed = true;
          }
        }
      }
      if (changed) {
        notifyListeners();
        if (_userEmail.isNotEmpty) {
          unawaited(refreshEmailInbox());
        }
      }
    } catch (_) {
      // Ignore in headless tests or unsupported storage sandboxes
    }
  }

  Future<void> _savePersistedPrefs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}fshare_prefs.json');
      await file.writeAsString(
        jsonEncode({
          'backendUrl': _backendUrl,
          'deviceName': _deviceName,
          'userEmail': _userEmail,
          'recentRecipientEmails': _recentRecipientEmails,
          'themeMode': _themeMode.name,
        }),
      );
    } catch (_) {
      // Ignore in headless unit tests without path_provider plugin
    }
  }

  void setRequireManualAccept(bool value) {
    if (_requireManualAccept == value) return;
    _requireManualAccept = value;
    notifyListeners();
  }

  void setWarnRiskyFileTypes(bool value) {
    if (_warnRiskyFileTypes == value) return;
    _warnRiskyFileTypes = value;
    notifyListeners();
  }

  void setCloudExpiryHours(int hours) {
    if (hours < 1 || hours == _cloudExpiryHours) return;
    _cloudExpiryHours = hours;
    notifyListeners();
  }

  void setMaxDownloads(int count) {
    if (count < 1 || count == _maxDownloads) return;
    _maxDownloads = count;
    notifyListeners();
  }

  Future<bool> refreshBackendHealth() async {
    final ok = await _cloudClient.checkHealth();
    _isCloudBackendConnected = ok;
    notifyListeners();
    return ok;
  }

  void stageFile({
    required String name,
    required int sizeBytes,
    String mimeType = 'application/octet-stream',
    String? localPath,
  }) {
    final safeName = sanitizeFileName(name);
    _stagedSendFiles.add(
      TransferFileItem(
        id: 'staged_${DateTime.now().microsecondsSinceEpoch}_${_stagedSendFiles.length}',
        name: safeName,
        sizeBytes: sizeBytes,
        mimeType: mimeType,
        localPath: localPath,
        isRisky: isRiskyFileName(safeName),
      ),
    );
    notifyListeners();
  }

  void removeStagedFile(String id) {
    _stagedSendFiles.removeWhere((item) => item.id == id);
    notifyListeners();
  }

  void clearStagedFiles() {
    if (_stagedSendFiles.isEmpty) return;
    _stagedSendFiles.clear();
    notifyListeners();
  }

  void toggleDeviceTrust(String id) {
    final index = _savedDevices.indexWhere((d) => d.id == id);
    if (index == -1) return;
    final current = _savedDevices[index];
    _savedDevices[index] = current.copyWith(isTrusted: !current.isTrusted);
    notifyListeners();
  }

  void cancelActiveTransfer(String transferId) {
    _cancelTokens[transferId]?.cancel();
  }

  /// Uploads all staged files (that have local paths) directly to S3/MinIO via FastAPI auth.
  Future<TransferSession?> startCloudUpload({
    bool enableShortCode = true,
    String? password,
    String? recipientEmail,
  }) async {
    final normalizedRecipient = recipientEmail?.trim().toLowerCase();
    if (normalizedRecipient != null &&
        normalizedRecipient.isNotEmpty &&
        !isValidEmail(normalizedRecipient)) {
      _lastError =
          'Enter a valid recipient Gmail/email address (for example friend@gmail.com).';
      notifyListeners();
      return null;
    }

    final filesToSend =
        _stagedSendFiles.where((f) => f.localPath != null).toList();
    if (filesToSend.isEmpty) {
      _lastError =
          'Select at least one local file from disk before uploading to Cloud.';
      notifyListeners();
      return null;
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();

    TransferSession? session;
    final cancelToken = TransferCancelToken();

    try {
      // 1. Stream-compute SHA-256 digests without buffering files in RAM
      final hashedFiles = <TransferFileItem>[];
      for (final item in filesToSend) {
        final digest = await computeFileSha256(item.localPath!);
        hashedFiles.add(item.copyWith(sha256: digest));
      }

      // 2. Create session on FastAPI
      session = await _cloudClient.createTransfer(
        senderLabel: _deviceName,
        mode: _defaultMode == TransferMode.hybrid
            ? TransferMode.hybrid
            : TransferMode.cloud,
        ttlHours: _cloudExpiryHours,
        maxDownloads: _maxDownloads,
        enableShortCode: enableShortCode,
        password: password,
        senderEmail: _userEmail.isNotEmpty ? _userEmail : null,
        recipientEmail:
            normalizedRecipient != null && normalizedRecipient.isNotEmpty
                ? normalizedRecipient
                : null,
      );
      _isCloudBackendConnected = true;
      _cancelTokens[session.id] = cancelToken;

      final activeEntry = session.copyWith(
        files: hashedFiles,
        status: TransferStatus.transferring,
      );
      _activeTransfers.insert(0, activeEntry);
      notifyListeners();

      // 3. Request scoped upload instructions
      final instructions = await _cloudClient.registerFiles(
        transferId: session.id,
        senderToken: session.senderToken!,
        files: hashedFiles,
      );

      // 4. Upload bytes directly to MinIO/S3
      final completionInputs = <({
        String fileId,
        String? sha256,
        List<({int partNumber, String etag})> parts,
      })>[];

      for (var i = 0; i < instructions.length; i++) {
        final inst = instructions[i];
        final localItem = hashedFiles[i];
        final parts = await _cloudClient.uploadFileDirect(
          instruction: inst,
          filePath: localItem.localPath!,
          contentType: localItem.mimeType,
          cancelToken: cancelToken,
          onProgress: (bytesSent) {
            _updateActiveFileProgress(session!.id, i, bytesSent);
            _maybeReportRemoteProgress(
              transferId: session.id,
              token: session.senderToken!,
              phase: 'uploading',
              fileId: inst.fileId,
            );
          },
        );
        _updateActiveFileProgress(session.id, i, localItem.sizeBytes);
        _maybeReportRemoteProgress(
          transferId: session.id,
          token: session.senderToken!,
          phase: 'uploading',
          fileId: inst.fileId,
          force: true,
        );
        completionInputs.add((
          fileId: inst.fileId,
          sha256: localItem.sha256,
          parts: parts,
        ));
      }

      // 5. Finalize upload (FastAPI verifies object existence & byte length in MinIO)
      final completed = await _cloudClient.completeTransfer(
        transferId: session.id,
        senderToken: session.senderToken!,
        files: completionInputs,
      );
      final finalShare = completed.copyWith(
        status: TransferStatus.completed,
        shareUrl: session.shareUrl,
        shortCode: session.shortCode,
        shortCodeExpiresAt: session.shortCodeExpiresAt,
        requiresPassword: session.requiresPassword,
      );

      _activeTransfers.removeWhere((t) => t.id == session!.id);
      _transferHistory.insert(0, finalShare);
      _latestCompletedShare = finalShare;
      _stagedSendFiles.clear();
      if (normalizedRecipient != null && normalizedRecipient.isNotEmpty) {
        addRecentRecipientEmail(normalizedRecipient);
      }
      _subscribeToShareEvents(finalShare.id, finalShare.senderToken!);
      return finalShare;
    } catch (e) {
      if (session != null) {
        _activeTransfers.removeWhere((t) => t.id == session!.id);
        _transferHistory.insert(
          0,
          session.copyWith(
            files: filesToSend,
            status: cancelToken.isCancelled
                ? TransferStatus.cancelled
                : TransferStatus.failed,
            errorMessage: e.toString(),
          ),
        );
      }
      _lastError = e.toString();
      return null;
    } finally {
      if (session != null) {
        _cancelTokens.remove(session.id);
      }
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Inspects incoming transfer from a short code, share link, or transfer ID + token.
  Future<TransferSession?> inspectIncomingByInput({
    required String rawInput,
    String? manualToken,
    String? password,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final rawUri = Uri.tryParse(rawInput.trim());
      if (rawUri != null &&
          (rawUri.scheme == 'http' || rawUri.scheme == 'https') &&
          rawUri.host.isNotEmpty) {
        final origin =
            '${rawUri.scheme}://${rawUri.host}${rawUri.hasPort ? ':${rawUri.port}' : ''}';
        if (origin != _cloudClient.baseUrl) {
          setBackendUrl(origin);
        }
      }

      String transferId;
      String token;
      if (looksLikeShortCode(rawInput)) {
        final resolved = await _cloudClient.resolveShortCode(rawInput);
        transferId = resolved.transferId;
        token = resolved.recipientToken;
      } else {
        final parsed = parseShareInput(rawInput, fallbackToken: manualToken);
        if (parsed == null) {
          _lastError =
              'Enter a 6-character code, paste a share link (?token=...), or provide Transfer ID + Token.';
          return null;
        }
        transferId = parsed.transferId;
        token = parsed.token;
      }

      final session = await _cloudClient.inspectTransfer(
        transferId: transferId,
        token: token,
        password: password,
      );
      _isCloudBackendConnected = true;
      _inspectedIncomingTransfer = session;
      _incomingPassword =
          session.passwordVerified ? password : null;
      return session;
    } catch (e) {
      _lastError = e.toString();
      _inspectedIncomingTransfer = null;
      _incomingPassword = null;
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Unlocks a password-protected incoming transfer and fetches its file list.
  Future<TransferSession?> unlockIncomingTransfer(String password) async {
    final incoming = _inspectedIncomingTransfer;
    if (incoming == null || incoming.recipientToken == null) return null;
    return inspectIncomingTransfer(
      transferId: incoming.id,
      token: incoming.recipientToken!,
      password: password,
    );
  }

  /// Fetches transfer metadata for recipient inspection before accepting.
  Future<TransferSession?> inspectIncomingTransfer({
    required String transferId,
    required String token,
    String? password,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final session = await _cloudClient.inspectTransfer(
        transferId: transferId,
        token: token,
        password: password,
      );
      _isCloudBackendConnected = true;
      _inspectedIncomingTransfer = session;
      _incomingPassword = session.passwordVerified ? password : null;
      return session;
    } catch (e) {
      _lastError = e.toString();
      _inspectedIncomingTransfer = null;
      _incomingPassword = null;
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> revokeLatestShare() async {
    final latest = _latestCompletedShare;
    if (latest == null || latest.senderToken == null) return false;
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await _cloudClient.revokeTransfer(
        transferId: latest.id,
        senderToken: latest.senderToken!,
      );
      _latestCompletedShare = null;
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> rejectIncomingTransfer() async {
    final incoming = _inspectedIncomingTransfer;
    if (incoming == null || incoming.recipientToken == null) return false;
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await _cloudClient.rejectTransfer(
        transferId: incoming.id,
        recipientToken: incoming.recipientToken!,
      );
      _transferHistory.insert(
        0,
        incoming.copyWith(status: TransferStatus.rejected),
      );
      _inspectedIncomingTransfer = null;
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Explicitly accepts the incoming transfer, streams files directly from MinIO/S3,
  /// and verifies SHA-256 integrity before marking complete.
  Future<bool> acceptAndDownloadIncomingTransfer({
    String? customSaveDirectory,
  }) async {
    final incoming = _inspectedIncomingTransfer;
    if (incoming == null || incoming.recipientToken == null) return false;

    _isBusy = true;
    _lastError = null;
    final cancelToken = TransferCancelToken();
    _cancelTokens[incoming.id] = cancelToken;
    notifyListeners();

    try {
      final saveDirPath =
          customSaveDirectory ?? await _resolveDefaultDownloadDirectory();
      _lastSavedDirectory = saveDirPath;

      await _cloudClient.acceptTransfer(
        transferId: incoming.id,
        recipientToken: incoming.recipientToken!,
        password: _incomingPassword,
      );

      final authorizedFiles = await _cloudClient.authorizeDownloads(
        transferId: incoming.id,
        recipientToken: incoming.recipientToken!,
        password: _incomingPassword,
      );

      final activeEntry = incoming.copyWith(
        status: TransferStatus.transferring,
        files: [
          for (final af in authorizedFiles)
            TransferFileItem(
              id: af.fileId,
              name: af.originalName,
              sizeBytes: af.sizeBytes,
              mimeType: af.mimeType,
              sha256: af.sha256,
              isRisky: af.isRisky,
            ),
        ],
      );
      _activeTransfers.insert(0, activeEntry);
      notifyListeners();

      final savedFiles = <TransferFileItem>[];
      for (var i = 0; i < authorizedFiles.length; i++) {
        final af = authorizedFiles[i];
        final destPath = '$saveDirPath${Platform.pathSeparator}${af.originalName}';
        final verifiedSha = await _cloudClient.downloadAndVerifyFile(
          downloadUrl: af.downloadUrl,
          destinationPath: destPath,
          expectedSha256: af.sha256,
          cancelToken: cancelToken,
          onProgress: (received) {
            _updateActiveFileProgress(incoming.id, i, received);
            _maybeReportRemoteProgress(
              transferId: incoming.id,
              token: incoming.recipientToken!,
              phase: 'downloading',
              fileId: af.fileId,
            );
          },
        );
        _updateActiveFileProgress(incoming.id, i, af.sizeBytes);
        _maybeReportRemoteProgress(
          transferId: incoming.id,
          token: incoming.recipientToken!,
          phase: 'downloading',
          fileId: af.fileId,
          force: true,
        );
        savedFiles.add(
          TransferFileItem(
            id: af.fileId,
            name: af.originalName,
            sizeBytes: af.sizeBytes,
            mimeType: af.mimeType,
            sha256: verifiedSha.isNotEmpty ? verifiedSha : af.sha256,
            bytesTransferred: af.sizeBytes,
            localPath: destPath,
            isRisky: af.isRisky,
          ),
        );
      }

      _activeTransfers.removeWhere((t) => t.id == incoming.id);
      _transferHistory.insert(
        0,
        incoming.copyWith(
          files: savedFiles,
          status: TransferStatus.completed,
        ),
      );
      _inspectedIncomingTransfer = null;
      return true;
    } catch (e) {
      _activeTransfers.removeWhere((t) => t.id == incoming.id);
      _transferHistory.insert(
        0,
        incoming.copyWith(
          status: cancelToken.isCancelled
              ? TransferStatus.cancelled
              : TransferStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      _lastError = e.toString();
      return false;
    } finally {
      _cancelTokens.remove(incoming.id);
      _isBusy = false;
      notifyListeners();
    }
  }

  void _updateActiveFileProgress(
    String transferId,
    int fileIndex,
    int bytesTransferred,
  ) {
    final idx = _activeTransfers.indexWhere((t) => t.id == transferId);
    if (idx == -1) return;
    final current = _activeTransfers[idx];
    if (fileIndex < 0 || fileIndex >= current.files.length) return;

    final updatedFiles = List<TransferFileItem>.from(current.files);
    updatedFiles[fileIndex] = updatedFiles[fileIndex].copyWith(
      bytesTransferred: bytesTransferred,
    );
    final totalDone =
        updatedFiles.fold(0, (sum, item) => sum + item.bytesTransferred);
    final now = DateTime.now();
    final sample = _speedSamples[transferId];
    double nextBps = current.bytesPerSecond;
    if (sample == null) {
      _speedSamples[transferId] = _SpeedSample(
        lastAt: now,
        lastBytes: totalDone,
        smoothedBps: 0,
      );
    } else {
      final elapsedMs = now.difference(sample.lastAt).inMilliseconds;
      if (elapsedMs >= 180) {
        final deltaBytes = totalDone - sample.lastBytes;
        final instBps =
            deltaBytes > 0 ? (deltaBytes * 1000 / elapsedMs) : 0.0;
        nextBps = sample.smoothedBps <= 0
            ? instBps
            : (sample.smoothedBps * 0.6) + (instBps * 0.4);
        sample.lastAt = now;
        sample.lastBytes = totalDone;
        sample.smoothedBps = nextBps;
      }
    }

    _activeTransfers[idx] = current.copyWith(
      files: updatedFiles,
      bytesPerSecond: nextBps,
    );
    notifyListeners();
  }

  Future<String> _resolveDefaultDownloadDirectory() async {
    final downloads = await getDownloadsDirectory();
    if (downloads != null) {
      final target = Directory(
        '${downloads.path}${Platform.pathSeparator}FileShare',
      );
      await target.create(recursive: true);
      return target.path;
    }
    final docs = await getApplicationDocumentsDirectory();
    final target = Directory(
      '${docs.path}${Platform.pathSeparator}FileShare',
    );
    await target.create(recursive: true);
    return target.path;
  }

  void _subscribeToShareEvents(String transferId, String token) {
    _liveStatusSummary = 'Waiting for recipient';
    _livePeerProgress = null;
    unawaited(
      _realtimeClient.connect(
        transferId: transferId,
        token: token,
        onModeChanged: (mode) {
          _realtimeMode = mode;
          notifyListeners();
        },
        onEvent: (event) {
          if (event.type == 'transfer.progress' && event.progress != null) {
            _livePeerProgress = event.progress;
            _liveStatusSummary =
                '${event.phase ?? "transferring"}: ${(event.progress! * 100).round()}%';
          } else if (event.event != null || event.status != null) {
            _liveStatusSummary =
                event.event ?? event.status ?? _liveStatusSummary;
            if (event.status == 'rejected' || event.status == 'revoked') {
              unawaited(_realtimeClient.disconnect());
            }
          }
          notifyListeners();
        },
      ),
    );
  }

  void _maybeReportRemoteProgress({
    required String transferId,
    required String token,
    required String phase,
    String? fileId,
    bool force = false,
  }) {
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastProgressReportAt).inMilliseconds < 250) {
      return;
    }
    _lastProgressReportAt = now;

    final idx = _activeTransfers.indexWhere((t) => t.id == transferId);
    if (idx == -1) return;
    final session = _activeTransfers[idx];
    if (session.totalBytes <= 0) return;

    unawaited(
      _cloudClient
          .reportProgress(
            transferId: transferId,
            token: token,
            phase: phase,
            bytesTransferred: session.transferredBytes,
            totalBytes: session.totalBytes,
            fileId: fileId,
          )
          .catchError((_) {}),
    );
  }

  @override
  void dispose() {
    unawaited(_peersSub?.cancel());
    unawaited(_lanSessionsSub?.cancel());
    unawaited(_lanServer?.dispose());
    unawaited(_localDiscovery.dispose());
    unawaited(_realtimeClient.dispose());
    super.dispose();
  }

  Future<void> startLocalDiscovery({
    String? fingerprint,
    bool startLanReceiver = true,
  }) async {
    String? effectiveFingerprint = fingerprint;
    if (startLanReceiver && _lanServer == null) {
      _lanIdentity ??= LanTlsIdentity.generate(commonName: _deviceName);
      final server = LocalLanServer(
        deviceId: _localDiscovery.localDeviceId,
        deviceName: _deviceName,
        platformName: Platform.operatingSystem,
        tlsIdentity: _lanIdentity!,
        saveDirectoryProvider: _resolveDefaultDownloadDirectory,
      );
      server.onSessionUpdated = (session) {
        if (session.status == TransferStatus.completed) {
          _transferHistory.insert(
            0,
            TransferSession(
              id: session.sessionId,
              direction: TransferDirection.receive,
              mode: TransferMode.local,
              peerName: session.senderName,
              files: List<TransferFileItem>.from(session.files),
              status: TransferStatus.completed,
              createdAt: session.createdAt,
            ),
          );
        }
        notifyListeners();
      };
      try {
        await server.start(port: 0);
        _lanServer = server;
        effectiveFingerprint ??= _lanIdentity!.fingerprintSha256;
        _lanSessionsSub = server.watchSessions.listen((sessions) {
          _incomingLanSessions
            ..clear()
            ..addAll(sessions);
          notifyListeners();
        });
      } catch (e) {
        _lastError = 'Could not bind local HTTPS listener: $e';
        notifyListeners();
        return;
      }
    } else if (_lanIdentity != null) {
      effectiveFingerprint ??= _lanIdentity!.fingerprintSha256;
    }

    if (startLanReceiver && _lanServer == null) {
      return;
    }

    await _peersSub?.cancel();
    _peersSub = _localDiscovery.watchNearbyPeers().listen((peers) {
      _nearbyPeers
        ..clear()
        ..addAll(peers);
      notifyListeners();
    });
    try {
      await _localDiscovery.start(
        alias: _deviceName,
        platformName: Platform.operatingSystem,
        advertisePort: localListenPort,
        fingerprint: effectiveFingerprint,
      );
    } catch (e) {
      _lastError = e.toString();
    }
    notifyListeners();
  }

  Future<void> stopLocalDiscovery() async {
    await _peersSub?.cancel();
    _peersSub = null;
    await _lanSessionsSub?.cancel();
    _lanSessionsSub = null;
    await _lanServer?.dispose();
    _lanServer = null;
    _incomingLanSessions.clear();
    await _localDiscovery.stopDiscovery();
    _nearbyPeers.clear();
    notifyListeners();
  }

  Future<void> acceptIncomingLanSession(String sessionId) async {
    await _lanServer?.acceptSession(sessionId);
    notifyListeners();
  }

  void rejectIncomingLanSession(String sessionId) {
    _lanServer?.rejectSession(sessionId);
    notifyListeners();
  }

  Future<bool> startLanUploadToSelectedPeer() async {
    final peer = _selectedLanPeer;
    final filesToSend =
        _stagedSendFiles.where((f) => f.localPath != null).toList();
    if (peer == null) {
      _lastError = 'Select a nearby device first.';
      notifyListeners();
      return false;
    }
    if (filesToSend.isEmpty) {
      _lastError = 'Pick at least one local file from disk before sending.';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _lastError = null;
    final cancelToken = TransferCancelToken();
    final sessionId = 'lan_out_${DateTime.now().microsecondsSinceEpoch}';
    _cancelTokens[sessionId] = cancelToken;

    final activeSession = TransferSession(
      id: sessionId,
      direction: TransferDirection.send,
      mode: TransferMode.local,
      peerName: peer.displayName,
      files: filesToSend,
      status: TransferStatus.awaitingAcceptance,
      createdAt: DateTime.now(),
    );
    _activeTransfers.insert(0, activeSession);
    notifyListeners();

    try {
      await _lanClient.sendFilesToPeer(
        peer: peer,
        senderName: _deviceName,
        files: filesToSend,
        cancelToken: cancelToken,
        onStatusChanged: (status) {
          final idx = _activeTransfers.indexWhere((t) => t.id == sessionId);
          if (idx != -1) {
            _activeTransfers[idx] = _activeTransfers[idx].copyWith(status: status);
            notifyListeners();
          }
        },
        onFileProgress: (fileIdx, bytesSent) {
          _updateActiveFileProgress(sessionId, fileIdx, bytesSent);
        },
      );

      _activeTransfers.removeWhere((t) => t.id == sessionId);
      _speedSamples.remove(sessionId);
      _transferHistory.insert(
        0,
        activeSession.copyWith(status: TransferStatus.completed),
      );
      _stagedSendFiles.clear();
      return true;
    } catch (e) {
      _activeTransfers.removeWhere((t) => t.id == sessionId);
      _speedSamples.remove(sessionId);
      _transferHistory.insert(
        0,
        activeSession.copyWith(
          status: cancelToken.isCancelled
              ? TransferStatus.cancelled
              : TransferStatus.failed,
          errorMessage: e.toString(),
        ),
      );
      _lastError = e.toString();
      return false;
    } finally {
      _cancelTokens.remove(sessionId);
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Automatically routes to Direct LAN if a peer on the same Wi-Fi is available
  /// and reachable, otherwise falls back cleanly to Cloud Transfer.
  Future<bool> sendFilesAutomatically({
    DiscoveredPeer? preferredPeer,
    bool enableShortCode = true,
    String? password,
    String? recipientEmail,
  }) async {
    _autoRouteNote = null;
    _lastError = null;
    final filesToSend =
        _stagedSendFiles.where((f) => f.localPath != null).toList();
    if (filesToSend.isEmpty) {
      _lastError = 'Pick at least one local file before sharing.';
      notifyListeners();
      return false;
    }

    final normalizedEmail = recipientEmail?.trim().toLowerCase();
    if (normalizedEmail != null && normalizedEmail.isNotEmpty) {
      _autoRouteNote = 'Sending over Cloud to $normalizedEmail';
      notifyListeners();
      final cloudSession = await startCloudUpload(
        enableShortCode: enableShortCode,
        password: password,
        recipientEmail: normalizedEmail,
      );
      return cloudSession != null;
    }

    final candidatePeer = preferredPeer ??
        _selectedLanPeer ??
        (_nearbyPeers.isNotEmpty ? _nearbyPeers.first : null);

    if (candidatePeer != null && _defaultMode != TransferMode.cloud) {
      _selectedLanPeer = candidatePeer;
      _autoRouteNote =
          'Same network detected — sending directly over Wi-Fi LAN to ${candidatePeer.displayName}';
      notifyListeners();
      final lanOk = await startLanUploadToSelectedPeer();
      if (lanOk) return true;

      final err = _lastError ?? '';
      final wasReachabilityFailure = err.contains('lan_unreachable') ||
          err.contains('peer_unreachable') ||
          err.contains('SocketException');
      if (!wasReachabilityFailure) {
        return false;
      }
      _autoRouteNote =
          '${candidatePeer.displayName} unreachable on local Wi-Fi — switched automatically to Cloud Transfer';
      _lastError = null;
      notifyListeners();
    } else {
      _autoRouteNote =
          'No peer reachable on same Wi-Fi — switched automatically to Cloud Transfer';
      notifyListeners();
    }

    final cloudSession = await startCloudUpload(
      enableShortCode: enableShortCode,
      password: password,
    );
    return cloudSession != null;
  }

  void selectLanPeer(DiscoveredPeer? peer) {
    _selectedLanPeer = peer;
    notifyListeners();
  }
}

class _SpeedSample {
  _SpeedSample({
    required this.lastAt,
    required this.lastBytes,
    required this.smoothedBps,
  });

  DateTime lastAt;
  int lastBytes;
  double smoothedBps;
}
