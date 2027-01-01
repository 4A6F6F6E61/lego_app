import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/theme/app_theme.dart';

class Segment<T> {
  const Segment({required this.value, required this.label, this.icon, this.count});

  final T value;
  final String label;
  final IconData? icon;
  final int? count;
}

/// A pill-style segmented control (used for filters, status and sort selection).
///
/// With [scrollable] the segments keep their natural width and scroll horizontally on narrow screens; otherwise they
/// share the available width equally.
class SegmentedControl<T> extends StatelessWidget {
  const SegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChange,
    this.scrollable = false,
    this.semanticsLabel,
  });

  final List<Segment<T>> segments;
  final T value;
  final ValueChanged<T>? onChange;
  final bool scrollable;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;

    final items = [
      for (final segment in segments)
        _SegmentButton<T>(
          segment: segment,
          selected: segment.value == value,
          onPress: onChange == null ? null : () => onChange!(segment.value),
          expand: !scrollable,
        ),
    ];

    final row = Row(
      mainAxisSize: scrollable ? MainAxisSize.min : MainAxisSize.max,
      children: [
        for (final item in items) scrollable ? item : Expanded(child: item),
      ],
    );

    return Semantics(
      label: semanticsLabel,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: colors.muted.withValues(alpha: 0.75),
          borderRadius: theme.style.borderRadius.lg,
          border: Border.all(color: colors.border),
        ),
        child: scrollable ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: row) : row,
      ),
    );
  }
}

class _SegmentButton<T> extends StatelessWidget {
  const _SegmentButton({required this.segment, required this.selected, required this.onPress, required this.expand});

  final Segment<T> segment;
  final bool selected;
  final VoidCallback? onPress;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final textStyle = theme.typography.body.sm.copyWith(
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: selected ? colors.foreground : colors.mutedForeground,
    );

    return FTappable(
      onPress: onPress,
      selected: selected,
      semanticsInMutuallyExclusiveGroup: true,
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(horizontal: expand ? 8 : 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? (colors.brightness == Brightness.dark ? colors.secondary : const Color(0xFFFFFFFF))
                : hovered
                ? colors.foreground.withValues(alpha: 0.04)
                : const Color(0x00000000),
            borderRadius: theme.style.borderRadius.md,
            boxShadow: selected
                ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 1))]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (segment.icon != null) ...[
                Icon(segment.icon, size: 15, color: textStyle.color),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(segment.label, style: textStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (segment.count != null) ...[
                const SizedBox(width: 6),
                Text(
                  '${segment.count}',
                  style: theme.typography.body.xs.copyWith(
                    color: selected ? colors.primary : colors.mutedForeground,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A thin, rounded, animated progress bar in a custom color (forui's progress is single-colored).
class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, this.color, this.height = 6});

  final double value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final radius = BorderRadius.circular(height);
    return Semantics(
      value: '${(value.clamp(0.0, 1.0) * 100).round()}%',
      child: Container(
        height: height,
        decoration: BoxDecoration(color: colors.foreground.withValues(alpha: 0.08), borderRadius: radius),
        alignment: AlignmentDirectional.centerStart,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => FractionallySizedBox(
            widthFactor: v,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(color: color ?? colors.primary, borderRadius: radius),
            ),
          ),
        ),
      ),
    );
  }
}

/// −  [count]  + stepper for "found" quantities. Tapping the number lets the user type an exact value.
class QuantityStepper extends StatefulWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.compact = false,
    this.decreaseLabel = 'Decrease found count',
    this.increaseLabel = 'Increase found count',
  });

  final int value;
  final int max;
  final ValueChanged<int> onChanged;
  final bool compact;
  final String decreaseLabel;
  final String increaseLabel;

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final _controller = TextEditingController(text: '${widget.value}');
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && oldWidget.value != widget.value) _controller.text = '${widget.value}';
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus) {
      _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    } else {
      _commit();
    }
  }

  void _commit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null) {
      _controller.text = '${widget.value}';
      return;
    }
    final clamped = parsed.clamp(0, widget.max);
    _controller.text = '$clamped';
    if (clamped != widget.value) widget.onChanged(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final extent = widget.compact ? 34.0 : 40.0;
    final done = widget.value >= widget.max;
    final radius = theme.style.borderRadius.lg;
    final numberStyle = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w700,
      color: done ? AppPalette.success : colors.foreground,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget step({required IconData icon, required String label, required VoidCallback? onPress, bool primary = false}) {
      return FTappable(
        semanticsLabel: label,
        onPress: onPress,
        builder: (context, variants, _) {
          final enabled = onPress != null;
          final hovered = variants.contains(FTappableVariant.hovered) || variants.contains(FTappableVariant.pressed);
          final background = !enabled
              ? const Color(0x00000000)
              : primary
              ? (hovered ? colors.hover(colors.primary) : colors.primary)
              : (hovered ? colors.foreground.withValues(alpha: 0.08) : const Color(0x00000000));
          final foreground = !enabled
              ? colors.mutedForeground.withValues(alpha: 0.4)
              : primary
              ? colors.primaryForeground
              : colors.foreground;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: extent,
            height: extent,
            decoration: BoxDecoration(color: background, borderRadius: radius),
            child: Icon(icon, size: widget.compact ? 16 : 18, color: foreground),
          );
        },
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.foreground.withValues(alpha: 0.04),
        borderRadius: radius,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(
            icon: FLucideIcons.minus,
            label: widget.decreaseLabel,
            onPress: widget.value > 0 ? () => widget.onChanged(widget.value - 1) : null,
          ),
          // "found / needed": the found number can be edited directly.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 14),
                    child: EditableText(
                      controller: _controller,
                      focusNode: _focusNode,
                      textAlign: TextAlign.end,
                      keyboardType: TextInputType.number,
                      style: numberStyle,
                      cursorColor: colors.primary,
                      backgroundCursorColor: colors.mutedForeground,
                      selectionColor: colors.primary.withValues(alpha: 0.3),
                      onSubmitted: (_) => _focusNode.unfocus(),
                    ),
                  ),
                ),
                Text(
                  ' / ${widget.max}',
                  style: theme.typography.body.sm.copyWith(
                    color: colors.mutedForeground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          step(
            icon: done ? FLucideIcons.check : FLucideIcons.plus,
            label: widget.increaseLabel,
            primary: !done,
            onPress: done ? null : () => widget.onChanged(widget.value + 1),
          ),
        ],
      ),
    );
  }
}
