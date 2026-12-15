import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/theme/app_theme.dart';

/// A subtle, blurred wash of color behind the whole app.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final strength = colors.brightness == Brightness.dark ? 0.028 : 0.022;

    // Full-size radial gradients (not clipped circles) with an eased falloff, so no edges are visible.
    Widget glow(Alignment center, Color color, double radius) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: radius,
          colors: [
            color.withValues(alpha: strength),
            color.withValues(alpha: strength * 0.45),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
    );

    return ColoredBox(
      color: colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 72, sigmaY: 72),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    glow(const Alignment(-0.9, -1.0), colors.primary, 1.25),
                    glow(const Alignment(1.0, 1.0), AppPalette.legoRed, 1.05),
                  ],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// A frosted-glass panel: blurs whatever is behind it and tints it with a translucent background.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.blur = 24,
    this.opacity = 0.6,
    this.shadow = const [],
  });

  final Widget child;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final double blur;
  final double opacity;
  final List<BoxShadow> shadow;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final panel = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background.withValues(alpha: opacity),
            borderRadius: borderRadius,
            border: border,
          ),
          child: child,
        ),
      ),
    );
    if (shadow.isEmpty) return panel;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: shadow),
      child: panel,
    );
  }
}

/// Shadow of floating panels (sidebar, bottom bar).
List<BoxShadow> floatingShadow(FColors colors) => [
  BoxShadow(
    color: const Color(0xFF000000).withValues(alpha: colors.brightness == Brightness.dark ? 0.35 : 0.08),
    blurRadius: 24,
    offset: const Offset(0, 8),
  ),
];

/// The app's card: translucent fill, hairline border, rounded corners and an optional hover/press effect.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onPress,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.borderWidth = 1,
    this.borderRadius,
    this.clip = false,
    this.semanticsLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;
  final BorderRadius? borderRadius;
  final bool clip;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final radius = borderRadius ?? theme.style.borderRadius.xl;

    Widget box({bool hovered = false}) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      padding: padding,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: hovered
            ? Color.alphaBlend(colors.primary.withValues(alpha: 0.05), color ?? colors.card)
            : (color ?? colors.card),
        borderRadius: radius,
        border: Border.all(
          color: hovered ? colors.primary.withValues(alpha: 0.4) : (borderColor ?? colors.border),
          width: borderWidth,
        ),
      ),
      child: child,
    );

    if (onPress == null && onLongPress == null) return box();

    return FTappable(
      onPress: onPress,
      onLongPress: onLongPress,
      semanticsLabel: semanticsLabel,
      builder: (context, variants, _) =>
          box(hovered: variants.contains(FTappableVariant.hovered) || variants.contains(FTappableVariant.focused)),
    );
  }
}
