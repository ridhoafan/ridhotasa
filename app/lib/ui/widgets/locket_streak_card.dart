import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../mascots/mascot_widgets.dart';

/// Interactive "Api Hangat Kopi & Mochi" daily Locket Streak card (v1.4.0).
///
/// Features 4 evolutionary visual tiers (`warm` 1-6d, `gold` 7-29d, `sakura` 30-99d,
/// `aurora` 100+d), tap-to-pet Kopi & Mochi haptic/heart burst, 7-day calendar strip,
/// monthly "Selimut Penjaga Streak" freeze counter, and 1-tap "Colek Pasangan" CTA
/// when 1/2 has sent today.
class LocketStreakCard extends StatefulWidget {
  const LocketStreakCard({
    super.key,
    required this.streak,
    required this.selfUserId,
    required this.partnerName,
    required this.onSnapLocket,
    required this.onNudgePartner,
  });

  final LocketStreak streak;
  final int selfUserId;
  final String partnerName;
  final VoidCallback onSnapLocket;
  final Future<void> Function() onNudgePartner;

  @override
  State<LocketStreakCard> createState() => _LocketStreakCardState();
}

class _LocketStreakCardState extends State<LocketStreakCard>
    with TickerProviderStateMixin {
  late final AnimationController _flameCtrl;
  late final AnimationController _petCtrl;
  bool _nudging = false;
  int _petCount = 0;

  @override
  void initState() {
    super.initState();
    _flameCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _petCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
  }

  @override
  void dispose() {
    _flameCtrl.dispose();
    _petCtrl.dispose();
    super.dispose();
  }

  void _handlePet() {
    HapticFeedback.lightImpact();
    setState(() => _petCount++);
    _petCtrl.forward(from: 0);
  }

  Future<void> _handleNudge() async {
    if (_nudging) return;
    HapticFeedback.mediumImpact();
    setState(() => _nudging = true);
    try {
      await widget.onNudgePartner();
    } finally {
      if (mounted) setState(() => _nudging = false);
    }
  }

  String _tierLabel(String tier) => switch (tier) {
        'aurora' => 'Api Aurora · 100+ Hari',
        'sakura' => 'Api Sakura · 30+ Hari',
        'gold' => 'Api Emas · 7+ Hari',
        'warm' => 'Api Hangat',
        _ => 'Yuk Nyalain Api Pertama',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final st = widget.streak;

    final selfSent = st.didUserSendToday(widget.selfUserId);
    final partnerSent = st.didUserSendToday(widget.selfUserId == 1 ? 2 : 1);
    final bothSent = st.bothSentToday;

    final primaryFlame = switch (st.tier) {
      'aurora' => c.statusSleep,
      'sakura' => c.accentPartner,
      'gold' => c.statusWarn,
      _ => c.accentPrimary,
    };

    final statusSubtitle = bothSent
        ? 'Api hari ini menyala terang berdua!'
        : (selfSent && !partnerSent)
            ? 'Kamu sudah kirim, tinggal ${widget.partnerName} nih'
            : (!selfSent && partnerSent)
                ? '${widget.partnerName} sudah kirim! Giliran kamu ya'
                : 'Kirim 1 foto Locket berdua untuk nyalain api hari ini';

    final dayLabels = _last7DayLabels();

    return Container(
      padding: EdgeInsets.all(s.md),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: s.radiusLg,
        border: Border.all(
          color: bothSent
              ? primaryFlame.withValues(alpha: 0.55)
              : c.borderHairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Interactive tap/pet flame + Kopi & Mochi duo
              GestureDetector(
                onTap: _handlePet,
                child: Semantics(
                  button: true,
                  label: 'Sentuh api streak Kopi dan Mochi',
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_flameCtrl, _petCtrl]),
                      builder: (context, _) {
                        final bounce = 1.0 +
                            math.sin(_petCtrl.value * math.pi) * 0.14;
                        return Transform.scale(
                          scale: bounce,
                          child: SizedBox(
                            width: 68,
                            height: 68,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  size: const Size(64, 64),
                                  painter: _StreakFlamePainter(
                                    pulse: _flameCtrl.value,
                                    petProgress: _petCtrl.value,
                                    active: st.currentDays > 0 || st.sentTodayCount > 0,
                                    bothLit: bothSent,
                                    outerColor: primaryFlame,
                                    innerColor: c.statusWarn,
                                    heartColor: c.accentPartner,
                                    petSeed: _petCount,
                                  ),
                                ),
                                Positioned(
                                  bottom: 2,
                                  child: MochiKopiPair(
                                    width: 52,
                                    height: 34,
                                    animate: bothSent || _petCtrl.isAnimating,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              SizedBox(width: s.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${st.currentDays} Hari',
                          style: t.displayMd.copyWith(color: primaryFlame),
                        ),
                        SizedBox(width: s.xs),
                        Flexible(
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s.xs,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: s.radiusPill,
                            ),
                            child: Text(
                              _tierLabel(st.tier),
                              style: t.overline.copyWith(
                                color: c.accentPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: s.xxs),
                    Text(
                      statusSubtitle,
                      style: t.bodySm,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: s.sm),

          // 7-day mini calendar strip + freeze & best record badges
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(7, (idx) {
                    final lit = idx < st.last7Days.length && st.last7Days[idx];
                    final isToday = idx == 6;
                    return Column(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: lit
                                ? primaryFlame
                                : (isToday ? c.accentSoft : c.bgCanvas),
                            border: Border.all(
                              color: isToday
                                  ? primaryFlame
                                  : (lit ? primaryFlame : c.borderHairline),
                            ),
                          ),
                          child: Icon(
                            lit
                                ? Icons.local_fire_department_rounded
                                : Icons.circle_outlined,
                            size: lit ? 14 : 8,
                            color: lit ? c.accentOnPrimary : c.textMuted,
                          ),
                        ),
                        SizedBox(height: s.xxs),
                        Text(
                          dayLabels[idx],
                          style: t.overline.copyWith(
                            fontSize: 10,
                            color: isToday ? c.textPrimary : c.textMuted,
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ],
          ),
          SizedBox(height: s.sm),

          // Stats + contextual 1-tap CTA
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: s.sm,
                  runSpacing: s.xxs,
                  children: [
                    Text(
                      'Rekor: ${st.bestDays}h',
                      style: t.overline,
                    ),
                    Text(
                      'Total: ${st.totalPhotos} foto',
                      style: t.overline,
                    ),
                    Text(
                      'Selimut: ${st.freezeLeft}x',
                      style: t.overline.copyWith(color: c.statusSleep),
                    ),
                  ],
                ),
              ),
              if (!selfSent)
                FilledButton.tonalIcon(
                  onPressed: widget.onSnapLocket,
                  icon: const Icon(Icons.camera_alt_rounded, size: 16),
                  label: const Text('Kirim Locket'),
                )
              else if (!partnerSent)
                FilledButton.tonalIcon(
                  onPressed: _nudging ? null : _handleNudge,
                  icon: const Icon(Icons.notifications_active_outlined, size: 16),
                  label: Text(_nudging ? 'Nyolek...' : 'Colek ${widget.partnerName}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<String> _last7DayLabels() {
    const names = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    final now = DateTime.now();
    return List.generate(7, (idx) {
      final d = now.subtract(Duration(days: 6 - idx));
      return names[(d.weekday - 1).clamp(0, 6)];
    });
  }
}

class _StreakFlamePainter extends CustomPainter {
  const _StreakFlamePainter({
    required this.pulse,
    required this.petProgress,
    required this.active,
    required this.bothLit,
    required this.outerColor,
    required this.innerColor,
    required this.heartColor,
    required this.petSeed,
  });

  final double pulse;
  final double petProgress;
  final bool active;
  final bool bothLit;
  final Color outerColor;
  final Color innerColor;
  final Color heartColor;
  final int petSeed;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.44;
    final baseR = (bothLit ? 22.0 : (active ? 17.0 : 13.0)) + pulse * 2.5;

    final haloPaint = Paint()
      ..color = outerColor.withValues(alpha: bothLit ? 0.24 : 0.12);
    canvas.drawCircle(Offset(cx, cy), baseR + 5, haloPaint);

    // Teardrop warm flame
    final path = Path()
      ..moveTo(cx, cy - baseR * 1.15)
      ..quadraticBezierTo(
        cx + baseR * 0.95,
        cy - baseR * 0.1,
        cx,
        cy + baseR * 0.85,
      )
      ..quadraticBezierTo(
        cx - baseR * 0.95,
        cy - baseR * 0.1,
        cx,
        cy - baseR * 1.15,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = outerColor.withValues(alpha: active ? 0.92 : 0.35),
    );

    if (active) {
      final innerR = baseR * 0.56;
      final inner = Path()
        ..moveTo(cx, cy - innerR * 0.9)
        ..quadraticBezierTo(
          cx + innerR * 0.8,
          cy + innerR * 0.05,
          cx,
          cy + innerR * 0.75,
        )
        ..quadraticBezierTo(
          cx - innerR * 0.8,
          cy + innerR * 0.05,
          cx,
          cy - innerR * 0.9,
        )
        ..close();
      canvas.drawPath(inner, Paint()..color = innerColor.withValues(alpha: 0.9));
    }

    // Floating little hearts when user taps/pets the streak card!
    if (petProgress > 0 && petProgress < 1) {
      final alpha = (1.0 - petProgress).clamp(0.0, 1.0);
      final heartPaint = Paint()..color = heartColor.withValues(alpha: alpha);
      for (var i = 0; i < 3; i++) {
        final angle = -math.pi / 2 + (i - 1) * 0.65 + (petSeed % 3) * 0.1;
        final dist = 14.0 + petProgress * 24.0;
        final hx = cx + math.cos(angle) * dist;
        final hy = cy + math.sin(angle) * dist - petProgress * 8;
        canvas.drawCircle(Offset(hx - 2, hy), 2.8, heartPaint);
        canvas.drawCircle(Offset(hx + 2, hy), 2.8, heartPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StreakFlamePainter old) =>
      old.pulse != pulse ||
      old.petProgress != petProgress ||
      old.active != active ||
      old.bothLit != bothLit ||
      old.outerColor != outerColor ||
      old.petSeed != petSeed;
}
