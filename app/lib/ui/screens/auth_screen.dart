import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../platform/native_call_bridge.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// 2-person zero-registration Welcome, Slot Picker, Password Login, and
/// 6-character 1-tap Pairing flow for `ridhotasa`.
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.initialServerUrl,
    required this.slots,
    required this.loadingSlots,
    required this.submitting,
    this.errorMessage,
    required this.onRefreshSlots,
    required this.onLogin,
    required this.onPair,
  });

  final String initialServerUrl;
  final List<UserSlotCard> slots;
  final bool loadingSlots;
  final bool submitting;
  final String? errorMessage;
  final Future<void> Function(String serverUrl) onRefreshSlots;
  final Future<void> Function({
    required String serverUrl,
    required String username,
    required String password,
  }) onLogin;
  final Future<void> Function({
    required String serverUrl,
    required String code,
  }) onPair;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late final TextEditingController _serverController;
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _pairCodeController = TextEditingController();

  bool _pairingMode = false;
  bool _showServerField = false;
  bool _obscurePassword = true;
  int? _selectedSlotId;

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(text: widget.initialServerUrl);
    if (widget.slots.isNotEmpty) {
      _selectSlot(widget.slots.first);
    }
  }

  @override
  void didUpdateWidget(covariant AuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slots.isEmpty &&
        widget.slots.isNotEmpty &&
        _selectedSlotId == null) {
      _selectSlot(widget.slots.first);
    }
  }

  @override
  void dispose() {
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _pairCodeController.dispose();
    super.dispose();
  }

  void _selectSlot(UserSlotCard slot) {
    setState(() {
      _selectedSlotId = slot.id;
      _usernameController.text = slot.username;
    });
  }

  Future<void> _submit() async {
    final url = _serverController.text.trim();
    if (_pairingMode) {
      final code = _pairCodeController.text.trim().toUpperCase();
      if (code.isEmpty) return;
      await widget.onPair(serverUrl: url, code: code);
    } else {
      final user = _usernameController.text.trim();
      final pass = _passwordController.text;
      if (user.isEmpty || pass.isEmpty) return;
      await widget.onLogin(serverUrl: url, username: user, password: pass);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(s.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: MochiKopiPair(width: 196, height: 120)),
                  SizedBox(height: s.md),
                  Text(
                    AppCopy.welcomeTitle,
                    style: t.displayMd,
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: s.xs),
                  Text(
                    AppCopy.welcomeSubtitle,
                    style: t.bodySm,
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: s.lg),

                  // Mode switcher: Password vs 6-char Pairing Code
                  Container(
                    padding: EdgeInsets.all(s.xxs),
                    decoration: BoxDecoration(
                      color: c.bgRail,
                      borderRadius: s.radiusPill,
                      border: Border.all(color: c.borderHairline),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ModeTabButton(
                            label: 'Masuk Akun',
                            selected: !_pairingMode,
                            onTap: () => setState(() => _pairingMode = false),
                          ),
                        ),
                        Expanded(
                          child: _ModeTabButton(
                            label: 'Kode Pasangan',
                            selected: _pairingMode,
                            onTap: () => setState(() => _pairingMode = true),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: s.md),

                  // Server URL disclosure toggle (stays clean for non-tech partner)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Server: ${_serverController.text}',
                          style: t.monoSm,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(
                          () => _showServerField = !_showServerField,
                        ),
                        child: Text(_showServerField ? 'Sembunyikan' : 'Ubah'),
                      ),
                    ],
                  ),
                  if (_showServerField) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _serverController,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(
                              labelText: AppCopy.serverLabel,
                              hintText: 'http://127.0.0.1:8080',
                            ),
                          ),
                        ),
                        SizedBox(width: s.xs),
                        OutlinedButton(
                          onPressed: widget.loadingSlots
                              ? null
                              : () => widget.onRefreshSlots(
                                    _serverController.text.trim(),
                                  ),
                          child: const Text('Cek'),
                        ),
                      ],
                    ),
                    SizedBox(height: s.md),
                  ],

                  if (!_pairingMode) ...[
                    // Fixed 2-person Slot Picker
                    if (widget.slots.isNotEmpty) ...[
                      Text(AppCopy.slotPickerTitle, style: t.labelSm),
                      SizedBox(height: s.xs),
                      Row(
                        children: widget.slots.map((slot) {
                          final selected = _selectedSlotId == slot.id;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: slot == widget.slots.first ? s.xs : 0,
                                left: slot == widget.slots.last ? s.xs : 0,
                              ),
                              child: Semantics(
                                button: true,
                                selected: selected,
                                label: 'Pilih akun ${slot.displayName}',
                                child: InkWell(
                                  borderRadius: s.radiusMd,
                                  onTap: () => _selectSlot(slot),
                                child: Container(
                                  padding: EdgeInsets.all(s.sm),
                                  decoration: BoxDecoration(
                                    color: selected ? c.accentSoft : c.bgSurface,
                                    borderRadius: s.radiusMd,
                                    border: Border.all(
                                      color: selected
                                          ? c.accentPrimary
                                          : c.borderHairline,
                                      width: selected ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      MascotAvatarBadge(
                                        character: mascotForUserSlot(slot.id),
                                        showPresenceDot: false,
                                        size: 48,
                                      ),
                                      SizedBox(height: s.xs),
                                      Text(
                                        slot.displayName,
                                        style: t.titleSm,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '@${slot.username}',
                                        style: t.bodySm.copyWith(fontSize: 12),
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
                      ),
                      SizedBox(height: s.md),
                    ] else ...[
                      TextField(
                        controller: _usernameController,
                        decoration: const InputDecoration(
                          labelText: 'Nama panggilan / username',
                          hintText: 'ridho atau tasa',
                        ),
                      ),
                      SizedBox(height: s.sm),
                    ],
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: AppCopy.passwordHint,
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Tampilkan sandi'
                              : 'Sembunyikan sandi',
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ] else ...[
                    Container(
                      padding: EdgeInsets.all(s.md),
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: s.radiusMd,
                        border: Border.all(color: c.borderHairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(AppCopy.pairTabCta, style: t.titleSm),
                          SizedBox(height: s.xs),
                          Text(AppCopy.pairHelper, style: t.bodySm),
                          SizedBox(height: s.md),
                          TextField(
                            controller: _pairCodeController,
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 8,
                            style: t.monoLg.copyWith(letterSpacing: 4),
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(
                              hintText: 'A7K9M2',
                              counterText: '',
                            ),
                            onSubmitted: (_) => _submit(),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (widget.errorMessage != null) ...[
                    SizedBox(height: s.sm),
                    Container(
                      padding: EdgeInsets.all(s.sm),
                      decoration: BoxDecoration(
                        color: c.statusDanger.withValues(alpha: 0.14),
                        borderRadius: s.radiusMd,
                        border: Border.all(
                          color: c.statusDanger.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        widget.errorMessage!,
                        style: t.bodySm.copyWith(color: c.statusDanger),
                      ),
                    ),
                  ],

                  SizedBox(height: s.lg),
                  FilledButton(
                    onPressed: widget.submitting ? null : _submit,
                    child: widget.submitting
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accentOnPrimary,
                            ),
                          )
                        : Text(
                            _pairingMode
                                ? 'Hubungkan Sekarang'
                                : AppCopy.loginCta,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Guided 2-Step Android Survival Setup card ("Biar call nggak putus pas tidur").
class AndroidSurvivalSheet extends StatelessWidget {
  const AndroidSurvivalSheet({
    super.key,
    required this.status,
    required this.onRequestNotifications,
    required this.onRequestBatteryExemption,
  });

  final AndroidSurvivalStatus status;
  final VoidCallback onRequestNotifications;
  final VoidCallback onRequestBatteryExemption;

  @override
  Widget build(BuildContext context) {
    final s = context.space;
    final t = context.text;

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(s.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: MochiKopiPair(width: 150, height: 96, sleeping: true),
            ),
            SizedBox(height: s.sm),
            Text(
              AppCopy.survivalTitle,
              style: t.titleMd,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: s.md),
            _SurvivalStepRow(
              done: status.notificationsGranted,
              title: AppCopy.survivalStep1Title,
              subtitle: AppCopy.survivalStep1Desc,
              onTap: onRequestNotifications,
            ),
            SizedBox(height: s.xs),
            _SurvivalStepRow(
              done: status.batteryOptimizationIgnored,
              title: AppCopy.survivalStep2Title,
              subtitle: AppCopy.survivalStep2Desc,
              onTap: onRequestBatteryExemption,
            ),
            SizedBox(height: s.md),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(AppCopy.laterCta),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurvivalStepRow extends StatelessWidget {
  const _SurvivalStepRow({
    required this.done,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool done;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      padding: EdgeInsets.all(s.sm),
      decoration: BoxDecoration(
        color: c.bgCanvas,
        borderRadius: s.radiusMd,
        border: Border.all(
          color: done ? c.statusOnline.withValues(alpha: 0.5) : c.borderHairline,
        ),
      ),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.circle_outlined,
            color: done ? c.statusOnline : c.accentPrimary,
          ),
          SizedBox(width: s.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.labelMd),
                Text(subtitle, style: t.bodySm),
              ],
            ),
          ),
          if (!done)
            FilledButton(
              onPressed: onTap,
              child: const Text('Izinkan'),
            ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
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

    return InkWell(
      borderRadius: s.radiusPill,
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: s.minTouchTarget),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.bgSurface : Colors.transparent,
          borderRadius: s.radiusPill,
          border: selected ? Border.all(color: c.borderHairline) : null,
        ),
        child: Text(
          label,
          style: t.labelMd.copyWith(
            color: selected ? c.accentPrimary : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
