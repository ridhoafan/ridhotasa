import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../platform/native_call_bridge.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// Simplified 2-person Welcome & Login screen for `ridhotasa` v1.1.0.
/// Auto-connects to the default server with ZERO server URL input or pairing tab
/// clutter on the front screen: pick **Ridho** or **Tasa**, enter password, enter!
/// Advanced server override & 6-char pairing code live cleanly inside a discreet
/// "Pengaturan Server" dialog at the bottom.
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
  static const List<UserSlotCard> _defaultCoupleSlots = <UserSlotCard>[
    UserSlotCard(id: 1, username: 'ridho', displayName: 'Ridho', role: 'admin'),
    UserSlotCard(id: 2, username: 'tasa', displayName: 'Tasa', role: 'partner'),
  ];

  late String _serverUrl;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  late UserSlotCard _selectedSlot;

  List<UserSlotCard> get _effectiveSlots =>
      widget.slots.isNotEmpty ? widget.slots : _defaultCoupleSlots;

  @override
  void initState() {
    super.initState();
    _serverUrl = widget.initialServerUrl;
    _selectedSlot = _effectiveSlots.first;
  }

  @override
  void didUpdateWidget(covariant AuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.slots.isNotEmpty) {
      final matched = widget.slots.where((s) => s.id == _selectedSlot.id);
      _selectedSlot =
          matched.isNotEmpty ? matched.first : widget.slots.first;
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    final pass = _passwordController.text;
    if (pass.isEmpty || widget.submitting) return;
    await widget.onLogin(
      serverUrl: _serverUrl,
      username: _selectedSlot.username,
      password: pass,
    );
  }

  Future<void> _openAdvancedServerDialog() async {
    final urlCtrl = TextEditingController(text: _serverUrl);
    final codeCtrl = TextEditingController();
    var pairMode = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          return AlertDialog(
            title: Text(AppCopy.serverSettingsCta, style: ctx.text.titleMd),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: AppCopy.serverLabel,
                      hintText: 'https://ridhotasa.afandev.web.id',
                    ),
                  ),
                  SizedBox(height: ctx.space.sm),
                  TextButton(
                    onPressed: () => setLocal(() => pairMode = !pairMode),
                    child: Text(
                      pairMode
                          ? 'Gunakan sandi biasa'
                          : AppCopy.pairTabCta,
                    ),
                  ),
                  if (pairMode) ...[
                    SizedBox(height: ctx.space.xs),
                    Text(AppCopy.pairHelper, style: ctx.text.bodySm),
                    SizedBox(height: ctx.space.xs),
                    TextField(
                      controller: codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 8,
                      style: ctx.text.monoMd.copyWith(letterSpacing: 3),
                      decoration: const InputDecoration(
                        labelText: 'Kode 6 huruf',
                        hintText: 'A7K9M2',
                        counterText: '',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () async {
                  final nextUrl = urlCtrl.text.trim();
                  if (nextUrl.isNotEmpty) {
                    setState(() => _serverUrl = nextUrl);
                  }
                  Navigator.of(ctx).pop();
                  if (pairMode && codeCtrl.text.trim().isNotEmpty) {
                    await widget.onPair(
                      serverUrl: _serverUrl,
                      code: codeCtrl.text.trim().toUpperCase(),
                    );
                  } else if (nextUrl.isNotEmpty) {
                    await widget.onRefreshSlots(nextUrl);
                  }
                },
                child: Text(pairMode ? 'Hubungkan' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    );
    urlCtrl.dispose();
    codeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final slots = _effectiveSlots;

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(s.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: MochiKopiPair(width: 192, height: 118)),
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
                  SizedBox(height: s.xl),

                  Text(AppCopy.slotPickerTitle, style: t.labelSm),
                  SizedBox(height: s.xs),

                  // Direct 2-person picker (Ridho & Tasa)
                  Row(
                    children: slots.map((slot) {
                      final selected = _selectedSlot.id == slot.id;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: slot == slots.first ? s.xs : 0,
                            left: slot == slots.last ? s.xs : 0,
                          ),
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: 'Pilih akun ${slot.displayName}',
                            child: InkWell(
                              borderRadius: s.radiusMd,
                              onTap: () => setState(() => _selectedSlot = slot),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.sm,
                                  vertical: s.md,
                                ),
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
                                      size: 52,
                                    ),
                                    SizedBox(height: s.xs),
                                    Text(
                                      slot.displayName,
                                      style: t.titleSm,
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
                  ),

                  SizedBox(height: s.md),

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
                    onSubmitted: (_) => _submitLogin(),
                  ),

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
                    onPressed: widget.submitting ? null : _submitLogin,
                    child: widget.submitting
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accentOnPrimary,
                            ),
                          )
                        : Text('${AppCopy.loginCta} sebagai ${_selectedSlot.displayName}'),
                  ),

                  SizedBox(height: s.md),
                  Center(
                    child: TextButton(
                      onPressed: _openAdvancedServerDialog,
                      child: Text(
                        AppCopy.serverSettingsCta,
                        style: t.bodySm.copyWith(color: c.textMuted),
                      ),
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

/// Guided 2-Step Android Survival Setup card ("Biar call tidak putus saat ketiduran").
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
