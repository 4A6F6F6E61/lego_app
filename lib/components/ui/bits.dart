import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';

/// A rounded square with a tinted background holding an icon.
class IconBadge extends StatelessWidget {
  const IconBadge({super.key, required this.icon, required this.color, this.size = 36});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// A small colored label, e.g. a status or a count.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color, this.icon, this.solid = false});

  final String label;
  final Color color;
  final IconData? icon;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final typography = context.theme.typography;
    final foreground = solid ? const Color(0xFFFFFFFF) : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: foreground), const SizedBox(width: 4)],
          Text(
            label,
            style: typography.body.xs.copyWith(color: foreground, fontWeight: FontWeight.w600, height: 1.2),
          ),
        ],
      ),
    );
  }
}

/// A round LEGO color swatch.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: context.theme.colors.foreground.withValues(alpha: 0.25)),
      ),
    );
  }
}

/// A product image (set or part) on a white tile, so transparent renders look right in dark mode too.
class ItemImage extends StatelessWidget {
  const ItemImage({super.key, required this.url, this.size, this.padding = 6, this.radius = 10, this.fit = BoxFit.contain});

  final String? url;
  final double? size;
  final double padding;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final placeholder = Icon(FLucideIcons.toyBrick, size: (size ?? 48) * 0.4, color: const Color(0xFF9CA3AF));

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: colors.border),
      ),
      child: url == null || url!.isEmpty
          ? Center(child: placeholder)
          : CachedNetworkImage(
              imageUrl: proxiedImageUrl(url!),
              fit: fit,
              fadeInDuration: const Duration(milliseconds: 150),
              placeholder: (_, _) => const Center(child: FCircularProgress(size: FCircularProgressSizeVariant.sm)),
              errorWidget: (_, _, _) => Center(child: placeholder),
            ),
    );
  }
}

/// Centered icon + message, optionally with an action. Used for empty and error states.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action, this.color});

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconBadge(icon: icon, color: color ?? theme.colors.mutedForeground, size: 56),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w600, color: theme.colors.foreground),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: FCircularProgress(size: FCircularProgressSizeVariant.lg));
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.title = 'Something went wrong', this.onRetry});

  final Object error;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: FLucideIcons.triangleAlert,
    color: context.theme.colors.error,
    title: title,
    message: '$error',
    action: onRetry == null
        ? null
        : FButton(
            variant: FButtonVariant.outline,
            mainAxisSize: MainAxisSize.min,
            onPress: onRetry,
            prefix: const Icon(FLucideIcons.refreshCw),
            child: const Text('Try again'),
          ),
  );
}

/// A section title with an optional count and trailing action.
class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, this.count, this.color, this.trailing});

  final String title;
  final int? count;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Text(
            title,
            style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600, color: theme.colors.foreground),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Pill(label: '$count', color: color ?? theme.colors.mutedForeground),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// Header of a top-level page: large title, subtitle and actions, kept consistent across tabs.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const [], this.leading});

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.display.xl2.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: theme.colors.foreground,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground),
                  ),
                ],
              ],
            ),
          ),
          for (final action in actions) ...[const SizedBox(width: 8), action],
        ],
      ),
    );
  }
}

/// Lays out [children] in a responsive grid with equal-height rows (without requiring a fixed aspect ratio).
class ResponsiveWrap extends StatelessWidget {
  const ResponsiveWrap({super.key, required this.children, required this.minItemWidth, this.spacing = 12});

  final List<Widget> children;
  final double minItemWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        var columns = ((constraints.maxWidth + spacing) / (minItemWidth + spacing)).floor().clamp(1, children.length);
        // Prefer full rows (e.g. 4 items as 2×2 rather than 3 + 1).
        while (columns > 1 && children.length % columns != 0) {
          columns--;
        }
        final itemWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;
        // Rows instead of a Wrap: every item in a row gets the height of the tallest one, so cards line up even
        // when one of them has more text.
        final rows = <Widget>[];
        for (var start = 0; start < children.length; start += columns) {
          final rowItems = children.sublist(start, (start + columns).clamp(0, children.length));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < columns; i++) ...[
                    if (i > 0) SizedBox(width: spacing),
                    SizedBox(width: itemWidth, child: i < rowItems.length ? rowItems[i] : null),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[if (i > 0) SizedBox(height: spacing), row],
          ],
        );
      },
    );
  }
}

/// The app mark: a 2×2 red brick seen from above.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    final stud = size * 0.27;
    final inset = size * 0.17;

    Widget studWidget() => Container(
      width: stud,
      height: stud,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF5A61), Color(0xFFD1000A)],
        ),
        boxShadow: [BoxShadow(color: const Color(0x40000000), blurRadius: size * 0.04, offset: Offset(0, size * 0.03))],
      ),
    );

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(inset),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEE1C25), AppPalette.legoRed],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: const Color(0x1F000000)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var row = 0; row < 2; row++)
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [studWidget(), studWidget()]),
        ],
      ),
    );
  }
}

/// Bottom padding for scrollable pages: includes the space reserved for the floating bottom bar on phones.
double pageBottomPadding(BuildContext context) => MediaQuery.paddingOf(context).bottom + 32;

/// A round user avatar: the profile picture, or initials when there is none (or it fails to load).
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.initials, this.url, this.size = 32});

  final String initials;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(initials, style: TextStyle(fontSize: size * 0.38, fontWeight: FontWeight.w600));
    if (url == null || url!.isEmpty) return FAvatar.raw(size: size, child: fallback);
    return FAvatar(
      image: CachedNetworkImageProvider(proxiedImageUrl(url!)),
      size: size,
      semanticsLabel: 'Profile picture',
      fallback: fallback,
    );
  }
}

/// From this window width on, the app shows the sidebar instead of the bottom bar.
const kSidebarMinWidth = 760.0;

/// Whether the sidebar (and with it the account menu) is visible.
bool showsSidebar(BuildContext context) => MediaQuery.sizeOf(context).width >= kSidebarMinWidth;
