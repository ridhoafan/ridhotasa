import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';

/// 1:1 Interactive **BeReal Dual-Camera Photo Card**:
/// - Renders the main photo full-bleed with the secondary selfie inset in a
///   rounded corner frame (`~30%` width, crisp border, subtle elevation).
/// - **Tap the inset PiP**: smoothly swaps Front <-> Back!
/// - **Long-press the main photo**: temporarily hides the inset PiP so you can
///   inspect the full main shot clearly; releases smoothly back on lift.
/// - Supports both network URLs (Chat, Memori, Locket Hub/History) and local
///   [File]s (post-capture BeReal preview).
class BeRealPhotoCard extends StatefulWidget {
  const BeRealPhotoCard({
    super.key,
    this.primaryUrl,
    this.secondaryUrl,
    this.primaryFile,
    this.secondaryFile,
    this.headers = const <String, String>{},
    this.aspectRatio = 1.0,
    this.borderRadius = 16,
    this.insetAlignment = Alignment.topLeft,
    this.initialSwapped = false,
    this.showBadge = true,
    this.onTapMain,
    this.onSwappedChanged,
  });

  final String? primaryUrl;
  final String? secondaryUrl;
  final File? primaryFile;
  final File? secondaryFile;
  final Map<String, String> headers;
  final double aspectRatio;
  final double borderRadius;
  final Alignment insetAlignment;
  final bool initialSwapped;
  final bool showBadge;
  final VoidCallback? onTapMain;
  final ValueChanged<bool>? onSwappedChanged;

  bool get hasSecondary =>
      (secondaryUrl != null && secondaryUrl!.isNotEmpty) ||
      secondaryFile != null;

  @override
  State<BeRealPhotoCard> createState() => _BeRealPhotoCardState();
}

class _BeRealPhotoCardState extends State<BeRealPhotoCard> {
  late bool _swapped;
  bool _hidingInset = false;

  @override
  void initState() {
    super.initState();
    _swapped = widget.initialSwapped;
  }

  void _toggleSwap() {
    if (!widget.hasSecondary) return;
    HapticFeedback.selectionClick();
    setState(() => _swapped = !_swapped);
    widget.onSwappedChanged?.call(_swapped);
  }

  Widget _buildPhoto({required bool useSecondary, required Key key}) {
    final file = useSecondary ? widget.secondaryFile : widget.primaryFile;
    final url = useSecondary ? widget.secondaryUrl : widget.primaryUrl;

    if (file != null) {
      return Image.file(
        file,
        key: key,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => _brokenPlaceholder(),
      );
    }
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        key: key,
        headers: widget.headers,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => _brokenPlaceholder(),
      );
    }
    return _brokenPlaceholder();
  }

  Widget _brokenPlaceholder() {
    final c = context.colors;
    return ColoredBox(
      color: c.bgSurface,
      child: Center(
        child: Icon(
          Icons.photo_outlined,
          color: c.textMuted,
          size: 32,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final hasDual = widget.hasSecondary;

    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final insetWidth = (constraints.maxWidth * 0.30).clamp(64.0, 124.0);
              final insetHeight = (insetWidth * 1.28).clamp(80.0, 160.0);

              return Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Main Full-Bleed Photo (tap -> Lightbox, long-press -> hide inset)
                  GestureDetector(
                    onTap: widget.onTapMain,
                    onLongPressStart: hasDual
                        ? (_) {
                            HapticFeedback.lightImpact();
                            setState(() => _hidingInset = true);
                          }
                        : null,
                    onLongPressEnd: hasDual
                        ? (_) => setState(() => _hidingInset = false)
                        : null,
                    onLongPressCancel: hasDual
                        ? () => setState(() => _hidingInset = false)
                        : null,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: _buildPhoto(
                        useSecondary: _swapped && hasDual,
                        key: ValueKey<String>(
                          'main_${_swapped ? 'sec' : 'pri'}_${widget.primaryUrl ?? widget.primaryFile?.path}',
                        ),
                      ),
                    ),
                  ),

                  // 2. Interactive Secondary Corner PiP (tap to Swap Front <-> Back)
                  if (hasDual)
                    Align(
                      alignment: widget.insetAlignment,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: AnimatedOpacity(
                          opacity: _hidingInset ? 0.0 : 1.0,
                          duration: const Duration(milliseconds: 160),
                          child: Semantics(
                            button: true,
                            label: 'Tukar kamera depan dan belakang',
                            child: GestureDetector(
                              onTap: _toggleSwap,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: insetWidth,
                                height: insetHeight,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.42),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(11.5),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      AnimatedSwitcher(
                                        duration:
                                            const Duration(milliseconds: 220),
                                        child: _buildPhoto(
                                          useSecondary: !_swapped,
                                          key: ValueKey<String>(
                                            'pip_${_swapped ? 'pri' : 'sec'}_${widget.secondaryUrl ?? widget.secondaryFile?.path}',
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        right: 4,
                                        bottom: 4,
                                        child: Container(
                                          padding: const EdgeInsets.all(3),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.52),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.cameraswitch_rounded,
                                            size: 13,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 3. Subtle BeReal Dual-Camera Badge (hidden when holding to inspect)
                  if (hasDual && widget.showBadge)
                    Positioned(
                      right: 10,
                      top: 10,
                      child: AnimatedOpacity(
                        opacity: _hidingInset ? 0.0 : 1.0,
                        duration: const Duration(milliseconds: 160),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.bgCanvas.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.flip_camera_android_rounded,
                                size: 12,
                                color: c.accentPrimary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'BeReal',
                                style: t.overline.copyWith(
                                  color: Colors.white,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
