import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Immutable item displayed inside [PhotoLightbox].
class LightboxPhotoItem {
  const LightboxPhotoItem({
    required this.url,
    this.caption = '',
    this.subtitle = '',
    this.actionLabel,
    this.onAction,
  });

  final String url;
  final String caption;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Full-screen photo lightbox that preserves every photo's true aspect ratio
/// (`BoxFit.contain`), supports pinch-to-zoom, double-tap zoom, and horizontal
/// swiping across gallery items (Memori, Locket History, Chat Media).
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
              return _ZoomablePhotoPage(
                url: widget.items[idx].url,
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
  const _ZoomablePhotoPage({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage> {
  final TransformationController _transformCtrl = TransformationController();
  TapDownDetails? _doubleTapDetails;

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
    return GestureDetector(
      onDoubleTapDown: (d) => _doubleTapDetails = d,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformCtrl,
        minScale: 0.8,
        maxScale: 4.5,
        child: Center(
          child: Image.network(
            widget.url,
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
    );
  }
}
