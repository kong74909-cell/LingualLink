import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'widgets/learner_tabs.dart';
import 'widgets/avatar_camera.dart';
import 'theme/appearance.dart';

import 'widgets/figma_pip.dart';
import 'demo.dart' show LinguaLink;

part 'navigation.dart';

const ink = Color(0xff09090b), lime = Color(0xffa3e635);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final book = await Book.load();
  runApp(
    LinkApp(
      book,
      appearance: await Appearance.load(),
      initial: Uri.base.queryParameters['screen'],
    ),
  );
}

class LinkApp extends StatefulWidget {
  final Book book;
  final String? initial;
  final Appearance? appearance;
  const LinkApp(this.book, {this.initial, this.appearance, super.key});
  @override
  State<LinkApp> createState() => _LinkAppState();
}

class _LinkAppState extends State<LinkApp> {
  late final appearance = widget.appearance ?? Appearance();
  @override
  void dispose() {
    if (widget.appearance == null) {
      appearance.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppearanceScope(
    controller: appearance,
    child: ValueListenableBuilder<bool>(
      valueListenable: appearance,
      builder: (context, dark, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'LinguaLink',
        theme: appColors(Brightness.light),
        darkTheme: appColors(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        themeAnimationDuration: Duration(
          milliseconds: MediaQuery.maybeOf(context)?.disableAnimations == true
              ? 0
              : 180,
        ),
        home: Builder(
          builder: (context) => Studio(
            widget.book,
            widget.initial ??
                (MediaQuery.sizeOf(context).width >= 900
                    ? '76:2077'
                    : '21:273'),
          ),
        ),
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
  Timer? timer, toastTimer;
  String? notice;
  bool show = false;
  final _avatar = AvatarStore();
  _Session _session = _Session();
  String sortKey = '';
  bool sortUp = true;
  void _refresh(VoidCallback action) {
    if (mounted) setState(action);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_avatar.restore());
    open(
      book.screens.containsKey(widget.initial) ? widget.initial : '21:273',
      fresh: true,
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    notice = null;
    toastTimer?.cancel();
    _avatar.dispose();
    _pressed.dispose();
    gaze.dispose();
    super.dispose();
  }

  void preview(String target) => setState(() => open(target, fresh: true));
  void open(String target, {bool fresh = false, String? mode}) {
    timer?.cancel();
    notice = null;
    sortKey = '';
    if (fresh) {
      history.clear();
    } else if (mode != 'SWAP') {
      history.add((id, rows));
    }
    id = target;
    rows = id == '21:388' && _session.preferences != null
        ? List.of(_session.preferences!)
        : book.layers(id);
    if (rows.isEmpty) return;
    if (rows.first.paint.a < .99 &&
        history.isNotEmpty &&
        book.screens[id]![1] == 1440) {
      rows = [...history.last.$2, ...rows];
    }
    if (id == '23:691' && !fromCall) {
      _session.rating = 0;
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
    notice = null;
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
    if (isInterest(l)) {
      final next = List.of(l.data);
      next[5] = l.data[5] == 0 ? 0xffa3e635 : 0;
      next[10] = [
        next[5] == 0 ? '18:388' : '18:386',
        'CHANGE_TO',
        'ON_CLICK',
        null,
      ];
      rows = [
        for (final item in rows)
          if (item == l)
            Layer(next, l.rect.topLeft - bounds(next).topLeft)
          else
            item,
      ];
      return;
    }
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
      if (id == '21:388' && l.name == 'Finish setup') {
        _session.preferences = List.of(rows);
      }
      if ((id == '21:388' && l.name == 'Finish setup' && fromProfile) ||
          (id == '23:766' && l.name == 'Practise with a partner' && fromCall)) {
        back();
        return;
      }
      if (id == '25:729' && l.name == 'Done') {
        open('21:454', fresh: true);
        return;
      }
      if (id == '23:657' && dest == '23:691') {
        open(dest, mode: 'SWAP');
        return;
      }
      if (id == '23:691' && dest == '25:729') {
        open(dest, mode: 'SWAP');
        return;
      }
      if (id == '21:454' && l.name == 'See all') {
        open('25:828');
        change(
          rows.firstWhere((r) => r.action != null && r.name == 'Missions'),
          '24:314',
        );
        return;
      }
      if (l.name == 'Logout' || dest == '21:273' && id == '84:3699') {
        fields.clear();
        show = false;
        open(dest, fresh: true);
        return;
      }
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
                              (e) =>
                                  e.value[3] == g &&
                                  e.value[0] != 'Mobile status bar',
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
    final light = isLight(context);
    final darkVideo = id == '23:691' && l.rect.top >= 42 && l.rect.top < 442;
    final adaptive = light && !darkVideo;
    final paint = adaptive ? lightPaint(v[4], text: l.size > 0) : l.paint;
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
          child: SvgPicture.asset(
            'assets/design/${v[13].last}',
            colorFilter:
                adaptive && n.startsWith('Glyph/') && n != 'Glyph/PhoneOff'
                ? const ColorFilter.mode(Color(0xff37465a), BlendMode.srcIn)
                : null,
          ),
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
        color: paint,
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
            labelFor(l),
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
        color: paint,
        border: v[5] != 0
            ? Border.all(
                color: adaptive && v[5] == 0xff272732
                    ? const Color(0xffd4dce7)
                    : Color(v[5]),
              )
            : null,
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
        style: TextStyle(
          fontSize: value.size,
          color: Theme.of(context).colorScheme.onSurface,
        ),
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

  final _pressed = ValueNotifier<Rect?>(null);
  Widget hit(Rect rect, String label, VoidCallback tap) {
    final interactive =
        rect.width <= 540 &&
        rect.height <= 200 &&
        !label.startsWith('Dismiss •');
    if (!interactive) {
      return position(
        rect,
        Semantics(
          button: true,
          label: label,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: tap,
            ),
          ),
        ),
      );
    }
    return position(
      rect,
      Semantics(
        label: label,
        button: true,
        child: Listener(
          onPointerDown: (_) => _pressed.value = rect,
          onPointerCancel: (_) => _pressed.value = null,
          onPointerUp: (_) => _pressed.value = null,
          onPointerMove: (e) {
            if (!(Offset.zero & rect.size).contains(e.localPosition)) {
              _pressed.value = null;
            }
          },
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey((id, label, rect)),
              onTap: tap,
              borderRadius: BorderRadius.circular(
                math.min(15, rect.height / 2),
              ),
              highlightColor: const Color(0x16ffffff),
              splashColor: const Color(0x30ffffff),
              hoverColor: const Color(0x10ffffff),
              focusColor: const Color(0x28a3e635),
            ),
          ),
        ),
      ),
    );
  }

  Widget feedbackLayer(Rect rect, Widget child) {
    if (rect.width > 540 ||
        rect.height > 200 ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return ValueListenableBuilder<Rect?>(
      valueListenable: _pressed,
      child: child,
      builder: (_, press, visual) {
        final active = press != null && inside(press, rect);
        return AnimatedScale(
          scale: active ? (press.width > 220 ? .978 : .95) : 1,
          duration: Duration(milliseconds: active ? 80 : 145),
          curve: active ? Curves.easeOut : Curves.easeOutCubic,
          child: visual,
        );
      },
    );
  }

  bool isInterest(Layer l) =>
      (id == '21:388' || id == '23:569') &&
      (l.action?.first == '18:386' || l.action?.first == '18:388');

  Widget canvas(double w, double h) {
    final widgets = <Widget>[], clicks = <Widget>[];
    final home = id == '21:454';
    final tab = LearnerTabs.pages.indexOf(id);
    final barStart = tab < 0
        ? -1
        : rows.indexWhere((l) => l.name == 'Learner navigation');
    for (int i = 0; i < rows.length; i++) {
      final l = rows[i], n = l.name, r = l.rect;
      if (barStart >= 0 && i >= barStart && r.top >= 748) continue;
      if (w == 390 && n == '100%' && r.top < 42) {
        clicks.add(
          position(
            const Rect.fromLTWH(306, 3, 36, 36),
            const ThemeControl(compact: true),
          ),
        );
        continue;
      }
      // The device draws its own status bar, so skip Figma's iPhone mock-up
      // (clock and Dynamic Island) and keep the band for the top controls.
      if (w == 390 && r.top < 42 && (n == '9:41' || n == 'Sensor')) continue;
      if ((id == '25:1019' || id == '21:454') && n == 'A' && l.size == 0) {
        final profile = id == '25:1019';
        widgets.add(
          position(
            r,
            ValueListenableBuilder(
              valueListenable: _avatar,
              builder: (context, bytes, _) => Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: [
                  ClipOval(
                    child: ColoredBox(
                      color: isLight(context)
                          ? const Color(0xffe3d1fa)
                          : l.paint,
                      child: bytes == null
                          ? initials()
                          : Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => initials(),
                            ),
                    ),
                  ),
                  if (profile)
                    const Positioned(
                      right: -2,
                      bottom: -2,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: lime,
                        child: Icon(Icons.camera_alt, size: 15, color: ink),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        clicks.add(
          hit(
            r,
            profile ? 'Edit profile photo' : 'Profile',
            profile ? editPhoto : () => go('25:1019'),
          ),
        );
        if (i + 1 < rows.length && rows[i + 1].name == 'A') {
          i++;
        }
        continue;
      }
      if (isInterest(l)) {
        widgets.add(
          position(
            r,
            InterestChip(
              key: ValueKey(n),
              label: n,
              selected: l.data[5] != 0,
              onTap: () => followLink(l),
            ),
          ),
        );
        if (i + 1 < rows.length &&
            rows[i + 1].size > 0 &&
            rows[i + 1].name == n) {
          i++;
        }
        continue;
      }
      if (n == 'Backdrop' ||
          (l.rect == Rect.fromLTWH(0, 0, w, h) &&
              l.paint.a > 0 &&
              l.paint.a < .99)) {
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
        final c = feedbackLayer(r, draw(l));
        widgets.add(
          position(
            r,
            l.data[12] == 1 ? c : Opacity(opacity: numAt(l.data[12]), child: c),
          ),
        );
      }
      if (!(id == '23:569' && (n == 'Objective' || n.startsWith('Checked='))) &&
          l.action != null &&
          (l.action!.length < 3 || l.action![2] != 'AFTER_TIMEOUT')) {
        clicks.add(hit(r, n, () => followLink(l)));
      }
      extras(l, widgets, clicks);
      if (n == 'Show') {
        clicks.add(hit(r.inflate(4), n, () => setState(() => show = !show)));
      }
      if (id == '23:691' &&
          n.startsWith('Glyph/') &&
          n != 'Glyph/PhoneOff' &&
          n != 'Glyph/Flag') {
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
            final meaning = {
              '注文 chūmon': 'order',
              'おすすめ osusume': 'recommendation',
              'お会計 okaikei': 'the bill',
            }[n];
            _session.words.add('$n · $meaning');
            message('Saved · $n');
          }),
        );
      }
    }
    if (id == '74:2384') {
      clicks.add(
        position(
          const Rect.fromLTWH(280, 631, 1128, 76),
          Material(
            color: isLight(context) ? Colors.white : const Color(0xff18181f),
            borderRadius: BorderRadius.circular(18),
            child: const Center(child: ThemeControl()),
          ),
        ),
      );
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
          child: Stack(
            children: [
              Positioned.fill(
                key: ValueKey(id),
                bottom: home ? 78 : 0,
                child: home
                    ? SingleChildScrollView(
                        key: const PageStorageKey('home-feed'),
                        child: SizedBox(
                          width: w,
                          height: 1012,
                          child: Stack(children: [...widgets, ...clicks]),
                        ),
                      )
                    : Stack(children: [...widgets, ...clicks]),
              ),
              if (tab >= 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 78,
                  child: LearnerTabs(
                    index: tab,
                    onSelect: (next) {
                      if (next != tab) {
                        setState(() => open(LearnerTabs.pages[next]));
                      }
                    },
                  ),
                ),
            ],
          ),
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
                    if (LearnerTabs.pages.contains(id)) return fit;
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
              if (w != 390)
                const Positioned(
                  right: 44,
                  bottom: 2,
                  width: 36,
                  height: 36,
                  child: ThemeControl(compact: true),
                ),
              if (notice != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 106,
                  child: IgnorePointer(
                    child: Center(
                      child: Material(
                        color: const Color(0xff343440),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          child: Text(
                            notice!,
                            style: const TextStyle(color: Colors.white),
                            semanticsLabel: notice,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 0,
                bottom: w == 390 ? null : 0,
                top: w == 390 ? 0 : null,
                child: Material(
                  color: isLight(context)
                      ? const Color(0xffe5ebf2)
                      : const Color(0xaa202028),
                  borderRadius: BorderRadius.circular(18),
                  child: IconButton(
                    tooltip: 'Pages · Learner / Admin / Components',
                    onPressed: directory,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: Icon(
                      Icons.grid_view_rounded,
                      color: accentText(context),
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
