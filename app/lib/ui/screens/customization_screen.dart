import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/models.dart';
import '../../core/network/session_store.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';
import '../widgets/ldr_delights_widgets.dart';
import '../widgets/photo_editor_screen.dart';

/// Full-screen **"Profil & Studio Kustomisasi"** for `ridhotasa` v1.2.0.
/// Replaces the cramped bottom sheet with 3 focused customization tabs:
/// 1. **Tampilan**: Base Theme, 6 WCAG-AA Couple Accent Palettes, WA/Discord Bubble Style,
///    Chat Wallpaper + Dim Slider, Text Size, and 3 Android Locket Widget Styles!
/// 2. **Suara & Notifikasi**: Selectable Chat & Ringtone sounds with instant **Tes** preview,
///    Vibration, Quiet Hours, and Android Background Keep-Alive toggle!
/// 3. **Profil & Pasangan**: Avatar crop editor, Daily Mood Check-In, Status with Auto-Expire,
///    Admin Pairing Code, Update Checker, and 7-tap Hidden Tech Inspector unlock!
class CustomizationScreen extends StatefulWidget {
  const CustomizationScreen({
    super.key,
    required this.selfUser,
    required this.partnerUser,
    required this.appVersionLabel,
    required this.preferences,
    required this.themeController,
    required this.techInspectorUnlocked,
    required this.resolveMediaUrl,
    required this.mediaHeaders,
    required this.onUpdatePreferences,
    required this.onUpdateStatus,
    required this.onUpdateMood,
    required this.onUpdateAvatar,
    required this.onPreviewChatSound,
    required this.onPreviewRingtone,
    required this.onPreviewKangen,
    required this.onGeneratePairingCode,
    required this.onCheckForUpdate,
    required this.onOpenAndroidSurvival,
    required this.onTechInspectorUnlockedChanged,
    required this.onOpenTechInspector,
    required this.onLogout,
  });

  final UserProfile selfUser;
  final UserProfile partnerUser;
  final String appVersionLabel;
  final AppearancePreferences preferences;
  final ThemeController themeController;
  final bool techInspectorUnlocked;
  final String Function(String url) resolveMediaUrl;
  final Map<String, String> mediaHeaders;
  final Future<void> Function(AppearancePreferences next) onUpdatePreferences;
  final Future<void> Function(
    String preset,
    String text, {
    int? expiresInMinutes,
  }) onUpdateStatus;
  final Future<void> Function(String emoji, String label, String note)
      onUpdateMood;
  final Future<void> Function(File avatarFile) onUpdateAvatar;
  final Future<void> Function(String preset) onPreviewChatSound;
  final Future<void> Function(String preset) onPreviewRingtone;
  final Future<void> Function() onPreviewKangen;
  final Future<PairingCodeResponse?> Function() onGeneratePairingCode;
  final Future<void> Function() onCheckForUpdate;
  final VoidCallback onOpenAndroidSurvival;
  final ValueChanged<bool> onTechInspectorUnlockedChanged;
  final VoidCallback onOpenTechInspector;
  final Future<void> Function() onLogout;

  @override
  State<CustomizationScreen> createState() => _CustomizationScreenState();
}

class _CustomizationScreenState extends State<CustomizationScreen> {
  late AppearancePreferences _prefs;
  late String _statusPreset;
  late final TextEditingController _statusText;
  int? _statusExpireMinutes;
  PairingCodeResponse? _pairingCode;
  bool _generatingCode = false;
  bool _uploadingAvatar = false;
  int _versionTapCount = 0;
  late bool _devUnlocked;

  @override
  void initState() {
    super.initState();
    _prefs = widget.preferences;
    _statusPreset = widget.selfUser.statusPreset;
    _statusText = TextEditingController(text: widget.selfUser.statusText);
    _devUnlocked = widget.techInspectorUnlocked;
  }

  @override
  void dispose() {
    _statusText.dispose();
    super.dispose();
  }

  Future<void> _savePrefs(AppearancePreferences next) async {
    setState(() => _prefs = next);
    await widget.onUpdatePreferences(next);
  }

  void _onTapVersion() {
    if (_devUnlocked) return;
    _versionTapCount++;
    if (_versionTapCount >= 7) {
      setState(() => _devUnlocked = true);
      widget.onTechInspectorUnlockedChanged(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mode Teknis (WebRTC Inspector) aktif.')),
      );
    }
  }

