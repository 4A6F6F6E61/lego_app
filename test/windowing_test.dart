// Exercises the desktop windowing path with flutter_test's simulated windowing system. Runs only when Flutter's
// `windowing` feature flag is on (`flutter config --enable-windowing`, main channel).
// ignore_for_file: invalid_use_of_internal_member, implementation_imports

import 'package:flutter/foundation.dart';
import 'package:flutter/src/foundation/_features.dart' as features;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/app.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/platform/windowing.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, ThemeMode;

class _DarkTheme extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.dark;
}

void main() {
  testWidgets('dialogs open as native windows and return their result', (tester) async {
    if (!features.isWindowingEnabled) {
      markTestSkipped('Flutter windowing feature flag is off');
      return;
    }
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(desktopWindowingEnabled, isTrue);
    dialogWindowChrome = (child) => DialogWindowApp(child: child);

    bool? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeModeProvider.overrideWith(_DarkTheme.new)],
        child: DesktopWindowHost(
          child: MaterialApp(
            localizationsDelegates: FLocalizations.localizationsDelegates,
            supportedLocales: FLocalizations.supportedLocales,
            builder: (context, child) => AppChrome(child: child!),
            home: Builder(
              builder: (context) => Center(
                child: FButton(
                  mainAxisSize: MainAxisSize.min,
                  onPress: () async => result = await confirmAction(
                    context,
                    title: 'Reset progress?',
                    message: 'Opened in its own window',
                    confirmLabel: 'Reset',
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
      wrapWithView: false,
    );
    await tester.pumpAndSettle();

    final registry = WindowRegistry.of(tester.element(find.text('Open')));
    expect(registry.windows, hasLength(1), reason: 'only the main window');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(registry.windows, hasLength(2), reason: 'the dialog got its own window');
    final dialogWindow = registry.windows.last.controller;
    expect(dialogWindow, isA<DialogWindowController>());
    expect((dialogWindow as DialogWindowController).parent, registry.windows.first.controller);
    expect(find.text('Opened in its own window'), findsOneWidget);
    // The OS draws the close button of a native window, so the in-app one is hidden.
    expect(find.bySemanticsLabel('Close'), findsNothing);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(registry.windows, hasLength(1), reason: 'the dialog window was destroyed');
    expect(find.text('Opened in its own window'), findsNothing);
  });
}
