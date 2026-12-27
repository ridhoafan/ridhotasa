import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../platform/app_updater.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

String formatBytesCompact(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
  final kb = bytes / 1024;
  return '${kb.toStringAsFixed(0)} KB';
}

/// Soft warm amber update pill shown when a newer Android `.apk` or Windows
/// `.exe`/`.zip` release is published on the Go server (or GitHub Releases).
class InAppUpdateBanner extends StatelessWidget {
  const InAppUpdateBanner({
    super.key,
    required this.progressListenable,
    required this.onOpenSheet,
  });

  final ValueListenable<UpdateProgress> progressListenable;
  final VoidCallback onOpenSheet;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UpdateProgress>(
      valueListenable: progressListenable,
      builder: (context, progress, _) {
        final release = progress.release;
        final visible = release != null &&
            release.updateAvailable &&
            (progress.stage == UpdateStage.available ||
                progress.stage == UpdateStage.downloading ||
                progress.stage == UpdateStage.verifying ||
                progress.stage == UpdateStage.needsInstallPermission ||
                progress.stage == UpdateStage.installing);
        if (!visible) return const SizedBox.shrink();

        final c = context.colors;
        final s = context.space;
        final t = context.text;
        final sizeStr = formatBytesCompact(release.sizeBytes);

        return Padding(
          padding: EdgeInsets.fromLTRB(s.md, s.xs, s.md, s.xs),
          child: Material(
            color: c.accentSoft,
            shape: RoundedRectangleBorder(
              borderRadius: s.radiusMd,
              side: BorderSide(color: c.accentPrimary.withValues(alpha: 0.4)),
            ),
            child: InkWell(
              onTap: onOpenSheet,
              borderRadius: s.radiusMd,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
                child: Row(
                  children: [
                    const CuteGiftMascot(size: 36),
                    SizedBox(width: s.sm),
                    Expanded(
                      child: Text(
                        progress.stage == UpdateStage.downloading
                            ? AppCopy.updateDownloading(progress.percent)
                            : AppCopy.updateBannerText(
                                release.version,
                                sizeStr.isEmpty ? 'Baru' : sizeStr,
                              ),
                        style: t.labelSm.copyWith(color: c.textPrimary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(width: s.xs),
                    FilledButton(
                      onPressed: onOpenSheet,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.sm,
                          vertical: s.xs,
                        ),
                      ),
                      child: const Text('Lihat'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Calm bottom sheet / modal for reviewing release notes & installing update.
class InAppUpdateSheet extends StatelessWidget {
  const InAppUpdateSheet({
    super.key,
    required this.progressListenable,
    required this.onStartUpdate,
    required this.onOpenInstallSettings,
  });

  final ValueListenable<UpdateProgress> progressListenable;
  final VoidCallback onStartUpdate;
  final VoidCallback onOpenInstallSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(s.lg),
        child: ValueListenableBuilder<UpdateProgress>(
          valueListenable: progressListenable,
          builder: (context, progress, _) {
            final release = progress.release;
            final isMandatory = release?.mandatory ?? false;
            final busy = progress.stage == UpdateStage.downloading ||
                progress.stage == UpdateStage.verifying ||
                progress.stage == UpdateStage.installing;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const CuteGiftMascot(size: 56),
                    SizedBox(width: s.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isMandatory
                                ? AppCopy.updateTitleMandatory
                                : AppCopy.updateTitleOptional,
                            style: t.titleMd,
                          ),
                          if (release != null)
                            Text(
                              'v${release.version} \u00B7 ${formatBytesCompact(release.sizeBytes)}',
                              style: t.monoSm,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: s.md),
                if (release != null && release.releaseNotes.isNotEmpty)
                  Container(
                    padding: EdgeInsets.all(s.sm),
                    decoration: BoxDecoration(
                      color: c.bgCanvas,
                      borderRadius: s.radiusMd,
                      border: Border.all(color: c.borderHairline),
                    ),
                    child: Text(release.releaseNotes, style: t.bodySm),
                  ),
                SizedBox(height: s.md),
                if (progress.stage == UpdateStage.downloading) ...[
                  LinearProgressIndicator(
                    value: progress.totalBytes > 0 ? progress.fraction : null,
                    backgroundColor: c.borderHairline,
                    color: c.accentPrimary,
                    minHeight: 8,
                    borderRadius: s.radiusPill,
                  ),
                  SizedBox(height: s.xs),
                  Text(
                    AppCopy.updateDownloading(progress.percent),
                    style: t.monoSm,
                    textAlign: TextAlign.center,
                  ),
                ] else if (progress.stage == UpdateStage.verifying) ...[
                  LinearProgressIndicator(
                    backgroundColor: c.borderHairline,
                    color: c.accentPrimary,
                    minHeight: 8,
                    borderRadius: s.radiusPill,
                  ),
                  SizedBox(height: s.xs),
                  Text(
                    AppCopy.updateVerifying,
                    style: t.bodySm,
                    textAlign: TextAlign.center,
                  ),
                ] else if (progress.stage == UpdateStage.installing) ...[
                  Text(
                    defaultTargetPlatform == TargetPlatform.windows
                        ? AppCopy.updateWindowsHandoff
                        : 'Membuka pemasang pembaruan...',
                    style: t.bodySm,
                    textAlign: TextAlign.center,
                  ),
                ] else if (progress.stage ==
                    UpdateStage.needsInstallPermission) ...[
                  Container(
                    padding: EdgeInsets.all(s.sm),
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: s.radiusMd,
                    ),
                    child: Text(
                      AppCopy.updateAndroidPerm,
                      style: t.bodySm.copyWith(color: c.textPrimary),
                    ),
                  ),
                  SizedBox(height: s.sm),
                  FilledButton(
                    onPressed: onOpenInstallSettings,
                    child: const Text('Buka Pengaturan'),
                  ),
                ] else ...[
                  if (progress.stage == UpdateStage.error) ...[
                    Text(
                      progress.errorMessage ?? AppCopy.updateFailed,
                      style: t.bodySm.copyWith(color: c.statusDanger),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: s.sm),
                  ],
                  FilledButton(
                    onPressed: busy ? null : onStartUpdate,
                    child: Text(
                      progress.stage == UpdateStage.error
                          ? 'Coba Lagi'
                          : AppCopy.updateNowCta,
                    ),
                  ),
                  if (!isMandatory) ...[
                    SizedBox(height: s.xs),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text(AppCopy.updateLaterCta),
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