  Future<void> _pickWallpaperPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    await _savePrefs(
      _prefs.copyWith(
        wallpaperMode: 'photo',
        wallpaperPhotoPath: picked.path,
      ),
    );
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
    final t = context.text;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: c.bgCanvas,
        appBar: AppBar(
          backgroundColor: c.bgRail,
          title: Text(AppCopy.studioTitle, style: t.titleMd),
          bottom: TabBar(
            labelColor: c.accentPrimary,
            unselectedLabelColor: c.textSecondary,
            indicatorColor: c.accentPrimary,
            tabs: const [
              Tab(text: 'Tampilan'),
              Tab(text: 'Suara & Notif'),
              Tab(text: 'Profil'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildAppearanceTab(context),
            _buildSoundNotificationTab(context),
            _buildProfileTab(context),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: THEME & ACCENT STUDIO + CHAT WALLPAPER + LOCKET WIDGET STYLE
  // ===========================================================================

  Widget _buildAppearanceTab(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final activeAccent = AccentPalette.fromId(_prefs.accentPaletteId);

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        // 1. Base Theme
        Text('Suasana Dasar', style: t.labelSm),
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
                      label: 'Tema ${mode.label}',
                      child: InkWell(
                        borderRadius: s.radiusMd,
                        onTap: () => _savePrefs(
                          _prefs.copyWith(baseTheme: mode.name),
                        ),
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: s.minTouchTarget,
                          ),
                          padding: EdgeInsets.all(s.xs),
                          decoration: BoxDecoration(
                            color: selected ? c.accentSoft : c.bgSurface,
                            borderRadius: s.radiusMd,
                            border: Border.all(
                              color:
                                  selected ? c.accentPrimary : c.borderHairline,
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

        // 2. 6 Curated Couple Accent Palettes
        Text(AppCopy.chooseAccentTitle, style: t.labelSm),
        SizedBox(height: s.xs),
        Wrap(
          spacing: s.xs,
          runSpacing: s.xs,
          children: AccentPalette.values.map((palette) {
            final selected = palette == activeAccent;
            return Semantics(
              button: true,
              selected: selected,
              label: 'Warna ${palette.label}',
              child: InkWell(
                borderRadius: s.radiusMd,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _savePrefs(_prefs.copyWith(accentPaletteId: palette.id));
                },
                child: Container(
                  constraints: BoxConstraints(minHeight: s.minTouchTarget),
                  padding: EdgeInsets.symmetric(
                    horizontal: s.sm,
                    vertical: s.xs,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? c.accentSoft : c.bgSurface,
                    borderRadius: s.radiusMd,
                    border: Border.all(
                      color: selected ? c.accentPrimary : c.borderHairline,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: palette.previewSwatch,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: s.xs),
                      Text(
                        palette.label,
                        style: t.labelSm.copyWith(
                          color: selected ? c.accentPrimary : c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(growable: false),
        ),
        SizedBox(height: s.lg),

        // 3. Message Bubble Style: WhatsApp vs Discord
        Text('Gaya Tampilan Obrolan', style: t.labelSm),
        SizedBox(height: s.xs),
        Row(
          children: [
            Expanded(
              child: _SelectableOptionCard(
                title: AppCopy.chatStyleWa,
                subtitle: 'Gelembung kanan-kiri dengan centang baca',
                selected: _prefs.bubbleStyle == 'whatsapp',
                onTap: () =>
                    _savePrefs(_prefs.copyWith(bubbleStyle: 'whatsapp')),
              ),
            ),
            SizedBox(width: s.xs),
            Expanded(
              child: _SelectableOptionCard(
                title: AppCopy.chatStyleDiscord,
                subtitle: 'Alur rapi rata kiri dengan avatar penuh',
                selected: _prefs.bubbleStyle == 'discord',
                onTap: () =>
                    _savePrefs(_prefs.copyWith(bubbleStyle: 'discord')),
              ),
            ),
          ],
        ),
        SizedBox(height: s.lg),

        // 4. Chat Wallpaper & Dim Slider
        Text(AppCopy.wallpaperTitle, style: t.labelSm),
        SizedBox(height: s.xs),
        Wrap(
          spacing: s.xs,
          runSpacing: s.xs,
          children: [
            _ChoiceChipBtn(
              label: 'Polos',
              selected: _prefs.wallpaperMode == 'solid',
              onTap: () => _savePrefs(_prefs.copyWith(wallpaperMode: 'solid')),
            ),
            _ChoiceChipBtn(
              label: 'Kopi & Mochi',
              selected: _prefs.wallpaperMode == 'doodles',
              onTap: () =>
                  _savePrefs(_prefs.copyWith(wallpaperMode: 'doodles')),
            ),
            _ChoiceChipBtn(
              label: 'Bintang & Bulan',
              selected: _prefs.wallpaperMode == 'stars',
              onTap: () => _savePrefs(_prefs.copyWith(wallpaperMode: 'stars')),
            ),
            _ChoiceChipBtn(
              label: 'Hati Halus',
              selected: _prefs.wallpaperMode == 'hearts',
              onTap: () => _savePrefs(_prefs.copyWith(wallpaperMode: 'hearts')),
            ),
            _ChoiceChipBtn(
              label: 'Foto Galeri',
              selected: _prefs.wallpaperMode == 'photo',
              onTap: _pickWallpaperPhoto,
            ),
          ],
        ),
        if (_prefs.wallpaperMode != 'solid') ...[
          SizedBox(height: s.sm),
          Row(
            children: [
              Expanded(
                child: Text(AppCopy.wallpaperDimTitle, style: t.bodySm),
              ),
              Text(
                '${(_prefs.wallpaperDim * 100).round()}%',
                style: t.monoSm,
              ),
            ],
          ),
          Slider(
            value: _prefs.wallpaperDim.clamp(0.15, 0.85),
            min: 0.15,
            max: 0.85,
            onChanged: (v) => _savePrefs(_prefs.copyWith(wallpaperDim: v)),
          ),
        ],
        SizedBox(height: s.lg),

        // 5. Text Scale
        Text('Ukuran Teks', style: t.labelSm),
        SizedBox(height: s.xs),
        Row(
          children: [
            for (final item in const [
              (label: 'Kecil', scale: 0.9),
              (label: 'Normal', scale: 1.0),
              (label: 'Besar', scale: 1.15),
            ])
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: item.scale == 1.15 ? 0 : s.xs,
                  ),
                  child: _SelectableOptionCard(
                    title: item.label,
                    subtitle: '${(item.scale * 100).round()}%',
                    selected: (_prefs.textScale - item.scale).abs() < 0.04,
                    onTap: () =>
                        _savePrefs(_prefs.copyWith(textScale: item.scale)),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: s.lg),

        // 6. Android 4x2 Locket Widget Style Picker with live visual preview
        Text('Gaya Widget Layar Depan Android (4x2)', style: t.labelSm),
        SizedBox(height: s.xs),
        Row(
          children: [
            Expanded(
              child: _WidgetStylePreviewCard(
                title: 'Foto Penuh',
                subtitle: 'Locket layar penuh',
                styleKey: 'full_photo',
                selected: _prefs.widgetStyle == 'full_photo',
                onTap: () =>
                    _savePrefs(_prefs.copyWith(widgetStyle: 'full_photo')),
              ),
            ),
            SizedBox(width: s.xs),
            Expanded(
              child: _WidgetStylePreviewCard(
                title: 'Split Hangat',
                subtitle: 'Polaroid + catatan',
                styleKey: 'cozy_split',
                selected: _prefs.widgetStyle == 'cozy_split',
                onTap: () =>
                    _savePrefs(_prefs.copyWith(widgetStyle: 'cozy_split')),
              ),
            ),
            SizedBox(width: s.xs),
            Expanded(
              child: _WidgetStylePreviewCard(
                title: 'Minimal',
                subtitle: 'Tipografi bersih',
                styleKey: 'minimal',
                selected: _prefs.widgetStyle == 'minimal',
                onTap: () =>
                    _savePrefs(_prefs.copyWith(widgetStyle: 'minimal')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 2: SOUND & NOTIFICATION STUDIO (WITH INSTANT PREVIEW + KEEP-ALIVE)
  // ===========================================================================

  Widget _buildSoundNotificationTab(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        Text('Nada Pesan Masuk', style: t.labelSm),
        SizedBox(height: s.xs),
        ...const [
          (key: 'pop', label: 'Pop Hangat'),
          (key: 'chime', label: 'Lonceng Kaca'),
          (key: 'bell', label: 'Tetes Lembut'),
          (key: 'silent', label: 'Hening'),
        ].map((item) {
          final selected = _prefs.chatSoundPreset == item.key;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? c.accentPrimary : c.textMuted,
            ),
            title: Text(item.label, style: t.bodyMd),
            trailing: item.key == 'silent'
                ? null
                : OutlinedButton(
                    onPressed: () => widget.onPreviewChatSound(item.key),
                    child: const Text('Tes'),
                  ),
            onTap: () {
              _savePrefs(_prefs.copyWith(chatSoundPreset: item.key));
              if (item.key != 'silent') {
                widget.onPreviewChatSound(item.key);
              }
            },
          );
        }),
        const Divider(),
        SizedBox(height: s.md),

        Text('Nada Dering Panggilan', style: t.labelSm),
        SizedBox(height: s.xs),
        ...const [
          (key: 'cozy', label: 'Melodi Senja'),
          (key: 'piano', label: 'Piano Lembut'),
          (key: 'system', label: 'Standar Hangat'),
        ].map((item) {
          final selected = _prefs.ringtonePreset == item.key;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? c.accentPrimary : c.textMuted,
            ),
            title: Text(item.label, style: t.bodyMd),
            trailing: OutlinedButton(
              onPressed: () => widget.onPreviewRingtone(item.key),
              child: const Text('Tes'),
            ),
            onTap: () {
              _savePrefs(_prefs.copyWith(ringtonePreset: item.key));
              widget.onPreviewRingtone(item.key);
            },
          );
        }),
        const Divider(),

        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.favorite_rounded, color: c.accentPartner),
          title: const Text('Nada Sapaan Kangen & Locket'),
          subtitle: const Text('Detak hati hangat + getar khusus'),
          trailing: OutlinedButton(
            onPressed: widget.onPreviewKangen,
            child: const Text('Tes'),
          ),
        ),

        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _prefs.vibrationEnabled,
          onChanged: (v) => _savePrefs(_prefs.copyWith(vibrationEnabled: v)),
          title: const Text('Getar saat notifikasi masuk'),
          subtitle: const Text('Membantu notifikasi lebih terasa di saku'),
        ),

        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _prefs.quietHoursEnabled,
          onChanged: (v) => _savePrefs(_prefs.copyWith(quietHoursEnabled: v)),
          title: const Text(AppCopy.quietHoursTitle),
          subtitle: Text(
            'Heningkan bunyi chat pukul ${_prefs.quietStartHour.toString().padLeft(2, '0')}:00 sampai ${_prefs.quietEndHour.toString().padLeft(2, '0')}:00 (call & kangen tetap berbunyi)',
          ),
        ),

        if (isAndroid) ...[
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _prefs.keepAliveEnabled,
            onChanged: (v) => _savePrefs(_prefs.copyWith(keepAliveEnabled: v)),
            title: const Text('Notifikasi Latar Belakang Aktif'),
            subtitle: const Text(
              'Jaga koneksi diam-diam agar pesan, Locket, dan panggilan langsung berbunyi meski HP terkunci',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.nightlight_round, color: c.statusSleep),
            title: const Text('Pengaturan Sleep-Call Android'),
            subtitle: const Text('Notifikasi dan bebas batasan baterai'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: widget.onOpenAndroidSurvival,
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // TAB 3: PROFILE, DAILY MOOD, AUTO-EXPIRE STATUS, UPDATE & HIDDEN INSPECTOR
  // ===========================================================================

  Widget _buildProfileTab(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final avatarUrl = widget.selfUser.avatarUrl;

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        // Editable Profile Header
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
                          width: 60,
                          height: 60,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => MascotAvatarBadge(
                            character: mascotForUserSlot(widget.selfUser.id),
                            mood: mascotMoodFromPreset(_statusPreset),
                            size: 60,
                          ),
                        ),
                      )
                    else
                      MascotAvatarBadge(
                        character: mascotForUserSlot(widget.selfUser.id),
                        mood: mascotMoodFromPreset(_statusPreset),
                        size: 60,
                      ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c.accentPrimary,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.bgCanvas, width: 2),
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
                                size: 13,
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
                  Text(widget.selfUser.displayName, style: t.titleLg),
                  Text(
                    'Ketuk foto untuk ganti avatar dengan crop 1:1',
                    style: t.bodySm,
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: s.lg),

        // Daily Mood Check-In
        DailyMoodCard(
          selfUser: widget.selfUser,
          partnerUser: widget.partnerUser,
          onUpdateMood: widget.onUpdateMood,
        ),
        SizedBox(height: s.lg),

        // Custom Status + Auto-Expire
        Text('Status Aktivitas', style: t.labelSm),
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
        TextField(
          controller: _statusText,
          decoration: const InputDecoration(
            hintText: 'Lagi ngapain nih? (mis. Lagi dengerin musik)',
          ),
        ),
        SizedBox(height: s.xs),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int?>(
                isExpanded: true,
                value: _statusExpireMinutes,
                decoration: const InputDecoration(labelText: 'Hapus otomatis'),
                items: const [
                  DropdownMenuItem(
                    value: null,
                    child: Text('Manual', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 60,
                    child: Text(
                      'Setelah 1 jam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 240,
                    child: Text(
                      'Setelah 4 jam',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 720,
                    child: Text('Hari ini', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (v) => setState(() => _statusExpireMinutes = v),
              ),
            ),
            SizedBox(width: s.xs),
            FilledButton(
              onPressed: () async {
                await widget.onUpdateStatus(
                  _statusPreset,
                  _statusText.text.trim(),
                  expiresInMinutes: _statusExpireMinutes,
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

        // Admin 6-char Pairing Code Generator
        if (widget.selfUser.isAdmin) ...[
          Container(
            padding: EdgeInsets.all(s.sm),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: s.radiusMd,
              border: Border.all(color: c.borderHairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(AppCopy.pairCodeTitle, style: t.titleSm),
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
                            const SnackBar(content: Text('Kode disalin.')),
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
                            if (mounted) setState(() => _pairingCode = res);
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

        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.system_update_alt_rounded, color: c.accentPrimary),
          title: const Text('Periksa Pembaruan Aplikasi'),
          subtitle: const Text('Cek versi terbaru ridhotasa'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: widget.onCheckForUpdate,
        ),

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
              icon: Icon(Icons.logout_rounded, size: 18, color: c.statusDanger),
              label: Text(
                'Keluar',
                style: t.labelMd.copyWith(color: c.statusDanger),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SelectableOptionCard extends StatelessWidget {
  const _SelectableOptionCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $subtitle',
      child: InkWell(
        borderRadius: s.radiusMd,
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: s.minTouchTarget),
          padding: EdgeInsets.all(s.sm),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : c.bgSurface,
            borderRadius: s.radiusMd,
            border: Border.all(
              color: selected ? c.accentPrimary : c.borderHairline,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: t.labelMd.copyWith(
                  color: selected ? c.accentPrimary : c.textPrimary,
                ),
              ),
              SizedBox(height: 2),
              Text(
                subtitle,
                style: t.bodySm.copyWith(fontSize: 11.5),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceChipBtn extends StatelessWidget {
  const _ChoiceChipBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: c.accentSoft,
      backgroundColor: c.bgSurface,
      side: BorderSide(color: selected ? c.accentPrimary : c.borderHairline),
      labelStyle: t.labelSm.copyWith(
        color: selected ? c.accentPrimary : c.textSecondary,
      ),
      shape: RoundedRectangleBorder(borderRadius: s.radiusPill),
    );
  }
}

class _WidgetStylePreviewCard extends StatelessWidget {
  const _WidgetStylePreviewCard({
    required this.title,
    required this.subtitle,
    required this.styleKey,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String styleKey;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Gaya widget $title',
      child: InkWell(
        borderRadius: s.radiusMd,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(s.xs),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : c.bgSurface,
            borderRadius: s.radiusMd,
            border: Border.all(
              color: selected ? c.accentPrimary : c.borderHairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              // Miniature visual preview of the 4x2 Android Home Screen widget
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: styleKey == 'full_photo'
                      ? c.accentPrimary.withValues(alpha: 0.35)
                      : c.bgCanvas,
                  borderRadius: s.radiusSm,
                  border: Border.all(color: c.borderHairline),
                ),
                padding: const EdgeInsets.all(4),
                child: styleKey == 'full_photo'
                    ? Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          height: 8,
                          width: 36,
                          decoration: BoxDecoration(
                            color: c.textPrimary.withValues(alpha: 0.75),
                            borderRadius: s.radiusPill,
                          ),
                        ),
                      )
                    : styleKey == 'cozy_split'
                        ? Row(
                            children: [
                              Container(
                                width: 22,
                                decoration: BoxDecoration(
                                  color: c.accentPrimary.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      height: 5,
                                      color: c.textPrimary.withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(height: 3),
                                    Container(
                                      height: 4,
                                      width: 24,
                                      color: c.textMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                height: 6,
                                width: 32,
                                color: c.accentPrimary,
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 4,
                                width: 44,
                                color: c.textSecondary,
                              ),
                            ],
                          ),
              ),
              SizedBox(height: s.xs),
              Text(
                title,
                style: t.labelSm.copyWith(
                  color: selected ? c.accentPrimary : c.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: t.overline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
