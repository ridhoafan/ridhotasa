import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/photo_editor_screen.dart';

/// Warm Settings & Profile sheet:
/// - Tap own avatar -> Camera/Gallery -> 1:1 [PhotoEditorScreen] -> update profile picture!
/// - Cozy status preset & status text editor
/// - Theme mode selector (Senja / Lampu Mati OLED / Pagi)
/// - Admin 6-char pairing code generator (slot 1 only)
/// - Android 2-step survival shortcut & In-App Update checker
/// - Hidden 7-tap App Version unlock for Developer Tech/WebRTC Inspector
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.selfUser,
    required this.appVersionLabel,
    required this.themeController,
    required this.techInspectorUnlocked,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onUpdateStatus,
    required this.onUpdateAvatar,
    required this.onGeneratePairingCode,
    required this.onCheckForUpdate,
    required this.onOpenAndroidSurvival,
    required this.onTechInspectorUnlockedChanged,
    required this.onOpenTechInspector,
    required this.onLogout,
  });

  final UserProfile selfUser;
  final String appVersionLabel;
  final ThemeController themeController;
  final bool techInspectorUnlocked;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final Future<void> Function(String preset, String text) onUpdateStatus;
  final Future<void> Function(File avatarFile) onUpdateAvatar;
  final Future<PairingCodeResponse?> Function() onGeneratePairingCode;
  final Future<void> Function() onCheckForUpdate;
  final VoidCallback onOpenAndroidSurvival;
  final ValueChanged<bool> onTechInspectorUnlockedChanged;
  final VoidCallback onOpenTechInspector;
  final Future<void> Function() onLogout;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late String _statusPreset;
  late final TextEditingController _statusText;
  PairingCodeResponse? _pairingCode;
  bool _generatingCode = false;
  bool _uploadingAvatar = false;
  int _versionTapCount = 0;
  late bool _devUnlocked;

  @override
  void initState() {
    super.initState();
    _statusPreset = widget.selfUser.statusPreset;
    _statusText = TextEditingController(text: widget.selfUser.statusText);
    _devUnlocked = widget.techInspectorUnlocked;
  }

  @override
  void dispose() {
    _statusText.dispose();
    super.dispose();
  }

  void _onTapVersion() {
    if (_devUnlocked) return;
    _versionTapCount++;
    if (_versionTapCount >= 7) {
      setState(() => _devUnlocked = true);
      widget.onTechInspectorUnlockedChanged(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mode Teknis (WebRTC Inspector) aktif.'),
        ),
      );
    }
  }

  Future<void> _changeAvatar() async {
    if (_uploadingAvatar) return;
    final isMobile = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    ImageSource? source = ImageSource.gallery;
    if (isMobile) {
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Ambil foto dari kamera'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Pilih foto dari galeri'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    }
    if (source == null || !mounted) return;

    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1024,
      imageQuality: 88,
    );
    if (picked == null || !mounted) return;

    final edited = await Navigator.of(context).push<PhotoEditorResult>(
      MaterialPageRoute<PhotoEditorResult>(
        builder: (_) => PhotoEditorScreen(
          imageFile: File(picked.path),
          mode: PhotoEditorMode.avatar,
        ),
      ),
    );
    if (edited == null || !mounted) return;

    setState(() => _uploadingAvatar = true);
    try {
      await widget.onUpdateAvatar(edited.file);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Foto profil berhasil diperbarui.')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final avatarUrl = widget.selfUser.avatarUrl;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(s.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header with editable profile picture
            Row(
              children: [
                Semantics(
                  button: true,
                  label: 'Ganti foto profil',
                  child: InkWell(
                    borderRadius: s.radiusPill,
                    onTap: _changeAvatar,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (avatarUrl != null && avatarUrl.isNotEmpty)
                          ClipOval(
                            child: Image.network(
                              widget.resolveMediaUrl(avatarUrl),
                              headers: widget.mediaHeaders,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => MascotAvatarBadge(
                                character: mascotForUserSlot(widget.selfUser.id),
                                mood: mascotMoodFromPreset(_statusPreset),
                                size: 56,
                              ),
                            ),
                          )
                        else
                          MascotAvatarBadge(
                            character: mascotForUserSlot(widget.selfUser.id),
                            mood: mascotMoodFromPreset(_statusPreset),
                            size: 56,
                          ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: c.accentPrimary,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.bgSurface, width: 2),
                            ),
                            child: _uploadingAvatar
                                ? Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: c.accentOnPrimary,
                                    ),
                                  )
                                : Icon(
                                    Icons.edit_rounded,
                                    size: 12,
                                    color: c.accentOnPrimary,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: s.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.selfUser.displayName, style: t.titleMd),
                      Text(
                        'Ketuk foto untuk mengganti avatar',
                        style: t.bodySm.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup pengaturan',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            SizedBox(height: s.md),

            // Cozy Status Picker
            Text('Status kamu sekarang', style: t.labelSm),
            SizedBox(height: s.xs),
            Wrap(
              spacing: s.xs,
              runSpacing: s.xs,
              children: const ['online', 'busy', 'nobar', 'sleep'].map((preset) {
                final selected = _statusPreset == preset;
                return ChoiceChip(
                  label: Text(AppCopy.statusLabel(preset)),
                  selected: selected,
                  onSelected: (_) {
                    setState(() {
                      _statusPreset = preset;
                      if (_statusText.text.trim().isEmpty) {
                        _statusText.text = AppCopy.defaultStatusText(preset);
                      }
                    });
                  },
                );
              }).toList(growable: false),
            ),
            SizedBox(height: s.xs),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _statusText,
                    decoration: const InputDecoration(
                      hintText: 'Lagi ngapain nih?',
                    ),
                  ),
                ),
                SizedBox(width: s.xs),
                FilledButton(
                  onPressed: () async {
                    await widget.onUpdateStatus(
                      _statusPreset,
                      _statusText.text.trim(),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Status diperbarui.')),
                      );
                    }
                  },
                  child: const Text('Simpan'),
                ),
              ],
            ),
            SizedBox(height: s.lg),

            // Theme Mode Switcher
            Text('Suasana Tampilan', style: t.labelSm),
            SizedBox(height: s.xs),
            ValueListenableBuilder<AppThemeMode>(
              valueListenable: widget.themeController,
              builder: (context, activeMode, _) {
                return Row(
                  children: AppThemeMode.values.map((mode) {
                    final selected = mode == activeMode;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: mode == AppThemeMode.values.last ? 0 : s.xs,
                        ),
                        child: Semantics(
                          button: true,
                          selected: selected,
                          label: 'Tema ${mode.label}, ${mode.description}',
                          child: InkWell(
                            borderRadius: s.radiusMd,
                            onTap: () => widget.themeController.setTheme(mode),
                            child: Container(
                              constraints: BoxConstraints(
                                minHeight: s.minTouchTarget,
                              ),
                              padding: EdgeInsets.all(s.xs),
                              decoration: BoxDecoration(
                                color: selected ? c.accentSoft : c.bgCanvas,
                                borderRadius: s.radiusMd,
                                border: Border.all(
                                  color: selected
                                      ? c.accentPrimary
                                      : c.borderHairline,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    mode.label,
                                    style: t.labelSm.copyWith(
                                      color: selected
                                          ? c.accentPrimary
                                          : c.textPrimary,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  Text(
                                    mode.description,
                                    style: t.overline,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
            SizedBox(height: s.lg),

            // Admin 6-char Pairing Code Generator
            if (widget.selfUser.isAdmin) ...[
              Container(
                padding: EdgeInsets.all(s.sm),
                decoration: BoxDecoration(
                  color: c.bgCanvas,
                  borderRadius: s.radiusMd,
                  border: Border.all(color: c.borderHairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(AppCopy.pairCodeTitle, style: t.titleSm),
                    SizedBox(height: 2),
                    Text(AppCopy.pairCodeSubtitle, style: t.bodySm),
                    SizedBox(height: s.sm),
                    if (_pairingCode != null)
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _pairingCode!.code,
                              style: t.monoLg.copyWith(
                                color: c.accentPrimary,
                                letterSpacing: 4,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Salin kode',
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: _pairingCode!.code),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Kode pasangan disalin.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded),
                          ),
                        ],
                      ),
                    OutlinedButton.icon(
                      onPressed: _generatingCode
                          ? null
                          : () async {
                              setState(() => _generatingCode = true);
                              try {
                                final res = await widget.onGeneratePairingCode();
                                if (mounted) {
                                  setState(() => _pairingCode = res);
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => _generatingCode = false);
                                }
                              }
                            },
                      icon: const Icon(Icons.qr_code_rounded, size: 18),
                      label: Text(
                        _pairingCode == null
                            ? 'Buat Kode 6 Huruf'
                            : 'Buat Kode Baru',
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: s.md),
            ],

            if (isAndroid)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.nightlight_round,
                  color: c.statusSleep,
                ),
                title: const Text('Pengaturan Sleep-Call Android'),
                subtitle: const Text('Notifikasi dan bebas batasan baterai'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenAndroidSurvival();
                },
              ),

            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.system_update_alt_rounded,
                color: c.accentPrimary,
              ),
              title: const Text('Periksa Pembaruan Aplikasi'),
              subtitle: const Text('Cek versi terbaru ridhotasa'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onCheckForUpdate,
            ),

            // Developer Tech Inspector toggle — ONLY visible after 7-tap unlock
            if (_devUnlocked) ...[
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _devUnlocked,
                onChanged: (v) {
                  setState(() => _devUnlocked = v);
                  widget.onTechInspectorUnlockedChanged(v);
                },
                title: Text(
                  'Mode Teknis (WebRTC Inspector)',
                  style: t.monoMd.copyWith(color: c.accentPrimary),
                ),
                subtitle: const Text(
                  'Tampilkan tombol >_ di ruang panggilan (khusus developer)',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenTechInspector();
                },
                icon: const Icon(Icons.terminal_rounded, size: 18),
                label: const Text('Buka Tech Inspector Sekarang'),
              ),
            ],

            SizedBox(height: s.md),
            const Divider(),
            SizedBox(height: s.xs),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: _onTapVersion,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: s.sm),
                      child: Text(
                        'ridhotasa v${widget.appVersionLabel}',
                        style: t.monoSm,
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    Navigator.of(context).pop();
                    await widget.onLogout();
                  },
                  icon: Icon(
                    Icons.logout_rounded,
                    size: 18,
                    color: c.statusDanger,
                  ),
                  label: Text(
                    'Keluar',
                    style: t.labelMd.copyWith(color: c.statusDanger),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
