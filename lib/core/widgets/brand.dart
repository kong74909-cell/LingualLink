import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/figma_pip.dart';
import '../language/language.dart';
import '../theme/lingua_theme.dart';

/// The pieces of the Figma design ("LingualLink / Midnight") that the real
/// screens share: logo, icons, back button, panels, Pip and the tab bar.

/// The "LL" monogram followed by the LinguaLink wordmark.
class LinguaLogo extends StatelessWidget {
  const LinguaLogo({super.key, this.size = 22, this.wordmark = true});

  /// Height of the wordmark text; the monogram scales with it.
  final double size;
  final bool wordmark;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'LinguaLink',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: Size(size * 32 / 22, size * 28 / 22),
            painter: const _MonogramPainter(),
          ),
          if (wordmark) ...[
            SizedBox(width: size * .36),
            Text(
              'LinguaLink',
              style: TextStyle(
                color: Theme.of(context).colorScheme.tertiary,
                fontWeight: FontWeight.w700,
                fontSize: size,
                letterSpacing: -size * .045,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Two lime L shapes, the second turned half a circle, as in the Figma
/// "LL Monogram" component (drawn on a 32 x 28 grid).
class _MonogramPainter extends CustomPainter {
  const _MonogramPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 28);
    final paint = Paint()..color = Palette.lime;
    final shape = Path()
      ..lineTo(9.5, 0)
      ..lineTo(9.5, 19.5)
      ..lineTo(20.5, 19.5)
      ..lineTo(20.5, 28)
      ..lineTo(0, 28)
      ..close();
    for (var i = 0; i < 2; i++) {
      canvas.drawPath(shape, paint);
      canvas
        ..translate(32, 28)
        ..rotate(math.pi);
    }
  }

  @override
  bool shouldRepaint(_MonogramPainter oldDelegate) => false;
}

/// An icon exported from the Figma file (assets/icons/NAME.svg).
class Glyph extends StatelessWidget {
  const Glyph(this.name, {super.key, this.size = 20, this.color});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/$name.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(
      color ??
          IconTheme.of(context).color ??
          Theme.of(context).colorScheme.onSurface,
      BlendMode.srcIn,
    ),
  );
}

/// The design's round, outlined back button.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({
    super.key,
    required this.onPressed,
    this.tooltip = 'Back',
    this.close = false,
  });

  final VoidCallback onPressed;
  final String tooltip;

  /// Shows a cross instead of an arrow, for leaving a flow.
  final bool close;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tr(tooltip),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(44),
        backgroundColor: scheme.surfaceContainer,
        side: BorderSide(color: scheme.outline),
        shape: const CircleBorder(),
      ),
      icon: close
          ? Icon(Icons.close_rounded, size: 20, color: scheme.onSurface)
          : Glyph('ArrowLeft200', size: 18, color: scheme.onSurface),
    );
  }
}

/// Back button and the thick lime progress bar at the top of sign-up steps.
class FlowTopBar extends StatelessWidget {
  const FlowTopBar({
    super.key,
    required this.progress,
    this.onBack,
    this.close = false,
    this.trailing,
  });

  final double progress;
  final VoidCallback? onBack;
  final bool close;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      children: [
        if (onBack != null) ...[
          RoundBackButton(
            onPressed: onBack!,
            close: close,
            tooltip: close ? tr('Close') : tr('Back'),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          // The step header already reads out "Step 3 of 7".
          child: ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 300,
              ),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 8,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

/// A rounded card with a thin border, the design's basic container.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.radius = 20,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? scheme.surfaceContainer,
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// A [Panel] that can be tapped anywhere.
class TapPanel extends StatelessWidget {
  const TapPanel({
    super.key,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });
  final VoidCallback? onTap;
  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    color: color,
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// The title above a part of a page, with an optional button beside it.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: action == null ? 10 : 2),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        ?action,
      ],
    ),
  );
}

