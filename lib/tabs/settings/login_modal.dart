import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';

/// Asks for Rebrickable credentials and resolves to the user token returned by [login] (null when cancelled).
Future<String?> showRebrickableLogin(
  BuildContext context, {
  required Future<String> Function(String, String) login,
}) {
  return showAppDialog<String>(
    context: context,
    title: 'Rebrickable login',
    size: const Size(420, 430),
    builder: (_) => LoginModal(login: login),
  );
}

class LoginModal extends HookWidget {
  const LoginModal({super.key, required this.login});

  final Future<String> Function(String username, String password) login;

  @override
  Widget build(BuildContext context) {
    final username = useTextEditingController();
    final password = useTextEditingController();
    final loading = useState(false);
    final error = useState<String?>(null);

    Future<void> submit() async {
      if (loading.value) return;
      if (username.text.trim().isEmpty || password.text.isEmpty) {
        error.value = 'Please enter your username and password.';
        return;
      }
      loading.value = true;
      error.value = null;
      try {
        final token = await login(username.text.trim(), password.text);
        if (context.mounted) closeDialog(context, token);
      } catch (e) {
        if (context.mounted) error.value = 'Login failed: $e';
      } finally {
        if (context.mounted) loading.value = false;
      }
    }

    return AppDialog(
      title: 'Rebrickable login',
      icon: FLucideIcons.link,
      body: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FTextField(
              label: const Text('Username or email'),
              control: FTextFieldControl.managed(controller: username),
              enabled: !loading.value,
              autofocus: true,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
            ),
            const SizedBox(height: 12),
            FTextField.password(
              control: FTextFieldControl.managed(controller: password),
              enabled: !loading.value,
              onSubmit: (_) => submit(),
            ),
            const SizedBox(height: 12),
            Text(
              'Your password is only sent to Rebrickable to create an access token; it is not stored.',
              style: context.theme.typography.body.xs.copyWith(
                color: context.theme.colors.mutedForeground,
              ),
            ),
            if (error.value != null) ...[
              const SizedBox(height: 12),
              FAlert(
                variant: FAlertVariant.destructive,
                icon: const Icon(FLucideIcons.circleAlert),
                title: Text(error.value!),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: loading.value ? null : () => closeDialog(context),
          child: const Text('Cancel'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: loading.value ? null : submit,
          prefix: loading.value
              ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
              : null,
          child: const Text('Sign in'),
        ),
      ],
    );
  }
}
