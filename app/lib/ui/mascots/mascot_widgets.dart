import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'kopi_mochi_painters.dart';

export 'kopi_mochi_painters.dart';

/// Maps slot ID (1 = Kopi, 2 = Mochi) to its companion character.
MascotCharacter mascotForUserSlot(int userId) {
  return userId == 1 ? MascotCharacter.kopi : MascotCharacter.mochi;
}

MascotMood mascotMoodFromPreset(String preset) {
  return switch (preset) {
    'online' => MascotMood.online,
    'busy' => MascotMood.busy,
    'nobar' => MascotMood.nobar,
    'sleep' => MascotMood.sleep,
    _ => MascotMood.offline,
  };
}

/// Animated pair of Kopi & Mochi — used on Login, Pairing, Ruang Berdua idle,
/// and OLED Sleep Mode (`sleeping: true`). Isolated in a [RepaintBoundary].
class MochiKopiPair extends StatefulWidget {
  const MochiKopiPair({
    super.key,
    this.width = 180,
    this.height = 116,
    this.sleeping = false,
    this.animate = true,
  });

  final double width;
  final double height;
  final bool sleeping;
  final bool animate;

  @override
  State<MochiKopiPair> createState() => _MochiKopiPairState();
}

class _MochiKopiPairState extends State<MochiKopiPair>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.sleeping ? 4200 : 2800),
    );
    if (widget.animate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MochiKopiPair oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sleeping != widget.sleeping) {
      _controller.duration = Duration(
        milliseconds: widget.sleeping ? 4200 : 2800,
      );
      if (widget.animate) _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldAnimate = widget.animate && !disableAnim;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: shouldAnimate
            ? AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return CustomPaint(
                    painter: PairMascotPainter(
                      colors: colors,
                      sleeping: widget.sleeping,
                      pulse: _controller.value,
                    ),
                  );
                },
              )
            : CustomPaint(
                painter: PairMascotPainter(
                  colors: colors,
                  sleeping: widget.sleeping,
                ),
              ),
      ),
    );
  }
}

/// Circular mascot avatar with live presence dot and optional isolated
/// speaking-level ring driven by a [ValueListenable<double>].
class MascotAvatarBadge extends StatelessWidget {
  const MascotAvatarBadge({
    super.key,
    required this.character,
    this.mood = MascotMood.online,
    this.size = 44,
    this.showPresenceDot = true,
    this.isOnline = true,
    this.audioLevelListenable,
  });

  final MascotCharacter character;
  final MascotMood mood;
  final double size;
  final bool showPresenceDot;
  final bool isOnline;
  final ValueListenable<double>? audioLevelListenable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ringColor =
        character == MascotCharacter.kopi ? c.accentPrimary : c.accentPartner;

    final dotColor = switch (mood) {
      MascotMood.sleep => c.statusSleep,
      MascotMood.busy => c.accentPrimary,
      MascotMood.nobar => c.accentPrimary,
      _ => isOnline ? c.statusOnline : c.textMuted,
    };

    Widget avatarCore = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.bgSurface,
        border: Border.all(color: c.borderHairline),
      ),
      padding: EdgeInsets.all(size * 0.08),
      child: CustomPaint(
        painter: SingleMascotPainter(
          character: character,
          mood: mood,
          colors: c,
        ),
      ),
    );

    if (audioLevelListenable != null) {
      avatarCore = ValueListenableBuilder<double>(
        valueListenable: audioLevelListenable!,
        builder: (context, level, child) {
          final speaking = level > 0.08;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: speaking
                    ? ringColor.withValues(alpha: (0.45 + level * 0.55).clamp(0.45, 1.0))
                    : Colors.transparent,
                width: speaking ? 2.5 : 1.5,
              ),
            ),
            child: child,
          );
        },
        child: avatarCore,
      );
    }

    return RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatarCore,
          if (showPresenceDot)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: math.max(11, size * 0.25),
                height: math.max(11, size * 0.25),
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bgRail, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Handcrafted cute empty-state block with title, cozy subtitle, and optional CTA.
class CuteEmptyIllustration extends StatelessWidget {
  const CuteEmptyIllustration({
    super.key,
    required this.kind,
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.size = 136,
  });

