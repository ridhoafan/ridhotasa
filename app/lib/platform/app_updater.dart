import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'native_channel.dart';

@immutable
class ReleaseInfo {
  const ReleaseInfo({
    required this.updateAvailable,
    required this.platform,
    this.id = '',
    this.version = '',
    this.versionCode = 0,
    this.mandatory = false,
    this.releaseNotes = '',
    this.fileName = '',
    this.sizeBytes = 0,
    this.sha256 = '',
    this.downloadUrl = '',
    this.publishedAt = 0,
  });

  factory ReleaseInfo.fromJson(Map<String, dynamic> json) {
    return ReleaseInfo(
      updateAvailable: json['update_available'] as bool? ?? false,
      id: json['id'] as String? ?? '',
      platform: json['platform'] as String? ?? '',
      version: json['version'] as String? ?? '',
      versionCode: (json['version_code'] as num?)?.toInt() ?? 0,
      mandatory: json['mandatory'] as bool? ?? false,
      releaseNotes: json['release_notes'] as String? ?? '',
      fileName: json['file_name'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      sha256: json['sha256'] as String? ?? '',
      downloadUrl: json['download_url'] as String? ?? '',
      publishedAt: (json['published_at'] as num?)?.toInt() ?? 0,
    );
  }

  final bool updateAvailable;
  final String id;
  final String platform;
  final String version;
  final int versionCode;
  final bool mandatory;
  final String releaseNotes;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final String downloadUrl;
  final int publishedAt;
}

enum UpdateStage {
  idle,
  checking,
  available,
  upToDate,
  downloading,
  verifying,
  needsInstallPermission,
  installing,
  error,
}

@immutable
class UpdateProgress {
  const UpdateProgress({
    required this.stage,
    this.release,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  static const UpdateProgress initial = UpdateProgress(stage: UpdateStage.idle);

  final UpdateStage stage;
  final ReleaseInfo? release;
  final int downloadedBytes;
  final int totalBytes;
  final String? errorMessage;

  double get fraction {
    if (totalBytes <= 0) return 0;
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get percent => (fraction * 100).round();
}

/// Cross-platform In-App Auto-Updater for BOTH Android (`.apk`) and Windows (`.zip` / `.exe`).
///
/// Aligns with `GET /api/releases/latest?platform=android|windows&current_code=<build>`.
class AppUpdater {
  final ValueNotifier<UpdateProgress> _progress = ValueNotifier<UpdateProgress>(UpdateProgress.initial);
  String? _pendingAndroidApkPath;

  ValueListenable<UpdateProgress> get progress => _progress;

  static String get currentPlatformKey {
    if (kIsWeb) return 'web';
    if (defaultTargetPlatform == TargetPlatform.android) return 'android';
    if (defaultTargetPlatform == TargetPlatform.windows) return 'windows';
    return defaultTargetPlatform.name;
  }

  Future<int> getCurrentVersionCode() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return int.tryParse(info.buildNumber) ?? 1;
    } catch (_) {
      return 1;
    }
  }

  Future<String> getCurrentVersionLabel() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return '1.0.0+1';
    }
  }

