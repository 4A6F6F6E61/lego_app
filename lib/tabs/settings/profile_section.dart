import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/profile.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/services/avatar_image.dart';

/// Opens the profile editor: a bottom sheet on phones, a dialog (native window on desktop) elsewhere.
Future<void> showEditProfile(BuildContext context) => showAppSheet<void>(
  context: context,
  title: 'Edit profile',
  size: const Size(460, 620),
  maxHeightRatio: 0.9,
  builder: (_) => const EditProfileDialog(),
);

/// The top of Settings: picture, name and username. Tapping it opens [EditProfileDialog].
class ProfileCard extends ConsumerWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final account = ref.watch(accountProvider);
    if (account == null) return const SizedBox.shrink();
    // Without a profile (backend not set up) there is nothing to edit.
    final editable = ref.watch(currentProfileProvider).value != null;

    return Surface(
      padding: const EdgeInsets.all(16),
      semanticsLabel: editable ? 'Edit profile' : null,
      onPress: editable ? () => showEditProfile(context) : null,
      child: Row(
        children: [
          UserAvatar(initials: account.initials, url: account.avatarUrl, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700, color: colors.foreground),
                ),
                Text(
                  account.username != null ? '@${account.username}' : (editable ? 'Add a username' : 'Profile'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(
                    color: account.username != null ? colors.primary : colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          if (editable) Icon(FLucideIcons.chevronRight, size: 18, color: colors.mutedForeground),
        ],
      ),
    );
  }
}

/// Edit picture, display name and username; shows the account's email (read-only).
class EditProfileDialog extends HookConsumerWidget {
  const EditProfileDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final account = ref.watch(accountProvider);
    final profile = ref.watch(currentProfileProvider).value;

    final displayName = useTextEditingController(text: profile?.displayName ?? '');
    final username = useTextEditingController(text: profile?.username ?? '');
    useListenable(displayName);
    useListenable(username);

    final saving = useState(false);
    final uploading = useState(false);
    final error = useState<String?>(null);

    if (account == null || profile == null) {
      return const AppDialog(title: 'Edit profile', body: SizedBox(height: 120, child: LoadingView()));
    }

    final newName = displayName.text.trim();
    final newUsername = username.text.trim();
    final usernameError = validateUsername(newUsername);
    final nameError = newName.length > 50 ? 'Use at most 50 characters.' : null;
    final dirty = newName != (profile.displayName ?? '') || newUsername != (profile.username ?? '');
    final canSave = dirty && usernameError == null && nameError == null && !saving.value;

    Future<void> save() async {
      saving.value = true;
      error.value = null;
      try {
        await ref
            .read(currentProfileProvider.notifier)
            .updateDetails(
              displayName: newName.isEmpty ? null : newName,
              username: newUsername.isEmpty ? null : newUsername,
            );
        if (context.mounted) closeDialog(context);
      } catch (e) {
        if (context.mounted) error.value = '$e';
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    Future<void> changePhoto() async {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024);
      if (file == null) return;
      uploading.value = true;
      error.value = null;
      try {
        final png = await prepareAvatar(await file.readAsBytes());
        await ref.read(currentProfileProvider.notifier).setAvatar(png, extension: 'png');
      } catch (e) {
        if (context.mounted) error.value = 'Could not update your picture: $e';
      } finally {
        if (context.mounted) uploading.value = false;
      }
    }

    Future<void> removePhoto() async {
      uploading.value = true;
      error.value = null;
      try {
        await ref.read(currentProfileProvider.notifier).removeAvatar();
      } catch (e) {
        if (context.mounted) error.value = 'Could not remove your picture: $e';
      } finally {
        if (context.mounted) uploading.value = false;
      }
    }

    // Live preview: initials follow the name being typed.
    final previewName = newName.isNotEmpty ? newName : (newUsername.isNotEmpty ? newUsername : account.name);

    return AppDialog(
      title: 'Edit profile',
      subtitle: 'Shared across all your apps',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: FTappable(
              semanticsLabel: 'Change profile picture',
              onPress: uploading.value ? null : changePhoto,
              builder: (context, variants, _) => Stack(
                clipBehavior: Clip.none,
                children: [
                  UserAvatar(initials: Profile.initials(previewName), url: account.avatarUrl, size: 96),
                  if (uploading.value)
                    const Positioned.fill(child: Center(child: FCircularProgress(size: FCircularProgressSizeVariant.lg))),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.background, width: 2),
                      ),
                      child: Icon(FLucideIcons.camera, size: 15, color: colors.primaryForeground),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              FButton(
                variant: FButtonVariant.ghost,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                onPress: uploading.value ? null : changePhoto,
                child: Text(account.avatarUrl == null ? 'Add picture' : 'Change picture'),
              ),
              if (account.avatarUrl != null)
                FButton(
                  variant: FButtonVariant.ghost,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  onPress: uploading.value ? null : removePhoto,
                  child: const Text('Remove'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FTextField(
            label: const Text('Display name'),
            hint: Profile.fallbackName(account.email),
            control: FTextFieldControl.managed(controller: displayName),
            enabled: !saving.value,
            error: nameError == null ? null : Text(nameError),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 14),
          FTextField(
            label: const Text('Username'),
            hint: 'e.g. brickbuilder',
            description: const Text('Optional. Lowercase letters, numbers, "_" and ".".'),
            error: usernameError == null ? null : Text(usernameError),
            control: FTextFieldControl.managed(controller: username),
            enabled: !saving.value,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [
              TextInputFormatter.withFunction((_, value) => value.copyWith(text: value.text.toLowerCase())),
              FilteringTextInputFormatter.deny(RegExp(r'\s')),
            ],
            prefixBuilder: (context, style, variants) =>
                FTextField.prefixIconBuilder(context, style, variants, const Icon(FLucideIcons.atSign)),
            onSubmit: (_) => canSave ? save() : null,
          ),
          if (account.email != null) ...[
            const SizedBox(height: 14),
            FTextField(
              label: const Text('Email'),
              description: const Text('Used to sign in. It is not shown to others.'),
              control: FTextFieldControl.managed(initial: TextEditingValue(text: account.email!)),
              readOnly: true,
              prefixBuilder: (context, style, variants) =>
                  FTextField.prefixIconBuilder(context, style, variants, const Icon(FLucideIcons.mail)),
            ),
          ],
          if (error.value != null) ...[
            const SizedBox(height: 14),
            FAlert(
              variant: FAlertVariant.destructive,
              icon: const Icon(FLucideIcons.circleAlert),
              title: Text(error.value!),
            ),
          ],
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: saving.value ? null : () => closeDialog(context),
          child: const Text('Cancel'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          prefix: saving.value ? const FCircularProgress(size: FCircularProgressSizeVariant.sm) : null,
          onPress: canSave ? save : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
