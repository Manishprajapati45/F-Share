const Set<String> _riskyExtensions = {
  'exe',
  'bat',
  'cmd',
  'sh',
  'bash',
  'zsh',
  'ps1',
  'msi',
  'dmg',
  'pkg',
  'app',
  'apk',
  'vbs',
  'jar',
  'scr',
  'com',
};

/// Formats a byte count into a clean human-readable string.
String formatBytes(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double value = bytes / 1024;
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  final precision = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(precision)} ${units[unitIndex]}';
}

/// Formats a byte-per-second throughput into a readable speed string.
String formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0 || bytesPerSecond.isNaN || bytesPerSecond.isInfinite) {
    return '0 B/s';
  }
  return '${formatBytes(bytesPerSecond.round())}/s';
}

/// Formats estimated remaining seconds from remaining bytes and speed.
String formatEta(int remainingBytes, double bytesPerSecond) {
  if (remainingBytes <= 0) return 'Done';
  if (bytesPerSecond <= 1) return 'Calculating...';
  final seconds = (remainingBytes / bytesPerSecond).ceil();
  if (seconds < 60) return '~${seconds}s left';
  final minutes = seconds ~/ 60;
  final remSec = seconds % 60;
  if (minutes < 60) return '~${minutes}m ${remSec}s left';
  final hours = minutes ~/ 60;
  return '~${hours}h ${minutes % 60}m left';
}

/// Returns true if the filename carries an executable or installer extension.
bool isRiskyFileName(String filename) {
  final dotIndex = filename.lastIndexOf('.');
  if (dotIndex < 0 || dotIndex == filename.length - 1) return false;
  final ext = filename.substring(dotIndex + 1).toLowerCase().trim();
  return _riskyExtensions.contains(ext);
}

/// Strips directory segments and control characters from untrusted peer filenames.
String sanitizeFileName(String rawName) {
  final normalized = rawName.replaceAll('\\', '/');
  final base = normalized.split('/').last;
  final cleaned = base.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
    return 'unnamed_file';
  }
  return cleaned;
}

/// Validates and normalizes a safe POSIX relative path (never traversal or absolute).
String? sanitizeRelativePath(String? rawPath) {
  if (rawPath == null) return null;
  final normalized = rawPath
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
      .trim();
  if (normalized.isEmpty) return null;
  if (normalized.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
    return null;
  }
  final segments =
      normalized.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) return null;
  if (segments.any((seg) => seg == '.' || seg == '..')) {
    return null;
  }
  return segments.join('/');
}

String formatRelativeTime(DateTime timestamp) {
  final diff = DateTime.now().difference(timestamp);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
