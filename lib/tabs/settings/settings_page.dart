import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api.dart';
import 'package:lego_app/components/account_actions.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/platform/windowing.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/tabs/settings/login_modal.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:package_info_plus/package_info_plus.dart';

class SettingsPage extends HookConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packageInfo = useFuture(useMemoized(PackageInfo.fromPlatform));
    final user = ref.watch(currentUserProvider).value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(title: 'Settings', subtitle: 'Integrations, appearance and account'),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 4, 20, pageBottomPadding(context)),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (user != null) ...[
                        Surface(
                          child: Row(
                            children: [
                              FAvatar.raw(size: 44, child: Text((user.email ?? 'U').characters.first.toUpperCase())),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.email ?? 'Signed in',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(height: 2),
                                    const Pill(label: 'Signed in', color: AppPalette.success),
                                  ],
                                ),
                              ),
                              FButton(
                                variant: FButtonVariant.outline,
                                mainAxisSize: MainAxisSize.min,
                                prefix: const Icon(FLucideIcons.logOut),
                                onPress: () => confirmAndSignOut(context),
                                child: const Text('Sign out'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      const _RebrickableSection(),
                      const SizedBox(height: 16),
                      const _BricksetSection(),
                      const SizedBox(height: 16),
                      const _AppearanceSection(),
                      const SizedBox(height: 16),
                      _AboutSection(version: packageInfo.data?.version),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.color, required this.title, this.subtitle, this.trailing, required this.child});

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Surface(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600)),
                    if (subtitle != null)
                      Text(subtitle!, style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

/// A secret text field that saves on submit or via its button and stays in sync with the stored value.
class _ApiKeyField extends HookWidget {
  const _ApiKeyField({required this.label, required this.value, required this.onSave});

  final String label;
  final String? value;
  final Future<void> Function(String value) onSave;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    useEffect(() {
      controller.text = value ?? '';
      return null;
    }, [value]);
    useListenable(controller);
    final dirty = controller.text.trim() != (value ?? '');

    Future<void> save() async {
      await onSave(controller.text.trim());
      if (context.mounted) showAppToast(context, '$label saved');
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: FTextField.password(
            label: Text(label),
            control: FTextFieldControl.managed(controller: controller),
            textInputAction: TextInputAction.done,
            autofillHints: const [],
            onSubmit: (_) => save(),
          ),
        ),
        const SizedBox(width: 8),
        FButton(
          variant: dirty ? FButtonVariant.primary : FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: dirty ? save : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _RebrickableSection extends HookConsumerWidget {
  const _RebrickableSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKey = ref.watch(rebrickableApiKeyProvider).value;
    final token = ref.watch(userTokenProvider).value;
    final syncing = useState(false);
    final linked = token != null && token.isNotEmpty;

    Future<void> link() async {
      if (apiKey == null || apiKey.isEmpty) {
        showAppToast(context, 'Enter your Rebrickable API key first', error: true);
        return;
      }
      final newToken = await showRebrickableLogin(
        context,
        login: (username, password) => userApi.tokenCreate(apiKey: apiKey, username: username, password: password),
      );
      if (newToken != null) {
        await ref.read(userTokenProvider.notifier).set(newToken);
        if (context.mounted) showAppToast(context, 'Rebrickable account linked');
      }
    }

    Future<void> sync() async {
      if (apiKey == null || apiKey.isEmpty || !linked) return;
      syncing.value = true;
      try {
        await ref.read(repositoryProvider).syncRebrickable(apiKey: apiKey, userToken: token);
        // Inventories of existing sets may have changed, not just the list of sets.
        ref.invalidate(setsProgressProvider);
        if (context.mounted) showAppToast(context, 'Collection synchronized');
      } catch (e) {
        if (context.mounted) showAppToast(context, 'Synchronization failed', description: '$e', error: true);
      } finally {
        if (context.mounted) syncing.value = false;
      }
    }

    return _Section(
      icon: FLucideIcons.refreshCw,
      color: context.theme.colors.primary,
      title: 'Rebrickable',
      subtitle: 'Imports your sets and inventories, exports missing parts',
      trailing: Pill(
        label: linked ? 'Linked' : 'Not linked',
        color: linked ? AppPalette.success : context.theme.colors.mutedForeground,
        icon: linked ? FLucideIcons.link : FLucideIcons.unlink,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ApiKeyField(
            label: 'Rebrickable API key',
            value: apiKey,
            onSave: (value) => ref.read(rebrickableApiKeyProvider.notifier).set(value),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!linked)
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  prefix: const Icon(FLucideIcons.logIn),
                  onPress: link,
                  child: const Text('Link Rebrickable account'),
                )
              else ...[
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  prefix: syncing.value
                      ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
                      : const Icon(FLucideIcons.refreshCw),
                  onPress: syncing.value ? null : sync,
                  child: Text(syncing.value ? 'Syncing…' : 'Sync now'),
                ),
                FButton(
                  variant: FButtonVariant.ghost,
                  mainAxisSize: MainAxisSize.min,
                  onPress: syncing.value
                      ? null
                      : () async {
                          await ref.read(userTokenProvider.notifier).clear();
                          if (context.mounted) showAppToast(context, 'Rebrickable account unlinked');
                        },
                  child: const Text('Unlink account'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _BricksetSection extends ConsumerWidget {
  const _BricksetSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Section(
      icon: FLucideIcons.bookOpen,
      color: AppPalette.warning,
      title: 'Brickset',
      subtitle: 'Needed to download PDF building instructions',
      child: _ApiKeyField(
        label: 'Brickset API key',
        value: ref.watch(bricksetApiKeyProvider).value,
        onSave: (value) => ref.read(bricksetApiKeyProvider.notifier).set(value),
      ),
    );
  }
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground)),
    );

    return _Section(
      icon: FLucideIcons.palette,
      color: AppPalette.spare,
      title: 'Appearance',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          label('Theme'),
          SegmentedControl<ThemeMode>(
            value: ref.watch(themeModeProvider),
            onChange: (mode) => ref.read(themeModeProvider.notifier).set(mode),
            segments: const [
              Segment(value: ThemeMode.system, label: 'System', icon: FLucideIcons.monitor),
              Segment(value: ThemeMode.light, label: 'Light', icon: FLucideIcons.sun),
              Segment(value: ThemeMode.dark, label: 'Dark', icon: FLucideIcons.moon),
            ],
          ),
          const SizedBox(height: 16),
          label('Default part sorting in sets'),
          SegmentedControl<PartSortOption>(
            value: ref.watch(partSortProvider),
            onChange: (option) => ref.read(partSortProvider.notifier).set(option),
            segments: const [
              Segment(value: PartSortOption.color, label: 'Color', icon: FLucideIcons.palette),
              Segment(value: PartSortOption.type, label: 'Type', icon: FLucideIcons.shapes),
            ],
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({required this.version});

  final String? version;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground)),
          const Spacer(),
          Text(value, style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );

    return _Section(
      icon: FLucideIcons.info,
      color: theme.colors.mutedForeground,
      title: 'About',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (version != null) row('Version', 'v$version'),
          row('Native dialog windows', desktopWindowingEnabled ? 'On' : 'Off'),
          const SizedBox(height: 8),
          Text(
            'LEGO® is a trademark of the LEGO Group, which does not sponsor, authorize or endorse this app. '
            'Part recognition by Brickognize, catalog data by Rebrickable and Brickset.',
            style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
          ),
        ],
      ),
    );
  }
}
