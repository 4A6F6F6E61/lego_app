import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/platform/windowing.dart';
import 'package:lego_app/util.dart';

/// Opens a zoomable image viewer: its own window on desktop, a full-screen overlay elsewhere.
Future<void> openImageViewer(BuildContext context, {required String imageUrl, String? title}) {
  if (canOpenDialogWindow(context)) {
    return showAppDialog<void>(
      context: context,
      title: title ?? 'Image',
      size: const Size(900, 720),
      builder: (_) => ImageViewer(imageUrl: imageUrl, title: title),
    );
  }

  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Close image',
    barrierColor: const Color(0xEB05070B),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    pageBuilder: (dialogContext, _, _) => DialogHandle(
      windowed: false,
      close: (_) => Navigator.of(dialogContext).pop(),
      child: ImageViewer(imageUrl: imageUrl, title: title),
    ),
  );
}

class ImageViewer extends StatefulWidget {
  const ImageViewer({super.key, required this.imageUrl, this.title});

  final String imageUrl;
  final String? title;

  @override
  State<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<ImageViewer> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() => _transform.value = _zoom?.value ?? _transform.value);
  Animation<Matrix4>? _zoom;
  Offset _doubleTapPosition = Offset.zero;

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _animateTo(Matrix4 target) {
    _zoom = Matrix4Tween(begin: _transform.value, end: target)
        .animate(CurvedAnimation(parent: _animation, curve: Curves.easeOutCubic));
    _animation.forward(from: 0);
  }

  void _toggleZoom() {
    if (_transform.value.getMaxScaleOnAxis() > 1.05) {
      _animateTo(Matrix4.identity());
      return;
    }
    const scale = 2.5;
    final p = _doubleTapPosition;
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(-p.dx * (scale - 1), -p.dy * (scale - 1), 0, 1)
        ..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    const foreground = Color(0xFFFFFFFF);

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => closeDialog(context)},
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: const Color(0xFF05070B),
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
                  onDoubleTap: _toggleZoom,
                  child: InteractiveViewer(
                    transformationController: _transform,
                    minScale: 0.5,
                    maxScale: 6,
                    child: Center(
                      child: CachedNetworkImage(
                        imageUrl: proxiedImageUrl(widget.imageUrl),
                        fit: BoxFit.contain,
                        placeholder: (_, _) => const FCircularProgress(size: FCircularProgressSizeVariant.lg),
                        errorWidget: (_, _, _) => const EmptyState(
                          icon: FLucideIcons.image,
                          title: 'Unable to load image',
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xCC000000), Color(0x00000000)],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.body.md.copyWith(color: foreground, fontWeight: FontWeight.w600),
                            ),
                          ),
                          _OverlayButton(
                            icon: FLucideIcons.rotateCcw,
                            label: 'Reset zoom',
                            onPress: () => _animateTo(Matrix4.identity()),
                          ),
                          _OverlayButton(icon: FLucideIcons.x, label: 'Close', onPress: () => closeDialog(context)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverlayButton extends StatelessWidget {
  const _OverlayButton({required this.icon, required this.label, required this.onPress});

  final IconData icon;
  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    return FTooltip(
      tipBuilder: (_, _) => Text(label),
      child: FTappable(
        semanticsLabel: label,
        onPress: onPress,
        builder: (context, variants, _) => Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color(variants.contains(FTappableVariant.hovered) ? 0x33FFFFFF : 0x00000000),
          ),
          child: Icon(icon, size: 20, color: const Color(0xFFFFFFFF)),
        ),
      ),
    );
  }
}
