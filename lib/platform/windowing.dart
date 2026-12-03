// Flutter's multi-window API is still experimental: it lives in `src/` and is marked @internal. It is only touched
// when `desktopWindowingEnabled` is true, so mobile and web builds never call into it.
// ignore_for_file: invalid_use_of_internal_member, implementation_imports

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/src/foundation/_features.dart' as features;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/widgets.dart';

/// Whether the app runs with Flutter's native desktop windowing (one OS window per Flutter view).
///
/// Requires the `main` channel with `flutter config --enable-windowing` (the tool then compiles the feature flag into
/// the app). Only Linux and Windows are enabled: their runners show the implicit startup window only once Flutter
/// renders into it, so it stays hidden while Dart creates the real windows. The macOS runner shows its storyboard
/// window immediately and would need the headless-engine setup from Flutter's `multiple_windows` example first.
final bool desktopWindowingEnabled =
    !kIsWeb &&
    features.isWindowingEnabled &&
    (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows);

/// Main window defaults (previously applied with the `window_manager` plugin).
const Size kInitialWindowSize = Size(1280, 800);
const Size kMinimumWindowSize = Size(380, 520);
const String kWindowTitle = 'Lego Tracker';

/// Starts the app. [wrapRoot] wraps the widget tree shared by every window (e.g. a `ProviderScope`, so that all windows
/// share state), [app] is the content of the main window.
void runWindowedApp({required Widget Function(Widget child) wrapRoot, required Widget app}) {
  if (!desktopWindowingEnabled) {
    runApp(wrapRoot(app));
    return;
  }
  // `runWidget` instead of `runApp`: the widget tree is not bound to the implicit view; every window is created and
  // rendered explicitly by [DesktopWindowHost].
  runWidget(wrapRoot(DesktopWindowHost(child: app)));
}

/// Creates the main window and hosts every additional window (dialogs) of the app.
class DesktopWindowHost extends StatefulWidget {
  const DesktopWindowHost({super.key, required this.child});

  final Widget child;

  @override
  State<DesktopWindowHost> createState() => _DesktopWindowHostState();
}

class _DesktopWindowHostState extends State<DesktopWindowHost> {
  late final WindowController _mainWindow = WindowController(
    size: kInitialWindowSize,
    constraints: BoxConstraints(minWidth: kMinimumWindowSize.width, minHeight: kMinimumWindowSize.height),
    title: kWindowTitle,
    delegate: _MainWindowDelegate(),
  );

  @override
  void dispose() {
    _mainWindow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WindowManager(
      initialWindows: [WindowEntry(controller: _mainWindow, builder: (_) => widget.child)],
    );
  }
}

class _MainWindowDelegate with WindowControllerDelegate {
  @override
  void onWindowDestroyed() {
    super.onWindowDestroyed();
    // Closing the main window quits the app, even if dialog windows are still open.
    ServicesBinding.instance.exitApplication(AppExitType.required);
  }
}

class _DialogWindowDelegate with DialogWindowControllerDelegate {
  _DialogWindowDelegate(this.onDestroyed);

  final VoidCallback onDestroyed;

  @override
  void onWindowDestroyed() {
    super.onWindowDestroyed();
    onDestroyed();
  }
}

/// Whether [context] can open native dialog windows.
bool canOpenDialogWindow(BuildContext context) =>
    desktopWindowingEnabled && WindowRegistry.maybeOf(context) != null;

/// Opens [builder] in a native dialog window that is modal to the window [context] belongs to.
///
/// [close] in the builder destroys the window and completes the returned future with its result. Closing the window
/// through the OS completes it with `null`.
Future<T?> showDialogWindow<T>({
  required BuildContext context,
  required Widget Function(BuildContext context, void Function([T? result]) close) builder,
  required Size size,
  String? title,
}) {
  assert(canOpenDialogWindow(context), 'Desktop windowing is not available in this context.');
  final registry = WindowRegistry.of(context);
  final parent = WindowScope.maybeOf(context);
  final completer = Completer<T?>();

  late final WindowEntry entry;
  late final DialogWindowController controller;

  void finish([T? result]) {
    if (!completer.isCompleted) completer.complete(result);
  }

  void close([T? result]) {
    finish(result);
    if (!controller.isDestroyed) controller.destroy();
  }

  controller = DialogWindowController(
    size: size,
    constraints: BoxConstraints(
      minWidth: math.min(size.width, 320),
      minHeight: math.min(size.height, 220),
    ),
    parent: parent,
    title: title ?? kWindowTitle,
    delegate: _DialogWindowDelegate(() {
      registry.unregister(entry);
      finish();
    }),
  );

  entry = WindowEntry(
    controller: controller,
    builder: (context) => _BoundedWindowContent(size: size, child: builder(context, close)),
  );
  registry.register(entry);
  return completer.future;
}

/// Gives the content of a window bounded constraints.
///
/// Fixed-size windows normally pass tight constraints to their view, but a windowing backend may report the window's
/// min/max constraints instead (e.g. unbounded maximums). Content that fills its window would then fail to lay out, so
/// it falls back to the requested window [size].
class _BoundedWindowContent extends StatelessWidget {
  const _BoundedWindowContent({required this.size, required this.child});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) return child;
        return SizedBox(
          width: constraints.hasBoundedWidth ? null : constraints.constrainWidth(size.width),
          height: constraints.hasBoundedHeight ? null : constraints.constrainHeight(size.height),
          child: child,
        );
      },
    );
  }
}