  final EmptyMascotKind kind;
  final String? title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final s = context.space;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: EdgeInsets.all(s.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                child: SizedBox(
                  width: size,
                  height: size * 0.86,
                  child: CustomPaint(
                    painter: EmptyScenePainter(kind: kind, colors: c),
                  ),
                ),
              ),
              SizedBox(height: s.md),
              if (title != null) ...[
                Text(
                  title!,
                  style: t.titleMd,
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: s.xs),
              ],
              Text(
                message,
                style: t.bodySm,
                textAlign: TextAlign.center,
              ),
              if (actionLabel != null && onAction != null) ...[
                SizedBox(height: s.md),
                FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Mochi holding a warm ribboned update gift box.
class CuteGiftMascot extends StatelessWidget {
  const CuteGiftMascot({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: SingleMascotPainter(
            character: MascotCharacter.mochi,
            mood: MascotMood.gift,
            colors: context.colors,
          ),
        ),
      ),
    );
  }
}

/// Reaction particle for Nobar emoji bursts & "Kangen ♡" nudges.
class FloatingReactionEvent {
  const FloatingReactionEvent({
    required this.id,
    required this.emoji,
    this.isHeartBurst = false,
  });

  final int id;
  final String emoji;
  final bool isHeartBurst;
}

/// Non-interactive overlay floating reactions gently along the right edge
/// without touching video renderers (100% isolated in a [RepaintBoundary]).
class FloatingReactionOverlay extends StatefulWidget {
  const FloatingReactionOverlay({
    super.key,
    required this.reactionStream,
  });

  final Stream<FloatingReactionEvent> reactionStream;

  @override
  State<FloatingReactionOverlay> createState() =>
      _FloatingReactionOverlayState();
}

class _FloatingReactionOverlayState extends State<FloatingReactionOverlay>
    with TickerProviderStateMixin {
  final List<_ActiveReaction> _active = <_ActiveReaction>[];
  final math.Random _rng = math.Random();
  StreamSubscription<FloatingReactionEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.reactionStream.listen(_spawn);
  }

  @override
  void didUpdateWidget(covariant FloatingReactionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reactionStream != widget.reactionStream) {
      _sub?.cancel();
      _sub = widget.reactionStream.listen(_spawn);
    }
  }

  void _spawn(FloatingReactionEvent event) {
    if (!mounted) return;
    final count = event.isHeartBurst ? 4 : 1;
    for (var i = 0; i < count; i++) {
      final controller = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 1500 + _rng.nextInt(550)),
      );
      final item = _ActiveReaction(
        emoji: event.emoji,
        controller: controller,
        horizontalDrift: (_rng.nextDouble() - 0.5) * 44,
        rightOffset: 18 + _rng.nextDouble() * 48,
        scale: 0.9 + _rng.nextDouble() * 0.35,
      );
      setState(() => _active.add(item));
      controller.forward().whenComplete(() {
        if (!mounted) return;
        setState(() => _active.remove(item));
        controller.dispose();
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final item in _active) {
      item.controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_active.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: _active.map((item) {
            return AnimatedBuilder(
              animation: item.controller,
              builder: (context, child) {
                final t = Curves.easeOutCubic.transform(item.controller.value);
                final opacity =
                    t < 0.7 ? 1.0 : ((1.0 - t) / 0.3).clamp(0.0, 1.0);
                return Positioned(
                  right: item.rightOffset + math.sin(t * math.pi * 2) * item.horizontalDrift * 0.35,
                  bottom: 84 + t * 210,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.scale(
                      scale: item.scale * (0.7 + 0.3 * math.min(1.0, t * 4)),
                      child: child,
                    ),
                  ),
                );
              },
              child: Text(
                item.emoji,
                style: const TextStyle(fontSize: 28),
              ),
            );
          }).toList(growable: false),
        ),
      ),
    );
  }
}

class _ActiveReaction {
  _ActiveReaction({
    required this.emoji,
    required this.controller,
    required this.horizontalDrift,
    required this.rightOffset,
    required this.scale,
  });

  final String emoji;
  final AnimationController controller;
  final double horizontalDrift;
  final double rightOffset;
  final double scale;
}
