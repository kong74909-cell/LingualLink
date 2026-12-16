part of '../demo.dart';

class PipMascot3D extends StatefulWidget {
  final bool compact;
  const PipMascot3D({super.key, this.compact = false});
  @override
  State<PipMascot3D> createState() => _PipState();
}

class _PipState extends State<PipMascot3D> with SingleTickerProviderStateMixin {
  late final AnimationController wave;
  Offset gaze = Offset.zero;
  int phrase = 0;
  static const greetings = [
    ('Annyeong! (안녕)', 'Hello in Korean!'),
    ('Annyeonghaseyo! (안녕하세요)', 'A polite hello!'),
    ('Hwaiting! (화이팅)', 'You’ve got this!'),
  ];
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
    final store = context.data;
    final bubble = Material(
      color: card,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: violet),
        borderRadius: BorderRadius.circular(17)
            .copyWith(bottomLeft: Radius.zero),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: () => setState(() => phrase = (phrase + 1) % 3),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: stack([
            label(greetings[phrase].$1, 14, lime),
            label(greetings[phrase].$2, 12, Colors.white70, FontWeight.w500),
          ]),
        ),
      ),
    );
    final cat = RepaintBoundary(
      child: FittedBox(
        child: SizedBox(
          width: 174,
          height: 153.923,
          child: AnimatedBuilder(
            animation: wave,
            builder: (_, child) {
              gaze = Offset.lerp(gaze, store.gazeDirection, .23)!;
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
                    left: 100.9255,
                    top: 53.3355,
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
    if (widget.compact) {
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
              child: cat,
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
    return Column(
      children: [
        Center(
          child: Container(
            width: 168,
            height: 168,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: card,
              border: Border.all(color: edge),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                label('こんにちは', 21),
                small,
                note('Hola · 안녕 · Bonjour', 14),
                small,
                label('Hello', 25, lime),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 153.923,
          child: LayoutBuilder(
            builder: (_, box) {
              final mid = box.maxWidth / 2;
              return Stack(
                children: [
                  Positioned(
                    left: mid - 153,
                    bottom: 0,
                    width: 174,
                    height: 153.923,
                    child: cat,
                  ),
                  Positioned(
                    left: mid + 3,
                    right: 0,
                    top: 0,
                    child: Align(alignment: Alignment.topLeft, child: bubble),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

