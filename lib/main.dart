import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lego_app/app.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/platform/windowing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SemanticsBinding.instance.ensureSemantics();

  await Supabase.initialize(
    url: 'https://ugeaobcrrhwqmvlpwmpw.supabase.co',
    publishableKey: 'sb_publishable_XYC10qjxJD7ryTFMVUBLUQ_rr6_gPkd',
    postgrestOptions: const PostgrestClientOptions(schema: 'lego_app'),
  );

  // Dialog windows (desktop) get the same theme, localizations and toaster as the main window.
  dialogWindowChrome = (child) => DialogWindowApp(child: child);

  // One ProviderScope above every window, so all windows share the same state.
  runWindowedApp(wrapRoot: (child) => ProviderScope(child: child), app: const LegoApp());
}
