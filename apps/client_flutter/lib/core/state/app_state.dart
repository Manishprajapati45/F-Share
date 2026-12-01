import 'package:material_ui/material_ui.dart';

import '../models/transfer_models.dart';
import '../utils/formatters.dart';

class AppState extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  TransferMode _defaultMode = TransferMode.hybrid;
  String _deviceName = 'My Device';
  String _backendUrl = 'http://localhost:8000';
  bool _requireManualAccept = true;
  bool _warnRiskyFileTypes = true;
  int _cloudExpiryHours = 24;
  int _maxDownloads = 5;
  int _selectedDestinationIndex = 0;

  final List<TransferFileItem> _stagedSendFiles = [];
  final List<TransferSession> _activeTransfers = [];
  final List<TransferSession> _transferHistory = [];
  final List<DiscoveredPeer> _nearbyPeers = [];
  final List<DiscoveredPeer> _savedDevices = [];

  // Getters
  ThemeMode get themeMode => _themeMode;
  TransferMode get defaultMode => _defaultMode;
  String get deviceName => _deviceName;
  String get backendUrl => _backendUrl;
  bool get requireManualAccept => _requireManualAccept;
  bool get warnRiskyFileTypes => _warnRiskyFileTypes;
  int get cloudExpiryHours => _cloudExpiryHours;
  int get maxDownloads => _maxDownloads;
  int get selectedDestinationIndex => _selectedDestinationIndex;

  List<TransferFileItem> get stagedSendFiles =>
      List.unmodifiable(_stagedSendFiles);
  List<TransferSession> get activeTransfers =>
      List.unmodifiable(_activeTransfers);
  List<TransferSession> get transferHistory =>
      List.unmodifiable(_transferHistory);
  List<DiscoveredPeer> get nearbyPeers => List.unmodifiable(_nearbyPeers);
  List<DiscoveredPeer> get savedDevices => List.unmodifiable(_savedDevices);

  /// Backend & LAN engines are intentionally marked disconnected until Phases 5-9.
  bool get isCloudBackendConnected => false;
  bool get isLocalDiscoveryActive => false;

  void navigateTo(int index) {
    if (index == _selectedDestinationIndex) return;
    _selectedDestinationIndex = index;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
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
  }

  void setBackendUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || trimmed == _backendUrl) return;
    _backendUrl = trimmed;
    notifyListeners();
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

  void stageFile({
    required String name,
    required int sizeBytes,
    String mimeType = 'application/octet-stream',
  }) {
    final safeName = sanitizeFileName(name);
    _stagedSendFiles.add(
      TransferFileItem(
        id: 'staged_${DateTime.now().microsecondsSinceEpoch}_${_stagedSendFiles.length}',
        name: safeName,
        sizeBytes: sizeBytes,
        mimeType: mimeType,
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
}
