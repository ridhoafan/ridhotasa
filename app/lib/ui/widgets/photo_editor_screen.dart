import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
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

enum CropAspectPreset {
  free('Bebas', null),
  square('1:1', 1.0),
  ratio4x3('4:3', 4 / 3),
  ratio16x9('16:9', 16 / 9),
  ratio9x16('9:16', 9 / 16);

  const CropAspectPreset(this.label, this.aspectRatio);
  final String label;
  final double? aspectRatio;
}

@immutable
class PhotoEditorResult {
  const PhotoEditorResult({
    required this.file,
    required this.caption,
    this.cropRectNormalized,
    this.quarterTurns = 0,
  });

  final File file;
  final String caption;
  final Rect? cropRectNormalized;
  final int quarterTurns;
}

enum _EditorTool { crop, draw }

enum _CropHandle {
  none,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  top,
  bottom,
  left,
  right,
  move,
}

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

/// Unmistakable WhatsApp-grade Photo Editor for Chat, Locket (1:1), and Profile Avatar (1:1).
/// Features:
/// - **Interactive Crop Box** with 4 visible L-shaped corner brackets (`48dp` hit zones),
///   4 edge bars, dimmed outer mask, 3x3 rule-of-thirds grid, and interior drag-to-move
/// - **Aspect Ratio Preset Pills**: `Bebas`, `1:1`, `4:3`, `16:9`, `9:16`
/// - **Rotate 90°**, **Reset**, and **Undo**
/// - **Freehand Doodle** with 44dp+ color swatches, brush size slider & preview dot
/// - **Draggable Text & 12 Kopi/Mochi Stickers** with bottom red Trash Drop-Zone
/// - **True Cropped PNG Export** clipped strictly to `_cropRect` via offscreen Canvas!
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

  /// Optional override for deterministic widget tests without disk JPEG decoding.
  final ImageProvider? imageProviderOverride;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  final GlobalKey _stageCaptureKey = GlobalKey();
  final TextEditingController _captionController = TextEditingController();

  _EditorTool _tool = _EditorTool.crop;
  late CropAspectPreset _aspectPreset;
  int _quarterTurns = 0;

  /// Normalized crop rectangle (`0.0..1.0`) within the stage box.
  Rect _cropRect = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
  _CropHandle _activeHandle = _CropHandle.none;
  bool _isDraggingCrop = false;

  double _strokeWidth = 4.5;
  int _selectedColorIndex = 0;
  bool _exporting = false;
  int _overlaySeq = 0;
  int? _draggingOverlayId;
  bool _overTrashZone = false;

  final List<_DrawStroke> _strokes = <_DrawStroke>[];
  _DrawStroke? _activeStroke;
  final List<_OverlayItem> _overlays = <_OverlayItem>[];

  Size _lastStageSize = const Size(320, 320);

  @override
  void initState() {
    super.initState();
    _aspectPreset =
        widget.mode.lockSquare ? CropAspectPreset.square : CropAspectPreset.free;
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  List<Color> _palette(AppColorsExtension c) => <Color>[
        c.textPrimary,
        c.accentPrimary,
        c.accentPartner,
        c.statusOnline,
        c.mascotStar,
        c.statusDanger,
      ];

  void _applyAspectPreset(CropAspectPreset preset, Size stageSize) {
    HapticFeedback.selectionClick();
    setState(() {
      _aspectPreset = preset;
      final ratio = preset.aspectRatio;
      if (ratio == null || stageSize.width <= 0 || stageSize.height <= 0) {
        return;
      }
      _cropRect = _fitCenteredAspectRect(stageSize, ratio);
    });
  }

  Rect _fitCenteredAspectRect(Size stageSize, double targetRatio) {
    final stageRatio = stageSize.width / stageSize.height;
    double normW;
    double normH;
    if (stageRatio > targetRatio) {
      normH = 0.86;
      normW = (normH * stageSize.height * targetRatio) / stageSize.width;
    } else {
      normW = 0.86;
      normH = (normW * stageSize.width / targetRatio) / stageSize.height;
    }
    normW = normW.clamp(0.2, 0.94);
    normH = normH.clamp(0.2, 0.94);
    final left = (1.0 - normW) / 2;
    final top = (1.0 - normH) / 2;
    return Rect.fromLTWH(left, top, normW, normH);
  }

  void _rotate90() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      if (_aspectPreset.aspectRatio != null) {
        _cropRect = _fitCenteredAspectRect(
          _lastStageSize,
          _aspectPreset.aspectRatio!,
        );
      }
    });
  }

  void _resetAll() {
    HapticFeedback.mediumImpact();
    setState(() {
      _quarterTurns = 0;
      _strokes.clear();
      _overlays.clear();
      _aspectPreset = widget.mode.lockSquare
          ? CropAspectPreset.square
          : CropAspectPreset.free;
      _cropRect = _aspectPreset.aspectRatio != null
          ? _fitCenteredAspectRect(_lastStageSize, _aspectPreset.aspectRatio!)
          : const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
    });
  }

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

  _CropHandle _hitTestHandle(Offset localPos, Size stageSize) {
    final rectPx = Rect.fromLTRB(
      _cropRect.left * stageSize.width,
      _cropRect.top * stageSize.height,
      _cropRect.right * stageSize.width,
      _cropRect.bottom * stageSize.height,
    );
    const hitRadius = 28.0; // >= 48dp diameter touch zone per corner/edge

    if ((localPos - rectPx.topLeft).distance <= hitRadius) {
      return _CropHandle.topLeft;
    }
    if ((localPos - rectPx.topRight).distance <= hitRadius) {
      return _CropHandle.topRight;
    }
    if ((localPos - rectPx.bottomLeft).distance <= hitRadius) {
      return _CropHandle.bottomLeft;
    }
    if ((localPos - rectPx.bottomRight).distance <= hitRadius) {
      return _CropHandle.bottomRight;
    }
    if ((localPos.dy - rectPx.top).abs() <= hitRadius &&
        localPos.dx >= rectPx.left &&
        localPos.dx <= rectPx.right) {
      return _CropHandle.top;
    }
    if ((localPos.dy - rectPx.bottom).abs() <= hitRadius &&
        localPos.dx >= rectPx.left &&
        localPos.dx <= rectPx.right) {
      return _CropHandle.bottom;
    }
    if ((localPos.dx - rectPx.left).abs() <= hitRadius &&
        localPos.dy >= rectPx.top &&
        localPos.dy <= rectPx.bottom) {
      return _CropHandle.left;
    }
    if ((localPos.dx - rectPx.right).abs() <= hitRadius &&
        localPos.dy >= rectPx.top &&
        localPos.dy <= rectPx.bottom) {
      return _CropHandle.right;
    }
    if (rectPx.contains(localPos)) {
      return _CropHandle.move;
    }
    return _CropHandle.none;
  }

  void _updateCropFromDrag(Offset deltaPx, Size stageSize) {
    if (_activeHandle == _CropHandle.none ||
        stageSize.width <= 0 ||
        stageSize.height <= 0) {
      return;
    }
    final dx = deltaPx.dx / stageSize.width;
    final dy = deltaPx.dy / stageSize.height;
    final minW = (80.0 / stageSize.width).clamp(0.15, 0.45);
    final minH = (80.0 / stageSize.height).clamp(0.15, 0.45);

    var l = _cropRect.left;
    var t = _cropRect.top;
    var r = _cropRect.right;
    var b = _cropRect.bottom;

    if (_activeHandle == _CropHandle.move) {
      final w = r - l;
      final h = b - t;
      l = (l + dx).clamp(0.0, 1.0 - w);
      t = (t + dy).clamp(0.0, 1.0 - h);
      setState(() => _cropRect = Rect.fromLTWH(l, t, w, h));
      return;
    }

    switch (_activeHandle) {
      case _CropHandle.topLeft:
        l = (l + dx).clamp(0.0, r - minW);
        t = (t + dy).clamp(0.0, b - minH);
      case _CropHandle.topRight:
        r = (r + dx).clamp(l + minW, 1.0);
        t = (t + dy).clamp(0.0, b - minH);
      case _CropHandle.bottomLeft:
        l = (l + dx).clamp(0.0, r - minW);
        b = (b + dy).clamp(t + minH, 1.0);
      case _CropHandle.bottomRight:
        r = (r + dx).clamp(l + minW, 1.0);
        b = (b + dy).clamp(t + minH, 1.0);
      case _CropHandle.top:
        t = (t + dy).clamp(0.0, b - minH);
      case _CropHandle.bottom:
        b = (b + dy).clamp(t + minH, 1.0);
      case _CropHandle.left:
        l = (l + dx).clamp(0.0, r - minW);
      case _CropHandle.right:
        r = (r + dx).clamp(l + minW, 1.0);
      case _CropHandle.none:
      case _CropHandle.move:
        break;
    }

    final lockedRatio = _aspectPreset.aspectRatio;
    if (lockedRatio != null) {
      final widthPx = (r - l) * stageSize.width;
      final targetHeightNorm = (widthPx / lockedRatio) / stageSize.height;
      if (_activeHandle == _CropHandle.topLeft ||
          _activeHandle == _CropHandle.topRight ||
          _activeHandle == _CropHandle.top) {
        t = (b - targetHeightNorm).clamp(0.0, b - minH);
        final actualW =
            ((b - t) * stageSize.height * lockedRatio) / stageSize.width;
        if (_activeHandle == _CropHandle.topLeft) {
          l = (r - actualW).clamp(0.0, r - minW);
        } else {
          r = (l + actualW).clamp(l + minW, 1.0);
        }
      } else {
        b = (t + targetHeightNorm).clamp(t + minH, 1.0);
        final actualW =
            ((b - t) * stageSize.height * lockedRatio) / stageSize.width;
        if (_activeHandle == _CropHandle.bottomLeft ||
            _activeHandle == _CropHandle.left) {
          l = (r - actualW).clamp(0.0, r - minW);
        } else {
          r = (l + actualW).clamp(l + minW, 1.0);
        }
      }
    }

    setState(() => _cropRect = Rect.fromLTRB(l, t, r, b));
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
            position: Offset(
              _lastStageSize.width * _cropRect.left + 20,
              _lastStageSize.height * _cropRect.top + 24,
            ),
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
            position: Offset(
              _lastStageSize.width * _cropRect.left + 28,
              _lastStageSize.height * _cropRect.top + 32,
            ),
            sticker: picked,
          ),
        );
        _tool = _EditorTool.crop;
      });
    }
  }

  /// Exports the exact region inside `_cropRect` (with rotation, doodles, and overlays).
  Future<void> _exportAndReturn() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    HapticFeedback.mediumImpact();
    try {
      final boundary = _stageCaptureKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      File outFile = widget.imageFile;

      if (boundary != null) {
        const pixelRatio = 2.0;
        final fullImage = await boundary.toImage(pixelRatio: pixelRatio);
        final srcRect = Rect.fromLTRB(
          (_cropRect.left * fullImage.width).clamp(0.0, fullImage.width - 1.0),
          (_cropRect.top * fullImage.height).clamp(0.0, fullImage.height - 1.0),
          (_cropRect.right * fullImage.width).clamp(1.0, fullImage.width.toDouble()),
          (_cropRect.bottom * fullImage.height).clamp(1.0, fullImage.height.toDouble()),
        );
        final outW = math.max(1, srcRect.width.round());
        final outH = math.max(1, srcRect.height.round());

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(
          fullImage,
          srcRect,
          Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
          Paint()..filterQuality = FilterQuality.high,
        );
        final picture = recorder.endRecording();
        final cropped = await picture.toImage(outW, outH);
        fullImage.dispose();

        final byteData = await cropped.toByteData(format: ui.ImageByteFormat.png);
        cropped.dispose();

        if (byteData != null) {
          final tempDir = await getTemporaryDirectory();
          final path =
              '${tempDir.path}${Platform.pathSeparator}ridhotasa_crop_${DateTime.now().millisecondsSinceEpoch}.png';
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
            cropRectNormalized: _cropRect,
            quarterTurns: _quarterTurns,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(
          PhotoEditorResult(
            file: widget.imageFile,
            caption: _captionController.text.trim(),
            cropRectNormalized: _cropRect,
            quarterTurns: _quarterTurns,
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
          _tool == _EditorTool.crop ? 'Potong & Edit Foto' : 'Coret Foto',
          style: t.titleSm,
        ),
        actions: [
          IconButton(
            tooltip: 'Putar 90 derajat',
            onPressed: _rotate90,
            icon: const Icon(Icons.rotate_90_degrees_cw_rounded),
          ),
          IconButton(
            tooltip: 'Urungkan',
            onPressed: canUndo ? _undo : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Reset semua',
            onPressed: _resetAll,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          // Mode Toolbar: Potong | Coret | Teks | Stiker
          Container(
            padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
            decoration: BoxDecoration(
              color: c.bgRail,
              border: Border(bottom: BorderSide(color: c.borderHairline)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ToolPillButton(
                    icon: Icons.crop_rounded,
                    label: 'Potong',
                    active: _tool == _EditorTool.crop,
                    onTap: () => setState(() => _tool = _EditorTool.crop),
                  ),
                  SizedBox(width: s.xs),
                  _ToolPillButton(
                    icon: Icons.brush_rounded,
                    label: 'Coret',
                    active: _tool == _EditorTool.draw,
                    onTap: () => setState(() => _tool = _EditorTool.draw),
                  ),
                  SizedBox(width: s.xs),
                  _ToolPillButton(
                    icon: Icons.title_rounded,
                    label: 'Teks',
                    active: false,
                    onTap: _addTextOverlay,
                  ),
                  SizedBox(width: s.xs),
                  _ToolPillButton(
                    icon: Icons.sentiment_satisfied_alt_rounded,
                    label: 'Stiker',
                    active: false,
                    onTap: _pickStickerOverlay,
                  ),
                ],
              ),
            ),
          ),

          // Sub-Toolbar: Aspect Ratio Presets (Crop mode) OR Brush Swatches (Draw mode)
          if (_tool == _EditorTool.crop)
            Container(
              padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
              decoration: BoxDecoration(
                color: c.bgCanvas,
                border: Border(bottom: BorderSide(color: c.borderHairline)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: CropAspectPreset.values.map((preset) {
                          final lockedOut = widget.mode.lockSquare &&
                              preset != CropAspectPreset.square;
                          final selected = _aspectPreset == preset;
                          return Padding(
                            padding: EdgeInsets.only(right: s.xs),
                            child: ChoiceChip(
                              label: Text(preset.label),
                              selected: selected,
                              onSelected: lockedOut
                                  ? null
                                  : (_) => _applyAspectPreset(
                                        preset,
                                        _lastStageSize,
                                      ),
                              selectedColor: c.accentSoft,
                              backgroundColor: c.bgSurface,
                              side: BorderSide(
                                color: selected
                                    ? c.accentPrimary
                                    : c.borderHairline,
                              ),
                              labelStyle: t.labelSm.copyWith(
                                color: selected
                                    ? c.accentPrimary
                                    : (lockedOut
                                        ? c.textMuted
                                        : c.textSecondary),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: s.radiusPill,
                              ),
                            ),
                          );
                        }).toList(growable: false),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xxs),
              decoration: BoxDecoration(
                color: c.bgCanvas,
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
                          return Semantics(
                            button: true,
                            selected: selected,
                            label: 'Pilih warna kuas ${i + 1}',
                            child: InkWell(
                              borderRadius: s.radiusPill,
                              onTap: () =>
                                  setState(() => _selectedColorIndex = i),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Center(
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: col,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: selected
                                            ? c.accentPrimary
                                            : c.borderHairline,
                                        width: selected ? 2.5 : 1.2,
                                      ),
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
                  Container(
                    width: _strokeWidth + 6,
                    height: _strokeWidth + 6,
                    decoration: BoxDecoration(
                      color: activeDrawColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(
                    width: 108,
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

          // Main Interactive Crop + Draw + Overlay Stage
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(s.md),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stageSize = Size(
                    math.max(120, constraints.maxWidth),
                    math.max(120, constraints.maxHeight),
                  );
                  if (_lastStageSize != stageSize) {
                    _lastStageSize = stageSize;
                    if (_aspectPreset.aspectRatio != null && !_isDraggingCrop) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          setState(() {
                            _cropRect = _fitCenteredAspectRect(
                              stageSize,
                              _aspectPreset.aspectRatio!,
                            );
                          });
                        }
                      });
                    }
                  }

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // Captured layer: Image (rotated) + Doodles + Overlays
                      RepaintBoundary(
                        key: _stageCaptureKey,
                        child: ColoredBox(
                          color: c.bgSurface,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RotatedBox(
                                quarterTurns: _quarterTurns,
                                child: widget.imageProviderOverride != null
                                    ? Image(
                                        image: widget.imageProviderOverride!,
                                        fit: BoxFit.contain,
                                      )
                                    : Image.file(
                                        widget.imageFile,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => Center(
                                          child: Text(
                                            'Pratinjau foto siap dipotong',
                                            style: t.bodySm,
                                          ),
                                        ),
                                      ),
                              ),

                              // Freehand Doodle layer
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

                              // Draggable Text & Kopi/Mochi Sticker Overlays
                              ..._overlays.map((item) {
                                return Positioned(
                                  left: item.position.dx,
                                  top: item.position.dy,
                                  child: GestureDetector(
                                    onPanStart: (_) {
                                      setState(
                                        () => _draggingOverlayId = item.id,
                                      );
                                    },
                                    onPanUpdate: (details) {
                                      setState(() {
                                        item.position += details.delta;
                                        _overTrashZone = item.position.dy >
                                            stageSize.height - 92;
                                      });
                                    },
                                    onPanEnd: (_) {
                                      setState(() {
                                        if (_overTrashZone) {
                                          HapticFeedback.mediumImpact();
                                          _overlays.removeWhere(
                                            (e) => e.id == item.id,
                                          );
                                        }
                                        _draggingOverlayId = null;
                                        _overTrashZone = false;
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
                                                color:
                                                    item.color ?? c.textPrimary,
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

                      // Interactive Crop Box Overlay (4 L-brackets + 4 edge bars + 3x3 grid + dimmed mask)
                      if (_tool == _EditorTool.crop)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onPanStart: (details) {
                              final handle = _hitTestHandle(
                                details.localPosition,
                                stageSize,
                              );
                              if (handle != _CropHandle.none) {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _activeHandle = handle;
                                  _isDraggingCrop = true;
                                });
                              }
                            },
                            onPanUpdate: (details) =>
                                _updateCropFromDrag(details.delta, stageSize),
                            onPanEnd: (_) {
                              setState(() {
                                _activeHandle = _CropHandle.none;
                                _isDraggingCrop = false;
                              });
                            },
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _CropBoxOverlayPainter(
                                  cropRectNormalized: _cropRect,
                                  colors: c,
                                  isDragging: _isDraggingCrop,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Helper hint pill at top of canvas in crop mode
                      if (_tool == _EditorTool.crop &&
                          _draggingOverlayId == null)
                        Positioned(
                          top: s.xs,
                          left: s.xs,
                          right: s.xs,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.sm,
                                  vertical: s.xxs + 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.videoScrim,
                                  borderRadius: s.radiusPill,
                                ),
                                child: Text(
                                  AppCopy.cropHint,
                                  style: t.overline.copyWith(
                                    color: c.textPrimary,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Bottom red Trash Drop-Zone when dragging an overlay
                      if (_draggingOverlayId != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: s.sm,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: EdgeInsets.symmetric(
                                horizontal: s.md,
                                vertical: s.xs,
                              ),
                              decoration: BoxDecoration(
                                color: _overTrashZone
                                    ? c.statusDanger
                                    : c.videoScrim,
                                borderRadius: s.radiusPill,
                                border: Border.all(
                                  color: c.statusDanger,
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    color: _overTrashZone
                                        ? c.accentOnPrimary
                                        : c.statusDanger,
                                    size: 18,
                                  ),
                                  SizedBox(width: s.xs),
                                  Text(
                                    AppCopy.trashDropHint,
                                    style: t.labelSm.copyWith(
                                      color: _overTrashZone
                                          ? c.accentOnPrimary
                                          : c.textPrimary,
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
                        'Geser sudut bingkai 1:1 untuk atur posisi foto profil',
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

class _ToolPillButton extends StatelessWidget {
  const _ToolPillButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: InkWell(
        borderRadius: s.radiusPill,
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: s.minTouchTarget - 4),
          padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
          decoration: BoxDecoration(
            color: active ? c.accentSoft : c.bgSurface,
            borderRadius: s.radiusPill,
            border: Border.all(
              color: active ? c.accentPrimary : c.borderHairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: active ? c.accentPrimary : c.textSecondary,
              ),
              SizedBox(width: s.xs),
              Text(
                label,
                style: t.labelSm.copyWith(
                  color: active ? c.accentPrimary : c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws the unmistakable WhatsApp-style interactive Crop Box:
/// - 65% outer dark scrim
/// - Crisp 2px border
/// - 3x3 rule-of-thirds grid (brightens while dragging)
/// - Thick 24dp L-shaped corner handles + midpoint edge bars
class _CropBoxOverlayPainter extends CustomPainter {
  const _CropBoxOverlayPainter({
    required this.cropRectNormalized,
    required this.colors,
    required this.isDragging,
  });

  final Rect cropRectNormalized;
  final AppColorsExtension colors;
  final bool isDragging;

  @override
  void paint(Canvas canvas, Size size) {
    final crop = Rect.fromLTRB(
      cropRectNormalized.left * size.width,
      cropRectNormalized.top * size.height,
      cropRectNormalized.right * size.width,
      cropRectNormalized.bottom * size.height,
    );

    // 1. Dimmed outer mask (even-odd path cut-out)
    final scrimPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(crop);
    canvas.drawPath(
      scrimPath,
      Paint()..color = colors.bgCanvas.withValues(alpha: 0.65),
    );

    // 2. 3x3 Rule-of-Thirds grid
    final gridPaint = Paint()
      ..color = colors.textPrimary.withValues(alpha: isDragging ? 0.45 : 0.22)
      ..strokeWidth = 1.0;
    for (var i = 1; i <= 2; i++) {
      final gx = crop.left + crop.width * (i / 3);
      final gy = crop.top + crop.height * (i / 3);
      canvas.drawLine(Offset(gx, crop.top), Offset(gx, crop.bottom), gridPaint);
      canvas.drawLine(Offset(crop.left, gy), Offset(crop.right, gy), gridPaint);
    }

    // 3. Outer border frame
    canvas.drawRect(
      crop,
      Paint()
        ..color = colors.textPrimary.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // 4. Visible L-shaped corner brackets (24dp arms, accent colored when dragging)
    final handlePaint = Paint()
      ..color = isDragging ? colors.accentPrimary : colors.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    const arm = 22.0;
    // Top-left
    canvas.drawLine(crop.topLeft, crop.topLeft + const Offset(arm, 0), handlePaint);
    canvas.drawLine(crop.topLeft, crop.topLeft + const Offset(0, arm), handlePaint);
    // Top-right
    canvas.drawLine(crop.topRight, crop.topRight + const Offset(-arm, 0), handlePaint);
    canvas.drawLine(crop.topRight, crop.topRight + const Offset(0, arm), handlePaint);
    // Bottom-left
    canvas.drawLine(crop.bottomLeft, crop.bottomLeft + const Offset(arm, 0), handlePaint);
    canvas.drawLine(crop.bottomLeft, crop.bottomLeft + const Offset(0, -arm), handlePaint);
    // Bottom-right
    canvas.drawLine(crop.bottomRight, crop.bottomRight + const Offset(-arm, 0), handlePaint);
    canvas.drawLine(crop.bottomRight, crop.bottomRight + const Offset(0, -arm), handlePaint);

    // 5. Midpoint edge bars
    const edgeBar = 16.0;
    final midX = crop.center.dx;
    final midY = crop.center.dy;
    canvas.drawLine(
      Offset(midX - edgeBar / 2, crop.top),
      Offset(midX + edgeBar / 2, crop.top),
      handlePaint,
    );
    canvas.drawLine(
      Offset(midX - edgeBar / 2, crop.bottom),
      Offset(midX + edgeBar / 2, crop.bottom),
      handlePaint,
    );
    canvas.drawLine(
      Offset(crop.left, midY - edgeBar / 2),
      Offset(crop.left, midY + edgeBar / 2),
      handlePaint,
    );
    canvas.drawLine(
      Offset(crop.right, midY - edgeBar / 2),
      Offset(crop.right, midY + edgeBar / 2),
      handlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropBoxOverlayPainter oldDelegate) {
    return oldDelegate.cropRectNormalized != cropRectNormalized ||
        oldDelegate.colors != colors ||
        oldDelegate.isDragging != isDragging;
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
