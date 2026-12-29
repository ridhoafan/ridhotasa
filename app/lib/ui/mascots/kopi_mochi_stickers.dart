import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'kopi_mochi_painters.dart';

/// Wire format for sending local Kopi & Mochi stickers over standard text messages
/// without requiring backend schema changes: `[STICKER:<id>]`.
const String kStickerPrefix = '[STICKER:';

String encodeStickerBody(String stickerId) => '$kStickerPrefix$stickerId]';

String? parseStickerId(String body) {
  final trimmed = body.trim();
  if (trimmed.startsWith(kStickerPrefix) && trimmed.endsWith(']')) {
    final id = trimmed.substring(kStickerPrefix.length, trimmed.length - 1);
    if (kKopiMochiStickers.any((s) => s.id == id)) return id;
  }
  return null;
}

@immutable
class KopiMochiStickerSpec {
  const KopiMochiStickerSpec({
    required this.id,
    required this.label,
    required this.character,
    required this.mood,
    this.isPair = false,
    this.sleeping = false,
    this.accentBadge,
  });

  final String id;
  final String label;
  final MascotCharacter character;
  final MascotMood mood;
  final bool isPair;
  final bool sleeping;
  final String? accentBadge;
}

/// 12 original handcrafted Kopi & Mochi stickers for chat & photo editor overlays.
const List<KopiMochiStickerSpec> kKopiMochiStickers = <KopiMochiStickerSpec>[
  KopiMochiStickerSpec(
    id: 'hug',
    label: 'Peluk dulu',
    character: MascotCharacter.kopi,
    mood: MascotMood.kangen,
    isPair: true,
  ),
  KopiMochiStickerSpec(
    id: 'miss_you',
    label: 'Kangen banget',
    character: MascotCharacter.mochi,
    mood: MascotMood.kangen,
    accentBadge: 'heart',
  ),
  KopiMochiStickerSpec(
    id: 'good_night',
    label: 'Met bobo',
    character: MascotCharacter.kopi,
    mood: MascotMood.sleep,
    isPair: true,
    sleeping: true,
  ),
  KopiMochiStickerSpec(
    id: 'eat_well',
    label: 'Jangan lupa makan',
    character: MascotCharacter.mochi,
    mood: MascotMood.online,
    accentBadge: 'star',
  ),
  KopiMochiStickerSpec(
    id: 'nobar',
    label: 'Yuk nobar!',
    character: MascotCharacter.kopi,
    mood: MascotMood.nobar,
  ),
  KopiMochiStickerSpec(
    id: 'proud',
    label: 'Bangga sama kamu',
    character: MascotCharacter.mochi,
    mood: MascotMood.gift,
    accentBadge: 'star',
  ),
  KopiMochiStickerSpec(
    id: 'sorry',
    label: 'Maafin aku ya',
    character: MascotCharacter.kopi,
    mood: MascotMood.reconnecting,
  ),
  KopiMochiStickerSpec(
    id: 'coffee',
    label: 'Ngopi yuk',
    character: MascotCharacter.kopi,
    mood: MascotMood.busy,
  ),
  KopiMochiStickerSpec(
    id: 'pout',
    label: 'Ngambek nih',
    character: MascotCharacter.mochi,
    mood: MascotMood.offline,
    accentBadge: 'cloud',
  ),
  KopiMochiStickerSpec(
    id: 'cheer',
    label: 'Semangat!',
    character: MascotCharacter.kopi,
    mood: MascotMood.kangen,
    accentBadge: 'star',
  ),
  KopiMochiStickerSpec(
    id: 'love_note',
    label: 'Sayang kamu',
    character: MascotCharacter.mochi,
    mood: MascotMood.locket,
    accentBadge: 'heart',
  ),
  KopiMochiStickerSpec(
    id: 'wave',
    label: 'Halo sayang',
    character: MascotCharacter.kopi,
    mood: MascotMood.online,
    isPair: true,
  ),
];

KopiMochiStickerSpec? stickerById(String id) {
  for (final s in kKopiMochiStickers) {
    if (s.id == id) return s;
  }
  return null;
}

/// Renders one handcrafted Kopi & Mochi sticker (100% vector, theme-reactive,
/// wrapped in [RepaintBoundary]).
class KopiMochiStickerWidget extends StatelessWidget {
  const KopiMochiStickerWidget({
    super.key,
    required this.spec,
    this.size = 112,
    this.showCaption = true,
  });

