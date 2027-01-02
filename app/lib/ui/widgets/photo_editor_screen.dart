import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/kopi_mochi_stickers.dart';
import 'photo_studio_filters.dart';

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

enum _StudioTool { crop, text, draw, filter, sticker }

enum _BrushKind {
  pen('Pen', Icons.edit_rounded),
  arrow('Panah', Icons.north_east_rounded),
  highlighter('Stabilo', Icons.border_color_rounded),
  neon('Neon', Icons.auto_awesome_rounded),
  chalk('Kapur', Icons.grain_rounded),
  eraser('Hapus', Icons.cleaning_services_rounded);

  const _BrushKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _IgFontStyle {
  modern('Modern'),
  classic('Classic'),
  neon('Neon'),
  typewriter('Typewriter'),
  bold('Bold'),
  handwriting('Tulisan');

  const _IgFontStyle(this.label);
  final String label;
}

enum _IgTextBgMode {
  plain('Polos'),
  solid('Solid'),
  frosted('Frosted'),
  invert('Invert');

  const _IgTextBgMode(this.label);
  final String label;
}

enum _OverlayKind { text, mascotSticker, clock, dateStamp, location, photoCutout, emoji }

enum _CutoutShape {
  square('Kotak'),
  circle('Bulat'),
  heart('Hati'),
  polaroid('Polaroid');

  const _CutoutShape(this.label);
  final String label;
}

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
    required this.brush,
  });

  final List<Offset> points;
  final Color color;
  final double width;
  final _BrushKind brush;
}

class _StudioOverlay {
  _StudioOverlay({
    required this.id,
    required this.kind,
    required this.position,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.text = '',
    this.color = Colors.white,
    this.fontSize = 26,
    this.fontStyle = _IgFontStyle.modern,
    this.bgMode = _IgTextBgMode.solid,
    this.textAlign = TextAlign.center,
    this.sticker,
    this.clockVariant = 0,
    this.cutoutFile,
    this.cutoutShape = _CutoutShape.square,
  });

  final int id;
  final _OverlayKind kind;
  Offset position;
  double scale;
  double rotation;
  String text;
  Color color;
  double fontSize;
  _IgFontStyle fontStyle;
  _IgTextBgMode bgMode;
  TextAlign textAlign;
  final KopiMochiStickerSpec? sticker;
  int clockVariant; // 0 = Digital, 1 = Neon, 2 = Minimal Pill
  final File? cutoutFile;
  _CutoutShape cutoutShape;

  _StudioOverlay clone() => _StudioOverlay(
        id: id,
        kind: kind,
        position: position,
        scale: scale,
        rotation: rotation,
        text: text,
        color: color,
        fontSize: fontSize,
        fontStyle: fontStyle,
        bgMode: bgMode,
        textAlign: textAlign,
        sticker: sticker,
        clockVariant: clockVariant,
        cutoutFile: cutoutFile,
        cutoutShape: cutoutShape,
      );
}

class _EditorSnapshot {
  _EditorSnapshot({
    required this.strokes,
    required this.overlays,
  });

  final List<_DrawStroke> strokes;
  final List<_StudioOverlay> overlays;
}

