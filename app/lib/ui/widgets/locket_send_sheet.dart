import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../platform/bereal_camera_bridge.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import 'bereal_preview_screen.dart';
import 'photo_editor_screen.dart';

typedef SendLocketCallback = Future<void> Function(
  File file,
  String caption, {
  File? secondaryFile,
});

/// Opens Camera or Gallery -> [PhotoEditorScreen] (1:1 locked) -> sends Locket directly!
Future<bool> launchQuickLocketFlow(
  BuildContext context, {
  required String partnerName,
  required ImageSource source,
  required SendLocketCallback onSendLocket,
}) async {
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source,
    maxWidth: 1600,
    imageQuality: 88,
  );
  if (picked == null || !context.mounted) return false;

  final hint = AppCopy.locketCaptionHints[
      math.Random().nextInt(AppCopy.locketCaptionHints.length)];
  final edited = await Navigator.of(context).push<PhotoEditorResult>(
    MaterialPageRoute<PhotoEditorResult>(
      builder: (_) => PhotoEditorScreen(
        imageFile: File(picked.path),
        mode: PhotoEditorMode.locket,
        captionHint: hint,
      ),
    ),
  );
  if (edited == null) return false;
  await onSendLocket(edited.file, edited.caption);
  return true;
}

/// Locket + BeReal Dual-Camera photo sheet:
/// - **BeReal 2 Kamera** (Android CameraX ConcurrentCamera + auto fallback)
/// - **Jepret Locket** (1-kamera) or **Pilih dari Galeri** -> IG×WA Studio
/// - **Ajak BeReal!** (audible prompt notification to partner)
class LocketSendSheet extends StatefulWidget {
  const LocketSendSheet({
    super.key,
    required this.partnerName,
    required this.onSendLocket,
    this.beRealCamera,
    this.onSendBeRealPrompt,
  });

  final String partnerName;
  final SendLocketCallback onSendLocket;
  final BeRealCameraBridge? beRealCamera;
  final Future<void> Function()? onSendBeRealPrompt;

  @override
  State<LocketSendSheet> createState() => _LocketSendSheetState();
}

class _LocketSendSheetState extends State<LocketSendSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _pickAndEdit(ImageSource source) async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await launchQuickLocketFlow(
        context,
        partnerName: widget.partnerName,
        source: source,
        onSendLocket: widget.onSendLocket,
      );
      if (mounted) {
        if (sent) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _busy = false);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Gagal mengirim Locket. Coba lagi sebentar ya.';
        });
      }
    }
  }

  Future<void> _captureBeReal() async {
    final bridge = widget.beRealCamera;
    if (_busy || bridge == null) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await launchBeRealCaptureFlow(
        context,
        cameraBridge: bridge,
        mode: PhotoEditorMode.locket,
        submitLabel: 'Kirim Locket',
        captionHint: 'Lagi ngapain sekarang?',
      );
      if (res != null) {
        await widget.onSendLocket(
          res.primaryFile,
          res.caption,
          secondaryFile: res.secondaryFile,
        );
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      if (mounted) setState(() => _busy = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Gagal mengirim BeReal Locket. Coba lagi sebentar ya.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final isMobile = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(s.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppCopy.locketSheetTitle(widget.partnerName),
              style: t.titleMd,
            ),
            SizedBox(height: s.xs),
            Text(
              'Jepret BeReal 2 kamera atau 1 foto, poles di Studio, lalu tampil langsung di layar depan HP pasanganmu.',
              style: t.bodySm,
            ),
            SizedBox(height: s.md),
            Center(
              child: SizedBox(
                width: 112,
                height: 100,
                child: CustomPaint(
                  painter: EmptyScenePainter(
                    kind: EmptyMascotKind.locket,
                    colors: c,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              SizedBox(height: s.xs),
              Text(
                _error!,
                style: t.bodySm.copyWith(color: c.statusDanger),
                textAlign: TextAlign.center,
              ),
            ],
            SizedBox(height: s.md),
            if (isMobile && widget.beRealCamera != null) ...[
              FilledButton.icon(
                onPressed: _busy ? null : _captureBeReal,
                icon: const Icon(Icons.flip_camera_android_rounded, size: 19),
                label: Text(
                  _busy ? 'Mengirim...' : AppCopy.beRealCaptureCta,
                ),
              ),
              SizedBox(height: s.xs),
            ],
            if (isMobile) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickAndEdit(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: const Text('Jepret Locket (1 Kamera)'),
              ),
              SizedBox(height: s.xs),
              OutlinedButton.icon(
                onPressed:
                    _busy ? null : () => _pickAndEdit(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Pilih dari Galeri'),
              ),
            ] else
              FilledButton.icon(
                onPressed:
                    _busy ? null : () => _pickAndEdit(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(_busy ? 'Mengirim...' : 'Pilih Foto Locket'),
              ),
            if (widget.onSendBeRealPrompt != null) ...[
              SizedBox(height: s.xs),
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        HapticFeedback.lightImpact();
                        Navigator.of(context).pop(false);
                        await widget.onSendBeRealPrompt!.call();
                      },
                icon: Icon(
                  Icons.notifications_active_outlined,
                  size: 18,
                  color: c.accentPrimary,
                ),
                label: Text(
                  '${AppCopy.beRealPromptCta} (Panggil ${widget.partnerName})',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
