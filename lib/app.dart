import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/router.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The main window.
class LegoApp extends ConsumerWidget {
  const LegoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Lego Tracker',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      themeMode: ref.watch(themeModeProvider),
      theme: AppTheme.material(Brightness.light),
      darkTheme: AppTheme.material(Brightness.dark),
      localizationsDelegates: FLocalizations.localizationsDelegates,
      supportedLocales: FLocalizations.supportedLocales,
      builder: (context, child) => AppChrome(child: _SaveErrorListener(child: child!)),
    );
  }
}

/// A desktop dialog window: same theme and localizations as the main window, no router.
class DialogWindowApp extends ConsumerWidget {
  const DialogWindowApp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: ref.watch(themeModeProvider),
      theme: AppTheme.material(Brightness.light),
      darkTheme: AppTheme.material(Brightness.dark),
      localizationsDelegates: FLocalizations.localizationsDelegates,
      supportedLocales: FLocalizations.supportedLocales,
      builder: (context, child) => AppChrome(child: child!),
      home: child,
    );
  }
}

/// forui theme (following the Material brightness), toasts and tooltips for a window.
class AppChrome extends StatelessWidget {
  const AppChrome({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: AppTheme.of(Theme.brightnessOf(context)),
      child: FToaster(
        child: FTooltipGroup(
          child: GestureDetector(
            // Tapping outside a text field dismisses the keyboard / commits the field.
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            behavior: HitTestBehavior.translucent,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Shows failed background saves (optimistic updates that had to be rolled back) as toasts.
class _SaveErrorListener extends ConsumerWidget {
  const _SaveErrorListener({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(saveErrorsProvider, (_, error) {
      if (error != null) showAppToast(context, 'Not saved', description: error.message, error: true);
    });
    return child;
  }
}
