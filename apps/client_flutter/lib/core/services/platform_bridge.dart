import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge to Android native MediaStore public Downloads, runtime permissions, and Foreground Service.
class PlatformBridge {
  static const MethodChannel _channel = MethodChannel('com.fshare.app/platform');

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  /// Saves a verified local file into public `Downloads/F-Share` via Android MediaStore.
  /// Returns the user-visible path if exported, or null on non-Android/unsupported environments.
  static Future<String?> saveToPublicDownloads({
    required String sourcePath,
    required String fileName,
    String? relativePath,
    String mimeType = 'application/octet-stream',
  }) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('saveToPublicDownloads', {
        'sourcePath': sourcePath,
        'fileName': fileName,
        'relativePath': ?relativePath,
        'mimeType': mimeType,
      });
    } catch (_) {
      return null;
    }
  }

  /// Requests Android 13+ Nearby Wi-Fi and Notification runtime permissions if needed.
  static Future<void> requestTransferPermissions() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('requestTransferPermissions');
    } catch (_) {}
  }

  /// Starts, updates, or stops the Android Foreground Service transfer notification.
  static Future<void> updateTransferNotification({
    required bool active,
    String title = 'F-Share Transfer',
    String body = '',
    int progressPercent = -1,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateTransferNotification', {
        'active': active,
        'title': title,
        'body': body,
        'progress': progressPercent,
      });
    } catch (_) {}
  }

  /// Opens the system Downloads/Files viewer on Android.
  static Future<bool> openDownloadsApp() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openDownloadsApp') ?? false;
    } catch (_) {
      return false;
    }
  }
}
