import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

class FigmaPip extends StatefulWidget {
  final Offset direction;
  const FigmaPip(this.direction, {super.key});
  @override
  State<FigmaPip> createState() => _PipState();
}

class _PipState extends State<FigmaPip> with SingleTickerProviderStateMixin {
  late final AnimationController wave;
  Offset gaze = Offset.zero;
  @override
  void initState() {
    super.initState();
    wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 860),
    )..repeat(reverse: true);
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
              gaze = Offset.lerp(gaze, widget.direction, .23)!;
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
