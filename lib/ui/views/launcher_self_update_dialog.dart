import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../data/services/app_installer_service.dart';
import '../../data/services/launcher_self_update_service.dart';
import '../../domain/models/release_info.dart';

class LauncherSelfUpdateDialog extends StatefulWidget {
  final ReleaseInfo release;
  final LauncherSelfUpdateService? updateService;

  const LauncherSelfUpdateDialog({
    super.key,
    required this.release,
    this.updateService,
  });

  /// Validates and opens an external HTTPS URL without invoking a command shell (`cmd.exe`).
  static bool isValidExternalHttpsUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    // Reject control characters or shell metacharacters
    if (RegExp(r'[\r\n\t"&|<>^`]').hasMatch(url)) return false;
    return true;
  }

  static void openUrl(String url) {
    final sanitized = url.trim();
    if (!isValidExternalHttpsUrl(sanitized)) return;

    if (Platform.isWindows) {
      // Avoid cmd.exe (/c start) to prevent shell metacharacter injection
      Process.run('rundll32.exe', ['url.dll,FileProtocolHandler', sanitized]);
    } else if (Platform.isMacOS) {
      Process.run('open', [sanitized]);
    } else if (Platform.isLinux) {
      Process.run('xdg-open', [sanitized]);
    }
  }

  @override
  State<LauncherSelfUpdateDialog> createState() => _LauncherSelfUpdateDialogState();
}

class _LauncherSelfUpdateDialogState extends State<LauncherSelfUpdateDialog> {
  bool _isUpdating = false;
  double _progress = 0.0;
  int _bytesReceived = 0;
  int _totalBytes = 0;
  String _status = '';
  String? _errorMessage;
  DownloadCancelToken? _cancelToken;
  DateTime _lastProgressUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastProgressPercent = -1;

  LauncherSelfUpdateService get _service =>
      widget.updateService ?? LauncherSelfUpdateService();

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  void _cancelUpdate() {
    _cancelToken?.cancel();
  }

  Future<void> _startUpdate(ReleaseAsset asset) async {
    final cancelToken = DownloadCancelToken();
    _cancelToken = cancelToken;
    _lastProgressPercent = -1;
    _lastProgressUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);

    setState(() {
      _isUpdating = true;
      _progress = 0.0;
      _bytesReceived = 0;
      _totalBytes = asset.sizeBytes;
      _status = 'Connecting to release asset download...';
      _errorMessage = null;
    });

