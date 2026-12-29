import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/app_theme.dart';
import '../mascots/kopi_mochi_stickers.dart';

enum PhotoEditorMode {
  chat('Kirim Foto', true, false),
  locket('Kirim Locket', true, true),
  avatar('Simpan Foto Profil', false, true);

  const PhotoEditorMode(this.submitLabel, this.showCaption, this.lockSquare);
  final String submitLabel;
  final bool showCaption;
  final bool lockSquare;
}

@immutable
class PhotoEditorResult {
  const PhotoEditorResult({
    required this.file,
    required this.caption,
  });

  final File file;
  final String caption;
}

enum _EditorTool { crop, draw }

class _DrawStroke {
  _DrawStroke({
    required this.points,
    required this.color,
    required this.width,
  });

  final List<Offset> points;
  final Color color;
  final double width;
}

class _OverlayItem {
  _OverlayItem({
    required this.id,
    required this.position,
    this.text,
    this.color,
    this.sticker,
  });

  final int id;
  Offset position;
  final String? text;
  final Color? color;
  final KopiMochiStickerSpec? sticker;
}

/// Shared WhatsApp-style Photo Editor for Chat, Locket (1:1), and Profile Avatar (1:1).
/// Supports Crop/Pan/Zoom, Freehand Doodle (colors + stroke width + undo),
/// Draggable Text & Kopi/Mochi Sticker overlays, and Caption input.
/// Exports crisp PNG bytes via [RepaintBoundary.toImage].
class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.imageFile,
    required this.mode,
    this.captionHint = 'Tulis keterangan foto...',
    this.imageProviderOverride,
  });

  final File imageFile;
  final PhotoEditorMode mode;
  final String captionHint;

  /// Optional override for deterministic widget tests without real disk JPEG decoding.
  final ImageProvider? imageProviderOverride;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  final GlobalKey _exportKey = GlobalKey();
  final TextEditingController _captionController = TextEditingController();
  final TransformationController _cropTransform = TransformationController();

  _EditorTool _tool = _EditorTool.crop;
  bool _squareCrop = false;
  double _strokeWidth = 4.5;
  int _selectedColorIndex = 0;
  bool _exporting = false;
  int _overlaySeq = 0;

  final List<_DrawStroke> _strokes = <_DrawStroke>[];
  _DrawStroke? _activeStroke;
  final List<_OverlayItem> _overlays = <_OverlayItem>[];

  @override
  void initState() {
    super.initState();
    _squareCrop = widget.mode.lockSquare;
  }

  @override
  void dispose() {
    _captionController.dispose();
    _cropTransform.dispose();
    super.dispose();
  }

  List<Color> _palette(AppColorsExtension c) => <Color>[
        c.textPrimary,
        c.accentPrimary,
        c.accentPartner,
        c.statusOnline,
        c.mascotStar,
        c.bgCanvas,
      ];

  void _undo() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_strokes.isNotEmpty) {
        _strokes.removeLast();
      } else if (_overlays.isNotEmpty) {
        _overlays.removeLast();
      }
    });
  }

  Future<void> _addTextOverlay() async {
    final ctrl = TextEditingController();
    final c = context.colors;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Tambah Teks', style: ctx.text.titleMd),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 48,
          decoration: const InputDecoration(
            hintText: 'Tulis sesuatu di foto...',
            counterText: '',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Tambahkan'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (text != null && text.trim().isNotEmpty && mounted) {
      final colors = _palette(c);
      setState(() {
        _overlays.add(
          _OverlayItem(
            id: ++_overlaySeq,
            position: const Offset(48, 64),
            text: text.trim(),
            color: colors[_selectedColorIndex % colors.length],
          ),
        );
        _tool = _EditorTool.crop;
      });
    }
  }

  Future<void> _pickStickerOverlay() async {
    final picked = await showModalBottomSheet<KopiMochiStickerSpec>(
      context: context,
      builder: (ctx) => SafeArea(
        child: KopiMochiStickerTray(
          onSelectSticker: (spec) => Navigator.of(ctx).pop(spec),
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _overlays.add(
          _OverlayItem(
            id: ++_overlaySeq,
            position: const Offset(64, 80),
            sticker: picked,
          ),
        );
        _tool = _EditorTool.crop;
      });
    }
  }

  Future<void> _exportAndReturn() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    HapticFeedback.mediumImpact();
    try {
      final boundary = _exportKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      File outFile = widget.imageFile;

      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (byteData != null) {
          final tempDir = await getTemporaryDirectory();
          final path =
              '${tempDir.path}${Platform.pathSeparator}ridhotasa_edit_${DateTime.now().millisecondsSinceEpoch}.png';
          outFile = await File(path).writeAsBytes(
            byteData.buffer.asUint8List(),
            flush: true,
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop(
          PhotoEditorResult(
            file: outFile,
            caption: _captionController.text.trim(),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(
          PhotoEditorResult(
            file: widget.imageFile,
            caption: _captionController.text.trim(),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final drawColors = _palette(c);
    final activeDrawColor = drawColors[_selectedColorIndex % drawColors.length];
    final canUndo = _strokes.isNotEmpty || _overlays.isNotEmpty;

    return Scaffold(
      backgroundColor: c.bgCanvas,
      appBar: AppBar(
        backgroundColor: c.bgRail,
        leading: IconButton(
          tooltip: 'Batal',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(
          _squareCrop ? 'Edit Foto (1:1)' : 'Edit Foto',
          style: t.titleSm,
        ),
        actions: [
          if (!widget.mode.lockSquare)
            IconButton(
              tooltip: _squareCrop ? 'Bebas rasio' : 'Potong 1:1',
              onPressed: () => setState(() => _squareCrop = !_squareCrop),
              icon: Icon(
                _squareCrop ? Icons.crop_square_rounded : Icons.crop_free_rounded,
                color: _squareCrop ? c.accentPrimary : c.textSecondary,
              ),
            ),
          IconButton(
            tooltip: 'Urungkan coretan atau tempelan',
            onPressed: canUndo ? _undo : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Coret gambar',
            onPressed: () => setState(
              () => _tool =
                  _tool == _EditorTool.draw ? _EditorTool.crop : _EditorTool.draw,
            ),
            icon: Icon(
              Icons.brush_rounded,
              color: _tool == _EditorTool.draw ? c.accentPrimary : c.textSecondary,
            ),
          ),
          IconButton(
            tooltip: 'Tambah teks',
            onPressed: _addTextOverlay,
            icon: const Icon(Icons.title_rounded),
          ),
          IconButton(
            tooltip: 'Tambah stiker Kopi & Mochi',
            onPressed: _pickStickerOverlay,
            icon: const Icon(Icons.sentiment_satisfied_alt_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          // Drawing color & brush width strip when Draw tool active
          if (_tool == _EditorTool.draw)
            Container(
              padding: EdgeInsets.symmetric(horizontal: s.md, vertical: s.xs),
              decoration: BoxDecoration(
                color: c.bgRail,
                border: Border(bottom: BorderSide(color: c.borderHairline)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(drawColors.length, (i) {
                          final col = drawColors[i];
                          final selected = i == _selectedColorIndex;
                          return Padding(
                            padding: EdgeInsets.only(right: s.xs),
                            child: Semantics(
                              button: true,
                              selected: selected,
                              label: 'Pilih warna kuas ${i + 1}',
                              child: InkWell(
                                borderRadius: s.radiusPill,
                                onTap: () =>
                                    setState(() => _selectedColorIndex = i),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: col,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? c.accentPrimary
                                          : c.borderHairline,
                                      width: selected ? 2.5 : 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                  SizedBox(width: s.xs),
                  Text('Tebal', style: t.labelSm),
                  SizedBox(
                    width: 104,
                    child: Slider(
                      value: _strokeWidth,
                      min: 2.0,
                      max: 12.0,
                      onChanged: (v) => setState(() => _strokeWidth = v),
                    ),
                  ),
                ],
              ),
            ),

          // Main Photo Canvas with Crop/Pan/Zoom, Doodle layer, and Draggable Overlays
          Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(s.md),
                child: AspectRatio(
                  aspectRatio: _squareCrop ? 1.0 : 4 / 5,
                  child: ClipRRect(
                    borderRadius: s.radiusMd,
                    child: RepaintBoundary(
                      key: _exportKey,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          border: Border.all(color: c.borderHairline),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Pinch/Pan Crop Base Image
                            InteractiveViewer(
                              transformationController: _cropTransform,
                              panEnabled: _tool == _EditorTool.crop,
                              scaleEnabled: _tool == _EditorTool.crop,
                              minScale: 1.0,
                              maxScale: 4.0,
                              child: widget.imageProviderOverride != null
                                  ? Image(
                                      image: widget.imageProviderOverride!,
                                      fit: BoxFit.cover,
                                    )
                                  : Image.file(
                                      widget.imageFile,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Center(
                                        child: Text(
                                          'Pratinjau foto siap diedit',
                                          style: t.bodySm,
                                        ),
                                      ),
                                    ),
                            ),

                            // 2. Freehand Doodle Layer
                            IgnorePointer(
                              ignoring: _tool != _EditorTool.draw,
                              child: GestureDetector(
                                onPanStart: (details) {
                                  setState(() {
                                    _activeStroke = _DrawStroke(
                                      points: <Offset>[details.localPosition],
                                      color: activeDrawColor,
                                      width: _strokeWidth,
                                    );
                                    _strokes.add(_activeStroke!);
                                  });
                                },
                                onPanUpdate: (details) {
                                  setState(() {
                                    _activeStroke?.points
                                        .add(details.localPosition);
                                  });
                                },
                                onPanEnd: (_) => _activeStroke = null,
                                child: CustomPaint(
                                  painter: _DoodlePainter(strokes: _strokes),
                                  size: Size.infinite,
                                ),
                              ),
                            ),

                            // 3. Draggable Text & Kopi/Mochi Sticker Overlays
                            ..._overlays.map((item) {
                              return Positioned(
                                left: item.position.dx,
                                top: item.position.dy,
                                child: GestureDetector(
                                  onPanUpdate: (details) {
                                    setState(() {
                                      item.position += details.delta;
                                    });
                                  },
                                  child: item.sticker != null
                                      ? KopiMochiStickerWidget(
                                          spec: item.sticker!,
                                          size: 92,
                                          showCaption: false,
                                        )
                                      : Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: s.sm,
                                            vertical: s.xs,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.videoScrim,
                                            borderRadius: s.radiusSm,
                                          ),
                                          child: Text(
                                            item.text ?? '',
                                            style: t.titleSm.copyWith(
                                              color: item.color ?? c.textPrimary,
                                            ),
                                          ),
                                        ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Bottom Caption & Submit Bar
          Container(
            padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.sm),
            decoration: BoxDecoration(
              color: c.bgRail,
              border: Border(top: BorderSide(color: c.borderHairline)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  if (widget.mode.showCaption) ...[
                    Expanded(
                      child: TextField(
                        controller: _captionController,
                        maxLength: 120,
                        decoration: InputDecoration(
                          hintText: widget.captionHint,
                          counterText: '',
                        ),
                      ),
                    ),
                    SizedBox(width: s.sm),
                  ] else
                    Expanded(
                      child: Text(
                        'Geser atau cubit foto untuk atur posisi 1:1',
                        style: t.bodySm,
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: _exporting ? null : _exportAndReturn,
                    icon: _exporting
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accentOnPrimary,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(widget.mode.submitLabel),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  const _DoodlePainter({required this.strokes});

  final List<_DrawStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        canvas.drawCircle(stroke.points.first, stroke.width / 2, paint);
        continue;
      }

      final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (var i = 1; i < stroke.points.length; i++) {
        path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DoodlePainter oldDelegate) => true;
}
