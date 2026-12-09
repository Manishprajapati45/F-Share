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
import '../services/platform_bridge.dart';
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
        return 'F-Share Device';
    }
  } catch (_) {
    return 'F-Share Device';
  }
}

class AppState extends ChangeNotifier {
  AppState({
    CloudApiClient? cloudClient,
    TransferRealtimeClient? realtimeClient,
    LocalDiscoveryService? localDiscovery,
    LocalLanClient? lanClient,
  })  : _cloudClient =
            cloudClient ?? CloudApiClient(baseUrl: _defaultApiBaseUrl),
        _hasCustomDiscovery = localDiscovery != null {
    _backendUrl = _cloudClient.baseUrl;
    _localDeviceId = localDiscovery?.localDeviceId ??
        'dev_${DateTime.now().microsecondsSinceEpoch}';
    _realtimeClient =
        realtimeClient ?? TransferRealtimeClient(apiClient: _cloudClient);
    _localDiscovery = localDiscovery ??
        LocalDiscoveryService(localDeviceId: _localDeviceId);
    _lanClient = lanClient ?? LocalLanClient(localDeviceId: _localDeviceId);
    unawaited(_loadPersistedPrefs());
  }

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static bool isValidEmail(String raw) =>
      _emailRegex.hasMatch(raw.trim().toLowerCase());

  final CloudApiClient _cloudClient;
  final bool _hasCustomDiscovery;
  late final TransferRealtimeClient _realtimeClient;
  late final LocalDiscoveryService _localDiscovery;
  late final LocalLanClient _lanClient;
  late String _localDeviceId;

  LanTlsIdentity? _lanIdentity;
  LocalLanServer? _lanServer;
  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<List<IncomingLanSession>>? _lanSessionsSub;
  Timer? _heartbeatTimer;
  DiscoveredPeer? _selectedLanPeer;
  final List<IncomingLanSession> _incomingLanSessions = [];

  ThemeMode _themeMode = ThemeMode.dark;
  TransferMode _defaultMode = TransferMode.hybrid;
  String _deviceName = _resolveDefaultDeviceName();
  String _backendUrl = _defaultApiBaseUrl;
  String _userEmail = '';
  String? _userAccessToken;
  String? _userId;
  String? _userDisplayName;
  DateTime? _userSessionExpiresAt;
  String? _backendDeviceId;
  String? _backendDeviceToken;
  bool _isInboxLoading = false;
  bool _isOtpRequestInFlight = false;
  bool _isOtpSent = false;
  String? _lastDevOtpHint;
  String? _pendingOtpEmail;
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
  DateTime _lastNotificationAt = DateTime.fromMillisecondsSinceEpoch(0);

  final List<TransferFileItem> _stagedSendFiles = [];
  final List<TransferSession> _activeTransfers = [];
  final List<TransferSession> _transferHistory = [];
  final List<DiscoveredPeer> _nearbyPeers = [];
  final List<DiscoveredPeer> _savedDevices = [];
  final List<DevicePairingInfo> _pairedDevices = [];
  final List<String> _recentRecipientEmails = [];
  final List<EmailInboxTransfer> _emailInboxTransfers = [];
  final Map<String, TransferCancelToken> _cancelTokens = {};
  final Map<String, _SpeedSample> _speedSamples = {};
  final Map<String, _ResumableJobMetadata> _resumableJobs = {};

  // Getters
  String get localDeviceId => _localDeviceId;
  ThemeMode get themeMode => _themeMode;
  TransferMode get defaultMode => _defaultMode;
  String get deviceName => _deviceName;
  String get backendUrl => _backendUrl;
  String get userEmail => _userEmail;
  String? get userAccessToken => _userAccessToken;
  bool get isEmailAuthenticated =>
      _userAccessToken != null &&
      _userAccessToken!.isNotEmpty &&
      (_userSessionExpiresAt == null ||
          _userSessionExpiresAt!.isAfter(DateTime.now()));
  String? get backendDeviceId => _backendDeviceId;
  bool get hasBackendDevice =>
      _backendDeviceId != null && _backendDeviceToken != null;
  bool get isInboxLoading => _isInboxLoading;
  bool get isOtpRequestInFlight => _isOtpRequestInFlight;
  bool get isOtpSent => _isOtpSent;
  String? get lastDevOtpHint => _lastDevOtpHint;
  String? get pendingOtpEmail => _pendingOtpEmail;
  List<String> get recentRecipientEmails =>
      List.unmodifiable(_recentRecipientEmails);
  List<EmailInboxTransfer> get emailInboxTransfers =>
      List.unmodifiable(_emailInboxTransfers);
  List<DevicePairingInfo> get pairedDevices =>
      List.unmodifiable(_pairedDevices);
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
  List<String> get localIpAddresses => _localDiscovery.knownLocalIps;
  DiscoveredPeer? get selectedLanPeer => _selectedLanPeer;
  int get localListenPort => _lanServer?.boundPort ?? 53318;
  bool get isLanReceiverRunning => _lanServer?.isRunning ?? false;
  String? get lanCertShortFingerprint => _lanIdentity?.shortFingerprint;
  String? get lanCertFingerprint => _lanIdentity?.fingerprintSha256;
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
  bool hasResumableState(String transferId) =>
      _resumableJobs.containsKey(transferId);

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  String _friendlyErrorMessage(Object error) {
    if (error is TransferPausedException) {
      return 'Transfer paused. You can resume anytime.';
    }
    if (error is LanTransferException) {
      if (error.code == 'paused') {
        return 'Transfer paused. You can resume when ready.';
      }
      return error.message;
    }
    if (error is CloudApiException) {
      if (error.statusCode == 401) {
        return error.message.isNotEmpty
            ? error.message
            : 'Authentication required. Please verify your email or check your transfer token.';
      }
      if (error.message.isNotEmpty) {
        return error.message;
      }
    }
    final raw = error.toString();
    if (raw.contains('SocketException') || raw.contains('ClientException')) {
      return 'Cannot reach F-Share server at $_backendUrl. Check your connection or Server URL in Settings.';
    }
    return raw.replaceFirst('Exception: ', '');
  }

