import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/core/models/models.dart';
import 'package:ridhotasa/core/network/session_store.dart';
import 'package:ridhotasa/main.dart';
import 'package:ridhotasa/theme/app_theme.dart';
import 'package:ridhotasa/ui/screens/auth_screen.dart';
import 'package:ridhotasa/ui/screens/customization_screen.dart';
import 'package:ridhotasa/ui/state/app_controller.dart';
import 'package:ridhotasa/ui/widgets/ldr_delights_widgets.dart';
import 'package:ridhotasa/ui/widgets/photo_editor_screen.dart';
import 'package:ridhotasa/ui/widgets/voice_note_bubble.dart';

// Minimal valid 1x1 transparent PNG for deterministic PhotoEditorScreen tests.
final _kOnePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  testWidgets('Desktop adaptive layout (1280x800) renders without overflow & hides Tech Inspector by default', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = AppController.preview();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(RidhotasaApp(controller: ctrl));
    await tester.pump(const Duration(milliseconds: 300));

    final err = tester.takeException();
    expect(err, isNull, reason: err?.toString());
    expect(ctrl.techInspectorUnlocked.value, isFalse);
    expect(find.textContaining('ridhotasa'), findsWidgets);
    expect(find.textContaining('obrolan'), findsWidgets);
  });

  testWidgets('Android Portrait adaptive layout (390x844) renders cleanly without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = AppController.preview(updateAvailable: true);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(RidhotasaApp(controller: ctrl));
    await tester.pump(const Duration(milliseconds: 300));

    final err = tester.takeException();
    expect(err, isNull, reason: err?.toString());
    expect(find.textContaining('versi baru'), findsWidgets);
  });

  testWidgets('Lampu Mati OLED Sleep Mode (Sleep Video Call) renders cleanly with zero overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final themeCtrl = ThemeController(AppThemeMode.lampuMati);
    final ctrl = AppController.preview(
      themeController: themeCtrl,
      inRoom: true,
      sleepMode: true,
    );

    await tester.pumpWidget(RidhotasaApp(controller: ctrl));
    await tester.pump(const Duration(milliseconds: 300));

    final err = tester.takeException();
    expect(err, isNull, reason: err?.toString());

    await tester.pumpWidget(const SizedBox.shrink());
    ctrl.dispose();
    themeCtrl.dispose();
  });

  testWidgets('v1.1.0 Simplified Login shows Ridho/Tasa picker without front-screen server URL or pairing tab', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppThemeMode.senja),
        home: AuthScreen(
          initialServerUrl: kDefaultServerUrl,
          slots: const [
            UserSlotCard(id: 1, username: 'ridho', displayName: 'Ridho', role: 'admin'),
            UserSlotCard(id: 2, username: 'tasa', displayName: 'Tasa', role: 'partner'),
          ],
          loadingSlots: false,
          submitting: false,
          onRefreshSlots: (_) async {},
          onLogin: ({required serverUrl, required username, required password}) async {},
          onPair: ({required serverUrl, required code}) async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final err = tester.takeException();
    expect(err, isNull, reason: err?.toString());
    expect(find.text('Ridho'), findsOneWidget);
    expect(find.text('Tasa'), findsOneWidget);
    expect(find.text('Kode Pasangan'), findsNothing);
    expect(find.textContaining('Pengaturan Server'), findsOneWidget);
  });

  testWidgets('v1.2.0 PhotoEditorScreen Interactive Crop Box, aspect presets & Rotate 90 render without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppThemeMode.senja),
        home: PhotoEditorScreen(
          imageFile: File('dummy.png'),
          mode: PhotoEditorMode.chat,
          imageProviderOverride: MemoryImage(_kOnePixelPng),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Kirim Foto'), findsOneWidget);
    expect(find.text('Bebas'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('4:3'), findsOneWidget);
    expect(find.text('16:9'), findsOneWidget);
    expect(find.text('9:16'), findsOneWidget);

    // Tap aspect presets to verify crop-box reflows cleanly without exceptions.
    await tester.tap(find.text('1:1'));
    await tester.pump();
    await tester.tap(find.text('16:9'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('v1.1.0 Ruang Berdua active room renders cleanly on Mobile Portrait & Desktop without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrlMobile = AppController.preview(inRoom: true);
    await tester.pumpWidget(RidhotasaApp(controller: ctrlMobile));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    ctrlMobile.dispose();

    tester.view.physicalSize = const Size(1280, 800);
    final ctrlDesktop = AppController.preview(inRoom: true);
    await tester.pumpWidget(RidhotasaApp(controller: ctrlDesktop));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    ctrlDesktop.dispose();
  });

  test('v1.2.0 Theme & Accent Studio: all 18 (3 themes x 6 palettes) meet WCAG AA contrast >= 4.5:1', () {
    expect(AccentPalette.values.length, equals(6));
    for (final mode in AppThemeMode.values) {
      for (final palette in AccentPalette.values) {
        final theme = AppTheme.build(mode, accent: palette);
        final ext = theme.extension<AppColorsExtension>();
        expect(ext, isNotNull, reason: 'Missing AppColorsExtension for $mode / $palette');
        final accentContrast = _contrastRatio(ext!.accentOnPrimary, ext.accentPrimary);
        expect(
          accentContrast,
          greaterThanOrEqualTo(4.5),
          reason: '$mode / $palette accent contrast $accentContrast < 4.5',
        );
        final bodyContrast = _contrastRatio(ext.textPrimary, ext.bgCanvas);
        expect(
          bodyContrast,
          greaterThanOrEqualTo(4.5),
          reason: '$mode / $palette textPrimary contrast $bodyContrast < 4.5',
        );
      }
    }
  });

  testWidgets('v1.2.0 CustomizationScreen (3 tabs) renders cleanly with zero overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final themeCtrl = ThemeController(AppThemeMode.senja);
    addTearDown(themeCtrl.dispose);

    const self = UserProfile(
      id: 1, username: 'ridho', displayName: 'Ridho', role: 'admin',
      statusPreset: 'online', statusText: 'Lagi santai', isOnline: true, lastSeenAt: 1735280000000,
    );
    const partner = UserProfile(
      id: 2, username: 'tasa', displayName: 'Tasa', role: 'partner',
      statusPreset: 'nobar', statusText: 'Siap nobar', isOnline: true, lastSeenAt: 1735280000000,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppThemeMode.senja),
        home: CustomizationScreen(
          selfUser: self,
          partnerUser: partner,
          appVersionLabel: '1.2.0+3',
          preferences: const AppearancePreferences(),
          themeController: themeCtrl,
          techInspectorUnlocked: false,
          resolveMediaUrl: (u) => u,
          mediaHeaders: const {},
          onUpdatePreferences: (_) async {},
          onUpdateStatus: (_, __, {int? expiresInMinutes}) async {},
          onUpdateMood: (_, __, ___) async {},
          onUpdateAvatar: (_) async {},
          onPreviewChatSound: (_) async {},
          onPreviewRingtone: (_) async {},
          onPreviewKangen: () async {},
          onGeneratePairingCode: () async => null,
          onCheckForUpdate: () async => 'Sudah terbaru',
          onOpenAndroidSurvival: () async {},
          onTechInspectorUnlockedChanged: (_) {},
          onOpenTechInspector: () {},
          onLogout: () async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    // Switch through Suara & Notif and Profil tabs.
    await tester.tap(find.textContaining('Suara'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('v1.2.0 VoiceNoteBubble, DateRouletteCard & CoupleMilestonesView render without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppThemeMode.senja),
        home: Scaffold(
          body: Column(
            children: [
              VoiceNoteBubble(
                media: const MediaAttachment(
                  id: 'med_vn_1',
                  url: '/api/media/med_vn_1',
                  mimeType: 'audio/mp4',
                  sizeBytes: 32768,
                  originalName: 'vn.m4a',
                  durationMs: 14000,
                ),
                resolveMediaUrl: (u) => u,
                mediaHeaders: const {},
                isSelf: true,
              ),
              DateRouletteCard(
                checklist: const [
                  ChecklistItem(id: 1, title: 'Makan ramen bareng', isDone: false, createdBy: 1, updatedAt: 1735280000000),
                ],
                watchlist: const [],
                onSendToChat: (_) async {},
              ),
              Expanded(
                child: CoupleMilestonesView(
                  milestones: const [
                    CoupleMilestone(
                      id: 1, title: 'Ketemu di Bandung', targetDate: '2027-07-20',
                      icon: 'train', kind: 'countdown', isPinnedWidget: true,
                      createdBy: 1, createdAt: 1735280000000, updatedAt: 1735280000000,
                    ),
                  ],
                  dayCount: 561,
                  onCreateMilestone: ({required title, required targetDate, required kind, required isPinnedWidget}) async {},
                  onTogglePinWidget: (_) async {},
                  onDeleteMilestone: (_) async {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('1x'), findsOneWidget);
    expect(find.text('Ketemu di Bandung'), findsOneWidget);
  });
}