  /// Queries `GET /api/releases/latest?platform=...&current_code=...`.
  Future<ReleaseInfo?> checkForUpdate({
    required String baseUrl,
    String? accessToken,
    int? currentCodeOverride,
    http.Client? httpClient,
  }) async {
    final platform = currentPlatformKey;
    if (platform != 'android' && platform != 'windows') return null;

    _progress.value = const UpdateProgress(stage: UpdateStage.checking);
    final currentCode = currentCodeOverride ?? await getCurrentVersionCode();
    final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$cleanBase/api/releases/latest?platform=$platform&current_code=$currentCode',
    );

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final headers = <String, String>{'Accept': 'application/json'};
      if (accessToken != null && accessToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $accessToken';
      }
      final resp = await client.get(uri, headers: headers).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        _progress.value = UpdateProgress(
          stage: UpdateStage.error,
          errorMessage: 'Gagal memeriksa pembaruan (${resp.statusCode}).',
        );
        return null;
      }
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final release = ReleaseInfo.fromJson(decoded);
      if (release.updateAvailable && release.versionCode > currentCode) {
        _progress.value = UpdateProgress(stage: UpdateStage.available, release: release);
        return release;
      }
      _progress.value = UpdateProgress(stage: UpdateStage.upToDate, release: release);
      return release;
    } catch (e) {
      _progress.value = const UpdateProgress(
        stage: UpdateStage.error,
        errorMessage: 'Tidak bisa memeriksa pembaruan sekarang.',
      );
      debugPrint('[AppUpdater] checkForUpdate error: $e');
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Streams download, verifies SHA-256, and hands off to Android FileProvider or
  /// detached Windows updater script.
  Future<bool> downloadAndInstall({
    required ReleaseInfo release,
    required String baseUrl,
    String? accessToken,
    http.Client? httpClient,
    Future<void> Function()? onBeforeWindowsExit,
  }) async {
    final downloadUri = _resolveDownloadUri(baseUrl, release.downloadUrl);
    final tempRoot = await getTemporaryDirectory();
    final updatesDir = Directory('${tempRoot.path}${Platform.pathSeparator}updates');
    if (!updatesDir.existsSync()) {
      updatesDir.createSync(recursive: true);
    }

    final safeName = release.fileName.isNotEmpty
        ? release.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        : (release.platform == 'android' ? 'ridhotasa-update.apk' : 'ridhotasa-update.zip');
    final targetFile = File('${updatesDir.path}${Platform.pathSeparator}$safeName');

    _progress.value = UpdateProgress(
      stage: UpdateStage.downloading,
      release: release,
      downloadedBytes: 0,
      totalBytes: release.sizeBytes,
    );

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    IOSink? sink;
    try {
      final request = http.Request('GET', downloadUri);
      if (accessToken != null && accessToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $accessToken';
      }
      final streamed = await client.send(request);
      if (streamed.statusCode != 200 && streamed.statusCode != 206) {
        throw HttpException('Download failed with HTTP ${streamed.statusCode}');
      }

      final total = streamed.contentLength ?? release.sizeBytes;
      sink = targetFile.openWrite();
      var received = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        _progress.value = UpdateProgress(
          stage: UpdateStage.downloading,
          release: release,
          downloadedBytes: received,
          totalBytes: total,
        );
      }
      await sink.flush();
      await sink.close();
      sink = null;

      // Verify SHA-256 before handing off to OS installer.
      _progress.value = UpdateProgress(
        stage: UpdateStage.verifying,
        release: release,
        downloadedBytes: received,
        totalBytes: total,
      );
      if (release.sha256.isNotEmpty) {
        final actualHash = await computeFileSha256(targetFile);
        if (actualHash.toLowerCase() != release.sha256.toLowerCase()) {
          if (targetFile.existsSync()) targetFile.deleteSync();
          _progress.value = UpdateProgress(
            stage: UpdateStage.error,
            release: release,
            errorMessage: 'File pembaruan tidak cocok. Coba unduh ulang ya.',
          );
          return false;
        }
      }

      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _installAndroidApk(targetFile, release);
      } else if (defaultTargetPlatform == TargetPlatform.windows) {
        return await _installWindowsPayload(
          targetFile,
          release,
          onBeforeWindowsExit: onBeforeWindowsExit,
        );
      }
      return false;
    } catch (e) {
      await sink?.close();
      if (targetFile.existsSync()) {
        try {
          targetFile.deleteSync();
        } catch (_) {}
      }
      _progress.value = UpdateProgress(
        stage: UpdateStage.error,
        release: release,
        errorMessage: 'Unduhannya sempat terputus. Coba ulang lagi ya.',
      );
      debugPrint('[AppUpdater] downloadAndInstall error: $e');
      return false;
    } finally {
      if (ownsClient) client.close();
    }
  }

  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<bool> _installAndroidApk(File apkFile, ReleaseInfo release) async {
    final canInstall =
        await NativeChannel.invoke<bool>('canRequestPackageInstalls', null, false) ?? false;
    if (!canInstall) {
      _pendingAndroidApkPath = apkFile.path;
      _progress.value = UpdateProgress(
        stage: UpdateStage.needsInstallPermission,
        release: release,
      );
      return false;
    }
    return _triggerAndroidInstallIntent(apkFile.path, release);
  }

  Future<void> openAndroidInstallPermissionSettings() async {
    await NativeChannel.invoke<void>('openUnknownAppSourcesSettings');
  }

  /// Call on `AppLifecycleState.resumed` after guiding the user to allow
  /// "Install unknown apps" for ridhotasa.
  Future<bool> resumePendingAndroidInstall() async {
    final apkPath = _pendingAndroidApkPath;
    final release = _progress.value.release;
    if (apkPath == null || release == null || !File(apkPath).existsSync()) {
      return false;
    }
    final canInstall =
        await NativeChannel.invoke<bool>('canRequestPackageInstalls', null, false) ?? false;
    if (!canInstall) return false;
    _pendingAndroidApkPath = null;
    return _triggerAndroidInstallIntent(apkPath, release);
  }

  Future<bool> _triggerAndroidInstallIntent(String apkPath, ReleaseInfo release) async {
    _progress.value = UpdateProgress(stage: UpdateStage.installing, release: release);
    final launched = await NativeChannel.invoke<bool>('installApkFromCache', {
      'apk_path': apkPath,
    }, false);
    if (launched != true) {
      _progress.value = UpdateProgress(
        stage: UpdateStage.error,
        release: release,
        errorMessage: 'Gagal membuka pemasang pembaruan.',
      );
      return false;
    }
    return true;
  }

  Future<bool> _installWindowsPayload(
    File payloadFile,
    ReleaseInfo release, {
    Future<void> Function()? onBeforeWindowsExit,
  }) async {
    _progress.value = UpdateProgress(stage: UpdateStage.installing, release: release);
    final currentExe = File(Platform.resolvedExecutable);
    final installDir = currentExe.parent.path;
    final exeName = currentExe.uri.pathSegments.last;

    if (payloadFile.path.toLowerCase().endsWith('.exe')) {
      // Silent installer handoff (Inno Setup / NSIS compatible).
      await Process.start(
        payloadFile.path,
        const ['/VERYSILENT', '/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      await onBeforeWindowsExit?.call();
      exit(0);
    }

    // Default portable `.zip` atomic swap + rollback PowerShell helper.
    final tempRoot = await getTemporaryDirectory();
    final helperDir = Directory('${tempRoot.path}${Platform.pathSeparator}ridhotasa_win_update');
    if (!helperDir.existsSync()) helperDir.createSync(recursive: true);

    final scriptFile = File('${helperDir.path}${Platform.pathSeparator}apply_update.ps1');
    await scriptFile.writeAsString(_windowsUpdaterScript, flush: true);

    await Process.start(
      'powershell.exe',
      <String>[
        '-NoProfile',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptFile.path,
        '-OldPid',
        '$pid',
        '-ZipPath',
        payloadFile.path,
        '-InstallDir',
        installDir,
        '-ExeName',
        exeName,
      ],
      mode: ProcessStartMode.detached,
    );

    await onBeforeWindowsExit?.call();
    exit(0);
  }

  /// Removes stale downloaded installers from previous successful updates.
  Future<void> cleanupStaleUpdates() async {
    try {
      final tempRoot = await getTemporaryDirectory();
      final updatesDir = Directory('${tempRoot.path}${Platform.pathSeparator}updates');
      if (updatesDir.existsSync()) {
        await updatesDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  static Uri _resolveDownloadUri(String baseUrl, String downloadUrl) {
    if (downloadUrl.startsWith('http://') || downloadUrl.startsWith('https://')) {
      return Uri.parse(downloadUrl);
    }
    final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final cleanPath = downloadUrl.startsWith('/') ? downloadUrl : '/$downloadUrl';
    return Uri.parse('$cleanBase$cleanPath');
  }

  void dispose() {
    _progress.dispose();
  }

  static const String _windowsUpdaterScript = r'''
param(
  [Parameter(Mandatory=$true)][int]$OldPid,
  [Parameter(Mandatory=$true)][string]$ZipPath,
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$ExeName
)

$ErrorActionPreference = "Stop"

try {
  $proc = Get-Process -Id $OldPid -ErrorAction SilentlyContinue
  if ($proc) {
    Wait-Process -Id $OldPid -Timeout 15 -ErrorAction SilentlyContinue
  }
  Start-Sleep -Milliseconds 500
} catch {}

$staging = Join-Path $env:TEMP ("ridhotasa_stage_" + [guid]::NewGuid().ToString("N"))
$backup  = Join-Path $env:TEMP ("ridhotasa_backup_" + [guid]::NewGuid().ToString("N"))

try {
  New-Item -ItemType Directory -Path $staging -Force | Out-Null
  Expand-Archive -Path $ZipPath -DestinationPath $staging -Force

  # If archive wraps files inside a single top-level directory, unwrap it.
  $entries = Get-ChildItem -Path $staging
  $sourceDir = $staging
  if ($entries.Count -eq 1 -and $entries[0].PSIsContainer) {
    $sourceDir = $entries[0].FullName
  }

  New-Item -ItemType Directory -Path $backup -Force | Out-Null
  Copy-Item -Path (Join-Path $InstallDir "*") -Destination $backup -Recurse -Force -ErrorAction SilentlyContinue

  Copy-Item -Path (Join-Path $sourceDir "*") -Destination $InstallDir -Recurse -Force
  Start-Process -FilePath (Join-Path $InstallDir $ExeName) -WorkingDirectory $InstallDir
} catch {
  try {
    if (Test-Path $backup) {
      Copy-Item -Path (Join-Path $backup "*") -Destination $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Start-Process -FilePath (Join-Path $InstallDir $ExeName) -WorkingDirectory $InstallDir
  } catch {}
} finally {
  Remove-Item -Path $staging -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -Path $backup -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -Path $ZipPath -Force -ErrorAction SilentlyContinue
}
''';
}
