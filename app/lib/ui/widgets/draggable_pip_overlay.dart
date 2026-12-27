import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

enum PipCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Spring-animated Draggable PiP frame for Cinema / Nobar Mode.
/// Always snaps magnetically to one of the 4 corners **strictly above**
/// [subtitleSafeBottom] so anime/movie subtitles are never obscured.
/// Wrapped in a [RepaintBoundary] so dragging never repaints the underlying video.
class DraggablePipOverlay extends StatefulWidget {
  const DraggablePipOverlay({
    super.key,
    required this.child,
    this.width = 160,
    this.height = 104,
    this.topInset = 64,
    this.sideInset = 16,
    this.subtitleSafeBottom,
    this.initialCorner = PipCorner.topRight,
    this.onTap,
  });

  final Widget child;
  final double width;
  final double height;
  final double topInset;
  final double sideInset;
  final double? subtitleSafeBottom;
  final PipCorner initialCorner;
  final VoidCallback? onTap;

  @override
  State<DraggablePipOverlay> createState() => _DraggablePipOverlayState();
}

class _DraggablePipOverlayState extends State<DraggablePipOverlay> {
  PipCorner _corner = PipCorner.topRight;
  Offset? _dragOffset;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _corner = widget.initialCorner;
  }

  Offset _cornerOffset(Size bounds, double bottomInset) {
    final maxX = (bounds.width - widget.width - widget.sideInset).clamp(
      widget.sideInset,
      double.infinity,
    );
    final maxY = (bounds.height - widget.height - bottomInset).clamp(
      widget.topInset,
      double.infinity,
    );

    return switch (_corner) {
      PipCorner.topLeft => Offset(widget.sideInset, widget.topInset),
      PipCorner.topRight => Offset(maxX, widget.topInset),
      PipCorner.bottomLeft => Offset(widget.sideInset, maxY),
      PipCorner.bottomRight => Offset(maxX, maxY),
    };
  }

  PipCorner _nearestCorner(Offset pos, Size bounds, double bottomInset) {
    final centerX = pos.dx + widget.width / 2;
    final centerY = pos.dy + widget.height / 2;
    final isRight = centerX >= bounds.width / 2;
    final playableMidY =
        widget.topInset + (bounds.height - widget.topInset - bottomInset) / 2;
    final isBottom = centerY >= playableMidY;

    if (isRight && isBottom) return PipCorner.bottomRight;
    if (!isRight && isBottom) return PipCorner.bottomLeft;
    if (isRight && !isBottom) return PipCorner.topRight;
    return PipCorner.topLeft;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final bottomSafe = widget.subtitleSafeBottom ?? s.pipSubtitleSafeBottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = constraints.biggest;
        final snapped = _cornerOffset(bounds, bottomSafe);
        final activePos = _dragOffset ?? snapped;

        final maxX = (bounds.width - widget.width - widget.sideInset).clamp(
          widget.sideInset,
          double.infinity,
        );
        final maxY = (bounds.height - widget.height - bottomSafe).clamp(
          widget.topInset,
          double.infinity,
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPositioned(
              duration:
                  _dragging ? Duration.zero : const Duration(milliseconds: 240),
              curve: Curves.easeOutBack,
              left: activePos.dx.clamp(widget.sideInset, maxX),
              top: activePos.dy.clamp(widget.topInset, maxY),
              width: widget.width,
              height: widget.height,
              child: RepaintBoundary(
                child: Semantics(
                  label: 'Jendela kamera pasangan, geser untuk pindah sudut',
                  child: GestureDetector(
                    onTap: widget.onTap,
                    onPanStart: (_) {
                      setState(() {
                        _dragging = true;
                        _dragOffset = snapped;
                      });
                    },
                    onPanUpdate: (details) {
                      setState(() {
                        final cur = _dragOffset ?? snapped;
                        _dragOffset = Offset(
                          (cur.dx + details.delta.dx).clamp(
                            widget.sideInset,
                            maxX,
                          ),
                          (cur.dy + details.delta.dy).clamp(
                            widget.topInset,
                            maxY,
                          ),
                        );
                      });
                    },
                    onPanEnd: (_) {
                      final endPos = _dragOffset ?? snapped;
                      setState(() {
                        _dragging = false;
                        _corner = _nearestCorner(endPos, bounds, bottomSafe);
                        _dragOffset = null;
                      });
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: s.radiusMd,
                        border: Border.all(
                          color: _dragging ? c.accentPrimary : c.borderHairline,
                          width: _dragging ? 2 : 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: c.videoScrimLight,
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(s.rMd - 1.5),
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
