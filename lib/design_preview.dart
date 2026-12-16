import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'widgets/figma_pip.dart';
import 'demo.dart' show LinguaLink;

const ink = Color(0xff09090b), lime = Color(0xffa3e635);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final book = await Book.load();
  runApp(LinkApp(book, initial: Uri.base.queryParameters['screen']));
}

class LinkApp extends StatelessWidget {
  final Book book;
  final String? initial;
  const LinkApp(this.book, {this.initial, super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'LinguaLink',
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['NotoJP', 'NotoKR'],
      scaffoldBackgroundColor: ink,
      colorSchemeSeed: lime,
    ),
    home: Builder(
      builder: (context) => Studio(
        book,
        initial ??
            (MediaQuery.sizeOf(context).width >= 900 ? '76:2077' : '21:273'),
      ),
    ),
  );
}

double numAt(dynamic n) => (n as num).toDouble();
Rect bounds(List v, [int start = 0]) => Rect.fromLTWH(
  numAt(v[start]),
  numAt(v[start + 1]),
  numAt(v[start + 2]),
  numAt(v[start + 3]),
);
bool inside(Rect outer, Rect inner) =>
    outer.inflate(.6).contains(inner.topLeft) &&
    outer.inflate(.6).contains(inner.bottomRight);

class Layer {
  final List data;
  final Rect rect;
  Layer(this.data, [Offset shift = Offset.zero])
    : rect = bounds(data).shift(shift);
  String get name => data[7];
  List? get action => data[10] is List ? data[10] : null;
  double get size => numAt(data[8]);
  Color get paint => Color(data[4]);
  Layer move(Offset delta) =>
      Layer(data, rect.topLeft - bounds(data).topLeft + delta);
}

class Book {
  final Map<String, List> screens, variants;
  Book(this.screens, this.variants);
  static Future<Book> load() async {
    final json = jsonDecode(
      await rootBundle.loadString('assets/design/screens.json'),
    );
    return Book(
      Map<String, List>.from(json[0]),
      Map<String, List>.from(json[1]),
    );
  }

  List<Layer> layers(String id) => [
    for (final row in screens[id]![4]) Layer(row),
  ];
}

class Studio extends StatefulWidget {
  final Book book;
  final String initial;
  const Studio(this.book, this.initial, {super.key});
  @override
  State<Studio> createState() => StudioState();
}