  void navigateTo(int index) {
    if (index == _selectedDestinationIndex) return;
    _selectedDestinationIndex = index;
    notifyListeners();
    if (index == 1 && _userEmail.isNotEmpty && isEmailAuthenticated) {
      unawaited(refreshEmailInbox());
    }
    if (index == 2) {
      unawaited(syncServerHistory());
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
    if (hasBackendDevice) {
      unawaited(registerOrRefreshBackendDevice());
    }
  }

  void setBackendUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed == _backendUrl) return;
    _backendUrl = trimmed;
    _cloudClient.updateBaseUrl(trimmed);
    _isCloudBackendConnected = false;
    notifyListeners();
    unawaited(_savePersistedPrefs());
  }

  Future<bool> setUserEmail(
    String email, {
    bool refreshInbox = true,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty) {
      await logoutCloudEmail();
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

  Future<bool> requestEmailOtp({
    required String email,
    String? displayName,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (!isValidEmail(normalized)) {
      _lastError = 'Enter a valid email address (for example name@gmail.com).';
      notifyListeners();
      return false;
    }
    _isOtpRequestInFlight = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await _cloudClient.requestEmailOtp(
        email: normalized,
        displayName: displayName ?? _deviceName,
      );
      _isCloudBackendConnected = true;
      _pendingOtpEmail = result.email;
      _isOtpSent = true;
      _lastDevOtpHint = result.devOtp;
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return false;
    } finally {
      _isOtpRequestInFlight = false;
      notifyListeners();
    }
  }

  Future<bool> verifyEmailOtp({
    required String email,
    required String otp,
    String? displayName,
  }) async {
    final normalized = email.trim().toLowerCase();
    final cleanedOtp = otp.trim();
    if (!isValidEmail(normalized)) {
      _lastError = 'Enter a valid email address.';
      notifyListeners();
      return false;
    }
    if (cleanedOtp.length < 4) {
      _lastError = 'Enter the 6-digit verification code sent to your email.';
      notifyListeners();
      return false;
    }
    _isOtpRequestInFlight = true;
    _lastError = null;
    notifyListeners();
    try {
      final auth = await _cloudClient.verifyEmailOtp(
        email: normalized,
        otp: cleanedOtp,
        displayName: displayName ?? _deviceName,
        deviceId: _backendDeviceId,
        deviceToken: _backendDeviceToken,
      );
      _isCloudBackendConnected = true;
      _userEmail = auth.email.toLowerCase();
      _userId = auth.userId;
      _userDisplayName = auth.displayName;
      _userAccessToken = auth.accessToken;
      _userSessionExpiresAt = auth.expiresAt;
      _isOtpSent = false;
      _pendingOtpEmail = null;
      _lastDevOtpHint = null;
      notifyListeners();
      await _savePersistedPrefs();
      unawaited(refreshEmailInbox());
      unawaited(syncServerHistory());
      unawaited(registerOrRefreshBackendDevice());
      return true;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return false;
    } finally {
      _isOtpRequestInFlight = false;
      notifyListeners();
    }
  }

  Future<void> logoutCloudEmail() async {
    _userEmail = '';
    _userId = null;
    _userDisplayName = null;
    _userAccessToken = null;
    _userSessionExpiresAt = null;
    _isOtpSent = false;
    _pendingOtpEmail = null;
    _lastDevOtpHint = null;
    _emailInboxTransfers.clear();
    notifyListeners();
    await _savePersistedPrefs();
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
      final items = await _cloudClient.fetchEmailInbox(
        target,
        userToken: _userAccessToken,
      );
      _isCloudBackendConnected = true;
      _emailInboxTransfers
        ..clear()
        ..addAll(items);
      _lastError = null;
    } catch (e) {
      if (e is CloudApiException && e.statusCode == 401) {
        _userAccessToken = null;
        _emailInboxTransfers.clear();
        _lastError =
            'Verify $target with a one-time code to view your Cloud Inbox.';
      } else {
        _lastError = _friendlyErrorMessage(e);
      }
    } finally {
      _isInboxLoading = false;
      notifyListeners();
    }
  }

  Future<TransferSession?> openEmailInboxTransfer(
    EmailInboxTransfer item, {
    String? password,
  }) async {
    return inspectIncomingTransfer(
      transferId: item.transferId,
      token: item.recipientToken,
      password: password,
    );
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
      _lastError = _friendlyErrorMessage(e);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> registerOrRefreshBackendDevice() async {
    try {
      if (_backendDeviceId != null && _backendDeviceToken != null) {
        try {
          await _cloudClient.updateDeviceMetadata(
            deviceId: _backendDeviceId!,
            deviceToken: _backendDeviceToken!,
            deviceName: _deviceName,
            tlsFingerprint: _lanIdentity?.fingerprintSha256,
            appVersion: '1.0.0',
          );
          await _cloudClient.sendDeviceHeartbeat(
            deviceId: _backendDeviceId!,
            deviceToken: _backendDeviceToken!,
          );
          _isCloudBackendConnected = true;
          _startHeartbeatLoop();
          unawaited(refreshPairings());
          return true;
        } on CloudApiException catch (e) {
          if (e.statusCode != 401 && e.statusCode != 404) {
            _lastError = _friendlyErrorMessage(e);
            return false;
          }
          _backendDeviceId = null;
          _backendDeviceToken = null;
        }
      }

      final registered = await _cloudClient.registerDevice(
        deviceName: _deviceName,
        platform: _currentPlatformName(),
        tlsFingerprint: _lanIdentity?.fingerprintSha256,
        appVersion: '1.0.0',
        userToken: _userAccessToken,
      );
      _backendDeviceId = registered.deviceId;
      _backendDeviceToken = registered.deviceToken;
      _isCloudBackendConnected = true;
      _startHeartbeatLoop();
      await _savePersistedPrefs();
      unawaited(refreshPairings());
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return false;
    }
  }

  void _startHeartbeatLoop() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      final devId = _backendDeviceId;
      final devToken = _backendDeviceToken;
      if (devId == null || devToken == null) return;
      unawaited(
        _cloudClient
            .sendDeviceHeartbeat(deviceId: devId, deviceToken: devToken)
            .catchError((_) {}),
      );
    });
  }

  Future<({String pairingId, String pairingCode, DateTime expiresAt})?>
      requestDevicePairing() async {
    _lastError = null;
    if (!hasBackendDevice) {
      final ok = await registerOrRefreshBackendDevice();
      if (!ok) return null;
    }
    try {
      final code = await _cloudClient.requestPairing(
        deviceId: _backendDeviceId!,
        deviceToken: _backendDeviceToken!,
      );
      _isCloudBackendConnected = true;
      notifyListeners();
      return code;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<DevicePairingInfo?> confirmDevicePairing(String pairingCode) async {
    _lastError = null;
    if (!hasBackendDevice) {
      final ok = await registerOrRefreshBackendDevice();
      if (!ok) return null;
    }
    try {
      final pairing = await _cloudClient.confirmPairing(
        deviceId: _backendDeviceId!,
        deviceToken: _backendDeviceToken!,
        pairingCode: pairingCode.trim(),
      );
      _isCloudBackendConnected = true;
      await refreshPairings();
      return pairing;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<void> refreshPairings() async {
    if (!hasBackendDevice) return;
    try {
      final list = await _cloudClient.listPairings(
        deviceId: _backendDeviceId!,
        deviceToken: _backendDeviceToken!,
      );
      _pairedDevices
        ..clear()
        ..addAll(list);
      notifyListeners();
    } catch (_) {
      // Keep cached list on transient network error
    }
  }

  Future<bool> revokePairing(String pairingId) async {
    if (!hasBackendDevice) return false;
    _lastError = null;
    try {
      await _cloudClient.revokePairing(
        deviceId: _backendDeviceId!,
        deviceToken: _backendDeviceToken!,
        pairingId: pairingId,
      );
      _pairedDevices.removeWhere((p) => p.pairingId == pairingId);
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<void> _loadPersistedPrefs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final prefsFile =
          File('${dir.path}${Platform.pathSeparator}fshare_prefs.json');
      if (await prefsFile.exists()) {
        final decoded = jsonDecode(await prefsFile.readAsString());
        if (decoded is Map<String, dynamic>) {
          var changed = false;
          final savedLocalId = decoded['localDeviceId'] as String?;
          if (!_hasCustomDiscovery &&
              savedLocalId != null &&
              savedLocalId.trim().isNotEmpty) {
            _localDeviceId = savedLocalId.trim();
            _localDiscovery.updateLocalDeviceId(_localDeviceId);
            _lanClient.updateLocalDeviceId(_localDeviceId);
            changed = true;
          }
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
          final savedToken = decoded['userAccessToken'] as String?;
          if (savedToken != null && savedToken.isNotEmpty) {
            _userAccessToken = savedToken;
            _userId = decoded['userId'] as String?;
            _userDisplayName = decoded['userDisplayName'] as String?;
            final expStr = decoded['userSessionExpiresAt'] as String?;
            _userSessionExpiresAt =
                expStr != null ? DateTime.tryParse(expStr) : null;
            changed = true;
          }
          final savedDevId = decoded['backendDeviceId'] as String?;
          final savedDevToken = decoded['backendDeviceToken'] as String?;
          if (savedDevId != null &&
              savedDevToken != null &&
              savedDevId.isNotEmpty &&
              savedDevToken.isNotEmpty) {
            _backendDeviceId = savedDevId;
            _backendDeviceToken = savedDevToken;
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
          }
        }
      }

      await _loadPersistedHistoryAndJobs(dir);

      if (_userEmail.isNotEmpty && isEmailAuthenticated) {
        unawaited(refreshEmailInbox().catchError((_) {}));
      }
      if (isEmailAuthenticated || hasBackendDevice) {
        unawaited(syncServerHistory().catchError((_) {}));
      }
      if (hasBackendDevice) {
        unawaited(registerOrRefreshBackendDevice().catchError((_) => false));
      }
    } catch (_) {
      // Ignore in headless unit tests without path_provider plugin
    }
  }

  Future<void> _savePersistedPrefs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}fshare_prefs.json');
      await file.writeAsString(
        jsonEncode({
          'localDeviceId': _localDeviceId,
          'backendUrl': _backendUrl,
          'deviceName': _deviceName,
          'userEmail': _userEmail,
          'userId': _userId,
          'userDisplayName': _userDisplayName,
          'userAccessToken': _userAccessToken,
          'userSessionExpiresAt': _userSessionExpiresAt?.toIso8601String(),
          'backendDeviceId': _backendDeviceId,
          'backendDeviceToken': _backendDeviceToken,
          'recentRecipientEmails': _recentRecipientEmails,
          'themeMode': _themeMode.name,
        }),
      );
    } catch (_) {
      // Ignore in headless unit tests without path_provider plugin
    }
  }

  Future<void> _loadPersistedHistoryAndJobs(Directory dir) async {
    try {
      final histFile =
          File('${dir.path}${Platform.pathSeparator}fshare_history.json');
      if (!await histFile.exists()) return;
      final decoded = jsonDecode(await histFile.readAsString());
      if (decoded is! Map<String, dynamic>) return;

      final histRaw = decoded['history'] as List<dynamic>? ?? const [];
      _transferHistory.clear();
      for (final raw in histRaw.whereType<Map<String, dynamic>>()) {
        _transferHistory.add(_sessionFromPersistedJson(raw));
      }

      final jobsRaw = decoded['resumableJobs'] as Map<String, dynamic>? ?? const {};
      _resumableJobs.clear();
      for (final entry in jobsRaw.entries) {
        if (entry.value is Map<String, dynamic>) {
          _resumableJobs[entry.key] = _ResumableJobMetadata.fromJson(
            entry.value as Map<String, dynamic>,
          );
        }
      }
      notifyListeners();
    } catch (_) {
      // Ignore corrupted local cache
    }
  }

  Future<void> _savePersistedHistoryAndJobs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final histFile =
          File('${dir.path}${Platform.pathSeparator}fshare_history.json');
      await histFile.writeAsString(
        jsonEncode({
          'history': _transferHistory
              .take(100)
              .map(_sessionToPersistedJson)
              .toList(),
          'resumableJobs': {
            for (final entry in _resumableJobs.entries)
              entry.key: entry.value.toJson(),
          },
        }),
      );
    } catch (_) {
      // Ignore in headless tests
    }
  }

  void _upsertHistory(TransferSession session) {
    _transferHistory.removeWhere((t) => t.id == session.id);
    _transferHistory.insert(0, session);
    if (_transferHistory.length > 100) {
      _transferHistory.removeRange(100, _transferHistory.length);
    }
    unawaited(_savePersistedHistoryAndJobs());
  }

  Future<void> clearLocalHistory() async {
    _transferHistory.clear();
    _resumableJobs.clear();
    notifyListeners();
    await _savePersistedHistoryAndJobs();
  }

  Future<void> syncServerHistory() async {
    if (!isEmailAuthenticated && !hasBackendDevice) return;
    try {
      final serverItems = await _cloudClient.fetchTransferHistory(
        userToken: _userAccessToken,
        deviceId: _backendDeviceId,
        deviceToken: _backendDeviceToken,
      );
      _isCloudBackendConnected = true;
      for (final remote in serverItems) {
        final localIdx =
            _transferHistory.indexWhere((t) => t.id == remote.id);
        if (localIdx == -1) {
          _transferHistory.add(remote);
        } else {
          final existing = _transferHistory[localIdx];
          if (existing.status == TransferStatus.paused &&
              hasResumableState(existing.id)) {
            continue;
          }
          final preserveLocalTerminal =
              existing.status == TransferStatus.completed ||
                  existing.status == TransferStatus.cancelled ||
                  existing.status == TransferStatus.rejected;
          final serverIsTerminal = remote.status == TransferStatus.expired ||
              remote.status == TransferStatus.rejected ||
              remote.status == TransferStatus.cancelled ||
              remote.status == TransferStatus.completed;
          _transferHistory[localIdx] = existing.copyWith(
            status: (preserveLocalTerminal && !serverIsTerminal)
                ? existing.status
                : remote.status,
            downloadCount: remote.downloadCount,
          );
        }
      }
      _transferHistory.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (_transferHistory.length > 100) {
        _transferHistory.removeRange(100, _transferHistory.length);
      }
      await _savePersistedHistoryAndJobs();
      notifyListeners();
    } catch (_) {
      // Offline / transient failures should not overwrite local history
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
    String? relativePath,
  }) {
    final safeName = sanitizeFileName(name);
    final safeRel = sanitizeRelativePath(relativePath);
    _stagedSendFiles.add(
      TransferFileItem(
        id: 'staged_${DateTime.now().microsecondsSinceEpoch}_${_stagedSendFiles.length}',
        name: safeName,
        sizeBytes: sizeBytes,
        mimeType: mimeType,
        relativePath: safeRel,
        localPath: localPath,
        isRisky: isRiskyFileName(safeName),
      ),
    );
    notifyListeners();
  }

  /// Recursively stages all regular files in [dirPath], preserving relative
  /// folder hierarchy for recipient reconstruction while enforcing a batch cap.
  Future<({int addedCount, bool truncated, int skippedEmpty})> stageFolder(
    String dirPath, {
    int maxFiles = 50,
  }) async {
    final rootDir = Directory(dirPath);
    if (!await rootDir.exists()) {
      _lastError = 'Selected folder could not be accessed.';
      notifyListeners();
      return (addedCount: 0, truncated: false, skippedEmpty: 0);
    }

    final normalizedRoot = rootDir.path.endsWith(Platform.pathSeparator)
        ? rootDir.path.substring(0, rootDir.path.length - 1)
        : rootDir.path;
    final parentPath = rootDir.parent.path;
    final prefixToStrip = parentPath.endsWith(Platform.pathSeparator)
        ? parentPath
        : '$parentPath${Platform.pathSeparator}';

    var added = 0;
    var truncated = false;
    var skippedEmpty = 0;

    await for (final entity
        in rootDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final base = entity.path.split(Platform.pathSeparator).last;
      if (base == '.DS_Store' ||
          base == 'Thumbs.db' ||
          base.endsWith('.part')) {
        continue;
      }
      final stat = await entity.stat();
      if (stat.size <= 0) {
        skippedEmpty++;
        continue;
      }
      if (added >= maxFiles) {
        truncated = true;
        break;
      }
      String rawRel;
      if (entity.path.startsWith(prefixToStrip)) {
        rawRel = entity.path.substring(prefixToStrip.length);
      } else if (entity.path.startsWith(normalizedRoot)) {
        final tail = entity.path.substring(normalizedRoot.length);
        rawRel = tail.replaceFirst(RegExp(r'^[/\\]+'), '');
      } else {
        rawRel = base;
      }
      stageFile(
        name: base,
        sizeBytes: stat.size,
        localPath: entity.path,
        relativePath: rawRel,
      );
      added++;
    }

    if (added == 0 && skippedEmpty == 0) {
      _lastError = 'The selected folder has no non-empty files.';
      notifyListeners();
    } else if (truncated) {
      _lastError =
          'Staged the first $maxFiles files from this folder (batch cap reached).';
      notifyListeners();
    }
    return (addedCount: added, truncated: truncated, skippedEmpty: skippedEmpty);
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

  void pauseActiveTransfer(String transferId) {
    _cancelTokens[transferId]?.pause();
  }

  void cancelActiveTransfer(String transferId) {
    _cancelTokens[transferId]?.cancel();
  }

  /// Uploads all staged files directly to S3/MinIO via FastAPI auth.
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
    var hashedFiles = filesToSend;

    try {
      final computed = <TransferFileItem>[];
      for (final item in filesToSend) {
        final digest = item.sha256 ?? await computeFileSha256(item.localPath!);
        computed.add(item.copyWith(sha256: digest));
      }
      hashedFiles = computed;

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
        userToken: _userAccessToken,
        deviceId: _backendDeviceId,
        deviceToken: _backendDeviceToken,
      );
      _isCloudBackendConnected = true;
      _cancelTokens[session.id] = cancelToken;

      final instructions = await _cloudClient.registerFiles(
        transferId: session.id,
        senderToken: session.senderToken!,
        files: hashedFiles,
      );

      final mappedFiles = <TransferFileItem>[
        for (var i = 0; i < instructions.length; i++)
          hashedFiles[i].copyWith(id: instructions[i].fileId),
      ];
      hashedFiles = mappedFiles;

      _resumableJobs[session.id] = _ResumableJobMetadata(
        transferId: session.id,
        direction: TransferDirection.send,
        mode: session.mode,
        peerName: session.peerName,
        createdAt: session.createdAt,
        senderToken: session.senderToken,
        recipientToken: session.recipientToken,
        shortCode: session.shortCode,
        shareUrl: session.shareUrl,
        requiresPassword: session.requiresPassword,
        password: password,
        senderEmail: session.senderEmail,
        recipientEmail: session.recipientEmail,
        files: hashedFiles,
      );

      final activeEntry = session.copyWith(
        files: hashedFiles,
        status: TransferStatus.transferring,
      );
      _activeTransfers.insert(0, activeEntry);
      _notifyPlatformProgress(session.id, active: true);
      notifyListeners();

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
          onPartUploaded: (partNumber, etag, sizeBytes) {
            unawaited(
              _cloudClient
                  .recordUploadedPart(
                    transferId: session!.id,
                    fileId: inst.fileId,
                    senderToken: session.senderToken!,
                    partNumber: partNumber,
                    etag: etag,
                    sizeBytes: sizeBytes,
                  )
                  .catchError((_) {}),
            );
          },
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

      final completed = await _cloudClient.completeTransfer(
        transferId: session.id,
        senderToken: session.senderToken!,
        files: completionInputs,
      );
      final finalShare = completed.copyWith(
        files: _currentActiveFilesOr(session.id, hashedFiles),
        status: TransferStatus.completed,
        shareUrl: session.shareUrl,
        shortCode: session.shortCode,
        shortCodeExpiresAt: session.shortCodeExpiresAt,
        requiresPassword: session.requiresPassword,
      );

      _activeTransfers.removeWhere((t) => t.id == session!.id);
      _speedSamples.remove(session.id);
      _resumableJobs.remove(session.id);
      _upsertHistory(finalShare);
      _latestCompletedShare = finalShare;
      _stagedSendFiles.clear();
      if (normalizedRecipient != null && normalizedRecipient.isNotEmpty) {
        addRecentRecipientEmail(normalizedRecipient);
      }
      _notifyPlatformDone(
        title: 'Cloud upload complete',
        body: '${finalShare.files.length} file(s) ready to share',
      );
      _subscribeToShareEvents(finalShare.id, finalShare.senderToken!);
      return finalShare;
    } catch (e) {
      if (session != null) {
        final currentSnapshot = _snapshotFilesFromActive(session.id, hashedFiles);
        _activeTransfers.removeWhere((t) => t.id == session!.id);
        _speedSamples.remove(session.id);
        final isPaused = cancelToken.isPaused || e is TransferPausedException;
        final isCancelled = cancelToken.isCancelled;
        final nextStatus = isCancelled
            ? TransferStatus.cancelled
            : isPaused
                ? TransferStatus.paused
                : TransferStatus.failed;
        if (isCancelled) {
          _resumableJobs.remove(session.id);
        } else {
          final existingJob = _resumableJobs[session.id];
          if (existingJob != null) {
            _resumableJobs[session.id] =
                existingJob.copyWith(files: currentSnapshot);
          }
        }
        _upsertHistory(
          session.copyWith(
            files: currentSnapshot,
            status: nextStatus,
            errorMessage: isPaused || isCancelled ? null : _friendlyErrorMessage(e),
          ),
        );
        _notifyPlatformDone(
          title: isPaused ? 'Upload paused' : 'Upload stopped',
          body: isPaused
              ? 'Tap Resume in History whenever you are ready.'
              : _friendlyErrorMessage(e),
        );
      }
      if (!cancelToken.isPaused && e is! TransferPausedException) {
        _lastError = _friendlyErrorMessage(e);
      }
      return null;
    } finally {
      if (session != null) {
        _cancelTokens.remove(session.id);
      }
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Resumes a paused or failed transfer (Cloud upload/download or LAN upload).
  Future<bool> resumeTransfer(String transferId) async {
    final job = _resumableJobs[transferId];
    if (job == null) {
      _lastError = 'No resumable checkpoint found for this transfer.';
      notifyListeners();
      return false;
    }
    if (job.mode == TransferMode.local && job.direction == TransferDirection.send) {
      return _resumeLanSend(job);
    }
    if (job.direction == TransferDirection.send) {
      return _resumeCloudUpload(job);
    }
    if (job.direction == TransferDirection.receive &&
        job.recipientToken != null) {
      return _resumeCloudDownload(job);
    }
    return false;
  }

  /// Retries or resumes a history transfer entry.
  Future<bool> retryTransfer(TransferSession session) async {
    if (session.status == TransferStatus.paused || hasResumableState(session.id)) {
      return resumeTransfer(session.id);
    }
    if (session.direction == TransferDirection.receive &&
        session.recipientToken != null) {
      final loaded = await inspectIncomingTransfer(
        transferId: session.id,
        token: session.recipientToken!,
      );
      if (loaded != null) {
        navigateTo(1);
        return true;
      }
      return false;
    }
    final localFiles = session.files
        .where((f) => f.localPath != null && File(f.localPath!).existsSync())
        .toList();
    if (localFiles.isEmpty) {
      _lastError =
          'Original local files are no longer available at their previous paths.';
      notifyListeners();
      return false;
    }
    _stagedSendFiles
      ..clear()
      ..addAll(localFiles.map((f) => f.copyWith(bytesTransferred: 0)));
    if (session.mode == TransferMode.local && _selectedLanPeer != null) {
      return startLanUploadToSelectedPeer();
    }
    final uploaded = await startCloudUpload(
      recipientEmail: session.recipientEmail,
    );
    return uploaded != null;
  }

  Future<bool> _resumeCloudUpload(_ResumableJobMetadata job) async {
    final senderToken = job.senderToken;
    if (senderToken == null) return false;
    _isBusy = true;
    _lastError = null;
    final cancelToken = TransferCancelToken();
    _cancelTokens[job.transferId] = cancelToken;

    final activeEntry = TransferSession(
      id: job.transferId,
      direction: TransferDirection.send,
      mode: job.mode,
      peerName: job.peerName,
      files: job.files,
      status: TransferStatus.transferring,
      createdAt: job.createdAt,
      senderToken: senderToken,
      recipientToken: job.recipientToken,
      shortCode: job.shortCode,
      shareUrl: job.shareUrl,
      requiresPassword: job.requiresPassword,
      senderEmail: job.senderEmail,
      recipientEmail: job.recipientEmail,
    );
    _activeTransfers.removeWhere((t) => t.id == job.transferId);
    _activeTransfers.insert(0, activeEntry);
    notifyListeners();

    try {
      final resumeStates = await _cloudClient.fetchResumeState(
        transferId: job.transferId,
        senderToken: senderToken,
      );
      final completionInputs = <({
        String fileId,
        String? sha256,
        List<({int partNumber, String etag})> parts,
      })>[];

      for (var i = 0; i < resumeStates.length; i++) {
        final state = resumeStates[i];
        final localIdx = job.files.indexWhere((f) => f.id == state.fileId);
        final localItem =
            localIdx >= 0 ? job.files[localIdx] : job.files[i];
        if (localItem.localPath == null ||
            !await File(localItem.localPath!).exists()) {
          throw Exception(
            'Local file ${localItem.name} no longer exists on disk.',
          );
        }

        if (state.uploadStatus == 'completed') {
          _updateActiveFileProgress(job.transferId, i, localItem.sizeBytes);
          completionInputs.add((
            fileId: state.fileId,
            sha256: localItem.sha256,
            parts: state.completedParts,
          ));
          continue;
        }

        final partSize = state.partSizeBytes ?? (8 * 1024 * 1024);
        final alreadySent = state.completedParts.length * partSize;
        final clampedSent = alreadySent.clamp(0, localItem.sizeBytes);
        _updateActiveFileProgress(job.transferId, i, clampedSent);

        final inst = RegisteredUploadInstruction(
          fileId: state.fileId,
          originalName: state.originalName,
          relativePath: state.relativePath,
          sizeBytes: state.sizeBytes,
          strategy: state.strategy,
          uploadId: state.uploadId,
          partSizeBytes: state.partSizeBytes,
          uploadUrl: state.singleUploadUrl,
          parts: state.remainingParts,
        );

        final newlyUploaded = await _cloudClient.uploadFileDirect(
          instruction: inst,
          filePath: localItem.localPath!,
          contentType: localItem.mimeType,
          skipPartNumbers:
              state.completedParts.map((p) => p.partNumber).toSet(),
          initialSentBytes: clampedSent,
          cancelToken: cancelToken,
          onPartUploaded: (partNumber, etag, sizeBytes) {
            unawaited(
              _cloudClient
                  .recordUploadedPart(
                    transferId: job.transferId,
                    fileId: state.fileId,
                    senderToken: senderToken,
                    partNumber: partNumber,
                    etag: etag,
                    sizeBytes: sizeBytes,
                  )
                  .catchError((_) {}),
            );
          },
          onProgress: (bytesSent) {
            _updateActiveFileProgress(job.transferId, i, bytesSent);
            _maybeReportRemoteProgress(
              transferId: job.transferId,
              token: senderToken,
              phase: 'uploading',
              fileId: state.fileId,
            );
          },
        );

        final mergedParts = <({int partNumber, String etag})>[
          ...state.completedParts,
          ...newlyUploaded,
        ]..sort((a, b) => a.partNumber.compareTo(b.partNumber));

        _updateActiveFileProgress(job.transferId, i, localItem.sizeBytes);
        completionInputs.add((
          fileId: state.fileId,
          sha256: localItem.sha256,
          parts: mergedParts,
        ));
      }

      final completed = await _cloudClient.completeTransfer(
        transferId: job.transferId,
        senderToken: senderToken,
        files: completionInputs,
      );
      final finalShare = completed.copyWith(
        files: _currentActiveFilesOr(job.transferId, job.files),
        status: TransferStatus.completed,
        shareUrl: job.shareUrl,
        shortCode: job.shortCode,
        requiresPassword: job.requiresPassword,
      );

      _activeTransfers.removeWhere((t) => t.id == job.transferId);
      _speedSamples.remove(job.transferId);
      _resumableJobs.remove(job.transferId);
      _upsertHistory(finalShare);
      _latestCompletedShare = finalShare;
      _stagedSendFiles.clear();
      _notifyPlatformDone(
        title: 'Cloud upload resumed & complete',
        body: '${finalShare.files.length} file(s) ready to share',
      );
      return true;
    } catch (e) {
      final snapshot = _snapshotFilesFromActive(job.transferId, job.files);
      _activeTransfers.removeWhere((t) => t.id == job.transferId);
      _speedSamples.remove(job.transferId);
      final isPaused = cancelToken.isPaused || e is TransferPausedException;
      final isCancelled = cancelToken.isCancelled;
      if (isCancelled) {
        _resumableJobs.remove(job.transferId);
      } else {
        _resumableJobs[job.transferId] = job.copyWith(files: snapshot);
      }
      _upsertHistory(
        activeEntry.copyWith(
          files: snapshot,
          status: isCancelled
              ? TransferStatus.cancelled
              : isPaused
                  ? TransferStatus.paused
                  : TransferStatus.failed,
          errorMessage:
              isPaused || isCancelled ? null : _friendlyErrorMessage(e),
        ),
      );
      if (!isPaused && !isCancelled) {
        _lastError = _friendlyErrorMessage(e);
      }
      return false;
    } finally {
      _cancelTokens.remove(job.transferId);
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> _resumeCloudDownload(_ResumableJobMetadata job) async {
    final token = job.recipientToken;
    if (token == null) return false;
    final inspected = await inspectIncomingTransfer(
      transferId: job.transferId,
      token: token,
      password: job.password,
    );
    if (inspected == null) return false;
    return acceptAndDownloadIncomingTransfer();
  }

  Future<bool> _resumeLanSend(_ResumableJobMetadata job) async {
    final peer = job.lanPeer;
    if (peer == null) {
      _lastError = 'Peer address is no longer cached for resume.';
      notifyListeners();
      return false;
    }
    _selectedLanPeer = peer;
    return startLanUploadToSelectedPeer(
      resumeTransferId: job.transferId,
      resumeLanSessionId: job.lanSessionId,
      resumeLanToken: job.lanToken,
      overrideFiles: job.files,
    );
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
      _incomingPassword = session.passwordVerified ? password : null;
      return session;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      _inspectedIncomingTransfer = null;
      _incomingPassword = null;
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<TransferSession?> unlockIncomingTransfer(String password) async {
    final incoming = _inspectedIncomingTransfer;
    if (incoming == null || incoming.recipientToken == null) return null;
    return inspectIncomingTransfer(
      transferId: incoming.id,
      token: incoming.recipientToken!,
      password: password,
    );
  }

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
      _lastError = _friendlyErrorMessage(e);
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
      _lastError = _friendlyErrorMessage(e);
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
      _upsertHistory(incoming.copyWith(status: TransferStatus.rejected));
      _inspectedIncomingTransfer = null;
      return true;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Explicitly accepts the incoming transfer, streams files directly from MinIO/S3,
  /// verifies SHA-256 integrity, and saves to Downloads/F-Share.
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

    List<TransferFileItem> activeFileList = incoming.files;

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

      activeFileList = [
        for (final af in authorizedFiles)
          TransferFileItem(
            id: af.fileId,
            name: af.originalName,
            relativePath: af.relativePath,
            sizeBytes: af.sizeBytes,
            mimeType: af.mimeType,
            sha256: af.sha256,
            isRisky: af.isRisky,
          ),
      ];

      _resumableJobs[incoming.id] = _ResumableJobMetadata(
        transferId: incoming.id,
        direction: TransferDirection.receive,
        mode: TransferMode.cloud,
        peerName: incoming.peerName,
        createdAt: incoming.createdAt,
        recipientToken: incoming.recipientToken,
        password: _incomingPassword,
        files: activeFileList,
      );

      final activeEntry = incoming.copyWith(
        status: TransferStatus.transferring,
        files: activeFileList,
      );
      _activeTransfers.removeWhere((t) => t.id == incoming.id);
      _activeTransfers.insert(0, activeEntry);
      _notifyPlatformProgress(incoming.id, active: true);
      notifyListeners();

      final savedFiles = <TransferFileItem>[];
      for (var i = 0; i < authorizedFiles.length; i++) {
        final af = authorizedFiles[i];
        final destPath = _joinSafeRelativeDest(
          saveDirPath,
          af.originalName,
          af.relativePath,
        );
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
        var finalSavedPath = destPath;
        if (Platform.isAndroid && customSaveDirectory == null) {
          final publicUri = await PlatformBridge.saveToPublicDownloads(
            sourcePath: destPath,
            fileName: af.originalName,
            relativePath: af.relativePath,
            mimeType: af.mimeType,
          );
          if (publicUri != null) {
            finalSavedPath = publicUri;
            try {
              final internalFile = File(destPath);
              if (await internalFile.exists()) {
                await internalFile.delete();
              }
            } catch (_) {}
          }
        }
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
            relativePath: af.relativePath,
            sizeBytes: af.sizeBytes,
            mimeType: af.mimeType,
            sha256: verifiedSha.isNotEmpty ? verifiedSha : af.sha256,
            bytesTransferred: af.sizeBytes,
            localPath: finalSavedPath,
            isRisky: af.isRisky,
          ),
        );
      }

      _activeTransfers.removeWhere((t) => t.id == incoming.id);
      _speedSamples.remove(incoming.id);
      _resumableJobs.remove(incoming.id);
      _upsertHistory(
        incoming.copyWith(
          files: savedFiles,
          status: TransferStatus.completed,
        ),
      );
      _inspectedIncomingTransfer = null;
      _notifyPlatformDone(
        title: 'Download complete',
        body: 'Saved ${savedFiles.length} file(s) to Downloads/F-Share',
      );
      return true;
    } catch (e) {
      final snapshot = _snapshotFilesFromActive(incoming.id, activeFileList);
      _activeTransfers.removeWhere((t) => t.id == incoming.id);
      _speedSamples.remove(incoming.id);
      final isPaused = cancelToken.isPaused || e is TransferPausedException;
      final isCancelled = cancelToken.isCancelled;
      if (isCancelled) {
        _resumableJobs.remove(incoming.id);
      } else {
        final job = _resumableJobs[incoming.id];
        if (job != null) {
          _resumableJobs[incoming.id] = job.copyWith(files: snapshot);
        }
      }
      _upsertHistory(
        incoming.copyWith(
          files: snapshot,
          status: isCancelled
              ? TransferStatus.cancelled
              : isPaused
                  ? TransferStatus.paused
                  : TransferStatus.failed,
          errorMessage: isPaused || isCancelled ? null : _friendlyErrorMessage(e),
        ),
      );
      _notifyPlatformDone(
        title: isPaused ? 'Download paused' : 'Download stopped',
        body: isPaused
            ? 'Tap Resume in History to continue from partial bytes.'
            : _friendlyErrorMessage(e),
      );
      if (!isPaused && !isCancelled) {
        _lastError = _friendlyErrorMessage(e);
      }
      return false;
    } finally {
      _cancelTokens.remove(incoming.id);
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> openDownloadsFolder() async {
    if (Platform.isAndroid) {
      return PlatformBridge.openDownloadsApp();
    }
    return false;
  }

  String _joinSafeRelativeDest(
    String baseDir,
    String fileName,
    String? relativePath,
  ) {
    final safeRel = sanitizeRelativePath(relativePath);
    if (safeRel == null || safeRel.isEmpty) {
      return '$baseDir${Platform.pathSeparator}$fileName';
    }
    return '$baseDir${Platform.pathSeparator}${safeRel.replaceAll('/', Platform.pathSeparator)}';
  }

  List<TransferFileItem> _currentActiveFilesOr(
    String transferId,
    List<TransferFileItem> fallback,
  ) {
    final idx = _activeTransfers.indexWhere((t) => t.id == transferId);
    if (idx == -1) return fallback;
    return List<TransferFileItem>.from(_activeTransfers[idx].files);
  }

  List<TransferFileItem> _snapshotFilesFromActive(
    String transferId,
    List<TransferFileItem> fallback,
  ) {
    return _currentActiveFilesOr(transferId, fallback);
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
    _notifyPlatformProgress(transferId, active: true);
    notifyListeners();
  }

  void _notifyPlatformProgress(String transferId, {required bool active}) {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    if (active && now.difference(_lastNotificationAt).inMilliseconds < 650) {
      return;
    }
    _lastNotificationAt = now;
    final idx = _activeTransfers.indexWhere((t) => t.id == transferId);
    if (idx == -1) return;
    final session = _activeTransfers[idx];
    final pct = (session.overallProgress * 100).round().clamp(0, 100);
    final verb = session.direction == TransferDirection.send
        ? 'Sending to ${session.peerName}'
        : 'Receiving from ${session.peerName}';
    unawaited(
      PlatformBridge.updateTransferNotification(
        active: true,
        title: verb,
        body:
            '${formatBytes(session.transferredBytes)} / ${formatBytes(session.totalBytes)} · ${formatSpeed(session.bytesPerSecond)}',
        progressPercent: pct,
      ),
    );
  }

  void _notifyPlatformDone({required String title, required String body}) {
    if (!Platform.isAndroid) return;
    unawaited(
      PlatformBridge.updateTransferNotification(
        active: false,
        title: title,
        body: body,
        progressPercent: -1,
      ),
    );
  }

  Future<String> _resolveDefaultDownloadDirectory() async {
    final downloads = await getDownloadsDirectory();
    if (downloads != null) {
      final target = Directory(
        '${downloads.path}${Platform.pathSeparator}F-Share',
      );
      await target.create(recursive: true);
      return target.path;
    }
    final docs = await getApplicationDocumentsDirectory();
    final target = Directory(
      '${docs.path}${Platform.pathSeparator}F-Share',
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
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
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
    if (Platform.isAndroid) {
      await PlatformBridge.requestTransferPermissions();
    }

    String? effectiveFingerprint = fingerprint;
    if (startLanReceiver && _lanServer == null) {
      if (_lanIdentity == null) {
        if (_hasCustomDiscovery) {
          _lanIdentity = LanTlsIdentity.generate(commonName: _deviceName);
        } else {
          String? storagePath;
          try {
            final supportDir = await getApplicationSupportDirectory();
            storagePath = supportDir.path;
          } catch (_) {}
          _lanIdentity = await LanTlsIdentity.loadOrCreate(
            commonName: _deviceName,
            storageDirectoryPath: storagePath,
          );
        }
      }

      final server = LocalLanServer(
        deviceId: _localDiscovery.localDeviceId,
        deviceName: _deviceName,
        platformName: _currentPlatformName(),
        tlsIdentity: _lanIdentity!,
        saveDirectoryProvider: _resolveDefaultDownloadDirectory,
        onFileCompletedPersist: Platform.isAndroid
            ? (stagedPath, fileName, relativePath, mimeType) async {
                final publicUri = await PlatformBridge.saveToPublicDownloads(
                  sourcePath: stagedPath,
                  fileName: fileName,
                  relativePath: relativePath,
                  mimeType: mimeType,
                );
                if (publicUri != null) {
                  try {
                    final staged = File(stagedPath);
                    if (await staged.exists()) {
                      await staged.delete();
                    }
                  } catch (_) {}
                }
                return publicUri;
              }
            : null,
      );
      server.onSessionUpdated = (session) {
        if (session.status == TransferStatus.completed) {
          _upsertHistory(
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
          _notifyPlatformDone(
            title: 'Received over Wi-Fi',
            body:
                '${session.files.length} file(s) from ${session.senderName}',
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
        platformName: _currentPlatformName(),
        advertisePort: localListenPort,
        fingerprint: effectiveFingerprint,
      );
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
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

  /// Connects directly to a LAN peer via IP/port (from QR scan or manual input)
  /// when hotspot / AP-isolation blocks mDNS multicast broadcasts.
  Future<DiscoveredPeer?> connectLanPeerManually({
    required String host,
    required int port,
    String? deviceId,
    String? displayName,
    String? fingerprint,
  }) async {
    _lastError = null;
    final cleanHost = host.trim();
    if (cleanHost.isEmpty || port <= 0) {
      _lastError = 'Enter a valid IP address and port (e.g. 192.168.1.25:53318).';
      notifyListeners();
      return null;
    }
    final probePeer = DiscoveredPeer(
      id: (deviceId != null && deviceId.trim().isNotEmpty)
          ? deviceId.trim()
          : 'manual_${cleanHost}_$port',
      displayName: (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : cleanHost,
      platform: 'lan',
      address: cleanHost,
      port: port,
      fingerprint: fingerprint,
      lastSeen: DateTime.now(),
    );
    try {
      final info = await _lanClient.verifyPeerEndpoint(probePeer);
      final verifiedPeer = DiscoveredPeer(
        id: (info['device_id'] as String?) ?? probePeer.id,
        displayName: (info['device_name'] as String?) ?? probePeer.displayName,
        platform: (info['platform'] as String?) ?? 'lan',
        address: cleanHost,
        port: port,
        fingerprint: fingerprint,
        lastSeen: DateTime.now(),
      );
      _localDiscovery.upsertManualPeer(verifiedPeer);
      _selectedLanPeer = verifiedPeer;
      if (!_nearbyPeers.any((p) => p.id == verifiedPeer.id)) {
        _nearbyPeers.add(verifiedPeer);
      }
      notifyListeners();
      return verifiedPeer;
    } catch (e) {
      _lastError = _friendlyErrorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<void> acceptIncomingLanSession(String sessionId) async {
    await _lanServer?.acceptSession(sessionId);
    notifyListeners();
  }

  void rejectIncomingLanSession(String sessionId) {
    _lanServer?.rejectSession(sessionId);
    notifyListeners();
  }

  Future<bool> startLanUploadToSelectedPeer({
    String? resumeTransferId,
    String? resumeLanSessionId,
    String? resumeLanToken,
    List<TransferFileItem>? overrideFiles,
  }) async {
    final peer = _selectedLanPeer;
    final filesToSend = overrideFiles ??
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
    final sessionId =
        resumeTransferId ?? 'lan_out_${DateTime.now().microsecondsSinceEpoch}';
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
    _activeTransfers.removeWhere((t) => t.id == sessionId);
    _activeTransfers.insert(0, activeSession);
    notifyListeners();

    String? authorizedLanSessionId = resumeLanSessionId;
    String? authorizedLanToken = resumeLanToken;

    try {
      await _lanClient.sendFilesToPeer(
        peer: peer,
        senderName: _deviceName,
        files: filesToSend,
        cancelToken: cancelToken,
        resumeSessionId: resumeLanSessionId,
        resumeLanToken: resumeLanToken,
        onSessionAuthorized: (sid, token) {
          authorizedLanSessionId = sid;
          authorizedLanToken = token;
          _resumableJobs[sessionId] = _ResumableJobMetadata(
            transferId: sessionId,
            direction: TransferDirection.send,
            mode: TransferMode.local,
            peerName: peer.displayName,
            createdAt: activeSession.createdAt,
            files: filesToSend,
            lanSessionId: sid,
            lanToken: token,
            lanPeer: peer,
          );
        },
        onStatusChanged: (status) {
          final idx = _activeTransfers.indexWhere((t) => t.id == sessionId);
          if (idx != -1) {
            _activeTransfers[idx] =
                _activeTransfers[idx].copyWith(status: status);
            notifyListeners();
          }
        },
        onFileProgress: (fileIdx, bytesSent) {
          _updateActiveFileProgress(sessionId, fileIdx, bytesSent);
        },
      );

      final doneFiles = _currentActiveFilesOr(sessionId, filesToSend);
      _activeTransfers.removeWhere((t) => t.id == sessionId);
      _speedSamples.remove(sessionId);
      _resumableJobs.remove(sessionId);
      _upsertHistory(
        activeSession.copyWith(
          files: doneFiles,
          status: TransferStatus.completed,
        ),
      );
      _stagedSendFiles.clear();
      _notifyPlatformDone(
        title: 'Wi-Fi transfer complete',
        body: 'Sent ${doneFiles.length} file(s) to ${peer.displayName}',
      );
      return true;
    } catch (e) {
      final snapshot = _snapshotFilesFromActive(sessionId, filesToSend);
      _activeTransfers.removeWhere((t) => t.id == sessionId);
      _speedSamples.remove(sessionId);
      final isPaused = cancelToken.isPaused ||
          (e is LanTransferException && e.code == 'paused');
      final isCancelled = cancelToken.isCancelled;
      if (isCancelled) {
        _resumableJobs.remove(sessionId);
      } else if (authorizedLanSessionId != null && authorizedLanToken != null) {
        _resumableJobs[sessionId] = _ResumableJobMetadata(
          transferId: sessionId,
          direction: TransferDirection.send,
          mode: TransferMode.local,
          peerName: peer.displayName,
          createdAt: activeSession.createdAt,
          files: snapshot,
          lanSessionId: authorizedLanSessionId,
          lanToken: authorizedLanToken,
          lanPeer: peer,
        );
      }
      _upsertHistory(
        activeSession.copyWith(
          files: snapshot,
          status: isCancelled
              ? TransferStatus.cancelled
              : isPaused
                  ? TransferStatus.paused
                  : TransferStatus.failed,
          errorMessage: isPaused || isCancelled ? null : _friendlyErrorMessage(e),
        ),
      );
      _notifyPlatformDone(
        title: isPaused ? 'Wi-Fi transfer paused' : 'Wi-Fi transfer stopped',
        body: isPaused
            ? 'Tap Resume in History to continue.'
            : _friendlyErrorMessage(e),
      );
      if (!isPaused && !isCancelled) {
        _lastError = _friendlyErrorMessage(e);
      }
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
          err.contains('SocketException') ||
          err.contains('unreachable');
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

  String _currentPlatformName() {
    try {
      return Platform.operatingSystem;
    } catch (_) {
      return 'unknown';
    }
  }

  Map<String, dynamic> _sessionToPersistedJson(TransferSession s) {
    return {
      'id': s.id,
      'direction': s.direction.name,
      'mode': s.mode.name,
      'peerName': s.peerName,
      'status': s.status.name,
      'createdAt': s.createdAt.toIso8601String(),
      'shareUrl': s.shareUrl,
      'shortCode': s.shortCode,
      'senderToken': s.senderToken,
      'recipientToken': s.recipientToken,
      'fileCount': s.fileCount,
      'requiresPassword': s.requiresPassword,
      'errorMessage': s.errorMessage,
      'senderEmail': s.senderEmail,
      'recipientEmail': s.recipientEmail,
      'files': s.files.map(_fileToJson).toList(),
    };
  }

  TransferSession _sessionFromPersistedJson(Map<String, dynamic> json) {
    return TransferSession(
      id: json['id'] as String,
      direction: TransferDirection.values.firstWhere(
        (d) => d.name == json['direction'],
        orElse: () => TransferDirection.send,
      ),
      mode: TransferMode.values.firstWhere(
        (m) => m.name == json['mode'],
        orElse: () => TransferMode.cloud,
      ),
      peerName: json['peerName'] as String? ?? 'Device',
      status: TransferStatus.values.firstWhere(
        (st) => st.name == json['status'],
        orElse: () => TransferStatus.completed,
      ),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      shareUrl: json['shareUrl'] as String?,
      shortCode: json['shortCode'] as String?,
      senderToken: json['senderToken'] as String?,
      recipientToken: json['recipientToken'] as String?,
      fileCount: json['fileCount'] as int? ?? 0,
      requiresPassword: json['requiresPassword'] as bool? ?? false,
      errorMessage: json['errorMessage'] as String?,
      senderEmail: json['senderEmail'] as String?,
      recipientEmail: json['recipientEmail'] as String?,
      files: (json['files'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_fileFromJson)
          .toList(),
    );
  }
}

Map<String, dynamic> _fileToJson(TransferFileItem f) => {
      'id': f.id,
      'name': f.name,
      'sizeBytes': f.sizeBytes,
      'mimeType': f.mimeType,
      'relativePath': f.relativePath,
      'sha256': f.sha256,
      'bytesTransferred': f.bytesTransferred,
      'localPath': f.localPath,
      'isRisky': f.isRisky,
    };

TransferFileItem _fileFromJson(Map<String, dynamic> j) => TransferFileItem(
      id: j['id'] as String? ?? '',
      name: j['name'] as String? ?? 'file',
      sizeBytes: j['sizeBytes'] as int? ?? 0,
      mimeType: j['mimeType'] as String? ?? 'application/octet-stream',
      relativePath: j['relativePath'] as String?,
      sha256: j['sha256'] as String?,
      bytesTransferred: j['bytesTransferred'] as int? ?? 0,
      localPath: j['localPath'] as String?,
      isRisky: j['isRisky'] as bool? ?? false,
    );

class _ResumableJobMetadata {
  _ResumableJobMetadata({
    required this.transferId,
    required this.direction,
    required this.mode,
    required this.peerName,
    required this.createdAt,
    required this.files,
    this.senderToken,
    this.recipientToken,
    this.password,
    this.shortCode,
    this.shareUrl,
    this.requiresPassword = false,
    this.senderEmail,
    this.recipientEmail,
    this.lanSessionId,
    this.lanToken,
    this.lanPeer,
  });

  final String transferId;
  final TransferDirection direction;
  final TransferMode mode;
  final String peerName;
  final DateTime createdAt;
  final List<TransferFileItem> files;
  final String? senderToken;
  final String? recipientToken;
  final String? password;
  final String? shortCode;
  final String? shareUrl;
  final bool requiresPassword;
  final String? senderEmail;
  final String? recipientEmail;
  final String? lanSessionId;
  final String? lanToken;
  final DiscoveredPeer? lanPeer;

  _ResumableJobMetadata copyWith({List<TransferFileItem>? files}) {
    return _ResumableJobMetadata(
      transferId: transferId,
      direction: direction,
      mode: mode,
      peerName: peerName,
      createdAt: createdAt,
      files: files ?? this.files,
      senderToken: senderToken,
      recipientToken: recipientToken,
      password: password,
      shortCode: shortCode,
      shareUrl: shareUrl,
      requiresPassword: requiresPassword,
      senderEmail: senderEmail,
      recipientEmail: recipientEmail,
      lanSessionId: lanSessionId,
      lanToken: lanToken,
      lanPeer: lanPeer,
    );
  }

  Map<String, dynamic> toJson() => {
        'transferId': transferId,
        'direction': direction.name,
        'mode': mode.name,
        'peerName': peerName,
        'createdAt': createdAt.toIso8601String(),
        'files': files.map(_fileToJson).toList(),
        'senderToken': senderToken,
        'recipientToken': recipientToken,
        'password': password,
        'shortCode': shortCode,
        'shareUrl': shareUrl,
        'requiresPassword': requiresPassword,
        'senderEmail': senderEmail,
        'recipientEmail': recipientEmail,
        'lanSessionId': lanSessionId,
        'lanToken': lanToken,
        if (lanPeer != null)
          'lanPeer': {
            'id': lanPeer!.id,
            'displayName': lanPeer!.displayName,
            'platform': lanPeer!.platform,
            'address': lanPeer!.address,
            'port': lanPeer!.port,
            'fingerprint': lanPeer!.fingerprint,
          },
      };

  factory _ResumableJobMetadata.fromJson(Map<String, dynamic> json) {
    DiscoveredPeer? peer;
    final peerRaw = json['lanPeer'] as Map<String, dynamic>?;
    if (peerRaw != null) {
      peer = DiscoveredPeer(
        id: peerRaw['id'] as String? ?? 'lan',
        displayName: peerRaw['displayName'] as String? ?? 'Peer',
        platform: peerRaw['platform'] as String? ?? 'lan',
        address: peerRaw['address'] as String? ?? '',
        port: peerRaw['port'] as int? ?? 53318,
        fingerprint: peerRaw['fingerprint'] as String?,
        lastSeen: DateTime.now(),
      );
    }
    return _ResumableJobMetadata(
      transferId: json['transferId'] as String,
      direction: TransferDirection.values.firstWhere(
        (d) => d.name == json['direction'],
        orElse: () => TransferDirection.send,
      ),
      mode: TransferMode.values.firstWhere(
        (m) => m.name == json['mode'],
        orElse: () => TransferMode.cloud,
      ),
      peerName: json['peerName'] as String? ?? 'Peer',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      files: (json['files'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_fileFromJson)
          .toList(),
      senderToken: json['senderToken'] as String?,
      recipientToken: json['recipientToken'] as String?,
      password: json['password'] as String?,
      shortCode: json['shortCode'] as String?,
      shareUrl: json['shareUrl'] as String?,
      requiresPassword: json['requiresPassword'] as bool? ?? false,
      senderEmail: json['senderEmail'] as String?,
      recipientEmail: json['recipientEmail'] as String?,
      lanSessionId: json['lanSessionId'] as String?,
      lanToken: json['lanToken'] as String?,
      lanPeer: peer,
    );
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
