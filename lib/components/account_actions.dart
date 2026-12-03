import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/db.dart';

/// Asks for confirmation, then signs out. The router redirects to the sign-in page once the auth state changes.
Future<void> confirmAndSignOut(BuildContext context) async {
  final ok = await confirmAction(
    context,
    title: 'Sign out?',
    message: 'You can sign back in at any time; your collection stays in your account.',
    confirmLabel: 'Sign out',
    destructive: true,
    icon: FLucideIcons.logOut,
  );
  if (ok) await auth.signOut();
}
