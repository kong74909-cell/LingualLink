import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Pip waves a few times when it comes into view and once more when it looks
/// somewhere else. After that it sits still, so that an open page does not
/// draw a new picture 60 times a second and empty the battery.
class FigmaPip extends StatefulWidget {
  final Offset direction;
  const FigmaPip(this.direction, {super.key});
  @override
  State<FigmaPip> createState() => _PipState();
}

class _PipState extends State<FigmaPip> with SingleTickerProviderStateMixin {
  static const greeting = 3;
  late final AnimationController wave;
  Offset gaze = Offset.zero;

  /// Waves still to make, the one being made included.
  int _left = 0;

  /// Whether this page is in view, and whether the phone allows animations.
  bool _seen = false, _still = false;

  @override
  void initState() {
    super.initState();
    wave =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 860),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) wave.reverse();
          if (status == AnimationStatus.dismissed && --_left > 0) {
            wave.forward();
          }
        });
  }

  void _wave(int times) {
    if (_still) return;
    _left = math.max(_left, times);
    if (!wave.isAnimating) wave.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off in another tab, and under another page.
    final seen = TickerMode.valuesOf(context).enabled;
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _left = 0;
      wave.value = 0;
    } else if (seen && !_seen) {
      _wave(greeting);
    }
    _seen = seen;
  }

  @override
  void didUpdateWidget(FigmaPip old) {
    super.didUpdateWidget(old);
    // The eyes move along with a wave. One that is nearly over is too short.
    if (old.direction != widget.direction) _wave(wave.isAnimating ? 2 : 1);
  }

  @override
  void dispose() {
    wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = RepaintBoundary(
      child: FittedBox(
        child: SizedBox(
          width: 174,
          height: 153.923,
          child: AnimatedBuilder(
            animation: wave,
            builder: (_, child) {
              gaze = _still
                  ? widget.direction
                  : Offset.lerp(gaze, widget.direction, .23)!;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 2,
                    top: -5.018,
                    width: 159.277,
                    height: 159.277,
                    child: SvgPicture.asset('assets/icons/body.svg'),
                  ),
                  for (final x in [57.55, 94.36])
                    Positioned(
                      left: x + gaze.dx * (gaze.dx < 0 ? 3.34 : 3.35),
                      top: 57.89 + gaze.dy * 2.68,
                      width: 11.377,
                      height: 18.069,
                      child: SvgPicture.asset('assets/icons/eye.svg'),
                    ),
                  Positioned(
                    left: 103.9255,
                    top: 61.3355,
                    width: 60.231,
                    height: 60.231,
                    child: Transform.rotate(
                      angle:
                          (10.89 -
                              20 * Curves.easeInOut.transform(wave.value)) *
                          math.pi /
                          180,
                      child: Stack(
                        children: [
                          Positioned(
                            left: 2.51,
                            top: 6.36,
                            width: 25.0962,
                            height: 46.1769,
                            child: SvgPicture.asset('assets/icons/paw.svg'),
                          ),
                        ],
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
    return cat;
  }
}
