import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:lego_app/components/account_actions.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/tabs/settings/profile_section.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

class _Destination {
  const _Destination(this.icon, this.label);

  final IconData icon;
  final String label;
}

const _destinations = [
  _Destination(FLucideIcons.layoutDashboard, 'Dashboard'),
  _Destination(FLucideIcons.boxes, 'Sets'),
  _Destination(FLucideIcons.scanSearch, 'Identify'),
  _Destination(FLucideIcons.settings, 'Settings'),
];

/// Gap between floating navigation panels and the window edges.
const _gap = 12.0;

/// Space reserved at the bottom of pages on phones so content can scroll out from under the floating bottom bar.
const _bottomBarReserve = 64.0 + _gap * 2;

/// App shell: a floating frosted sidebar on wide screens, a floating frosted bottom bar on phones.
class NavigationPage extends StatelessWidget {
  const NavigationPage({super.key, required this.navShell});

  final StatefulNavigationShell navShell;

  void _select(int index) => navShell.goBranch(index, initialLocation: index == navShell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final isRootCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    return RootRouteScope(
      isCurrent: isRootCurrent,
      child: AppBackdrop(
        child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= kSidebarMinWidth) {
            return Row(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(_gap, _gap, 0, _gap),
                  child: _FloatingPanel(
                    child: _Sidebar(index: navShell.currentIndex, onSelect: _select),
                  ),
                ),
                Expanded(child: navShell),
              ],
            );
          }

          // Pages extend under the bar (it is translucent); the extra bottom padding lets them scroll clear of it.
          final media = MediaQuery.of(context);
          return Stack(
            children: [
              Positioned.fill(
                child: MediaQuery(
                  data: media.copyWith(
                    padding: media.padding.copyWith(bottom: media.padding.bottom + _bottomBarReserve),
                  ),
                  child: navShell,
                ),
              ),
              Positioned(
                left: _gap,
                right: _gap,
                bottom: media.padding.bottom,
                child: _FloatingPanel(
                  radius: 24,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: _MobileNavigationBar(index: navShell.currentIndex, onChange: _select),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

class _MobileNavigationBar extends StatelessWidget {
  const _MobileNavigationBar({required this.index, required this.onChange});

  final int index;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth / _destinations.length;
        final selectedColor = colors.secondary;

        return Stack(
          children: [
            AnimatedPositioned(
              left: itemWidth * index + 4,
              top: 4,
              bottom: 4,
              width: itemWidth - 8,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOutCubic,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selectedColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.border),
                ),
              ),
            ),
            FBottomNavigationBar(
              index: index,
              onChange: onChange,
              safeAreaBottom: true,
              style: const FBottomNavigationBarStyleDelta.delta(
                decoration: DecorationDelta.value(BoxDecoration()),
                padding: EdgeInsetsGeometryDelta.value(EdgeInsets.symmetric(vertical: 6)),
              ),
              children: [
                for (final destination in _destinations)
                  FBottomNavigationBarItem(icon: Icon(destination.icon), label: Text(destination.label)),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// A rounded, frosted panel floating above the backdrop (macOS-style).
class _FloatingPanel extends StatelessWidget {
  const _FloatingPanel({required this.child, this.radius = 20});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Glass(
      opacity: colors.brightness == Brightness.dark ? 0.55 : 0.65,
      blur: 30,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: colors.border),
      shadow: floatingShadow(colors),
      child: child,
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final account = ref.watch(accountProvider);

    return FSidebar(
      style: const FSidebarStyleDelta.delta(
        // No own background or edge border: the floating glass panel provides both.
        decoration: DecorationDelta.value(BoxDecoration()),
        constraints: BoxConstraints.tightFor(width: 240),
        headerPadding: EdgeInsetsGeometryDelta.value(EdgeInsets.fromLTRB(14, 16, 14, 8)),
        contentPadding: EdgeInsetsGeometryDelta.value(EdgeInsets.symmetric(vertical: 8)),
        footerPadding: EdgeInsetsGeometryDelta.value(EdgeInsets.fromLTRB(8, 8, 8, 10)),
        groupStyle: FSidebarGroupStyleDelta.delta(
          itemStyle: FSidebarItemStyleDelta.delta(
            padding: EdgeInsetsGeometryDelta.value(EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
            borderRadius: BorderRadius.all(Radius.circular(10)),
            iconSpacing: 12,
          ),
        ),
      ),
      header: Row(
        children: [
          const LogoMark(size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Lego Tracker',
                  style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w700, color: colors.foreground),
                ),
                Text(
                  'Rebuild your collection',
                  style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
      footer: account == null ? null : _AccountMenu(account: account),
      children: [
        FSidebarGroup(
          children: [
            for (final (i, destination) in _destinations.indexed)
              FSidebarItem(
                icon: Icon(destination.icon),
                label: Text(destination.label),
                selected: i == index,
                onPress: () => onSelect(i),
              ),
          ],
        ),
      ],
    );
  }
}

/// The account button at the bottom of the sidebar: opens a menu with the profile, theme switch and sign out.
class _AccountMenu extends ConsumerWidget {
  const _AccountMenu({required this.account});

  final AccountInfo account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final themeMode = ref.watch(themeModeProvider);
    final avatar = UserAvatar(initials: account.initials, url: account.avatarUrl, size: 32);

    FItem themeItem(ThemeMode mode, IconData icon, String label, FPopoverController controller) => FItem(
      prefix: Icon(icon),
      title: Text(label),
      selected: themeMode == mode,
      suffix: themeMode == mode ? const Icon(FLucideIcons.check) : null,
      onPress: () {
        ref.read(themeModeProvider.notifier).set(mode);
        controller.hide();
      },
    );

    return FPopoverMenu(
      // Opens upwards from the bottom of the sidebar.
      menuAnchor: Alignment.bottomLeft,
      childAnchor: Alignment.topLeft,
      // The outer `context` (not the popover's) opens follow-up dialogs: the popover closes before they appear.
      menuBuilder: (_, controller, _) => [
        FItemGroup(
          children: [
            FItem(
              prefix: avatar,
              title: Text(account.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: account.username == null
                  ? null
                  : Text('@${account.username}', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            FItem(
              prefix: const Icon(FLucideIcons.userPen),
              title: const Text('Edit profile'),
              onPress: () {
                controller.hide();
                showEditProfile(context);
              },
            ),
          ],
        ),
        FItemGroup(
          children: [
            themeItem(ThemeMode.system, FLucideIcons.monitor, 'System theme', controller),
            themeItem(ThemeMode.light, FLucideIcons.sun, 'Light', controller),
            themeItem(ThemeMode.dark, FLucideIcons.moon, 'Dark', controller),
          ],
        ),
        FItemGroup(
          children: [
            FItem(
              variant: FItemVariant.destructive,
              prefix: const Icon(FLucideIcons.logOut),
              title: const Text('Sign out'),
              onPress: () {
                controller.hide();
                confirmAndSignOut(context);
              },
            ),
          ],
        ),
      ],
      builder: (context, controller, _) => FTappable(
        onPress: controller.toggle,
        semanticsLabel: 'Account menu',
        builder: (context, variants, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: variants.contains(FTappableVariant.hovered)
                ? colors.foreground.withValues(alpha: 0.05)
                : const Color(0x00000000),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600, color: colors.foreground),
                    ),
                    if (account.username != null)
                      Text(
                        '@${account.username}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                      ),
                  ],
                ),
              ),
              Icon(FLucideIcons.chevronsUpDown, size: 16, color: colors.mutedForeground),
            ],
          ),
        ),
      ),
    );
  }
}