    try {
      final verifiedPath = await _service.downloadAndVerifyAsset(
        asset: asset,
        cancelToken: cancelToken,
        onStatusUpdate: (msg) {
          if (!mounted) return;
          setState(() {
            _status = msg;
          });
        },
        onProgress: (progress, received, total) {
          if (!mounted) return;
          final effectiveTotal = total > 0 ? total : asset.sizeBytes;
          final effectiveProgress = effectiveTotal > 0
              ? (received / effectiveTotal).clamp(0.0, 1.0)
              : progress;
          final percent = (effectiveProgress * 100).floor();
          final now = DateTime.now();
          final shouldNotify = percent != _lastProgressPercent ||
              now.difference(_lastProgressUiUpdate) >= const Duration(milliseconds: 100) ||
              received == effectiveTotal;
          if (!shouldNotify) return;

          _lastProgressPercent = percent;
          _lastProgressUiUpdate = now;
          setState(() {
            _bytesReceived = received;
            _totalBytes = effectiveTotal;
            _progress = effectiveProgress;
          });
        },
      );

      if (!mounted) return;

      final outcome = await _service.launchVerifiedUpdate(
        verifiedPath,
        onStatusUpdate: (msg) {
          if (!mounted) return;
          setState(() {
            _status = msg;
          });
        },
      );

      if (mounted) {
        setState(() {
          _status = outcome.statusMessage;
          _isUpdating = false;
        });
      }
    } on DownloadCancelledException {
      if (mounted) {
        setState(() {
          _status = '';
          _errorMessage = 'Update download cancelled.';
          _isUpdating = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Update error: $e';
          _isUpdating = false;
        });
      }
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferredAsset = widget.release.findLauncherAssetForCurrentPlatform();
    final installerAsset = widget.release.findInstallerForCurrentPlatform();
    final isInstaller = installerAsset != null;
    final activeAsset = installerAsset ?? preferredAsset;
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

    return Dialog(
      backgroundColor: AppTheme.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppTheme.primaryAccent),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      Icons.system_update,
                      size: 22,
                      color: AppTheme.warning,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Scout Launcher Update',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Current: ${SuiteConstants.currentVersion}  •  New: ${widget.release.tagName}',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'Consolas',
                            color: AppTheme.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_isUpdating)
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),

              Text(
                'WHAT\'S NEW IN ${widget.release.tagName} (${dateFormat.format(widget.release.publishedAt)})',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                  color: AppTheme.textPrimary.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),

              // Changelog container
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.inputFill,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      widget.release.body.trim().isNotEmpty
                          ? widget.release.body.trim()
                          : 'No release notes provided for this version.',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'Consolas',
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Error banner if any
              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.15),
                    border: Border.all(color: AppTheme.error),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 18, color: AppTheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(fontSize: 11, color: AppTheme.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Completion status banner when dialog remains open (e.g. macOS DMG)
              if (!_isUpdating && _errorMessage == null && _status.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.15),
                    border: Border.all(color: AppTheme.success),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline, size: 18, color: AppTheme.success),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _status,
                          style: TextStyle(fontSize: 11, color: AppTheme.success),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Progress bar during update
              if (_isUpdating) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.inputFill,
                    border: Border.all(color: AppTheme.primaryAccent.withValues(alpha: 0.5)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _status,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryAccent,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_totalBytes > 0)
                            Text(
                              '${(_progress * 100).toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'Consolas',
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryAccent,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _totalBytes > 0 ? _progress : null,
                        backgroundColor: AppTheme.surface,
                        color: AppTheme.primaryAccent,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      const SizedBox(height: 6),
                      if (_totalBytes > 0)
                        Text(
                          '${(_bytesReceived / (1024 * 1024)).toStringAsFixed(1)} MB of ${(_totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                          style: TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: 10,
                            color: AppTheme.textPrimary.withValues(alpha: 0.5),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              if (!_isUpdating && activeAsset != null) ...[
                Row(
                  children: [
                    Icon(
                      isInstaller ? Icons.verified : Icons.folder_zip,
                      size: 14,
                      color: isInstaller ? AppTheme.success : AppTheme.textPrimary.withValues(alpha: 0.6),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isInstaller
                            ? 'Installer Asset: ${activeAsset.name} (${(activeAsset.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)'
                            : 'Archive Asset: ${activeAsset.name} (${(activeAsset.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
                        style: TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 11,
                          color: isInstaller ? AppTheme.success : AppTheme.textPrimary.withValues(alpha: 0.6),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // Action buttons
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _isUpdating
                          ? _cancelUpdate
                          : () => Navigator.of(context).pop(),
                      child: Text(_isUpdating ? 'Cancel' : 'Later'),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_browser, size: 15),
                      label: const Text('View on GitHub'),
                      onPressed: () {
                        final encodedTag = Uri.encodeComponent(widget.release.tagName);
                        final url =
                            'https://github.com/${SuiteConstants.defaultGithubOwner}/${SuiteConstants.launcherRepoName}/releases/tag/$encodedTag';
                        LauncherSelfUpdateDialog.openUrl(url);
                      },
                    ),
                    if (activeAsset != null && activeAsset.downloadUrl.isNotEmpty) ...[
                      if (isInstaller && (Platform.isWindows || Platform.isLinux))
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.success,
                            foregroundColor: AppTheme.onFilled,
                          ),
                          icon: _isUpdating
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.onFilled),
                                )
                              : const Icon(Icons.system_update_alt, size: 16),
                          label: Text(_isUpdating ? 'Updating...' : 'Install & Update'),
                          onPressed: _isUpdating ? null : () => _startUpdate(activeAsset),
                        )
                      else if (isInstaller)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primaryAccent,
                            foregroundColor: AppTheme.onFilled,
                          ),
                          icon: _isUpdating
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.onFilled),
                                )
                              : const Icon(Icons.download_for_offline, size: 16),
                          label: Text(_isUpdating ? 'Downloading...' : 'Update & Open'),
                          onPressed: _isUpdating ? null : () => _startUpdate(activeAsset),
                        )
                      else
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.warning,
                            foregroundColor: AppTheme.onFilled,
                          ),
                          icon: const Icon(Icons.download, size: 15),
                          label: Text('Download ${widget.release.tagName}'),
                          onPressed: () {
                            LauncherSelfUpdateDialog.openUrl(activeAsset.downloadUrl);
                          },
                        ),
                    ],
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
