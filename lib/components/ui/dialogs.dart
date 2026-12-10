import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/bits.dart';
import 'package:lego_app/platform/windowing.dart';

/// Gives dialog content a way to close itself, regardless of whether it is shown as an in-app overlay, a bottom sheet
/// or a native desktop window. Content should call [closeDialog] instead of `Navigator.pop`.
class DialogHandle extends InheritedWidget {
  const DialogHandle({super.key, required this.close, required this.windowed, required super.child});

  final void Function(Object? result) close;

  /// True when the content fills its own OS window.
  final bool windowed;

  static DialogHandle? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<DialogHandle>();

  @override
  bool updateShouldNotify(DialogHandle oldWidget) => windowed != oldWidget.windowed;
}

/// Closes the dialog/sheet/window that [context] belongs to, completing it with [result].
void closeDialog<T>(BuildContext context, [T? result]) {
  final handle = DialogHandle.maybeOf(context);
  if (handle != null) {
    handle.close(result);
  } else {
    Navigator.of(context).pop(result);
  }
}

/// Wraps dialog windows in the app's theme, localizations and toaster. Installed by the app at start-up.
Widget Function(Widget child) dialogWindowChrome = (child) => child;

/// Shows a dialog.
///
/// On desktop with Flutter windowing enabled it opens as a native window of [size] (modal to the current window);
/// elsewhere it is an overlay dialog with a blurred barrier, at most [size].width wide.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Size size = const Size(440, 460),
  String? title,
  bool barrierDismissible = true,
}) {
  if (canOpenDialogWindow(context)) {
    return showDialogWindow<T>(
      context: context,
      size: size,
      title: title,
      builder: (context, close) => dialogWindowChrome(
        DialogHandle(
          windowed: true,
          close: (result) => close(result as T?),
          child: Builder(builder: builder),
        ),
      ),
    );
  }

  return showFDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext, _, animation) => DialogHandle(
      windowed: false,
      close: (result) => Navigator.of(dialogContext).pop(result as T?),
      child: SafeArea(
        child: FDialog(
          style: FDialogStyleDelta.delta(
            decoration: DecorationDelta.value(
              BoxDecoration(
                color: context.theme.colors.background,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: context.theme.colors.border),
              ),
            ),
          ),
          animation: animation,
          constraints: BoxConstraints(minWidth: 280, maxWidth: size.width),
          builder: (context, _) => builder(context),
        ),
      ),
    ),
  );
}

/// Shows a menu-like panel: a bottom sheet on phones, a dialog (window) on larger screens and desktop.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Size size = const Size(440, 420),
  String? title,
  double maxHeightRatio = 9 / 16,
}) {
  final isPhone = MediaQuery.sizeOf(context).width < 600;
  if (!isPhone || canOpenDialogWindow(context)) {
    return showAppDialog<T>(context: context, builder: builder, size: size, title: title);
  }

  return showFSheet<T>(
    context: context,
    side: FLayout.btt,
    useRootNavigator: true,
    mainAxisMaxRatio: maxHeightRatio,
    builder: (sheetContext) => DialogHandle(
      windowed: false,
      close: (result) => Navigator.of(sheetContext).pop(result as T?),
      child: _SheetFrame(child: Builder(builder: builder)),
    ),
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      decoration: BoxDecoration(
        color: theme.colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colors.mutedForeground.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// The standard dialog layout: icon, title, subtitle, scrollable body and actions.
///
/// Adapts to its container: inside a native window it fills the window (the OS provides the close button), inside an
/// overlay or sheet it sizes to its content.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.actions = const [],
    this.scrollable = true,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget body;
  final List<Widget> actions;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final windowed = DialogHandle.maybeOf(context)?.windowed ?? false;

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          IconBadge(icon: icon!, color: iconColor ?? colors.primary, size: 40),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700, color: colors.foreground),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(color: colors.mutedForeground),
                ),
            ],
          ),
        ),
        if (!windowed)
          FButton.icon(
            variant: FButtonVariant.ghost,
            size: FButtonSizeVariant.sm,
            semanticsLabel: 'Close',
            onPress: () => closeDialog(context),
            child: const Icon(FLucideIcons.x),
          ),
      ],
    );

    final content = DefaultTextStyle.merge(
      style: theme.typography.body.sm.copyWith(color: colors.foreground, height: 1.45),
      child: scrollable ? SingleChildScrollView(child: body) : body,
    );

    final column = Column(
      mainAxisSize: windowed ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 12),
        if (windowed) Expanded(child: content) else Flexible(child: content),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
        ],
      ],
    );

    final padded = Padding(padding: const EdgeInsets.all(16), child: column);
    if (!windowed) return padded;
    return ColoredBox(
      color: colors.background,
      child: SafeArea(child: padded),
    );
  }
}

/// Asks the user to confirm an action. Resolves to `false` when dismissed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    title: title,
    size: const Size(420, 250),
    builder: (context) => AppDialog(
      title: title,
      icon: icon,
      iconColor: destructive ? context.theme.colors.destructive : null,
      body: Text(message),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: () => closeDialog(context, false),
          child: const Text('Cancel'),
        ),
        FButton(
          variant: destructive ? FButtonVariant.destructive : FButtonVariant.primary,
          mainAxisSize: MainAxisSize.min,
          autofocus: true,
          onPress: () => closeDialog(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Shows a toast if [context] is inside a toaster (it may belong to a dialog window that has just closed).
void showAppToast(
  BuildContext context,
  String title, {
  String? description,
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted || context.findAncestorStateOfType<FToasterState>() == null) return;
  showFToast(
    context: context,
    title: Text(title),
    description: description == null ? null : Text(description),
    variant: error ? FToastVariant.destructive : FToastVariant.primary,
    icon: Icon(error ? FLucideIcons.circleAlert : FLucideIcons.circleCheck),
    suffixBuilder: actionLabel == null
        ? null
        : (context, entry) => FButton(
            size: FButtonSizeVariant.xs,
            variant: FButtonVariant.outline,
            mainAxisSize: MainAxisSize.min,
            onPress: () {
              entry.dismiss();
              onAction?.call();
            },
            child: Text(actionLabel),
          ),
  );
}
