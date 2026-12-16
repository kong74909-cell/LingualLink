import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/appearance.dart';

class LearnerTabs extends StatelessWidget {
  const LearnerTabs({
    super.key,
    required this.index,
    required this.onSelect,
    this.admin = false,
  });
  final bool admin;
  final int index;
  final ValueChanged<int> onSelect;
  static const pages = ['21:454', '21:638', '25:828', '25:904', '25:1019'];
  static const labels = ['Home', 'Match', 'Learn', 'Progress', 'Profile'];
  static const assets = [
    '867fc3aa7555288a',
    'cb477479c14ce484',
    '8aeb25e8cec63565',
    '1be6a96378e93f62',
    '8632eba0a251a85c',
  ];
  @override
  Widget build(BuildContext context) => Material(
    color: isLight(context) ? Colors.white : const Color(0xff18181f),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, label)
            in (admin
                    ? const ["Overview", "Users", "Missions", "Reports"]
                    : labels)
                .indexed)
          Expanded(
            child: _TabButton(
              index: i,
              admin: admin,
              label: label,
              selected: i == index,
              onTap: () => onSelect(i),
            ),
          ),
      ],
    ),
  );
}

class _TabButton extends StatefulWidget {
  const _TabButton({
    required this.index,
    required this.admin,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final int index;
  final bool admin;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    const lime = Color(0xffa3e635);
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      selected: widget.selected,
      button: true,
      child: InkWell(
        onHighlightChanged: (v) {
          if (mounted) setState(() => down = v);
        },
        onTap: widget.onTap,
        highlightColor: Colors.transparent,
        splashColor: const Color(0x20a3e635),
        child: AnimatedScale(
          scale: down && !reduce ? .94 : 1,
          duration: Duration(milliseconds: reduce ? 0 : 100),
          child: TweenAnimationBuilder<double>(
            duration: _selectionDuration(reduce, widget.selected),
            curve: Curves.easeOutCubic,
            tween: Tween(end: widget.selected ? 1.0 : 0.0),
            builder: (context, t, child) {
              final color = Color.lerp(
                isLight(context)
                    ? const Color(0xff566273)
                    : const Color(0xffa1a1aa),
                accentText(context),
                t,
              )!;
              final lift = 16 * t;
              final diameter = 22 + 32 * t;
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: 25 - lift - diameter / 2,
                    child: Container(
                      key: ValueKey('tab-icon-${widget.label}'),
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: lime.withValues(alpha: t),
                        boxShadow: t > 0
                            ? [
                                BoxShadow(
                                  color: lime.withValues(alpha: .16 * t),
                                  blurRadius: 14 * t,
                                  offset: Offset(0, 3 * t),
                                ),
                              ]
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: widget.admin
                          ? Icon(
                              const [
                                Icons.grid_view_rounded,
                                Icons.people_outline,
                                Icons.library_books_outlined,
                                Icons.flag_outlined,
                              ][widget.index],
                              size: 21 + 5 * t,
                              color: Color.lerp(
                                color,
                                const Color(0xff09090b),
                                t,
                              ),
                            )
                          : SvgPicture.asset(
                              'assets/design/${LearnerTabs.assets[widget.index]}.svg',
                              width: 21 + 5 * t,
                              height: 21 + 5 * t,
                              colorFilter: ColorFilter.mode(
                                Color.lerp(color, const Color(0xff09090b), t)!,
                                BlendMode.srcIn,
                              ),
                            ),
                    ),
                  ),
                  Positioned(
                    top: 41,
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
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

Duration _selectionDuration(bool reduce, bool selected) => Duration(
  milliseconds: reduce
      ? 0
      : selected
      ? 245
      : 175,
);

class InterestChip extends StatefulWidget {
  const InterestChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<InterestChip> createState() => _InterestChipState();
}

class _InterestChipState extends State<InterestChip> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    const lime = Color(0xffa3e635);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: AnimatedScale(
        scale: pressed && !reduce ? .94 : 1,
        duration: Duration(milliseconds: reduce ? 0 : 100),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: widget.selected ? 1.0 : 0.0),
          duration: _selectionDuration(reduce, widget.selected),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Transform.translate(
            offset: Offset(0, -2 * t),
            transformHitTests: false,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: lime.withValues(alpha: .16 * t),
                    blurRadius: 10 * t,
                    offset: Offset(0, 2 * t),
                  ),
                ],
              ),
              child: Material(
                key: ValueKey('interest-${widget.label}'),
                animationDuration: Duration.zero,
                color: Color.lerp(
                  isLight(context)
                      ? const Color(0xffe4e9f0)
                      : const Color(0xff272732),
                  lime,
                  t,
                ),
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: widget.onTap,
                  onHighlightChanged: (down) {
                    if (mounted) setState(() => pressed = down);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color.lerp(
                              isLight(context)
                                  ? const Color(0xff18202c)
                                  : const Color(0xfff4f4f5),
                              const Color(0xff09090b),
                              t,
                            ),
                          ),
                        ),
                      ),
                    ),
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
