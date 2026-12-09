import 'package:material_ui/material_ui.dart';

import '../models/transfer_models.dart';
import '../utils/formatters.dart';
import 'common_widgets.dart';

class FileItemCard extends StatelessWidget {
  const FileItemCard({
    super.key,
    required this.file,
    this.showProgress = false,
    this.warnIfRisky = true,
    this.onRemove,
  });

  final TransferFileItem file;
  final bool showProgress;
  final bool warnIfRisky;
  final VoidCallback? onRemove;

  IconData _iconForName(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'heic':
        return Icons.image_outlined;
      case 'mp4':
      case 'mov':
      case 'mkv':
        return Icons.movie_outlined;
      case 'mp3':
      case 'wav':
      case 'aac':
      case 'flac':
        return Icons.audiotrack_outlined;
      case 'pdf':
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return Icons.description_outlined;
      case 'zip':
      case 'tar':
      case 'gz':
      case '7z':
        return Icons.folder_zip_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final risky = warnIfRisky && isRiskyFileName(file.name);

    return AppCard(
      padding: const EdgeInsets.all(14),
      borderColor: risky ? scheme.error.withValues(alpha: 0.45) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _iconForName(file.name),
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.relativePath != null && file.relativePath!.isNotEmpty
                          ? file.relativePath!
                          : file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatBytes(file.sizeBytes)} • ${file.mimeType}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (risky)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: StatusBadge(
                    label: 'Executable / Risky',
                    icon: Icons.warning_amber_rounded,
                    color: scheme.error,
                  ),
                ),
              if (file.sha256 != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: StatusBadge(
                    label: 'SHA-256',
                    icon: Icons.verified_user_outlined,
                    color: scheme.tertiary,
                  ),
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove file',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: file.progress,
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatBytes(file.bytesTransferred)} / ${formatBytes(file.sizeBytes)}',
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
