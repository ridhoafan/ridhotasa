import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridhotasa/main.dart';
import 'package:ridhotasa/theme/app_theme.dart';
import 'package:ridhotasa/ui/state/app_controller.dart';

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

  testWidgets('Lampu Mati OLED Sleep Mode renders cleanly with zero overflow', (tester) async {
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
}
