import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';

/// Immutable item displayed inside [PhotoLightbox].
/// Supports optional [secondaryUrl] for 1:1 interactive BeReal dual-camera photos
/// (tap inset PiP to Swap Front <-> Back, long-press to temporarily hide PiP!).
class LightboxPhotoItem {
  const LightboxPhotoItem({
    required this.url,
    this.secondaryUrl,
    this.caption = '',
    this.subtitle = '',
    this.actionLabel,
    this.onAction,
  });

  final String url;
  final String? secondaryUrl;
  final String caption;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  bool get isBeReal => secondaryUrl != null && secondaryUrl!.isNotEmpty;
}

/// Full-screen photo lightbox that preserves every photo's true aspect ratio
/// (`BoxFit.contain`), supports pinch-to-zoom, double-tap zoom, horizontal
/// swiping across gallery items, and 1:1 interactive BeReal Front <-> Back swap!
class PhotoLightbox extends StatefulWidget {
  const PhotoLightbox({
    super.key,
    required this.items,
    required this.headers,
    this.initialIndex = 0,
  });

  final List<LightboxPhotoItem> items;
  final Map<String, String> headers;
  final int initialIndex;

  static Future<void> show(
    BuildContext context, {
    required List<LightboxPhotoItem> items,
    required Map<String, String> headers,
    int initialIndex = 0,
  }) {
    if (items.isEmpty) return Future<void>.value();
    final safeIdx = initialIndex.clamp(0, items.length - 1);
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.94),
      useSafeArea: false,
      builder: (_) => PhotoLightbox(
        items: items,
        headers: headers,
        initialIndex: safeIdx,
      ),
    );
  }

  @override
  State<PhotoLightbox> createState() => _PhotoLightboxState();
}

class _PhotoLightboxState extends State<PhotoLightbox> {
  late final PageController _pageCtrl;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.space;
    final t = context.text;
    final item = widget.items[_currentIndex];

    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed swipeable gallery showing true aspect ratio (BoxFit.contain)
          PageView.builder(
            controller: _pageCtrl,
            itemCount: widget.items.length,
            onPageChanged: (idx) => setState(() => _currentIndex = idx),
            itemBuilder: (context, idx) {
              final cur = widget.items[idx];
              return _ZoomablePhotoPage(
                url: cur.url,
                secondaryUrl: cur.secondaryUrl,
                headers: widget.headers,
              );
            },
          ),

          // Top bar: index badge + optional action + close button
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.72),
                    Colors.transparent,
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: s.sm,
                    vertical: s.xs,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Tutup',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                      if (widget.items.length > 1)
                        Text(
                          '${_currentIndex + 1} / ${widget.items.length}',
                          style: t.monoSm.copyWith(color: Colors.white70),
                        ),
                      if (item.isBeReal) ...[
                        SizedBox(width: s.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Ketuk PiP untuk tukar kamera',
                            style: t.overline.copyWith(color: Colors.white),
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (item.actionLabel != null && item.onAction != null)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            item.onAction!.call();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(
                            Icons.drive_file_move_outlined,
                            size: 18,
                          ),
                          label: Text(item.actionLabel!),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom caption & timestamp bar
          if (item.caption.isNotEmpty || item.subtitle.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.82),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(s.lg, s.lg, s.lg, s.md),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (item.caption.isNotEmpty)
                          Text(
                            item.caption,
                            style: t.bodyMd.copyWith(color: Colors.white),
                          ),
                        if (item.subtitle.isNotEmpty) ...[
                          SizedBox(height: s.xxs),
                          Text(
                            item.subtitle,
                            style: t.overline.copyWith(color: Colors.white70),
                          ),
                        ],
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

class _ZoomablePhotoPage extends StatefulWidget {
  const _ZoomablePhotoPage({
    required this.url,
    required this.headers,
    this.secondaryUrl,
  });

  final String url;
  final String? secondaryUrl;
  final Map<String, String> headers;

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage> {
  final TransformationController _transformCtrl = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _swapped = false;
  bool _hidingInset = false;

  bool get _hasSecondary =>
      widget.secondaryUrl != null && widget.secondaryUrl!.isNotEmpty;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final currentScale = _transformCtrl.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _transformCtrl.value = Matrix4.identity();
      return;
    }
    final pos = _doubleTapDetails?.localPosition ?? Offset.zero;
    const targetScale = 2.4;
    _transformCtrl.value = Matrix4.identity()
      ..translate(-pos.dx * (targetScale - 1), -pos.dy * (targetScale - 1))
      ..scale(targetScale);
  }

  @override
  Widget build(BuildContext context) {
    final mainUrl = (_hasSecondary && _swapped)
        ? widget.secondaryUrl!
        : widget.url;
    final pipUrl = (_hasSecondary && _swapped)
        ? widget.url
        : widget.secondaryUrl;

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onDoubleTapDown: (d) => _doubleTapDetails = d,
          onDoubleTap: _handleDoubleTap,
          onLongPressStart: _hasSecondary
              ? (_) {
                  HapticFeedback.lightImpact();
                  setState(() => _hidingInset = true);
                }
              : null,
          onLongPressEnd: _hasSecondary
              ? (_) => setState(() => _hidingInset = false)
              : null,
          onLongPressCancel: _hasSecondary
              ? () => setState(() => _hidingInset = false)
              : null,
          child: InteractiveViewer(
            transformationController: _transformCtrl,
            minScale: 0.8,
            maxScale: 4.5,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Image.network(
                  mainUrl,
                  key: ValueKey<String>(mainUrl),
                  headers: widget.headers,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(color: Colors.white70),
                    );
                  },
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 48,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_hasSecondary && pipUrl != null)
          Positioned(
            left: 16,
            top: 86,
            child: AnimatedOpacity(
              opacity: _hidingInset ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 160),
              child: Semantics(
                button: true,
                label: 'Tukar kamera depan dan belakang',
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _swapped = !_swapped);
                  },
                  child: Container(
                    width: 112,
                    height: 146,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.92),
                        width: 2.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(13.5),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.network(
                            pipUrl,
                            headers: widget.headers,
                            fit: BoxFit.cover,
                          ),
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.cameraswitch_rounded,
                                size: 15,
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
      ],
    );
  }
}