class StudioState extends State<Studio> {
  Book get book => widget.book;
  late String id;
  late List<Layer> rows;
  final history = <(String, List<Layer>)>[];
  final fields = <String, String>{}, saved = <String, String>{};
  final toggles = <String>{};
  final gaze = ValueNotifier(Offset.zero);
  Timer? timer;
  bool show = false;
  @override
  void initState() {
    super.initState();
    open(
      book.screens.containsKey(widget.initial) ? widget.initial : '21:273',
      fresh: true,
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    gaze.dispose();
    super.dispose();
  }

  void preview(String target) => setState(() => open(target, fresh: true));
  void open(String target, {bool fresh = false, String? mode}) {
    timer?.cancel();
    if (fresh) {
      history.clear();
    } else if (mode != 'SWAP') {
      history.add((id, rows));
    }
    id = target;
    rows = book.layers(id);
    if (rows.isEmpty) return;
    if (rows.first.paint.a < .99 &&
        history.isNotEmpty &&
        book.screens[id]![1] == 1440) {
      rows = [...history.last.$2, ...rows];
    }
    if (id == '23:633') {
      timer = Timer(const Duration(milliseconds: 2400), () {
        if (mounted) setState(() => open('23:657', mode: 'SWAP'));
      });
    }
    if (id == '23:657') {
      timer = Timer(const Duration(seconds: 24), () {
        if (mounted) setState(() => open('21:638', fresh: true));
      });
    }
  }

  void back() {
    timer?.cancel();
    if (history.isEmpty) {
      open(book.screens[id]![1] == 1440 ? '73:895' : '21:273', fresh: true);
      return;
    }
    final prev = history.removeLast();
    id = prev.$1;
    rows = prev.$2;
  }

  void change(Layer l, String dest) {
    final variant = book.variants[dest]!;
    final source = bounds(variant, 1);
    Rect area = l.rect;
    if (variant[0] == '18:390') {
      final selected = l.data[4] == 0xff272732;
      final color = dest == '18:384'
          ? 0xffa855f7
          : dest == '18:388'
          ? 0xff3f3f46
          : 0xffa3e635;
      rows = [
        for (final r in rows)
          if (r == l)
            Layer([
              ...r.data.sublist(0, 4),
              selected ? color : 0xff272732,
              ...r.data.sublist(5),
            ])
          else if (inside(area, r.rect) && r.size > 0)
            Layer([
              ...r.data.sublist(0, 4),
              selected && color == 0xffa3e635 ? 0xff09090b : 0xfff4f4f5,
              ...r.data.sublist(5),
            ])
          else
            r,
      ];
      return;
    }
    if (variant[0] == '20:311') {
      area = Rect.fromLTWH(0, l.rect.top, 390, 750 - l.rect.top);
    } else {
      for (final r in rows.reversed) {
        if (inside(r.rect, l.rect) &&
            (r.rect.width - source.width).abs() < 1 &&
            (r.rect.height - source.height).abs() < 1) {
          area = r.rect;
          break;
        }
      }
    }
    final start = variant[0] == '20:311'
        ? Offset(0, 750 - source.height)
        : area.topLeft;
    final parts = book
        .layers(variant[0])
        .where((r) => inside(source, r.rect))
        .map((r) => r.move(start - source.topLeft))
        .toList();
    if (parts.isEmpty) return;
    final kept = rows.where((r) => !inside(area, r.rect)).toList();
    if (!parts.any((x) => x.rect == source.shift(start - source.topLeft))) {
      kept.add(
        Layer([
          start.dx,
          start.dy,
          source.width,
          source.height,
          0,
          0,
          0,
          'Component',
          0,
          0,
          0,
          0,
          1,
          [],
        ]),
      );
    }
    rows = [...kept, ...parts];
  }

  void followLink(Layer l) {
    final a = l.action!;
    final String dest = a.first;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (dest == 'CLOSE' || dest == 'BACK') {
        back();
        return;
      }
      if (book.variants.containsKey(dest)) {
        change(l, dest);
        return;
      }
      if (l.name == 'Save user' ||
          l.name == 'Create draft' ||
          l.name == 'Save Changes') {
        for (final r in rows.where((r) => r.name == 'Field')) {
          final value = fields[fieldKey(r)];
          if (value != null && value.isNotEmpty) {
            final old = rows[rows.indexOf(r) + 1].name;
            saved[old] = value;
          }
        }
      }
      if (book.screens.containsKey(dest)) open(dest, mode: a[1]);
    });
  }

  String fieldKey(Layer r) => '$id-${r.rect.topLeft}';
  Future<void> directory() async {
    final dest = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xff18181f),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .82,
          child: DefaultTabController(
            length: 3,
            initialIndex: book.screens[id]![3],
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: 'Learner'),
                    Tab(text: 'Admin Web'),
                    Tab(text: 'Components'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (int g = 0; g < 3; g++)
                        ListView(
                          children: [
                            if (g == 1)
                              ListTile(
                                leading: const Icon(Icons.login),
                                title: const Text('Admin sign in'),
                                onTap: () => Navigator.pop(ctx, '76:2077'),
                              ),
                            if (g == 0)
                              ListTile(
                                leading: const Icon(Icons.play_circle_outline),
                                title: const Text('Interactive practice demo'),
                                onTap: () => Navigator.pop(ctx, 'demo'),
                              ),
                            for (final entry in book.screens.entries.where(
                              (e) => e.value[3] == g,
                            ))
                              ListTile(
                                selected: id == entry.key,
                                title: Text(entry.value[0]),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.pop(ctx, entry.key),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || dest == null) return;
    if (dest == 'demo') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Stack(
            children: [
              const LinguaLink(),
              Positioned(
                top: 4,
                right: 4,
                child: SafeArea(
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    setState(() => open(dest, fresh: true));
  }

  Widget position(Rect r, Widget child) =>
      Positioned.fromRect(rect: r, child: child);
  Widget draw(Layer l) {
    final v = l.data;
    final n = l.name;
    if (n == 'gradient') {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff7745ac), Color(0xff392c59), Color(0xff171725)],
          ),
        ),
      );
    }
    if (n == 'Pip_Mascot') {
      return ValueListenableBuilder<Offset>(
        valueListenable: gaze,
        builder: (_, p, child) => FigmaPip(p),
      );
    }
    if (n == 'Paw') {
      return Align(
        alignment: Alignment.centerLeft,
        child: SvgPicture.asset('assets/design/${v[13][0]}', width: 75),
      );
    }
    if ((v[13] as List).isNotEmpty) {
      return Center(
        child: FractionallySizedBox(
          widthFactor: .88,
          heightFactor: .88,
          child: SvgPicture.asset('assets/design/${v[13].last}'),
        ),
      );
    }
    if (l.size > 0) {
      final fs = l.size;
      final lines = math.max(1, (l.rect.height / (fs * 1.25)).round());
      final style = TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: const ['NotoJP', 'NotoKR'],
        fontSize: fs,
        color: l.paint,
        fontWeight: FontWeight.values[((v[9] as int) ~/ 100 - 1).clamp(0, 8)],
        height: l.rect.height / lines / fs,
        decoration: TextDecoration.none,
      );
      final align = v[11] == 'CENTER'
          ? Alignment.center
          : v[11] == 'RIGHT'
          ? Alignment.centerRight
          : Alignment.centerLeft;
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: align,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: lines == 1 ? double.infinity : l.rect.width * 1.045,
          ),
          child: Text(
            saved[n] ?? n,
            style: style,
            textAlign: align == Alignment.center
                ? TextAlign.center
                : TextAlign.left,
            softWrap: lines > 1,
          ),
        ),
      );
    }
    final radius = Radius.circular(numAt(v[6]));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: l.paint,
        border: v[5] != 0 ? Border.all(color: Color(v[5])) : null,
        borderRadius: n == 'Pip / Speech bubble'
            ? BorderRadius.only(
                topLeft: radius,
                topRight: radius,
                bottomRight: radius,
              )
            : BorderRadius.all(radius),
      ),
    );
  }

  Widget field(Layer l, Layer value) {
    final key = fieldKey(l);
    final placeholder =
        value.name.startsWith('Enter ') ||
        [
          'Full name',
          'Email address',
          'Word / reading / meaning',
          'What should learners accomplish?',
        ].contains(value.name);
    final password =
        value.name.contains('••') || value.name.contains('password');
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 15, vertical: 2),
      child: TextFormField(
        key: ValueKey('$key-${value.name}'),
        obscureText: password && !show,
        initialValue:
            fields[key] ??
            (placeholder
                ? ''
                : password
                ? 'LinguaLink'
                : saved[value.name] ?? value.name),
        onChanged: (s) => fields[key] = s,
        style: TextStyle(fontSize: value.size, color: Colors.white),
        decoration: InputDecoration(
          hintText: placeholder ? value.name : null,
          isCollapsed: true,
          border: InputBorder.none,
        ),
        textAlignVertical: TextAlignVertical.center,
        maxLines: password
            ? 1
            : l.rect.height > 70
            ? 3
            : 1,
      ),
    );
  }

  Widget hit(Rect rect, String label, VoidCallback tap) => position(
    rect,
    Semantics(
      button: true,
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap),
      ),
    ),
  );

  Widget canvas(double w, double h) {
    final widgets = <Widget>[], clicks = <Widget>[];
    for (int i = 0; i < rows.length; i++) {
      final l = rows[i], n = l.name, r = l.rect;
      if (n == 'Backdrop') {
        clicks.clear();
      }
      if (n == 'Field' && i + 1 < rows.length && rows[i + 1].size > 0) {
        widgets.add(position(r, draw(l)));
        clicks.add(position(r, Center(child: field(l, rows[++i]))));
        continue;
      }
      if (l.data[4] != 0 ||
          l.data[5] != 0 ||
          l.size > 0 ||
          n.startsWith('Glyph/') ||
          ['gradient', 'Paw', 'Pip_Mascot'].contains(n)) {
        final c = draw(l);
        widgets.add(
          position(
            r,
            l.data[12] == 1 ? c : Opacity(opacity: numAt(l.data[12]), child: c),
          ),
        );
      }
      if (l.action != null &&
          (l.action!.length < 3 || l.action![2] != 'AFTER_TIMEOUT')) {
        clicks.add(hit(r, n, () => followLink(l)));
      }
      if (n == 'Show') {
        clicks.add(hit(r.inflate(4), n, () => setState(() => show = !show)));
      }
      if (id == '23:691' && n.startsWith('Glyph/') && n != 'Glyph/PhoneOff') {
        final rect = r.inflate(12);
        if (toggles.contains(n)) {
          widgets.add(
            position(
              rect,
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: lime, width: 2),
                ),
              ),
            ),
          );
        }
        clicks.add(
          hit(
            rect,
            n,
            () => setState(() {
              if (!toggles.add(n)) toggles.remove(n);
            }),
          ),
        );
      }
      if (id == '23:691' &&
          l.size == 0 &&
          ['注文 chūmon', 'おすすめ osusume', 'お会計 okaikei'].contains(n)) {
        clicks.add(
          hit(r, n, () {
            toggles.add(n);
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('Saved · $n')));
          }),
        );
      }
    }
    void track(PointerEvent e) {
      double axis(double x, double length) => x < length / 3
          ? -1
          : x < length * 2 / 3
          ? 0
          : 1;
      gaze.value = Offset(
        axis(e.localPosition.dx, w),
        axis(e.localPosition.dy, h),
      );
    }

    return SizedBox(
      width: w,
      height: h,
      child: MouseRegion(
        onExit: (_) => gaze.value = Offset.zero,
        child: Listener(
          onPointerDown: track,
          onPointerMove: track,
          onPointerHover: track,
          onPointerUp: (_) => gaze.value = Offset.zero,
          child: Stack(children: [...widgets, ...clicks]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = book.screens[id]!;
    final w = numAt(screen[1]), h = numAt(screen[2]);
    return PopScope(
      canPop: history.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(back);
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final fit = FittedBox(
                      fit: w == 390 && box.maxWidth > 640
                          ? BoxFit.scaleDown
                          : BoxFit.contain,
                      child: canvas(w, h),
                    );
                    return InteractiveViewer(
                      key: ValueKey(id),
                      minScale: 1,
                      maxScale: 12,
                      panEnabled: true,
                      scaleEnabled: true,
                      child: fit,
                    );
                  },
                ),
              ),
              Positioned(
                right: 0,
                bottom: w == 390 && id != "21:273" ? 79 : 0,
                child: Material(
                  color: const Color(0xaa202028),
                  borderRadius: BorderRadius.circular(18),
                  child: IconButton(
                    tooltip: 'Pages · Learner / Admin / Components',
                    onPressed: directory,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(
                      Icons.grid_view_rounded,
                      color: lime,
                      size: 16,
                    ),
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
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
