import 'package:universal_io/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/backup/native_backup_service.dart';
import '../../services/backup/web_backup_service.dart';
import '../../utils/character_image_storage.dart';
import '../../services/backup/web_download.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/common/common_appbar.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _isProcessing = false;
  String _progressText = '';

  void _updateProgress(String text) {
    if (mounted) setState(() => _progressText = text);
  }

  Future<void> _createBackup() async {
    final l10n = AppLocalizations.of(context);
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    Directory? scratch;

    try {
      if (kIsWeb) {
        await _createBackupWeb(l10n);
        return;
      }

      _updateProgress(l10n.backupProgressDb);

      final imageRoot = await CharacterImageStorage.baseStorageDir();
      final now = DateTime.now();
      final timestamp =
          '${now.year}${_pad(now.month)}${_pad(now.day)}_${_pad(now.hour)}${_pad(now.minute)}${_pad(now.second)}';
      final fileName = 'flan_backup_$timestamp.zip';

      final tempDir = await getTemporaryDirectory();
      scratch = await tempDir.createTemp('flan-export-');
      final tempZipPath = p.join(scratch.path, fileName);
      await NativeBackupService(imageRoot).exportZip(
        scratch,
        tempZipPath,
        progress:
            (current, total) =>
                _updateProgress(l10n.backupProgressFiles(current, total)),
      );

      _updateProgress(l10n.backupProgressSaving);

      if (Platform.isAndroid) {
        const platform = MethodChannel('com.flanapp.flan/file_saver');
        final result = await platform.invokeMethod('copyFileToDownloads', {
          'sourcePath': tempZipPath,
          'fileName': fileName,
        });

        if (result == true && mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: l10n.backupSuccessDownloads(fileName),
          );
        } else if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: l10n.backupSaveFailed,
          );
        }
      } else {
        final target =
            Platform.isIOS
                ? p.join(
                  (await getApplicationDocumentsDirectory()).path,
                  fileName,
                )
                : await FilePicker.platform.saveFile(
                  dialogTitle: l10n.backupCreateButton,
                  fileName: fileName,
                  type: FileType.custom,
                  allowedExtensions: ['zip'],
                );
        if (target == null) return;
        await File(tempZipPath).copy(target);
        if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: l10n.backupSuccessIos(p.basename(target)),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _progressText = '';
        });
      }
      if (scratch != null) await scratch.delete(recursive: true);
    }
  }

  Future<void> _restoreBackup() async {
    if (_isProcessing) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isProcessing = true);
    try {
      if (kIsWeb) {
        await _restoreBackupWeb(l10n);
        return;
      }

      final result = await FilePicker.platform.pickFiles(type: FileType.any);
      if (result == null || result.files.single.path == null || !mounted) {
        return;
      }
      final file = result.files.single;
      final extension = p.extension(file.name).toLowerCase();
      if (!{'.zip', '.db'}.contains(extension)) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupInvalidFile,
        );
        return;
      }

      _updateProgress(l10n.backupRestoreProgressReading);
      final root = await CharacterImageStorage.baseStorageDir();
      final restored = await NativeBackupService(root).restore(
        source: file.path!,
        zipped: extension == '.zip',
        confirm: (createdAt) async {
          if (!mounted) return false;
          final confirmed = await CommonDialog.showConfirmation(
            context: context,
            title: l10n.backupRestoreConfirmTitle,
            content: l10n.backupRestoreConfirmContent(
              createdAt ?? l10n.backupCreatedAtUnknown,
            ),
            confirmText: l10n.backupRestoreConfirmButton,
            isDestructive: true,
          );
          if (!mounted || confirmed != true) return false;
          _updateProgress(l10n.backupRestoreProgressDb);
          return true;
        },
      );
      if (restored && mounted) {
        await CommonDialog.showInfo(
          context: context,
          title: l10n.backupRestoreSuccessTitle,
          content: l10n.backupRestoreSuccessContent,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupRestoreFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _progressText = '';
        });
      }
    }
  }

  // ── Web backup (JSON dump → browser download) ─────────────────────────────

  Future<void> _createBackupWeb(AppLocalizations l10n) async {
    try {
      final bytes = await WebBackupService().exportToBytes();
      final now = DateTime.now();
      final timestamp =
          '${now.year}${_pad(now.month)}${_pad(now.day)}_${_pad(now.hour)}${_pad(now.minute)}${_pad(now.second)}';
      final fileName = 'flan_web_backup_$timestamp.json';
      await downloadBytesAsFile(bytes, fileName);

      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupSuccessDownloads(fileName),
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupFailed(e.toString()),
        );
      }
    }
  }

  Future<void> _restoreBackupWeb(AppLocalizations l10n) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.single.bytes == null) return;

      final bytes = result.files.single.bytes!;

      if (!mounted) return;
      final confirm = await CommonDialog.showConfirmation(
        context: context,
        title: l10n.backupRestoreConfirmTitle,
        content: l10n.backupRestoreConfirmContent(result.files.single.name),
        confirmText: l10n.backupRestoreConfirmButton,
        isDestructive: true,
      );
      if (confirm != true) return;

      setState(() => _isProcessing = true);
      final restored = await WebBackupService().restoreFromBytes(bytes);

      if (mounted) {
        await CommonDialog.showInfo(
          context: context,
          title: l10n.backupRestoreSuccessTitle,
          content:
              restored.hasSchemaMismatch
                  ? '${l10n.backupRestoreSuccessContent}\n(schema v${restored.backupSchemaVersion} → v${restored.currentSchemaVersion})'
                  : l10n.backupRestoreSuccessContent,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.backupRestoreFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _progressText = '';
        });
      }
    }
  }

  String _pad(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(title: AppLocalizations.of(context).backupTitle),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.backup, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            l10n.backupSectionTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.backupSectionDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _isProcessing ? null : _createBackup,
                          icon: const Icon(Icons.file_download),
                          label: Text(l10n.backupCreateButton),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.restore, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            l10n.backupRestoreTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.backupRestoreDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.backupRestoreWarning,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isProcessing ? null : _restoreBackup,
                          icon: const Icon(Icons.file_upload),
                          label: Text(l10n.backupRestoreButton),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_isProcessing)
            Container(
              color: Colors.black26,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          _progressText.isNotEmpty
                              ? _progressText
                              : l10n.backupProcessing,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
