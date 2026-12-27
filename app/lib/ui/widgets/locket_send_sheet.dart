import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

typedef SendLocketCallback = Future<void> Function(File file, String caption);

/// Locket-style photo composer: pick or snap a photo, add a cozy caption,
/// and push straight onto the partner's Android 4x2 Home Screen widget.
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
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _captionController = TextEditingController();
  late final String _captionHint;
  File? _selectedFile;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _captionHint = AppCopy.locketCaptionHints[
        math.Random().nextInt(AppCopy.locketCaptionHints.length)];
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1440,
        imageQuality: 85,
      );
      if (picked != null && mounted) {
        setState(() {
          _selectedFile = File(picked.path);
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Belum bisa membuka foto sekarang.');
      }
    }
  }

  Future<void> _submit() async {
    final file = _selectedFile;
    if (file == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSendLocket(file, _captionController.text.trim());
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Gagal mengirim foto. Coba lagi sebentar ya.';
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
        padding: EdgeInsets.fromLTRB(
          s.lg,
          s.lg,
          s.lg,
          s.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppCopy.locketSheetTitle(widget.partnerName),
                style: t.titleMd,
              ),
              SizedBox(height: s.md),

              // Polaroid-inspired Locket preview frame
              Container(
                height: 220,
                decoration: BoxDecoration(
                  color: c.bgCanvas,
                  borderRadius: s.radiusLg,
                  border: Border.all(color: c.borderHairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: _selectedFile != null
                    ? Image.file(_selectedFile!, fit: BoxFit.cover)
                    : CuteEmptyIllustration(
                        kind: EmptyMascotKind.locket,
                        message: AppCopy.emptyLocketText,
                        size: 112,
                      ),
              ),
              SizedBox(height: s.sm),

              Row(
                children: [
                  if (isMobile) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _sending
                            ? null
                            : () => _pick(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: const Text('Ambil Foto'),
                      ),
                    ),
                    SizedBox(width: s.xs),
                  ],
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sending
                          ? null
                          : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Pilih Galeri'),
                    ),
                  ),
                ],
              ),
              SizedBox(height: s.sm),

              TextField(
                controller: _captionController,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: 'Catatan manis (opsional)',
                  hintText: _captionHint,
                  counterText: '',
                ),
              ),
              if (_error != null) ...[
                SizedBox(height: s.xs),
                Text(
                  _error!,
                  style: t.bodySm.copyWith(color: c.statusDanger),
                ),
              ],
              SizedBox(height: s.md),
              FilledButton.icon(
                onPressed: _selectedFile == null || _sending ? null : _submit,
                icon: _sending
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.accentOnPrimary,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(
                  _sending ? 'Mengirim ke layar depan...' : 'Kirim Locket',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
