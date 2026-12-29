import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import 'photo_editor_screen.dart';

typedef SendLocketCallback = Future<void> Function(File file, String caption);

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

/// Locket photo sheet: 1-tap Camera ("Jepret Locket") or Gallery -> 1:1 Photo Editor -> send.
class LocketSendSheet extends StatefulWidget {
  const LocketSendSheet({
    super.key,
    required this.partnerName,
    required this.onSendLocket,
  });

  final String partnerName;
  final SendLocketCallback onSendLocket;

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
              'Foto akan otomatis dipotong 1:1, bisa dicoret atau ditambah stiker, lalu tampil langsung di layar depan HP pasanganmu.',
              style: t.bodySm,
            ),
            SizedBox(height: s.md),
            Center(
              child: SizedBox(
                width: 120,
                height: 108,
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
            if (isMobile) ...[
              FilledButton.icon(
                onPressed: _busy ? null : () => _pickAndEdit(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: Text(_busy ? 'Mengirim...' : 'Jepret Locket'),
              ),
              SizedBox(height: s.xs),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickAndEdit(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Pilih dari Galeri'),
              ),
            ] else
              FilledButton.icon(
                onPressed: _busy ? null : () => _pickAndEdit(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(_busy ? 'Mengirim...' : 'Pilih Foto Locket'),
              ),
          ],
        ),
      ),
    );
  }
}