/// **1:1 Full IG Stories x WhatsApp Photo Studio** for `ridhotasa` v1.3.0:
/// - **WhatsApp Interactive Crop Box** (4 L-corner brackets `56dp` hit zones,
///   4 edge bars, 65% dimmed mask, 3x3 grid, interior drag-to-move, 5 aspect
///   presets `Bebas/1:1/4:3/16:9/9:16`, Rotate 90°, **Flip Horizontal / Mirror**, Reset)
/// - **True IG Inline Text Tool**: tap canvas to type inline, vertical left Font Size
///   slider, 6 Font Styles, 4 Background Modes, Alignment, Eyedropper RGB sampler
/// - **True IG Draw Tool**: 5 Brushes (`Pen`, `Panah` auto-arrow, `Stabilo`, `Neon Glow`,
///   `Kapur`) + `Hapus` Eraser, Undo & Redo, Eyedropper
/// - **10 IG Color Filters + Light Adjustments** (`Cerah/Kontras/Saturasi/Hangat` + intensity)
/// - **Full IG Stickers**: Stiker Jam (tap cycles 3 styles), Date Stamp Film,
///   Lokasi/Cuaca Pill, Photo-on-Photo Cutout (tap cycles Kotak/Bulat/Hati/Polaroid),
///   12 Kopi & Mochi Stickers, Big Emoji
/// - **2-Finger Pinch + Rotate + Drag** with **Magnetic Center & Angle Snap Guides**
///   and red **Trash Drop-Zone**, plus true offscreen cropped PNG export!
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
  final GlobalKey _photoOnlyKey = GlobalKey();
  final TextEditingController _captionController = TextEditingController();
  final TextEditingController _inlineTextCtrl = TextEditingController();
  final FocusNode _inlineTextFocus = FocusNode();

  _StudioTool _tool = _StudioTool.crop;
  late CropAspectPreset _aspectPreset;
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  bool _capturing = false;

  // Interactive WhatsApp Crop Box (normalized 0..1)
  Rect _cropRect = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
  _CropHandle _activeHandle = _CropHandle.none;
  bool _isDraggingCrop = false;
  Size _lastStageSize = const Size(320, 320);

  // Filters & Light Adjustments
  PhotoFilterPreset _filterPreset = PhotoFilterPreset.asli;
  double _filterIntensity = 1.0;
  PhotoLightAdjustments _adjust = const PhotoLightAdjustments();
  bool _showAdjustSubpanel = false;

  // Draw Tool (5 brushes + eraser)
  _BrushKind _brush = _BrushKind.pen;
  double _strokeWidth = 5.0;
  Color _activeColor = Colors.white;
  bool _colorInitialized = false;

  // Eyedropper Pixel Sampler
  bool _eyedropperActive = false;
  Offset? _eyedropperPos;
  Color? _eyedropperSampled;
  ByteData? _eyedropperRgba;
  int _eyedropperImgW = 0;
  int _eyedropperImgH = 0;

  // Inline IG Text Editor state
  bool _inlineTextOpen = false;
  int? _editingTextOverlayId;
  double _inlineFontSize = 28.0;
  _IgFontStyle _inlineFontStyle = _IgFontStyle.modern;
  _IgTextBgMode _inlineBgMode = _IgTextBgMode.solid;
  TextAlign _inlineAlign = TextAlign.center;

  // Strokes, Overlays & Undo/Redo stacks
  final List<_DrawStroke> _strokes = <_DrawStroke>[];
  _DrawStroke? _activeStroke;
  final List<_StudioOverlay> _overlays = <_StudioOverlay>[];
  final List<_EditorSnapshot> _undoStack = <_EditorSnapshot>[];
  final List<_EditorSnapshot> _redoStack = <_EditorSnapshot>[];
  int _overlaySeq = 0;

  // 2-Finger Gesture + Magnetic Snap + Trash Zone state
  int? _activeGestureOverlayId;
  Offset _gestureStartFocal = Offset.zero;
  Offset _overlayStartPos = Offset.zero;
  double _overlayStartScale = 1.0;
  double _overlayStartRot = 0.0;
  bool _snapCenterX = false;
  bool _snapCenterY = false;
  bool _snapAngle = false;
  bool _overTrashZone = false;

  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _aspectPreset =
        widget.mode.lockSquare ? CropAspectPreset.square : CropAspectPreset.free;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_colorInitialized) {
      _activeColor = Colors.white;
      _colorInitialized = true;
    }
  }

  @override
  void dispose() {
    _captionController.dispose();
    _inlineTextCtrl.dispose();
    _inlineTextFocus.dispose();
    super.dispose();
  }

  List<Color> _swatches(AppColorsExtension c) => <Color>[
        Colors.white,
        Colors.black,
        c.accentPrimary,
        c.accentPartner,
        c.statusOnline,
        c.mascotStar,
        c.statusDanger,
        Colors.cyanAccent,
        Colors.amber,
        Colors.deepPurpleAccent,
      ];

  void _pushUndoSnapshot() {
    _undoStack.add(
      _EditorSnapshot(
        strokes: _strokes
            .map(
              (s) => _DrawStroke(
                points: List<Offset>.from(s.points),
                color: s.color,
                width: s.width,
                brush: s.brush,
              ),
            )
            .toList(growable: false),
        overlays: _overlays.map((o) => o.clone()).toList(growable: false),
      ),
    );
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _redoStack.add(
      _EditorSnapshot(
        strokes: _strokes
            .map(
              (s) => _DrawStroke(
                points: List<Offset>.from(s.points),
                color: s.color,
                width: s.width,
                brush: s.brush,
              ),
            )
            .toList(growable: false),
        overlays: _overlays.map((o) => o.clone()).toList(growable: false),
      ),
    );
    final prev = _undoStack.removeLast();
    setState(() {
      _strokes
        ..clear()
        ..addAll(prev.strokes);
      _overlays
        ..clear()
        ..addAll(prev.overlays);
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _undoStack.add(
      _EditorSnapshot(
        strokes: _strokes
            .map(
              (s) => _DrawStroke(
                points: List<Offset>.from(s.points),
                color: s.color,
                width: s.width,
                brush: s.brush,
              ),
            )
            .toList(growable: false),
        overlays: _overlays.map((o) => o.clone()).toList(growable: false),
      ),
    );
    final next = _redoStack.removeLast();
    setState(() {
      _strokes
        ..clear()
        ..addAll(next.strokes);
      _overlays
        ..clear()
        ..addAll(next.overlays);
    });
  }

  // ---------------------------------------------------------------------------
  // Crop & Transform Helpers
  // ---------------------------------------------------------------------------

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

  void _toggleMirror() {
    HapticFeedback.selectionClick();
    setState(() => _flipHorizontal = !_flipHorizontal);
  }

  void _resetAll() {
    HapticFeedback.mediumImpact();
    _pushUndoSnapshot();
    setState(() {
      _quarterTurns = 0;
      _flipHorizontal = false;
      _filterPreset = PhotoFilterPreset.asli;
      _filterIntensity = 1.0;
      _adjust = const PhotoLightAdjustments();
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

  _CropHandle _hitTestCropHandle(Offset localPos, Size stageSize) {
    final rect = Rect.fromLTRB(
      _cropRect.left * stageSize.width,
      _cropRect.top * stageSize.height,
      _cropRect.right * stageSize.width,
      _cropRect.bottom * stageSize.height,
    );
    const hitRadius = 28.0; // 56x56dp generous corner hit zone

    if ((localPos - rect.topLeft).distance <= hitRadius) {
      return _CropHandle.topLeft;
    }
    if ((localPos - rect.topRight).distance <= hitRadius) {
      return _CropHandle.topRight;
    }
    if ((localPos - rect.bottomLeft).distance <= hitRadius) {
      return _CropHandle.bottomLeft;
    }
    if ((localPos - rect.bottomRight).distance <= hitRadius) {
      return _CropHandle.bottomRight;
    }
    if ((localPos.dy - rect.top).abs() <= 20 &&
        localPos.dx >= rect.left &&
        localPos.dx <= rect.right) {
      return _CropHandle.top;
    }
    if ((localPos.dy - rect.bottom).abs() <= 20 &&
        localPos.dx >= rect.left &&
        localPos.dx <= rect.right) {
      return _CropHandle.bottom;
    }
    if ((localPos.dx - rect.left).abs() <= 20 &&
        localPos.dy >= rect.top &&
        localPos.dy <= rect.bottom) {
      return _CropHandle.left;
    }
    if ((localPos.dx - rect.right).abs() <= 20 &&
        localPos.dy >= rect.top &&
        localPos.dy <= rect.bottom) {
      return _CropHandle.right;
    }
    if (rect.contains(localPos)) {
      return _CropHandle.move;
    }
    return _CropHandle.none;
  }

  void _updateCropFromDrag(Offset delta, Size stageSize) {
    if (_activeHandle == _CropHandle.none ||
        stageSize.width <= 0 ||
        stageSize.height <= 0) {
      return;
    }
    final dx = delta.dx / stageSize.width;
    final dy = delta.dy / stageSize.height;
    const minSize = 0.22;

    var left = _cropRect.left;
    var top = _cropRect.top;
    var right = _cropRect.right;
    var bottom = _cropRect.bottom;

    if (_activeHandle == _CropHandle.move) {
      final w = right - left;
      final h = bottom - top;
      left = (left + dx).clamp(0.0, 1.0 - w);
      top = (top + dy).clamp(0.0, 1.0 - h);
      setState(() => _cropRect = Rect.fromLTWH(left, top, w, h));
      return;
    }

    switch (_activeHandle) {
      case _CropHandle.topLeft:
        left = (left + dx).clamp(0.0, right - minSize);
        top = (top + dy).clamp(0.0, bottom - minSize);
      case _CropHandle.topRight:
        right = (right + dx).clamp(left + minSize, 1.0);
        top = (top + dy).clamp(0.0, bottom - minSize);
      case _CropHandle.bottomLeft:
        left = (left + dx).clamp(0.0, right - minSize);
        bottom = (bottom + dy).clamp(top + minSize, 1.0);
      case _CropHandle.bottomRight:
        right = (right + dx).clamp(left + minSize, 1.0);
        bottom = (bottom + dy).clamp(top + minSize, 1.0);
      case _CropHandle.top:
        top = (top + dy).clamp(0.0, bottom - minSize);
      case _CropHandle.bottom:
        bottom = (bottom + dy).clamp(top + minSize, 1.0);
      case _CropHandle.left:
        left = (left + dx).clamp(0.0, right - minSize);
      case _CropHandle.right:
        right = (right + dx).clamp(left + minSize, 1.0);
      case _CropHandle.move:
      case _CropHandle.none:
        break;
    }

    final targetRatio = _aspectPreset.aspectRatio;
    if (targetRatio != null) {
      final pxW = (right - left) * stageSize.width;
      final targetPxH = pxW / targetRatio;
      final normH = targetPxH / stageSize.height;
      if (_activeHandle == _CropHandle.topLeft ||
          _activeHandle == _CropHandle.topRight ||
          _activeHandle == _CropHandle.top) {
        top = (bottom - normH).clamp(0.0, bottom - minSize);
      } else {
        bottom = (top + normH).clamp(top + minSize, 1.0);
      }
      final clampedPxH = (bottom - top) * stageSize.height;
      final clampedNormW = (clampedPxH * targetRatio) / stageSize.width;
      if (_activeHandle == _CropHandle.topLeft ||
          _activeHandle == _CropHandle.bottomLeft ||
          _activeHandle == _CropHandle.left) {
        left = (right - clampedNormW).clamp(0.0, right - minSize);
      } else {
        right = (left + clampedNormW).clamp(left + minSize, 1.0);
      }
    }

    setState(() => _cropRect = Rect.fromLTRB(left, top, right, bottom));
  }

  // ---------------------------------------------------------------------------
  // Eyedropper Pixel Sampler (samples actual RGB pixel from rendered photo!)
  // ---------------------------------------------------------------------------

  Future<void> _activateEyedropper() async {
    HapticFeedback.selectionClick();
    try {
      final boundary = _photoOnlyKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final img = await boundary.toImage(pixelRatio: 1.0);
        final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (mounted && rgba != null) {
          setState(() {
            _eyedropperRgba = rgba;
            _eyedropperImgW = img.width;
            _eyedropperImgH = img.height;
            _eyedropperActive = true;
            _eyedropperPos = Offset(
              _lastStageSize.width / 2,
              _lastStageSize.height / 2,
            );
            _eyedropperSampled = _sampleRgbaAt(_eyedropperPos!);
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _eyedropperActive = true;
        _eyedropperPos = Offset(
          _lastStageSize.width / 2,
          _lastStageSize.height / 2,
        );
        _eyedropperSampled = _activeColor;
      });
    }
  }

  Color _sampleRgbaAt(Offset localPos) {
    final data = _eyedropperRgba;
    if (data == null ||
        _eyedropperImgW <= 0 ||
        _eyedropperImgH <= 0 ||
        _lastStageSize.width <= 0 ||
        _lastStageSize.height <= 0) {
      return _activeColor;
    }
    final normX = (localPos.dx / _lastStageSize.width).clamp(0.0, 0.999);
    final normY = (localPos.dy / _lastStageSize.height).clamp(0.0, 0.999);
    final px = (normX * _eyedropperImgW).floor();
    final py = (normY * _eyedropperImgH).floor();
    final idx = (py * _eyedropperImgW + px) * 4;
    if (idx < 0 || idx + 3 >= data.lengthInBytes) return _activeColor;
    final r = data.getUint8(idx);
    final g = data.getUint8(idx + 1);
    final b = data.getUint8(idx + 2);
    return Color.fromARGB(255, r, g, b);
  }

  void _finishEyedropper() {
    final sampled = _eyedropperSampled;
    HapticFeedback.mediumImpact();
    setState(() {
      if (sampled != null) _activeColor = sampled;
      _eyedropperActive = false;
      _eyedropperPos = null;
    });
  }

  // ---------------------------------------------------------------------------
  // True IG Inline Text Editor
  // ---------------------------------------------------------------------------

  void _openInlineTextEditor({_StudioOverlay? existing}) {
    HapticFeedback.selectionClick();
    if (existing != null) {
      _editingTextOverlayId = existing.id;
      _inlineTextCtrl.text = existing.text;
      _inlineFontSize = existing.fontSize;
      _inlineFontStyle = existing.fontStyle;
      _inlineBgMode = existing.bgMode;
      _inlineAlign = existing.textAlign;
      _activeColor = existing.color;
    } else {
      _editingTextOverlayId = null;
      _inlineTextCtrl.clear();
      _inlineFontSize = 28.0;
    }
    setState(() {
      _tool = _StudioTool.text;
      _inlineTextOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineTextFocus.requestFocus();
    });
  }

  void _commitInlineText() {
    final text = _inlineTextCtrl.text.trim();
    if (text.isNotEmpty) {
      _pushUndoSnapshot();
      if (_editingTextOverlayId != null) {
        final idx = _overlays.indexWhere((o) => o.id == _editingTextOverlayId);
        if (idx != -1) {
          final item = _overlays[idx];
          item.text = text;
          item.color = _activeColor;
          item.fontSize = _inlineFontSize;
          item.fontStyle = _inlineFontStyle;
          item.bgMode = _inlineBgMode;
          item.textAlign = _inlineAlign;
        }
      } else {
        _overlays.add(
          _StudioOverlay(
            id: ++_overlaySeq,
            kind: _OverlayKind.text,
            position: Offset(
              _lastStageSize.width * 0.5,
              _lastStageSize.height * 0.45,
            ),
            text: text,
            color: _activeColor,
            fontSize: _inlineFontSize,
            fontStyle: _inlineFontStyle,
            bgMode: _inlineBgMode,
            textAlign: _inlineAlign,
          ),
        );
      }
    }
    _inlineTextFocus.unfocus();
    setState(() {
      _inlineTextOpen = false;
      _editingTextOverlayId = null;
    });
  }

  // ---------------------------------------------------------------------------
  // Full IG Sticker Drawer (Jam, Date Stamp, Lokasi, Photo Cutout, Mascots, Emoji)
  // ---------------------------------------------------------------------------

  Future<void> _openStickerDrawer() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final c = ctx.colors;
        final s = ctx.space;
        final t = ctx.text;
        const quickEmojis = <String>[
          '❤️', '🥺', '🥰', '✨', '🌙', '☕', '🍓', '🎬', '🫶', '🔥', '😂', '🤍',
        ];
        const quickLocations = <String>[
          'Jakarta \u00B7 Cerah',
          'Hujan Rintik',
          'Kangen Kamu',
          'Lagi Nobar',
          'Kopi Sore',
          'Mode Tidur',
        ];

        return SafeArea(
          child: SizedBox(
            height: math.min(540, MediaQuery.sizeOf(ctx).height * 0.72),
            child: ListView(
              padding: EdgeInsets.all(s.md),
              children: [
                Text('Stiker Studio', style: t.titleMd),
                SizedBox(height: s.xs),
                Text('STIKER INTERAKTIF IG', style: t.overline),
                SizedBox(height: s.xs),
                Wrap(
                  spacing: s.xs,
                  runSpacing: s.xs,
                  children: [
                    ActionChip(
                      avatar: Icon(
                        Icons.schedule_rounded,
                        size: 18,
                        color: c.accentPrimary,
                      ),
                      label: Text(
                        'Jam ${DateFormat('HH:mm').format(DateTime.now())}',
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _addClockSticker();
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(
                        Icons.camera_roll_outlined,
                        size: 18,
                        color: Colors.amber,
                      ),
                      label: Text(
                        "Date '${DateFormat('yy MM dd').format(DateTime.now())}",
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _addDateStampSticker();
                      },
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 18,
                        color: c.accentPartner,
                      ),
                      label: const Text('Foto Potongan'),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _pickPhotoCutoutSticker();
                      },
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.location_on_outlined,
                        size: 18,
                        color: c.statusOnline,
                      ),
                      label: const Text('Lokasi Custom'),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _promptLocationSticker();
                      },
                    ),
                  ],
                ),
                SizedBox(height: s.sm),
                Text('LOKASI & SUASANA CEPAT', style: t.overline),
                SizedBox(height: s.xs),
                Wrap(
                  spacing: s.xs,
                  runSpacing: s.xs,
                  children: quickLocations
                      .map(
                        (loc) => ActionChip(
                          label: Text(loc),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _addLocationSticker(loc);
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
                SizedBox(height: s.md),
                Text('KOPI & MOCHI (12 STIKER)', style: t.overline),
                SizedBox(height: s.xs),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: kKopiMochiStickers.length,
                  itemBuilder: (_, idx) {
                    final spec = kKopiMochiStickers[idx];
                    return InkWell(
                      borderRadius: s.radiusMd,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _pushUndoSnapshot();
                        setState(() {
                          _overlays.add(
                            _StudioOverlay(
                              id: ++_overlaySeq,
                              kind: _OverlayKind.mascotSticker,
                              position: Offset(
                                _lastStageSize.width * 0.5,
                                _lastStageSize.height * 0.5,
                              ),
                              sticker: spec,
                            ),
                          );
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          borderRadius: s.radiusMd,
                          border: Border.all(color: c.borderHairline),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: KopiMochiStickerWidget(spec: spec, size: 44),
                            ),
                            Text(
                              spec.label,
                              style: t.overline.copyWith(fontSize: 9.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                SizedBox(height: s.md),
                Text('EMOJI BESAR', style: t.overline),
                SizedBox(height: s.xs),
                Wrap(
                  spacing: s.xs,
                  runSpacing: s.xs,
                  children: quickEmojis
                      .map(
                        (e) => InkWell(
                          borderRadius: s.radiusMd,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _pushUndoSnapshot();
                            setState(() {
                              _overlays.add(
                                _StudioOverlay(
                                  id: ++_overlaySeq,
                                  kind: _OverlayKind.emoji,
                                  position: Offset(
                                    _lastStageSize.width * 0.5,
                                    _lastStageSize.height * 0.5,
                                  ),
                                  text: e,
                                  fontSize: 48,
                                ),
                              );
                            });
                          },
                          child: Container(
                            width: 48,
                            height: 48,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c.bgSurface,
                              borderRadius: s.radiusMd,
                              border: Border.all(color: c.borderHairline),
                            ),
                            child: Text(
                              e,
                              style: const TextStyle(fontSize: 26),
                            ),
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _addClockSticker() {
    _pushUndoSnapshot();
    setState(() {
      _overlays.add(
        _StudioOverlay(
          id: ++_overlaySeq,
          kind: _OverlayKind.clock,
          position: Offset(
            _lastStageSize.width * 0.5,
            _lastStageSize.height * 0.28,
          ),
          text: DateFormat('HH:mm').format(DateTime.now()),
        ),
      );
    });
  }

  void _addDateStampSticker() {
    _pushUndoSnapshot();
    setState(() {
      _overlays.add(
        _StudioOverlay(
          id: ++_overlaySeq,
          kind: _OverlayKind.dateStamp,
          position: Offset(
            _lastStageSize.width * 0.72,
            _lastStageSize.height * 0.82,
          ),
          text: "'${DateFormat('yy MM dd').format(DateTime.now())}",
        ),
      );
    });
  }

  void _addLocationSticker(String text) {
    _pushUndoSnapshot();
    setState(() {
      _overlays.add(
        _StudioOverlay(
          id: ++_overlaySeq,
          kind: _OverlayKind.location,
          position: Offset(
            _lastStageSize.width * 0.5,
            _lastStageSize.height * 0.22,
          ),
          text: text,
        ),
      );
    });
  }

  Future<void> _promptLocationSticker() async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stiker Lokasi / Cuaca'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'mis. Bandung · 23°C Cerah',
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
            child: const Text('Pasang'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.trim().isNotEmpty && mounted) {
      _addLocationSticker(res.trim());
    }
  }

  Future<void> _pickPhotoCutoutSticker() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 960,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    _pushUndoSnapshot();
    setState(() {
      _overlays.add(
        _StudioOverlay(
          id: ++_overlaySeq,
          kind: _OverlayKind.photoCutout,
          position: Offset(
            _lastStageSize.width * 0.5,
            _lastStageSize.height * 0.5,
          ),
          cutoutFile: File(picked.path),
          cutoutShape: _CutoutShape.polaroid,
        ),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // True Offscreen Cropped PNG Export
  // ---------------------------------------------------------------------------

  Future<void> _exportAndReturn() async {
    if (_exporting) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _exporting = true;
      _capturing = true;
      _inlineTextOpen = false;
      _eyedropperActive = false;
    });

    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final boundary = _stageCaptureKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      File outFile = widget.imageFile;

      if (boundary != null) {
        final fullImage = await boundary.toImage(pixelRatio: 2.4);
        final srcRect = Rect.fromLTRB(
          (_cropRect.left * fullImage.width).clamp(0.0, fullImage.width - 2.0),
          (_cropRect.top * fullImage.height).clamp(0.0, fullImage.height - 2.0),
          (_cropRect.right * fullImage.width).clamp(2.0, fullImage.width.toDouble()),
          (_cropRect.bottom * fullImage.height).clamp(2.0, fullImage.height.toDouble()),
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
        final bytes = await cropped.toByteData(format: ui.ImageByteFormat.png);

        if (bytes != null) {
          final tempDir = await getTemporaryDirectory();
          final path =
              '${tempDir.path}${Platform.pathSeparator}ridhotasa_studio_${DateTime.now().millisecondsSinceEpoch}.png';
          outFile = await File(path).writeAsBytes(
            bytes.buffer.asUint8List(),
            flush: true,
          );
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop(
        PhotoEditorResult(
          file: outFile,
          caption: _captionController.text.trim(),
          cropRectNormalized: _cropRect,
          quarterTurns: _quarterTurns,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop(
        PhotoEditorResult(
          file: widget.imageFile,
          caption: _captionController.text.trim(),
          cropRectNormalized: _cropRect,
          quarterTurns: _quarterTurns,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _capturing = false;
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Text Style Builder (6 IG Font Styles + 4 Background Modes)
  // ---------------------------------------------------------------------------

  TextStyle _igTextStyle(_IgFontStyle style, double fontSize, Color color) {
    final base = switch (style) {
      _IgFontStyle.modern => TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: color,
        ),
      _IgFontStyle.classic => TextStyle(
          fontFamily: 'Georgia',
          fontFamilyFallback: const ['serif'],
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      _IgFontStyle.neon => TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: Colors.white,
          shadows: [
            Shadow(color: color, blurRadius: 14),
            Shadow(color: color, blurRadius: 28),
          ],
        ),
      _IgFontStyle.typewriter => TextStyle(
          fontFamily: 'monospace',
          fontFamilyFallback: const ['Consolas', 'Roboto Mono', 'monospace'],
          fontSize: fontSize * 0.88,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
          color: color,
        ),
      _IgFontStyle.bold => TextStyle(
          fontSize: fontSize * 1.05,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.4,
          color: color,
        ),
      _IgFontStyle.handwriting => TextStyle(
          fontFamily: 'Georgia',
          fontFamilyFallback: const ['cursive', 'serif'],
          fontStyle: FontStyle.italic,
          fontSize: fontSize * 1.04,
          fontWeight: FontWeight.w500,
          color: color,
        ),
    };
    return base;
  }

  Widget _buildStyledTextPill({
    required String text,
    required Color color,
    required double fontSize,
    required _IgFontStyle fontStyle,
    required _IgTextBgMode bgMode,
    required TextAlign textAlign,
  }) {
    final display = fontStyle == _IgFontStyle.bold ? text.toUpperCase() : text;
    final lum = color.computeLuminance();
    final contrastFg = lum > 0.55 ? Colors.black : Colors.white;

    return switch (bgMode) {
      _IgTextBgMode.plain => Text(
          display,
          textAlign: textAlign,
          style: _igTextStyle(fontStyle, fontSize, color).copyWith(
            shadows: fontStyle == _IgFontStyle.neon
                ? _igTextStyle(fontStyle, fontSize, color).shadows
                : [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.75),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
        ),
      _IgTextBgMode.solid => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            display,
            textAlign: textAlign,
            style: _igTextStyle(fontStyle, fontSize, contrastFg),
          ),
        ),
      _IgTextBgMode.frosted => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.56),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Text(
            display,
            textAlign: textAlign,
            style: _igTextStyle(fontStyle, fontSize, color),
          ),
        ),
      _IgTextBgMode.invert => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: contrastFg.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color, width: 2),
          ),
          child: Text(
            display,
            textAlign: textAlign,
            style: _igTextStyle(fontStyle, fontSize, color),
          ),
        ),
    };
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final combinedMatrix = buildCombinedColorMatrix(
      preset: _filterPreset,
      intensity: _filterIntensity,
      adjust: _adjust,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                // 1. Sleek Top Studio Bar
                _buildTopBar(context),

                // 2. Central Interactive Stage (Crop + Filters + Draw + 2-Finger Overlays)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: s.sm,
                      vertical: s.xs,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final stageW = constraints.maxWidth;
                        final stageH = constraints.maxHeight;
                        _lastStageSize = Size(stageW, stageH);

                        return Center(
                          child: SizedBox(
                            width: stageW,
                            height: stageH,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Capturable Stage (RepaintBoundary isolated)
                                RepaintBoundary(
                                  key: _stageCaptureKey,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      // 2a. Base Photo + Rotate + Flip + GPU ColorFilter
                                      RepaintBoundary(
                                        key: _photoOnlyKey,
                                        child: ColorFiltered(
                                          colorFilter: ColorFilter.matrix(
                                            combinedMatrix,
                                          ),
                                          child: Transform(
                                            alignment: Alignment.center,
                                            transform: Matrix4.diagonal3Values(
                                              _flipHorizontal ? -1.0 : 1.0,
                                              1.0,
                                              1.0,
                                            ),
                                            child: RotatedBox(
                                              quarterTurns: _quarterTurns,
                                              child: Image(
                                                image: widget
                                                        .imageProviderOverride ??
                                                    FileImage(widget.imageFile),
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) =>
                                                    ColoredBox(
                                                  color: c.bgSurface,
                                                  child: const Center(
                                                    child: Icon(
                                                      Icons
                                                          .broken_image_outlined,
                                                      color: Colors.white54,
                                                      size: 40,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                      // 2b. 5-Brush Freehand Draw Canvas
                                      CustomPaint(
                                        painter: _StudioStrokePainter(
                                          strokes: _strokes,
                                          activeStroke: _activeStroke,
                                        ),
                                        size: Size.infinite,
                                      ),

                                      // 2c. 2-Finger Gesturable Text & Sticker Overlays
                                      ..._overlays.map(
                                        (item) => _buildOverlayWidget(
                                          context,
                                          item,
                                          Size(stageW, stageH),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // 2d. Magnetic Snap Center & Angle Guides
                                if (!_capturing &&
                                    (_snapCenterX ||
                                        _snapCenterY ||
                                        _snapAngle))
                                  IgnorePointer(
                                    child: CustomPaint(
                                      painter: _MagneticSnapGuidePainter(
                                        snapX: _snapCenterX,
                                        snapY: _snapCenterY,
                                        snapAngle: _snapAngle,
                                        accent: c.accentPrimary,
                                      ),
                                      size: Size.infinite,
                                    ),
                                  ),

                                // 2e. Interactive Tool Gesture Layer (Crop / Draw / Tap-to-Text / Eyedropper)
                                if (!_capturing && _eyedropperActive)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onPanDown: (d) => setState(() {
                                        _eyedropperPos = d.localPosition;
                                        _eyedropperSampled =
                                            _sampleRgbaAt(d.localPosition);
                                      }),
                                      onPanUpdate: (d) => setState(() {
                                        _eyedropperPos = d.localPosition;
                                        _eyedropperSampled =
                                            _sampleRgbaAt(d.localPosition);
                                      }),
                                      onPanEnd: (_) => _finishEyedropper(),
                                      onTapUp: (d) {
                                        _eyedropperSampled =
                                            _sampleRgbaAt(d.localPosition);
                                        _finishEyedropper();
                                      },
                                      child: Stack(
                                        children: [
                                          if (_eyedropperPos != null)
                                            Positioned(
                                              left: (_eyedropperPos!.dx - 28)
                                                  .clamp(0.0, stageW - 56),
                                              top: (_eyedropperPos!.dy - 72)
                                                  .clamp(0.0, stageH - 56),
                                              child: Container(
                                                width: 56,
                                                height: 56,
                                                decoration: BoxDecoration(
                                                  color: _eyedropperSampled ??
                                                      _activeColor,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 3,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                        alpha: 0.55,
                                                      ),
                                                      blurRadius: 12,
                                                    ),
                                                  ],
                                                ),
                                                child: const Icon(
                                                  Icons.colorize_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  )
                                else if (!_capturing &&
                                    _tool == _StudioTool.crop)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onPanStart: (details) {
                                        final hit = _hitTestCropHandle(
                                          details.localPosition,
                                          Size(stageW, stageH),
                                        );
                                        if (hit != _CropHandle.none) {
                                          HapticFeedback.selectionClick();
                                          setState(() {
                                            _activeHandle = hit;
                                            _isDraggingCrop = true;
                                          });
                                        }
                                      },
                                      onPanUpdate: (details) {
                                        _updateCropFromDrag(
                                          details.delta,
                                          Size(stageW, stageH),
                                        );
                                      },
                                      onPanEnd: (_) => setState(() {
                                        _activeHandle = _CropHandle.none;
                                        _isDraggingCrop = false;
                                      }),
                                      child: CustomPaint(
                                        painter: _CropBoxOverlayPainter(
                                          cropRectNormalized: _cropRect,
                                          accent: c.accentPrimary,
                                          dragging: _isDraggingCrop,
                                        ),
                                      ),
                                    ),
                                  )
                                else if (!_capturing &&
                                    _tool == _StudioTool.draw)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onPanStart: (d) {
                                        if (_brush == _BrushKind.eraser) {
                                          _eraseNear(d.localPosition);
                                          return;
                                        }
                                        _pushUndoSnapshot();
                                        setState(() {
                                          _activeStroke = _DrawStroke(
                                            points: <Offset>[d.localPosition],
                                            color: _activeColor,
                                            width: _strokeWidth,
                                            brush: _brush,
                                          );
                                        });
                                      },
                                      onPanUpdate: (d) {
                                        if (_brush == _BrushKind.eraser) {
                                          _eraseNear(d.localPosition);
                                          return;
                                        }
                                        setState(() {
                                          _activeStroke?.points
                                              .add(d.localPosition);
                                        });
                                      },
                                      onPanEnd: (_) {
                                        if (_activeStroke != null) {
                                          setState(() {
                                            _strokes.add(_activeStroke!);
                                            _activeStroke = null;
                                          });
                                        }
                                      },
                                      child: const SizedBox.expand(),
                                    ),
                                  )
                                else if (!_capturing &&
                                    _tool == _StudioTool.text &&
                                    !_inlineTextOpen)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onTap: () => _openInlineTextEditor(),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),

                                // 2f. Red Trash Drop-Zone while dragging overlays
                                if (!_capturing &&
                                    _activeGestureOverlayId != null)
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 140),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: _overTrashZone ? 20 : 14,
                                          vertical: _overTrashZone ? 12 : 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _overTrashZone
                                              ? c.statusDanger
                                              : c.statusDanger
                                                  .withValues(alpha: 0.78),
                                          borderRadius: s.radiusPill,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.delete_outline_rounded,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                            SizedBox(width: s.xxs),
                                            Text(
                                              AppCopy.trashDropHint,
                                              style: t.labelSm.copyWith(
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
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

                // 3. Context-Sensitive Tool Control Strip
                _buildToolControls(context),

                // 4. Bottom Caption + Primary Submit Bar
                _buildBottomActionBar(context),
              ],
            ),

            // 5. Full-Screen Inline IG Text Editor Overlay (with Left Font-Size Slider!)
            if (_inlineTextOpen) _buildInlineTextOverlay(context),
          ],
        ),
      ),
    );
  }

  void _eraseNear(Offset pt) {
    final radius = (_strokeWidth * 2.6).clamp(18.0, 44.0);
    final hitIdx = _strokes.lastIndexWhere(
      (stroke) => stroke.points.any((p) => (p - pt).distance <= radius),
    );
    if (hitIdx != -1) {
      _pushUndoSnapshot();
      HapticFeedback.selectionClick();
      setState(() => _strokes.removeAt(hitIdx));
    }
  }

  // ---------------------------------------------------------------------------
  // Top Studio Bar
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(BuildContext context) {
    final c = context.colors;
    final s = context.space;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: s.xs, vertical: s.xxs),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Tutup editor',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ToolPill(
                    icon: Icons.crop_rounded,
                    label: 'Potong',
                    selected: _tool == _StudioTool.crop,
                    onTap: () => setState(() {
                      _tool = _StudioTool.crop;
                      _eyedropperActive = false;
                    }),
                  ),
                  SizedBox(width: s.xxs),
                  _ToolPill(
                    icon: Icons.text_fields_rounded,
                    label: 'Teks',
                    selected: _tool == _StudioTool.text,
                    onTap: () => _openInlineTextEditor(),
                  ),
                  SizedBox(width: s.xxs),
                  _ToolPill(
                    icon: Icons.brush_rounded,
                    label: 'Gambar',
                    selected: _tool == _StudioTool.draw,
                    onTap: () => setState(() {
                      _tool = _StudioTool.draw;
                      _eyedropperActive = false;
                    }),
                  ),
                  SizedBox(width: s.xxs),
                  _ToolPill(
                    icon: Icons.auto_fix_high_rounded,
                    label: 'Filter',
                    selected: _tool == _StudioTool.filter,
                    onTap: () => setState(() {
                      _tool = _StudioTool.filter;
                      _eyedropperActive = false;
                    }),
                  ),
                  SizedBox(width: s.xxs),
                  _ToolPill(
                    icon: Icons.emoji_emotions_outlined,
                    label: 'Stiker',
                    selected: _tool == _StudioTool.sticker,
                    onTap: () {
                      setState(() {
                        _tool = _StudioTool.sticker;
                        _eyedropperActive = false;
                      });
                      unawaited(_openStickerDrawer());
                    },
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Urungkan (Undo)',
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: Icon(
              Icons.undo_rounded,
              color: _undoStack.isEmpty ? Colors.white30 : Colors.white,
            ),
          ),
          IconButton(
            tooltip: 'Ulangi (Redo)',
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: Icon(
              Icons.redo_rounded,
              color: _redoStack.isEmpty ? Colors.white30 : c.accentPrimary,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Overlay Renderer with 2-Finger Pinch + Rotate + Drag + Magnetic Snap
  // ---------------------------------------------------------------------------

  Widget _buildOverlayWidget(
    BuildContext context,
    _StudioOverlay item,
    Size stageSize,
  ) {
    final c = context.colors;
    final t = context.text;

    Widget content;
    switch (item.kind) {
      case _OverlayKind.text:
        content = _buildStyledTextPill(
          text: item.text,
          color: item.color,
          fontSize: item.fontSize,
          fontStyle: item.fontStyle,
          bgMode: item.bgMode,
          textAlign: item.textAlign,
        );
      case _OverlayKind.mascotSticker:
        content = KopiMochiStickerWidget(spec: item.sticker!, size: 96);
      case _OverlayKind.emoji:
        content = Text(item.text, style: TextStyle(fontSize: item.fontSize));
      case _OverlayKind.clock:
        content = _buildClockSticker(item, c, t);
      case _OverlayKind.dateStamp:
        content = Text(
          item.text,
          style: t.monoLg.copyWith(
            color: Colors.amber,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.0,
            shadows: [
              Shadow(color: Colors.deepOrange.withValues(alpha: 0.9), blurRadius: 8),
            ],
          ),
        );
      case _OverlayKind.location:
        content = Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.location_on_rounded, size: 16, color: c.accentPrimary),
              const SizedBox(width: 4),
              Text(
                item.text,
                style: t.labelMd.copyWith(color: Colors.black87),
              ),
            ],
          ),
        );
      case _OverlayKind.photoCutout:
        content = _buildPhotoCutoutSticker(item);
    }

    return Positioned(
      left: item.position.dx,
      top: item.position.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateZ(item.rotation)
            ..scale(item.scale),
          child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              if (item.kind == _OverlayKind.text) {
                _openInlineTextEditor(existing: item);
              } else if (item.kind == _OverlayKind.clock) {
                setState(() => item.clockVariant = (item.clockVariant + 1) % 3);
              } else if (item.kind == _OverlayKind.photoCutout) {
                setState(() {
                  final nextIdx =
                      (item.cutoutShape.index + 1) % _CutoutShape.values.length;
                  item.cutoutShape = _CutoutShape.values[nextIdx];
                });
              }
            },
            onScaleStart: (details) {
              _pushUndoSnapshot();
              _activeGestureOverlayId = item.id;
              _gestureStartFocal = details.focalPoint;
              _overlayStartPos = item.position;
              _overlayStartScale = item.scale;
              _overlayStartRot = item.rotation;
              setState(() => _overTrashZone = false);
            },
            onScaleUpdate: (details) {
              final delta = details.focalPoint - _gestureStartFocal;
              var nextX =
                  (_overlayStartPos.dx + delta.dx).clamp(24.0, stageSize.width - 24);
              var nextY =
                  (_overlayStartPos.dy + delta.dy).clamp(24.0, stageSize.height - 24);

              // Magnetic Center X/Y Snap (within 8dp)
              final centerX = stageSize.width / 2;
              final centerY = stageSize.height / 2;
              final hitX = (nextX - centerX).abs() <= 8.0;
              final hitY = (nextY - centerY).abs() <= 8.0;
              if (hitX) {
                if (!_snapCenterX) HapticFeedback.selectionClick();
                nextX = centerX;
              }
              if (hitY) {
                if (!_snapCenterY) HapticFeedback.selectionClick();
                nextY = centerY;
              }

              // 2-Finger Pinch Scale & Angle Snap (0° / ±90°)
              final nextScale =
                  (_overlayStartScale * details.scale).clamp(0.45, 3.6);
              var nextRot = normalizeRadians(_overlayStartRot + details.rotation);
              var hitAngle = false;
              for (final snap in const [0.0, math.pi / 2, -math.pi / 2]) {
                if ((nextRot - snap).abs() < 0.07) {
                  if (!_snapAngle) HapticFeedback.selectionClick();
                  nextRot = snap;
                  hitAngle = true;
                  break;
                }
              }

              final nearTrash = nextY > stageSize.height - 58 &&
                  (nextX - centerX).abs() < 92;

              setState(() {
                item.position = Offset(nextX, nextY);
                item.scale = nextScale;
                item.rotation = nextRot;
                _snapCenterX = hitX;
                _snapCenterY = hitY;
                _snapAngle = hitAngle;
                _overTrashZone = nearTrash;
              });
            },
            onScaleEnd: (_) {
              if (_overTrashZone) {
                HapticFeedback.mediumImpact();
                setState(() {
                  _overlays.removeWhere((o) => o.id == item.id);
                });
              }
              setState(() {
                _activeGestureOverlayId = null;
                _snapCenterX = false;
                _snapCenterY = false;
                _snapAngle = false;
                _overTrashZone = false;
              });
            },
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _buildClockSticker(
    _StudioOverlay item,
    AppColorsExtension c,
    AppTypographyExtension t,
  ) {
    return switch (item.clockVariant) {
      0 => Text(
          item.text,
          style: t.displayLg.copyWith(
            fontSize: 38,
            color: Colors.white,
            fontWeight: FontWeight.w800,
            shadows: [
              Shadow(color: Colors.black.withValues(alpha: 0.65), blurRadius: 8),
            ],
          ),
        ),
      1 => Text(
          item.text,
          style: t.monoLg.copyWith(
            fontSize: 34,
            color: Colors.white,
            fontWeight: FontWeight.w700,
            shadows: [
              Shadow(color: c.accentPrimary, blurRadius: 16),
              Shadow(color: c.accentPrimary, blurRadius: 30),
            ],
          ),
        ),
      _ => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.68),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 16, color: c.accentPrimary),
              const SizedBox(width: 6),
              Text(
                item.text,
                style: t.monoMd.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
    };
  }

  Widget _buildPhotoCutoutSticker(_StudioOverlay item) {
    final file = item.cutoutFile;
    if (file == null) return const SizedBox.shrink();
    final img = Image.file(
      file,
      width: 112,
      height: 112,
      fit: BoxFit.cover,
    );

    return switch (item.cutoutShape) {
      _CutoutShape.square => Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 2.5),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(11.5), child: img),
        ),
      _CutoutShape.circle => Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
          ),
          child: ClipOval(child: img),
        ),
      _CutoutShape.heart => ClipPath(
          clipper: const HeartStickerClipper(),
          child: img,
        ),
      _CutoutShape.polaroid => Container(
          padding: const EdgeInsets.fromLTRB(7, 7, 7, 24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: img,
        ),
    };
  }

  // ---------------------------------------------------------------------------
  // Tool-Specific Control Strip
  // ---------------------------------------------------------------------------

  Widget _buildToolControls(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    if (_tool == _StudioTool.crop) {
      return Padding(
        padding: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...CropAspectPreset.values.map((preset) {
                    final selected = _aspectPreset == preset;
                    final disabled =
                        widget.mode.lockSquare && preset != CropAspectPreset.square;
                    return Padding(
                      padding: EdgeInsets.only(right: s.xs),
                      child: ChoiceChip(
                        label: Text(preset.label),
                        selected: selected,
                        onSelected: disabled
                            ? null
                            : (_) => _applyAspectPreset(preset, _lastStageSize),
                        selectedColor: c.accentSoft,
                        backgroundColor: c.bgSurface,
                        side: BorderSide(
                          color: selected ? c.accentPrimary : c.borderHairline,
                        ),
                        labelStyle: t.labelSm.copyWith(
                          color: disabled
                              ? c.textMuted
                              : selected
                                  ? c.accentPrimary
                                  : Colors.white,
                        ),
                      ),
                    );
                  }),
                  IconButton(
                    tooltip: 'Putar 90 derajat',
                    onPressed: _rotate90,
                    icon: const Icon(
                      Icons.rotate_90_degrees_cw_rounded,
                      color: Colors.white,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Balik Horizontal (Mirror)',
                    onPressed: _toggleMirror,
                    icon: Icon(
                      Icons.flip_rounded,
                      color: _flipHorizontal ? c.accentPrimary : Colors.white,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reset semua edit',
                    onPressed: _resetAll,
                    icon: const Icon(
                      Icons.restart_alt_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              AppCopy.cropHint,
              style: t.overline.copyWith(color: Colors.white60),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }

    if (_tool == _StudioTool.draw) {
      final swatches = _swatches(c);
      return Padding(
        padding: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 5 Brushes + Eraser
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _BrushKind.values.map((b) {
                  final sel = _brush == b;
                  return Padding(
                    padding: EdgeInsets.only(right: s.xs),
                    child: ChoiceChip(
                      avatar: Icon(
                        b.icon,
                        size: 16,
                        color: sel ? c.accentPrimary : Colors.white70,
                      ),
                      label: Text(b.label),
                      selected: sel,
                      onSelected: (_) => setState(() => _brush = b),
                      selectedColor: c.accentSoft,
                      backgroundColor: c.bgSurface,
                      labelStyle: t.labelSm.copyWith(
                        color: sel ? c.accentPrimary : Colors.white,
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
            ),
            // Brush Size Slider
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  child: Container(
                    width: _strokeWidth.clamp(4.0, 22.0),
                    height: _strokeWidth.clamp(4.0, 22.0),
                    decoration: BoxDecoration(
                      color: _activeColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: _strokeWidth,
                    min: 2.0,
                    max: 24.0,
                    activeColor: c.accentPrimary,
                    onChanged: (v) => setState(() => _strokeWidth = v),
                  ),
                ),
              ],
            ),
            // Eyedropper + 44dp Swatches
            _buildColorPaletteRow(context, swatches),
          ],
        ),
      );
    }

    if (_tool == _StudioTool.filter) {
      return Padding(
        padding: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('10 Filter IG'),
                  selected: !_showAdjustSubpanel,
                  onSelected: (_) => setState(() => _showAdjustSubpanel = false),
                  selectedColor: c.accentSoft,
                  backgroundColor: c.bgSurface,
                  labelStyle: t.labelSm.copyWith(
                    color: !_showAdjustSubpanel ? c.accentPrimary : Colors.white,
                  ),
                ),
                SizedBox(width: s.xs),
                ChoiceChip(
                  label: const Text('Atur Cahaya'),
                  selected: _showAdjustSubpanel,
                  onSelected: (_) => setState(() => _showAdjustSubpanel = true),
                  selectedColor: c.accentSoft,
                  backgroundColor: c.bgSurface,
                  labelStyle: t.labelSm.copyWith(
                    color: _showAdjustSubpanel ? c.accentPrimary : Colors.white,
                  ),
                ),
              ],
            ),
            SizedBox(height: s.xxs),
            if (!_showAdjustSubpanel) ...[
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: PhotoFilterPreset.values.length,
                  separatorBuilder: (_, __) => SizedBox(width: s.xs),
                  itemBuilder: (_, idx) {
                    final preset = PhotoFilterPreset.values[idx];
                    final sel = _filterPreset == preset;
                    return ChoiceChip(
                      label: Text(preset.label),
                      selected: sel,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _filterPreset = preset);
                      },
                      selectedColor: c.accentSoft,
                      backgroundColor: c.bgSurface,
                      labelStyle: t.labelSm.copyWith(
                        color: sel ? c.accentPrimary : Colors.white,
                      ),
                    );
                  },
                ),
              ),
              if (_filterPreset != PhotoFilterPreset.asli)
                Row(
                  children: [
                    Text(
                      'Intensitas ${(_filterIntensity * 100).round()}%',
                      style: t.overline.copyWith(color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _filterIntensity,
                        min: 0.0,
                        max: 1.0,
                        activeColor: c.accentPrimary,
                        onChanged: (v) => setState(() => _filterIntensity = v),
                      ),
                    ),
                  ],
                ),
            ] else
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LightSliderRow(
                    label: 'Cerah',
                    value: _adjust.brightness,
                    onChanged: (v) =>
                        setState(() => _adjust = _adjust.copyWith(brightness: v)),
                  ),
                  _LightSliderRow(
                    label: 'Kontras',
                    value: _adjust.contrast,
                    onChanged: (v) =>
                        setState(() => _adjust = _adjust.copyWith(contrast: v)),
                  ),
                  _LightSliderRow(
                    label: 'Saturasi',
                    value: _adjust.saturation,
                    onChanged: (v) =>
                        setState(() => _adjust = _adjust.copyWith(saturation: v)),
                  ),
                  _LightSliderRow(
                    label: 'Hangat',
                    value: _adjust.warmth,
                    onChanged: (v) =>
                        setState(() => _adjust = _adjust.copyWith(warmth: v)),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    // Text or Sticker tool hint strip
    return Padding(
      padding: EdgeInsets.fromLTRB(s.md, 0, s.md, s.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _tool == _StudioTool.text
                  ? 'Ketuk kanvas untuk tambah teks, atau cubit 2 jari untuk putar & perbesar.'
                  : 'Ketuk stiker Jam/Foto di kanvas untuk ganti gaya & bentuknya.',
              style: t.overline.copyWith(color: Colors.white70),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: _tool == _StudioTool.text
                ? () => _openInlineTextEditor()
                : _openStickerDrawer,
            child: Text(
              _tool == _StudioTool.text ? '+ Teks' : '+ Stiker',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorPaletteRow(BuildContext context, List<Color> swatches) {
    final c = context.colors;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          // Eyedropper Color Picker Button
          Semantics(
            button: true,
            label: 'Ambil warna dari foto (Eyedropper)',
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: _activateEyedropper,
              child: Container(
                width: 44,
                height: 44,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: _eyedropperActive ? c.accentPrimary : c.bgSurface,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Icon(
                  Icons.colorize_rounded,
                  size: 20,
                  color: _eyedropperActive ? c.accentOnPrimary : Colors.white,
                ),
              ),
            ),
          ),
          ...swatches.map((swatch) {
            final selected = _activeColor.toARGB32() == swatch.toARGB32();
            return Semantics(
              button: true,
              selected: selected,
              label: 'Pilih warna',
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _activeColor = swatch);
                },
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Container(
                      width: selected ? 30 : 24,
                      height: selected ? 30 : 24,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? c.accentPrimary : Colors.white70,
                          width: selected ? 3 : 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // True IG Inline Text Overlay (Left Font-Size Slider + 6 Fonts + 4 Bg Modes)
  // ---------------------------------------------------------------------------

  Widget _buildInlineTextOverlay(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final swatches = _swatches(c);

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.72),
      child: Column(
        children: [
          // Top Controls: Alignment + Background Mode + Selesai
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.sm, vertical: s.xs),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Perataan teks',
                  onPressed: () {
                    setState(() {
                      _inlineAlign = switch (_inlineAlign) {
                        TextAlign.center => TextAlign.left,
                        TextAlign.left => TextAlign.right,
                        _ => TextAlign.center,
                      };
                    });
                  },
                  icon: Icon(
                    switch (_inlineAlign) {
                      TextAlign.left => Icons.format_align_left_rounded,
                      TextAlign.right => Icons.format_align_right_rounded,
                      _ => Icons.format_align_center_rounded,
                    },
                    color: Colors.white,
                  ),
                ),
                IconButton(
                  tooltip: 'Gaya latar teks (${_inlineBgMode.label})',
                  onPressed: () {
                    setState(() {
                      final next = (_inlineBgMode.index + 1) %
                          _IgTextBgMode.values.length;
                      _inlineBgMode = _IgTextBgMode.values[next];
                    });
                  },
                  icon: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _inlineBgMode == _IgTextBgMode.plain
                          ? Colors.transparent
                          : Colors.white24,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white70),
                    ),
                    child: Text(
                      'A',
                      style: t.labelMd.copyWith(color: Colors.white),
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _commitInlineText,
                  child: Text(
                    'Selesai',
                    style: t.titleSm.copyWith(color: c.accentPrimary),
                  ),
                ),
              ],
            ),
          ),

          // Center Text Input + Left Edge Vertical Font Size Slider!
          Expanded(
            child: Row(
              children: [
                // Vertical Font Size Slider on Left Edge
                SizedBox(
                  width: 44,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Slider(
                      value: _inlineFontSize,
                      min: 16.0,
                      max: 54.0,
                      activeColor: c.accentPrimary,
                      onChanged: (v) => setState(() => _inlineFontSize = v),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: s.md),
                      child: TextField(
                        controller: _inlineTextCtrl,
                        focusNode: _inlineTextFocus,
                        maxLines: 4,
                        minLines: 1,
                        textAlign: _inlineAlign,
                        style: _igTextStyle(
                          _inlineFontStyle,
                          _inlineFontSize,
                          _activeColor,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          filled: false,
                          hintText: 'Tulis sesuatu...',
                          hintStyle: _igTextStyle(
                            _inlineFontStyle,
                            _inlineFontSize,
                            Colors.white54,
                          ),
                        ),
                        onSubmitted: (_) => _commitInlineText(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
              ],
            ),
          ),

          // 6 Font Style Pills
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: s.sm),
              itemCount: _IgFontStyle.values.length,
              separatorBuilder: (_, __) => SizedBox(width: s.xs),
              itemBuilder: (_, idx) {
                final style = _IgFontStyle.values[idx];
                final sel = _inlineFontStyle == style;
                return ChoiceChip(
                  label: Text(style.label),
                  selected: sel,
                  onSelected: (_) => setState(() => _inlineFontStyle = style),
                  selectedColor: c.accentSoft,
                  backgroundColor: c.bgSurface,
                  labelStyle: t.labelSm.copyWith(
                    color: sel ? c.accentPrimary : Colors.white,
                  ),
                );
              },
            ),
          ),
          SizedBox(height: s.xs),

          // Eyedropper + Swatches
          Padding(
            padding: EdgeInsets.fromLTRB(s.sm, 0, s.sm, s.sm),
            child: _buildColorPaletteRow(context, swatches),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom Caption + Submit Bar
  // ---------------------------------------------------------------------------

  Widget _buildBottomActionBar(BuildContext context) {
    final c = context.colors;
    final s = context.space;

    return Padding(
      padding: EdgeInsets.fromLTRB(s.md, s.xs, s.md, s.sm),
      child: Row(
        children: [
          if (widget.mode.showCaption) ...[
            Expanded(
              child: TextField(
                controller: _captionController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: widget.captionHint,
                  hintStyle: const TextStyle(color: Colors.white54),
                  fillColor: c.bgSurface,
                  filled: true,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: s.md,
                    vertical: s.sm,
                  ),
                ),
              ),
            ),
            SizedBox(width: s.xs),
          ] else
            const Spacer(),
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
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(widget.mode.submitLabel),
          ),
        ],
      ),
    );
  }
}

class _ToolPill extends StatelessWidget {
  const _ToolPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? c.accentPrimary
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? c.accentPrimary : Colors.white,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: t.labelSm.copyWith(
                  color: selected ? c.accentPrimary : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LightSliderRow extends StatelessWidget {
  const _LightSliderRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              style: t.overline.copyWith(color: Colors.white70),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: -1.0,
              max: 1.0,
              activeColor: c.accentPrimary,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive WhatsApp-style Crop Box painter (65% outer dim mask, 3x3 grid,
/// 4 L-shaped corner brackets, and 4 centered edge bars).
class _CropBoxOverlayPainter extends CustomPainter {
  const _CropBoxOverlayPainter({
    required this.cropRectNormalized,
    required this.accent,
    required this.dragging,
  });

  final Rect cropRectNormalized;
  final Color accent;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      cropRectNormalized.left * size.width,
      cropRectNormalized.top * size.height,
      cropRectNormalized.right * size.width,
      cropRectNormalized.bottom * size.height,
    );

    final maskPath = Path()
      ..addRect(Offset.zero & size)
      ..addRect(rect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      maskPath,
      Paint()..color = Colors.black.withValues(alpha: dragging ? 0.54 : 0.65),
    );

    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: dragging ? 0.45 : 0.25)
      ..strokeWidth = 1.0;
    for (var i = 1; i <= 2; i++) {
      final x = rect.left + rect.width * (i / 3);
      final y = rect.top + rect.height * (i / 3);
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), gridPaint);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
    }

    const arm = 22.0;
    final bracketPaint = Paint()
      ..color = dragging ? accent : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.square;

    canvas.drawLine(rect.topLeft, rect.topLeft + const Offset(arm, 0), bracketPaint);
    canvas.drawLine(rect.topLeft, rect.topLeft + const Offset(0, arm), bracketPaint);

    canvas.drawLine(rect.topRight, rect.topRight + const Offset(-arm, 0), bracketPaint);
    canvas.drawLine(rect.topRight, rect.topRight + const Offset(0, arm), bracketPaint);

    canvas.drawLine(rect.bottomLeft, rect.bottomLeft + const Offset(arm, 0), bracketPaint);
    canvas.drawLine(rect.bottomLeft, rect.bottomLeft + const Offset(0, -arm), bracketPaint);

    canvas.drawLine(rect.bottomRight, rect.bottomRight + const Offset(-arm, 0), bracketPaint);
    canvas.drawLine(rect.bottomRight, rect.bottomRight + const Offset(0, -arm), bracketPaint);

    final edgePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(rect.center.dx - 14, rect.top),
      Offset(rect.center.dx + 14, rect.top),
      edgePaint,
    );
    canvas.drawLine(
      Offset(rect.center.dx - 14, rect.bottom),
      Offset(rect.center.dx + 14, rect.bottom),
      edgePaint,
    );
    canvas.drawLine(
      Offset(rect.left, rect.center.dy - 14),
      Offset(rect.left, rect.center.dy + 14),
      edgePaint,
    );
    canvas.drawLine(
      Offset(rect.right, rect.center.dy - 14),
      Offset(rect.right, rect.center.dy + 14),
      edgePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropBoxOverlayPainter oldDelegate) {
    return oldDelegate.cropRectNormalized != cropRectNormalized ||
        oldDelegate.dragging != dragging ||
        oldDelegate.accent != accent;
  }
}

/// Magnetic Center X/Y & Angle Snap Guide painter.
class _MagneticSnapGuidePainter extends CustomPainter {
  const _MagneticSnapGuidePainter({
    required this.snapX,
    required this.snapY,
    required this.snapAngle,
    required this.accent,
  });

  final bool snapX;
  final bool snapY;
  final bool snapAngle;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = accent.withValues(alpha: 0.85)
      ..strokeWidth = 1.4;
    if (snapX) {
      canvas.drawLine(
        Offset(size.width / 2, 0),
        Offset(size.width / 2, size.height),
        p,
      );
    }
    if (snapY) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        p,
      );
    }
    if (snapAngle) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2),
        6,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MagneticSnapGuidePainter oldDelegate) {
    return oldDelegate.snapX != snapX ||
        oldDelegate.snapY != snapY ||
        oldDelegate.snapAngle != snapAngle;
  }
}

/// 5-Brush IG Draw Painter: `Pen`, `Panah` (auto-arrowhead), `Stabilo`
/// (translucent flat highlighter), `Neon` (glow blur + white core), `Kapur`
/// (textured chalk dots).
class _StudioStrokePainter extends CustomPainter {
  const _StudioStrokePainter({
    required this.strokes,
    required this.activeStroke,
  });

  final List<_DrawStroke> strokes;
  final _DrawStroke? activeStroke;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      _paintStroke(canvas, stroke);
    }
    if (activeStroke != null) {
      _paintStroke(canvas, activeStroke!);
    }
  }

  void _paintStroke(Canvas canvas, _DrawStroke stroke) {
    if (stroke.points.isEmpty) return;

    if (stroke.brush == _BrushKind.chalk) {
      final dotPaint = Paint()
        ..color = stroke.color.withValues(alpha: 0.72)
        ..style = PaintingStyle.fill;
      for (var i = 0; i < stroke.points.length; i++) {
        final p = stroke.points[i];
        final r = (stroke.width * 0.42).clamp(1.5, 8.0);
        canvas.drawCircle(p, r, dotPaint);
        canvas.drawCircle(
          p + Offset((i % 3 - 1) * r * 0.9, ((i + 1) % 3 - 1) * r * 0.9),
          r * 0.55,
          dotPaint..color = stroke.color.withValues(alpha: 0.45),
        );
      }
      return;
    }

    final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
    for (var i = 1; i < stroke.points.length; i++) {
      path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
    }

    switch (stroke.brush) {
      case _BrushKind.pen:
        canvas.drawPath(
          path,
          Paint()
            ..color = stroke.color
            ..strokeWidth = stroke.width
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      case _BrushKind.arrow:
        final paint = Paint()
          ..color = stroke.color
          ..strokeWidth = stroke.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        canvas.drawPath(path, paint);
        if (stroke.points.length >= 2) {
          final tip = stroke.points.last;
          final prev = stroke.points[math.max(0, stroke.points.length - 4)];
          final angle = math.atan2(tip.dy - prev.dy, tip.dx - prev.dx);
          final headLen = (stroke.width * 3.2).clamp(14.0, 34.0);
          final wing1 = Offset(
            tip.dx - headLen * math.cos(angle - 0.52),
            tip.dy - headLen * math.sin(angle - 0.52),
          );
          final wing2 = Offset(
            tip.dx - headLen * math.cos(angle + 0.52),
            tip.dy - headLen * math.sin(angle + 0.52),
          );
          canvas.drawLine(tip, wing1, paint);
          canvas.drawLine(tip, wing2, paint);
        }
      case _BrushKind.highlighter:
        canvas.drawPath(
          path,
          Paint()
            ..color = stroke.color.withValues(alpha: 0.36)
            ..strokeWidth = stroke.width * 2.2
            ..strokeCap = StrokeCap.square
            ..strokeJoin = StrokeJoin.bevel
            ..style = PaintingStyle.stroke,
        );
      case _BrushKind.neon:
        canvas.drawPath(
          path,
          Paint()
            ..color = stroke.color
            ..strokeWidth = stroke.width * 2.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              (stroke.width * 1.1).clamp(4.0, 18.0),
            ),
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.92)
            ..strokeWidth = (stroke.width * 0.55).clamp(2.0, 8.0)
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      case _BrushKind.chalk:
      case _BrushKind.eraser:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _StudioStrokePainter oldDelegate) => true;
}
