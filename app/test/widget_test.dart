import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/core/models/models.dart';
import 'package:ridhotasa/core/network/session_store.dart';
import 'package:ridhotasa/main.dart';
import 'package:ridhotasa/theme/app_theme.dart';
import 'package:ridhotasa/ui/screens/auth_screen.dart';
import 'package:ridhotasa/ui/state/app_controller.dart';
import 'package:ridhotasa/ui/widgets/photo_editor_screen.dart';

// Minimal valid 1x1 transparent PNG for deterministic PhotoEditorScreen tests.
final _kOnePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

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
    // Update banner should surface when updateAvailable is true.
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

    // Unmount and dispose controller before test invariants verify no pending timers.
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
    // Front screen must NOT clutter with "Kode Pasangan" tab or raw URL text input.
    expect(find.text('Kode Pasangan'), findsNothing);
    expect(find.textContaining('Pengaturan Server'), findsOneWidget);
  });

  testWidgets('v1.1.0 PhotoEditorScreen renders Crop, Draw, Text, Sticker & Caption without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppThemeMode.senja),
        home: PhotoEditorScreen(
          imageFile: File('dummy.png'),
          mode: PhotoEditorMode.locket,
          imageProviderOverride: MemoryImage(_kOnePixelPng),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final err = tester.takeException();
    expect(err, isNull, reason: err?.toString());
    expect(find.text('Kirim Locket'), findsOneWidget);
  });

  testWidgets('v1.1.0 Ruang Berdua active room renders cleanly on Mobile Portrait & Desktop without overflow', (tester) async {
    // Mobile Portrait (390x844)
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

    // Desktop (1280x800)
    tester.view.physicalSize = const Size(1280, 800);
    final ctrlDesktop = AppController.preview(inRoom: true);
    await tester.pumpWidget(RidhotasaApp(controller: ctrlDesktop));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    ctrlDesktop.dispose();
  });
}
