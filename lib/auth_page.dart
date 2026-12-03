import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthPage extends HookWidget {
  const AuthPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isLogin = useState(true);
    final email = useTextEditingController();
    final password = useTextEditingController();
    final loading = useState(false);
    final error = useState<String?>(null);
    final notice = useState<String?>(null);

    Future<void> submit() async {
      if (loading.value) return;
      error.value = null;
      notice.value = null;
      if (email.text.trim().isEmpty || password.text.isEmpty) {
        error.value = 'Please enter your email and password.';
        return;
      }

      loading.value = true;
      try {
        final client = Supabase.instance.client.auth;
        if (isLogin.value) {
          await client.signInWithPassword(email: email.text.trim(), password: password.text);
        } else {
          await client.signUp(email: email.text.trim(), password: password.text);
          notice.value = 'Account created. Check your inbox to confirm your email, then sign in.';
          isLogin.value = true;
        }
      } on AuthException catch (e) {
        error.value = e.message;
      } catch (e) {
        error.value = '${isLogin.value ? 'Sign in' : 'Registration'} failed: $e';
      } finally {
        if (context.mounted) loading.value = false;
      }
    }

    return AppBackdrop(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Glass(
              opacity: 0.55,
              borderRadius: theme.style.borderRadius.xl3,
              border: Border.all(color: theme.colors.border),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
                child: AutofillGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: LogoMark(size: 52)),
                      const SizedBox(height: 18),
                      Text(
                        'Lego Tracker',
                        textAlign: TextAlign.center,
                        style: theme.typography.display.xl2.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: theme.colors.foreground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Track sets, count parts and rebuild your collection.',
                        textAlign: TextAlign.center,
                        style: theme.typography.body.sm.copyWith(color: theme.colors.mutedForeground),
                      ),
                      const SizedBox(height: 24),
                      SegmentedControl<bool>(
                        value: isLogin.value,
                        onChange: loading.value
                            ? null
                            : (value) {
                                isLogin.value = value;
                                error.value = null;
                              },
                        segments: const [
                          Segment(value: true, label: 'Sign in', icon: FLucideIcons.logIn),
                          Segment(value: false, label: 'Create account', icon: FLucideIcons.userPlus),
                        ],
                      ),
                      const SizedBox(height: 20),
                      FTextField.email(
                        control: FTextFieldControl.managed(controller: email),
                        enabled: !loading.value,
                        autofocus: true,
                        prefixBuilder: (context, style, variants) =>
                            FTextField.prefixIconBuilder(context, style, variants, const Icon(FLucideIcons.mail)),
                      ),
                      const SizedBox(height: 14),
                      FTextField.password(
                        control: FTextFieldControl.managed(controller: password),
                        enabled: !loading.value,
                        textInputAction: TextInputAction.done,
                        autofillHints: [isLogin.value ? AutofillHints.password : AutofillHints.newPassword],
                        onSubmit: (_) => submit(),
                      ),
                      if (error.value != null) ...[
                        const SizedBox(height: 16),
                        FAlert(
                          variant: FAlertVariant.destructive,
                          icon: const Icon(FLucideIcons.circleAlert),
                          title: Text(error.value!),
                        ),
                      ],
                      if (notice.value != null) ...[
                        const SizedBox(height: 16),
                        FAlert(icon: const Icon(FLucideIcons.mail), title: Text(notice.value!)),
                      ],
                      const SizedBox(height: 22),
                      FButton(
                        onPress: loading.value ? null : submit,
                        prefix: loading.value
                            ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
                            : Icon(isLogin.value ? FLucideIcons.arrowRight : FLucideIcons.check),
                        child: Text(isLogin.value ? 'Sign in' : 'Create account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
