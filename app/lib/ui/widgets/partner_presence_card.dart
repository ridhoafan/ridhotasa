import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// Warm partner presence card for Windows Desktop rail & Mobile Ruang header.
/// Flattened per anti-slop R-14 (zero nested boxes): uses typography & spacing
/// instead of a bordered box inside a bordered box.
class PartnerPresenceCard extends StatelessWidget {
  const PartnerPresenceCard({
    super.key,
    required this.partner,
    required this.inVoiceRoom,
    this.dayCount = 0,
    this.pinnedNote = '',
    this.resolveMediaUrl,
    this.mediaHeaders = const <String, String>{},
    this.audioLevelListenable,
    required this.onSendKangen,
    this.onTapCard,
  });

  final UserProfile partner;
  final bool inVoiceRoom;
  final int dayCount;
  final String pinnedNote;
  final String Function(String url)? resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final ValueListenable<double>? audioLevelListenable;
  final ValueChanged<String> onSendKangen;
  final VoidCallback? onTapCard;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    final statusSummary = partner.statusText.isNotEmpty
        ? partner.statusText
        : AppCopy.statusLabel(partner.statusPreset);

    return Material(
      color: c.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: s.radiusMd,
        side: BorderSide(color: c.borderHairline),
      ),
      child: InkWell(
        onTap: onTapCard,
        borderRadius: s.radiusMd,
        child: Padding(
          padding: EdgeInsets.all(s.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _PartnerAvatar(
                    partner: partner,
                    size: 42,
                    resolveMediaUrl: resolveMediaUrl,
                    mediaHeaders: mediaHeaders,
                    audioLevelListenable: audioLevelListenable,
                  ),
                  SizedBox(width: s.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          partner.displayName,
                          style: t.titleSm,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: s.xxs / 2),
                        Text(
                          inVoiceRoom
                              ? 'Di Ruang Berdua, yuk nyusul'
                              : statusSummary,
                          style: t.bodySm.copyWith(
                            color: inVoiceRoom
                                ? c.statusOnline
                                : c.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: s.xs),
                  _KangenButton(onSendKangen: onSendKangen),
                ],
              ),
              if (dayCount > 0 || pinnedNote.isNotEmpty) ...[
                SizedBox(height: s.xs),
                if (dayCount > 0)
                  Text(
                    'Hari ke-$dayCount bersama',
                    style: t.overline.copyWith(
                      color: c.accentPrimary,
                      letterSpacing: 0.3,
                    ),
                  ),
                if (pinnedNote.isNotEmpty) ...[
                  if (dayCount > 0) SizedBox(height: s.xxs),
                  Text(
                    '\u201C$pinnedNote\u201D',
                    style: t.bodySm.copyWith(
                      fontStyle: FontStyle.italic,
                      color: c.textSecondary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact pill for Android Portrait Top Bar.
class PartnerTopPill extends StatelessWidget {
  const PartnerTopPill({
    super.key,
    required this.partner,
    required this.inVoiceRoom,
    this.resolveMediaUrl,
    this.mediaHeaders = const <String, String>{},
    required this.onSendKangen,
    required this.onTapPartner,
  });

  final UserProfile partner;
  final bool inVoiceRoom;
  final String Function(String url)? resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final ValueChanged<String> onSendKangen;
  final VoidCallback onTapPartner;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTapPartner,
            borderRadius: s.radiusMd,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.minTouchTarget),
              child: Row(
                children: [
                  _PartnerAvatar(
                    partner: partner,
                    size: 38,
                    resolveMediaUrl: resolveMediaUrl,
                    mediaHeaders: mediaHeaders,
                  ),
                  SizedBox(width: s.sm),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          partner.displayName,
                          style: t.titleSm,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          inVoiceRoom
                              ? 'Di Ruang Berdua'
                              : (partner.statusText.isNotEmpty
                                  ? partner.statusText
                                  : AppCopy.statusLabel(partner.statusPreset)),
                          style: t.bodySm.copyWith(
                            fontSize: 12,
                            color: inVoiceRoom
                                ? c.statusOnline
                                : c.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _KangenButton(onSendKangen: onSendKangen),
      ],
    );
  }
}

class _PartnerAvatar extends StatelessWidget {
  const _PartnerAvatar({
    required this.partner,
    required this.size,
    this.resolveMediaUrl,
    this.mediaHeaders = const <String, String>{},
    this.audioLevelListenable,
  });

  final UserProfile partner;
  final double size;
  final String Function(String url)? resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final ValueListenable<double>? audioLevelListenable;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = partner.avatarUrl;
    if (avatarUrl != null && avatarUrl.isNotEmpty && resolveMediaUrl != null) {
      final c = context.colors;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: Image.network(
              resolveMediaUrl!(avatarUrl),
              headers: mediaHeaders,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => MascotAvatarBadge(
                character: mascotForUserSlot(partner.id),
                mood: mascotMoodFromPreset(partner.statusPreset),
                isOnline: partner.isOnline,
                size: size,
                audioLevelListenable: audioLevelListenable,
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: partner.isOnline ? c.statusOnline : c.textMuted,
                shape: BoxShape.circle,
                border: Border.all(color: c.bgRail, width: 2),
              ),
            ),
          ),
        ],
      );
    }
    return MascotAvatarBadge(
      character: mascotForUserSlot(partner.id),
      mood: mascotMoodFromPreset(partner.statusPreset),
      isOnline: partner.isOnline,
      size: size,
      audioLevelListenable: audioLevelListenable,
    );
  }
}

class _KangenButton extends StatelessWidget {
  const _KangenButton({required this.onSendKangen});

  final ValueChanged<String> onSendKangen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;

    return Semantics(
      button: true,
      label: 'Kirim sapaan kangen',
      hint: 'Ketuk untuk kirim kangen, tahan untuk pilih pesan',
      child: Tooltip(
        message: 'Kangen (tahan untuk pilihan pesan)',
        child: Material(
          color: c.accentPartnerSoft,
          shape: RoundedRectangleBorder(
            borderRadius: s.radiusPill,
            side: BorderSide(color: c.accentPartner.withValues(alpha: 0.35)),
          ),
          child: InkWell(
            borderRadius: s.radiusPill,
            onTap: () {
              HapticFeedback.mediumImpact();
              onSendKangen(AppCopy.defaultKangen);
            },
            onLongPress: () => _showPresetPicker(context),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: s.minTouchTarget,
                minHeight: s.minTouchTarget,
              ),
              child: Icon(
                Icons.favorite_rounded,
                color: c.accentPartner,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showPresetPicker(BuildContext context) async {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.all(s.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kirim sapaan kangen', style: t.titleMd),
                SizedBox(height: s.sm),
                ...AppCopy.kangenPresets.map(
                  (msg) => ListTile(
                    contentPadding: EdgeInsets.symmetric(horizontal: s.xs),
                    shape: RoundedRectangleBorder(borderRadius: s.radiusMd),
                    leading: Icon(
                      Icons.favorite_border_rounded,
                      color: c.accentPartner,
                    ),
                    title: Text(msg, style: t.bodyMd),
                    onTap: () => Navigator.of(ctx).pop(msg),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) {
      HapticFeedback.mediumImpact();
      onSendKangen(picked);
    }
  }
}
