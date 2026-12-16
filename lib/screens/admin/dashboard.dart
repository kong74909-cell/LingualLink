part of '../../demo.dart';

class _Chart extends StatefulWidget {
  final bool bars;
  const _Chart(this.bars);
  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  int? hover;
  @override
  Widget build(BuildContext context) {
    final names = widget.bars
        ? languages.take(5).toList()
        : ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final values = widget.bars
        ? [92, 73, 61, 44, 32]
        : [20, 38, 32, 58, 51, 79, 92];
    return panel(
      stack([
        label(widget.bars ? 'Top Languages' : 'User Growth', 19),
        gap,
        LayoutBuilder(
          builder: (_, box) {
            final width = box.maxWidth / names.length;
            void point(Offset pos) => setState(
              () => hover = (pos.dx / width).floor().clamp(0, names.length - 1),
            );
            return MouseRegion(
              onHover: (e) => point(e.localPosition),
              onExit: (_) => setState(() => hover = null),
              child: GestureDetector(
                onTapDown: (e) => point(e.localPosition),
                child: Stack(
                  children: [
                    CustomPaint(
                      size: Size(box.maxWidth, 190),
                      painter: _Plot(values, widget.bars, hover),
                    ),
                    if (hover != null)
                      Positioned(
                        left: math.max(
                          0,
                          math.min(
                            box.maxWidth - 135,
                            (hover! + .5) * width - 60,
                          ),
                        ),
                        top: 2,
                        child: Material(
                          color: card,
                          borderRadius: BorderRadius.circular(12),
                          child: badge(
                            '${names[hover!]} • ${values[hover!]} users',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        Row(
          children: [
            for (final n in names)
              Expanded(
                child: Center(child: FittedBox(child: label(n, 12, muted))),
              ),
          ],
        ),
      ]),
    );
  }
}

class _Plot extends CustomPainter {
  final List<int> values;
  final bool bars;
  final int? hover;
  _Plot(this.values, this.bars, this.hover);
  @override
  bool shouldRepaint(_Plot old) => old.hover != hover;
  @override
  void paint(Canvas c, Size size) {
    final width = size.width / values.length;
    final line = Path();
    for (double y = 40; y <= 180; y += 35) {
      c.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = edge);
    }
    for (int i = 0; i < values.length; i++) {
      final x = (i + .5) * width, y = 180 - values[i] * 1.4;
      if (bars) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(x - width * .28, y, x + width * .28, 180),
            const Radius.circular(7),
          ),
          Paint()..color = hover == i ? lime : violet,
        );
      } else {
        if (i == 0) {
          line.moveTo(x, y);
        } else {
          line.lineTo(x, y);
        }
        c.drawCircle(
          Offset(x, y),
          hover == i ? 8 : 4,
          Paint()..color = hover == i ? lavender : lime,
        );
      }
    }
    if (!bars) {
      c.drawPath(
        line,
        Paint()
          ..color = lime
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      line
        ..lineTo(size.width - width / 2, 180)
        ..lineTo(width / 2, 180)
        ..close();
      c.drawPath(
        line,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x65a3e635), Colors.transparent],
          ).createShader(Offset.zero & size),
      );
    }
  }
}