/// Pip's speech bubble: violet border, square bottom-left corner.
class SpeechBubble extends StatelessWidget {
  const SpeechBubble({
    super.key,
    required this.title,
    this.subtitle,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const radius = BorderRadius.only(
      topLeft: Radius.circular(17),
      topRight: Radius.circular(17),
      bottomRight: Radius.circular(17),
    );
    return Semantics(
      liveRegion: true,
      child: Material(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: scheme.secondary),
          borderRadius: radius,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.tertiary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface.withValues(alpha: .75),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pip the mascot with a speech bubble beside it. [compact] is the smaller
/// version used on Home.
class PipWithBubble extends StatelessWidget {
  const PipWithBubble({
    super.key,
    required this.bubble,
    this.gaze = Offset.zero,
    this.compact = false,
  });

  final Widget bubble;

  /// Where Pip looks, from (-1, -1) to (1, 1).
  final Offset gaze;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pip = ExcludeSemantics(child: FigmaPip(gaze));
    if (compact) {
      return SizedBox(
        height: 115,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -18,
              bottom: -8,
              width: 156,
              height: 136,
              child: pip,
            ),
            Positioned(
              left: 127,
              right: 0,
              top: 22,
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 210),
                  child: bubble,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 154,
      child: LayoutBuilder(
        builder: (_, box) {
          final middle = box.maxWidth / 2;
          return Stack(
            children: [
              Positioned(
                left: middle - 153,
                bottom: 0,
                width: 174,
                height: 154,
                child: pip,
              ),
              Positioned(
                left: middle + 3,
                right: 0,
                top: 0,
                child: Align(alignment: Alignment.topLeft, child: bubble),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One destination of [LinguaTabBar].
class TabSpec {
  const TabSpec(this.label, this.asset);
  final String label;

  /// An icon in assets/design, exported from the Figma navigation bar.
  final String asset;
}

/// The design's bottom navigation: the selected tab rises into a lime circle.
class LinguaTabBar extends StatelessWidget {
  const LinguaTabBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onSelect,
    this.unread = const {},
  });

  final List<TabSpec> tabs;
  final int index;

  /// How much is new on a tab, by its place. Tabs without news are left out.
  final Map<int, int> unread;
  final ValueChanged<int> onSelect;

  /// The size without what the phone keeps free below. The guide needs it to
  /// find a tab.
  static const height = 72.0, maxWidth = 640.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outline)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: height,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: maxWidth),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, tab) in tabs.indexed)
                      Expanded(
                        child: _TabButton(
                          tab: tab,
                          position: i + 1,
                          count: tabs.length,
                          selected: i == index,
                          unread: unread[i] ?? 0,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatefulWidget {
  const _TabButton({
    required this.tab,
    required this.position,
    required this.count,
    required this.selected,
    required this.unread,
    required this.onTap,
  });

  final TabSpec tab;
  final int position, count, unread;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      selected: widget.selected,
      button: true,
      label: [
        tr('{label}, tab {n} of {total}', {
          'label': tr(widget.tab.label),
          'n': widget.position,
          'total': widget.count,
        }),
        if (widget.unread > 0) tr('{n} unread', {'n': widget.unread}),
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('tab-${widget.tab.label}'),
        onTap: widget.onTap,
        onHighlightChanged: (v) {
          if (mounted) setState(() => _down = v);
        },
        highlightColor: Colors.transparent,
        splashColor: Palette.lime.withValues(alpha: .12),
        child: AnimatedScale(
          scale: _down && !reduce ? .94 : 1,
          duration: Duration(milliseconds: reduce ? 0 : 100),
          child: TweenAnimationBuilder<double>(
            duration: Duration(
              milliseconds: reduce
                  ? 0
                  : widget.selected
                  ? 245
                  : 175,
            ),
            curve: Curves.easeOutCubic,
            tween: Tween(end: widget.selected ? 1.0 : 0.0),
            builder: (context, t, _) {
              final color = Color.lerp(
                scheme.onSurfaceVariant,
                scheme.tertiary,
                t,
              )!;
              final lift = 14 * t;
              final diameter = 22 + 30 * t;
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: 24 - lift - diameter / 2,
                    child: Container(
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Palette.lime.withValues(alpha: t),
                        boxShadow: t > 0
                            ? [
                                BoxShadow(
                                  color: Palette.lime.withValues(
                                    alpha: .16 * t,
                                  ),
                                  blurRadius: 14 * t,
                                  offset: Offset(0, 3 * t),
                                ),
                              ]
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: SvgPicture.asset(
                        'assets/design/${widget.tab.asset}.svg',
                        width: 21 + 4 * t,
                        height: 21 + 4 * t,
                        colorFilter: ColorFilter.mode(
                          Color.lerp(color, Palette.ink, t)!,
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                  ),
                  if (widget.unread > 0)
                    Positioned(
                      top: 6 - lift / 2,
                      // Beside the icon, whichever way the tab is shown.
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Transform.translate(
                          offset: Offset(14 + 6 * t, 0),
                          child: CountBadge(widget.unread),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 44,
                    child: Text(
                      tr(widget.tab.label),
                      style: TextStyle(
                        color: color,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A name with its value beside it, one of a list of facts in a [Panel].
class FactRow extends StatelessWidget {
  const FactRow(this.label, this.value, {super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// A round count of what is new.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  /// How many messages are unread.
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('{n} unread', {'n': count}),
    excludeSemantics: true,
    child: Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: const Color(0xffdc2626),
        borderRadius: BorderRadius.circular(9),
      ),
      // As wide as the number, not as the place it is in.
      child: Center(
        widthFactor: 1,
        child: Text(
          count > 99 ? '99+' : '$count',
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

/// A small coloured pill label, e.g. an interest on a profile.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.tertiary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c),
      ),
    );
  }
}
