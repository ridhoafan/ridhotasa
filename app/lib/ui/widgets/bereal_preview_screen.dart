import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../platform/bereal_camera_bridge.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import 'bereal_photo_card.dart';
import 'photo_editor_screen.dart';

@immutable
class BeRealSendResult {
  const BeRealSendResult({
    required this.primaryFile,
    this.secondaryFile,
    required this.caption,
  });

  final File primaryFile;
  final File? secondaryFile;
  final String caption;
}

/// Launches Android native CameraX 1.4.1 Dual-Camera (`BeRealCameraActivity`)
/// and opens the interactive [BeRealPreviewScreen] (tap PiP to swap Front <-> Back,
/// optional edit main photo in full IG×WA Studio, write caption, send both!).
/// On Desktop (no dual camera), falls back smoothly to gallery + Photo Studio.
Future<BeRealSendResult?> launchBeRealCaptureFlow(
  BuildContext context, {
  required BeRealCameraBridge cameraBridge,
  required PhotoEditorMode mode,
  String submitLabel = 'Kirim BeReal',
  String captionHint = 'Lagi ngapain sekarang?',
}) async {
  if (!cameraBridge.isSupported) {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      imageQuality: 90,
    );
    if (picked == null || !context.mounted) return null;
    final edited = await Navigator.of(context).push<PhotoEditorResult>(
      MaterialPageRoute<PhotoEditorResult>(
        builder: (_) => PhotoEditorScreen(
          imageFile: File(picked.path),
          mode: mode,
          captionHint: captionHint,
        ),
      ),
    );
    if (edited == null) return null;
    return BeRealSendResult(
      primaryFile: edited.file,
      caption: edited.caption,
    );
  }

  final capture = await cameraBridge.captureDualPhoto();
  if (capture == null || !context.mounted) return null;

  final primary = File(capture.primaryPath);
  final secondary = capture.secondaryPath.isNotEmpty
      ? File(capture.secondaryPath)
      : null;

  return Navigator.of(context).push<BeRealSendResult>(
    MaterialPageRoute<BeRealSendResult>(
      builder: (_) => BeRealPreviewScreen(
        primaryFile: primary,
        secondaryFile: secondary,
        initialSwapped: capture.swapped,
        editorMode: mode,
        submitLabel: submitLabel,
        captionHint: captionHint,
      ),
    ),
  );
}

/// Post-capture interactive BeReal Dual-Camera preview screen:
/// - Tap the corner selfie inset to swap Front <-> Back before sending
/// - Long-press to inspect full main shot cleanly
/// - Tap **Edit Foto Utama** to polish the main shot in the full IG×WA Studio
class BeRealPreviewScreen extends StatefulWidget {
  const BeRealPreviewScreen({
    super.key,
    required this.primaryFile,
    this.secondaryFile,
    this.initialSwapped = false,
    this.editorMode = PhotoEditorMode.chat,
    this.submitLabel = 'Kirim BeReal',
    this.captionHint = 'Lagi ngapain sekarang?',
  });

  final File primaryFile;
  final File? secondaryFile;
  final bool initialSwapped;
  final PhotoEditorMode editorMode;
  final String submitLabel;
  final String captionHint;

  @override
  State<BeRealPreviewScreen> createState() => _BeRealPreviewScreenState();
}

class _BeRealPreviewScreenState extends State<BeRealPreviewScreen> {
  late File _primaryFile;
  File? _secondaryFile;
  late bool _swapped;
  final TextEditingController _captionCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _primaryFile = widget.primaryFile;
    _secondaryFile = widget.secondaryFile;
    _swapped = widget.initialSwapped;
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    super.dispose();
  }

  File get _effectivePrimary =>
      (_swapped && _secondaryFile != null) ? _secondaryFile! : _primaryFile;

  File? get _effectiveSecondary =>
      (_swapped && _secondaryFile != null) ? _primaryFile : _secondaryFile;

  Future<void> _editMainPhoto() async {
    HapticFeedback.selectionClick();
    final target = _effectivePrimary;
    final edited = await Navigator.of(context).push<PhotoEditorResult>(
      MaterialPageRoute<PhotoEditorResult>(
        builder: (_) => PhotoEditorScreen(
          imageFile: target,
          mode: widget.editorMode,
          captionHint: widget.captionHint,
        ),
      ),
    );
    if (edited == null || !mounted) return;
    setState(() {
      if (_swapped && _secondaryFile != null) {
        _secondaryFile = edited.file;
      } else {
        _primaryFile = edited.file;
      }
      if (edited.caption.isNotEmpty) {
        _captionCtrl.text = edited.caption;
      }
    });
  }

  void _submit() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(
      BeRealSendResult(
        primaryFile: _effectivePrimary,
        secondaryFile: _effectiveSecondary,
        caption: _captionCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          AppCopy.beRealCaptureCta,
          style: t.titleMd.copyWith(color: Colors.white),
        ),
        actions: [
          TextButton.icon(
            onPressed: _editMainPhoto,
            icon: Icon(
              Icons.auto_fix_high_rounded,
              size: 18,
              color: c.accentPrimary,
            ),
            label: Text(
              'Edit Studio',
              style: t.labelMd.copyWith(color: c.accentPrimary),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(s.md),
                  child: BeRealPhotoCard(
                    primaryFile: _primaryFile,
                    secondaryFile: _secondaryFile,
                    aspectRatio:
                        widget.editorMode.lockSquare ? 1.0 : 3 / 4,
                    initialSwapped: _swapped,
                    onSwappedChanged: (val) => setState(() => _swapped = val),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.md),
              child: Text(
                AppCopy.beRealSwapHint,
                style: t.overline.copyWith(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.md),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captionCtrl,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: widget.captionHint,
                        hintStyle: const TextStyle(color: Colors.white54),
                        fillColor: c.bgSurface,
                        filled: true,
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(width: s.xs),
                  FilledButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(widget.submitLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