  final KopiMochiStickerSpec spec;
  final double size;
  final bool showCaption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return RepaintBoundary(
      child: Container(
        width: size,
        padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: s.xs),
        decoration: BoxDecoration(
          color: c.bgSurface,
          borderRadius: s.radiusLg,
          border: Border.all(color: c.borderHairline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size * 0.82,
              height: size * 0.62,
              child: CustomPaint(
                painter: spec.isPair
                    ? PairMascotPainter(
                        colors: c,
                        sleeping: spec.sleeping,
                      )
                    : _StickerSoloPainter(
                        spec: spec,
                        colors: c,
                      ),
              ),
            ),
            if (showCaption) ...[
              SizedBox(height: s.xxs),
              Text(
                spec.label,
                style: t.labelSm.copyWith(
                  color: c.textPrimary,
                  fontSize: size < 96 ? 10.5 : 11.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StickerSoloPainter extends CustomPainter {
  const _StickerSoloPainter({
    required this.spec,
    required this.colors,
  });

  final KopiMochiStickerSpec spec;
  final AppColorsExtension colors;

  @override
  void paint(Canvas canvas, Size size) {
    SingleMascotPainter(
      character: spec.character,
      mood: spec.mood,
      colors: colors,
    ).paint(canvas, size);

    final r = math.min(size.width, size.height) * 0.14;
    final badgeCenter = Offset(size.width * 0.82, size.height * 0.22);
    if (spec.accentBadge == 'heart') {
      final path = Path()
        ..moveTo(badgeCenter.dx, badgeCenter.dy + r * 0.65)
        ..cubicTo(
          badgeCenter.dx - r * 1.1,
          badgeCenter.dy,
          badgeCenter.dx - r * 0.8,
          badgeCenter.dy - r * 0.8,
          badgeCenter.dx,
          badgeCenter.dy - r * 0.15,
        )
        ..cubicTo(
          badgeCenter.dx + r * 0.8,
          badgeCenter.dy - r * 0.8,
          badgeCenter.dx + r * 1.1,
          badgeCenter.dy,
          badgeCenter.dx,
          badgeCenter.dy + r * 0.65,
        );
      canvas.drawPath(path, Paint()..color = colors.accentPartner);
    } else if (spec.accentBadge == 'star') {
      final path = Path()
        ..moveTo(badgeCenter.dx, badgeCenter.dy - r)
        ..quadraticBezierTo(
          badgeCenter.dx,
          badgeCenter.dy,
          badgeCenter.dx + r,
          badgeCenter.dy,
        )
        ..quadraticBezierTo(
          badgeCenter.dx,
          badgeCenter.dy,
          badgeCenter.dx,
          badgeCenter.dy + r,
        )
        ..quadraticBezierTo(
          badgeCenter.dx,
          badgeCenter.dy,
          badgeCenter.dx - r,
          badgeCenter.dy,
        )
        ..quadraticBezierTo(
          badgeCenter.dx,
          badgeCenter.dy,
          badgeCenter.dx,
          badgeCenter.dy - r,
        )
        ..close();
      canvas.drawPath(path, Paint()..color = colors.mascotStar);
    } else if (spec.accentBadge == 'cloud') {
      final paint = Paint()..color = colors.textMuted.withValues(alpha: 0.7);
      canvas.drawCircle(badgeCenter, r * 0.6, paint);
      canvas.drawCircle(
        Offset(badgeCenter.dx - r * 0.45, badgeCenter.dy + r * 0.15),
        r * 0.45,
        paint,
      );
      canvas.drawCircle(
        Offset(badgeCenter.dx + r * 0.45, badgeCenter.dy + r * 0.15),
        r * 0.42,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StickerSoloPainter oldDelegate) {
    return oldDelegate.spec != spec || oldDelegate.colors != colors;
  }
}

/// Thumb-friendly 12-sticker tray for Chat composer.
class KopiMochiStickerTray extends StatelessWidget {
  const KopiMochiStickerTray({
    super.key,
    required this.onSelectSticker,
  });

  final ValueChanged<KopiMochiStickerSpec> onSelectSticker;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      height: 248,
      decoration: BoxDecoration(
        color: c.bgRail,
        border: Border(top: BorderSide(color: c.borderHairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(s.md, s.xs, s.md, s.xxs),
            child: Text('Stiker Kopi & Mochi', style: t.labelSm),
          ),
          Expanded(
            child: GridView.builder(
              padding: EdgeInsets.all(s.sm),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 108,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.96,
              ),
              itemCount: kKopiMochiStickers.length,
              itemBuilder: (context, index) {
                final spec = kKopiMochiStickers[index];
                return Semantics(
                  button: true,
                  label: 'Kirim stiker ${spec.label}',
                  child: InkWell(
                    borderRadius: s.radiusLg,
                    onTap: () => onSelectSticker(spec),
                    child: KopiMochiStickerWidget(spec: spec, size: 92),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
