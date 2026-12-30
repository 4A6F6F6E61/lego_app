import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:material_ui/material_ui.dart';

/// The app's forui themes: a clean neutral base with a LEGO-blue accent and slightly translucent cards, so the soft
/// color backdrop shines through.
abstract final class AppTheme {
  static final _lightColors = FColors(
    brightness: Brightness.light,
    systemOverlayStyle: SystemUiOverlayStyle.dark,
    barrier: const Color(0x33101828),
    background: const Color(0xFFF4F6FB),
    foreground: const Color(0xFF0B1220),
    primary: const Color(0xFF0B63CE),
    primaryForeground: const Color(0xFFFFFFFF),
    secondary: const Color(0xFFE9EDF5),
    secondaryForeground: const Color(0xFF0B1220),
    muted: const Color(0xFFEDF0F6),
    mutedForeground: const Color(0xFF5B6678),
    destructive: const Color(0xFFDC2626),
    destructiveForeground: const Color(0xFFFFFFFF),
    error: const Color(0xFFDC2626),
    errorForeground: const Color(0xFFFFFFFF),
    card: const Color(0xD9FFFFFF),
    border: const Color(0x1A0B1220),
  );

  static final _darkColors = FColors(
    brightness: Brightness.dark,
    systemOverlayStyle: SystemUiOverlayStyle.light,
    barrier: const Color(0x66000000),
    background: const Color(0xFF0A0C11),
    foreground: const Color(0xFFF3F5F9),
    primary: const Color(0xFF4C9AFF),
    primaryForeground: const Color(0xFF051226),
    secondary: const Color(0xFF1B202A),
    secondaryForeground: const Color(0xFFF3F5F9),
    muted: const Color(0xFF181C25),
    mutedForeground: const Color(0xFF97A1B2),
    destructive: const Color(0xFFFF6467),
    destructiveForeground: const Color(0xFFFFFFFF),
    error: const Color(0xFFFF6467),
    errorForeground: const Color(0xFFFFFFFF),
    card: const Color(0xC7141820),
    border: const Color(0x17FFFFFF),
  );

  /// Desktop themes use denser spacing; touch themes larger hit targets.
  static bool get _isTouch => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => true,
    _ => false,
  };

  static final FThemeData light = FThemeData(colors: _lightColors, touch: _isTouch, debugLabel: 'Lego Light');
  static final FThemeData dark = FThemeData(colors: _darkColors, touch: _isTouch, debugLabel: 'Lego Dark');

  static FThemeData of(Brightness brightness) => brightness == Brightness.dark ? dark : light;

  static ThemeData material(Brightness brightness) {
    final base = of(brightness).toApproximateMaterialTheme();
    return base.copyWith(
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...base.pageTransitionsTheme.builders,
          TargetPlatform.android: const _ModalAwarePredictiveBackBuilder(),
        },
      ),
    );
  }
}

/// Propagates whether the enclosing shell route is currently the top-most route on the root navigator.
///
/// When a modal, sheet, or full-screen overlay is pushed onto the root navigator (`useRootNavigator: true`), routes
/// inside a nested branch navigator remain `isCurrent` on their own navigator. Exposing this flag lets Android's
/// predictive-back gesture yield to the root modal instead of popping the page behind it.
class RootRouteScope extends InheritedWidget {
  const RootRouteScope({super.key, required this.isCurrent, required super.child});

  final bool isCurrent;

  static bool isCurrentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RootRouteScope>()?.isCurrent ?? true;

  @override
  bool updateShouldNotify(RootRouteScope oldWidget) => isCurrent != oldWidget.isCurrent;
}

class _ModalAwarePredictiveBackBuilder extends PageTransitionsBuilder {
  const _ModalAwarePredictiveBackBuilder();

  static const _delegate = PredictiveBackPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return PopScope(
      canPop: RootRouteScope.isCurrentOf(context),
      child: _delegate.buildTransitions(route, context, animation, secondaryAnimation, child),
    );
  }
}

/// Semantic accent colors shared by the whole app (status, progress, part flags).
abstract final class AppPalette {
  static const success = Color(0xFF10B981);
  static const warning = Color(0xFFF59E0B);
  static const info = Color(0xFF3B82F6);
  static const spare = Color(0xFF8B5CF6);
  static const lost = Color(0xFFEF4444);
  static const legoRed = Color(0xFFE3000B);
  static const legoYellow = Color(0xFFFFCF00);

  /// Red → amber → green as a set or part gets completed.
  static Color progress(double value) {
    final p = value.clamp(0.0, 1.0);
    if (p >= 1.0) return success;
    if (p < 0.5) return Color.lerp(lost, warning, p / 0.5)!;
    return Color.lerp(warning, success, (p - 0.5) / 0.5)!;
  }
}

extension LegoSetStatusStyle on LegoSetStatus {
  String get label => switch (this) {
    LegoSetStatus.backlog => 'Backlog',
    LegoSetStatus.currentlyBuilding => 'Building',
    LegoSetStatus.built => 'Built',
  };

  IconData get icon => switch (this) {
    LegoSetStatus.backlog => FLucideIcons.archive,
    LegoSetStatus.currentlyBuilding => FLucideIcons.hammer,
    LegoSetStatus.built => FLucideIcons.circleCheck,
  };

  Color get color => switch (this) {
    LegoSetStatus.backlog => AppPalette.info,
    LegoSetStatus.currentlyBuilding => AppPalette.warning,
    LegoSetStatus.built => AppPalette.success,
  };
}
