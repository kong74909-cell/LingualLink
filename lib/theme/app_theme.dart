part of '../demo.dart';

const bg = Color(0xff09090b),
    surface = Color(0xff121216),
    card = Color(0xff18181f),
    edge = Color(0xff272732),
    lime = Color(0xffa3e635),
    violet = Color(0xffa855f7),
    lavender = Color(0xffce9fff),
    muted = Color(0xffaaaab8);
final appTheme = ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Inter',
  scaffoldBackgroundColor: bg,
  dividerColor: edge,
  colorScheme: const ColorScheme.dark(
    primary: lime,
    onPrimary: bg,
    secondary: violet,
    surface: surface,
    outline: edge,
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: lime,
    contentTextStyle: TextStyle(color: bg, fontWeight: FontWeight.bold),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: card,
    border: border(edge),
    enabledBorder: border(edge),
    focusedBorder: border(violet),
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: const BorderSide(color: edge),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.hovered) ? const Color(0xffbef264) : lime,
      ),
      foregroundColor: const WidgetStatePropertyAll(bg),
      minimumSize: const WidgetStatePropertyAll(Size(80, 48)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
      ),
    ),
  ),
);
OutlineInputBorder border(Color c) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(12),
  borderSide: BorderSide(color: c),
);
Widget label(
  String s, [
  double size = 14,
  Color color = Colors.white,
  FontWeight weight = FontWeight.w600,
]) => Text(
  s,
  style: TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    letterSpacing: size >= 26 ? -size * .04 : 0,
    height: 1.35,
  ),
);
const gap = SizedBox(height: 16, width: 16);
Widget panel(Widget child, {double pad = 16, Color color = surface}) =>
    Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: edge),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
Widget badge(String s, [Color c = lime]) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  decoration: BoxDecoration(
    color: c.withAlpha(27),
    borderRadius: BorderRadius.circular(20),
  ),
  child: label(s, 12, c),
);
Widget stack(List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: children,
);
Widget flow(List<Widget> children, {double min = 290}) => LayoutBuilder(
  builder: (_, box) {
    final n = math.max(
      1,
      math.min(children.length, ((box.maxWidth + 16) / (min + 16)).floor()),
    );
    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        for (final child in children)
          SizedBox(
            width: (box.maxWidth - 16 * (n - 1)) / n - .01,
            child: child,
          ),
      ],
    );
  },
);
Widget action(String title, VoidCallback run, [IconData icon = Icons.add]) =>
    FilledButton.icon(
      onPressed: run,
      icon: Icon(icon, size: 18),
      label: Text(title),
    );

class LinguaLinkLogo extends StatelessWidget {
  const LinguaLinkLogo({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CustomPaint(size: const Size(32, 28), painter: MonogramPainter()),
      const SizedBox(width: 8),
      const Text(
        'LinguaLink',
        style: TextStyle(
          color: lime,
          fontWeight: FontWeight.w700,
          fontSize: 22,
          letterSpacing: -1,
        ),
      ),
    ],
  );
}

class MonogramPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    for (int i = 0; i < 2; i++) {
      c.drawPath(
        Path()
          ..lineTo(9.5, 0)
          ..lineTo(9.5, 19.5)
          ..lineTo(20.5, 19.5)
          ..lineTo(20.5, 28)
          ..lineTo(0, 28)
          ..close(),
        Paint()..color = lime,
      );
      c.translate(32, 28);
      c.rotate(math.pi);
    }
  }

  @override
  bool shouldRepaint(MonogramPainter old) => false;
}

Widget field(
  String title,
  String value,
  ValueChanged<String> change, {
  bool secret = false,
  Widget? suffix,
}) => TextFormField(
  initialValue: value,
  obscureText: secret,
  onChanged: change,
  decoration: InputDecoration(labelText: title, suffixIcon: suffix),
);
Widget choice(
  String name,
  String value,
  List<String> values,
  ValueChanged<String> change,
) => DropdownButtonFormField<String>(
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: name),
  items: [for (final v in values) DropdownMenuItem(value: v, child: Text(v))],
  onChanged: (s) => change(s!),
);
bool validEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);

const small = SizedBox(width: 8, height: 8);
Widget glyph(String name, [double size = 20, Color? tint]) => SvgPicture.asset(
  'assets/icons/$name.svg',
  width: size,
  height: size,
  colorFilter: tint == null ? null : ColorFilter.mode(tint, BlendMode.srcIn),
);
Widget note(String s, [double size = 14]) =>
    label(s, size, muted, FontWeight.w400);
Widget cta(String text, VoidCallback onTap, {bool dark = false}) => SizedBox(
  width: double.infinity,
  child: FilledButton(
    style: dark
        ? FilledButton.styleFrom(
            backgroundColor: card,
            foregroundColor: Colors.white,
            side: const BorderSide(color: edge),
          )
        : null,
    onPressed: onTap,
    child: Text(text, textAlign: TextAlign.center),
  ),
);
Widget tapCard(
  VoidCallback onTap,
  Widget child, {
  Color color = card,
  double pad = 16,
  bool selected = false,
}) => Material(
  color: color,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(22),
    side: BorderSide(color: selected ? lime : edge, width: selected ? 2 : 1),
  ),
  clipBehavior: Clip.antiAlias,
  child: InkWell(
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.all(pad),
      child: SizedBox(width: double.infinity, child: child),
    ),
  ),
);
Widget rowTitle(String title, Widget end) => Row(
  children: [
    Expanded(child: label(title, 17)),
    end,
  ],
);
Widget section(String title, Widget child) =>
    stack([label(title, 13, muted), small, child, gap]);
Widget chips(
  List<String> values,
  Set<String> selected,
  ValueChanged<String> change, {
  Color color = lime,
  bool outline = false,
}) => Wrap(
  spacing: 7,
  runSpacing: 8,
  children: [
    for (final v in values)
      if (outline)
        InterestChip(
          key: ValueKey(v),
          label: v,
          selected: selected.contains(v),
          onTap: () => change(v),
        )
      else
        Material(
          color: selected.contains(v) ? color : edge,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => change(v),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: label(
                v,
                12,
                selected.contains(v) && color == lime ? bg : Colors.white,
              ),
            ),
          ),
        ),
  ],
);
void toggle<T>(Set<T> items, T item) {
  if (!items.add(item)) items.remove(item);
}

Widget stats(List<(String, String, String)> items) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final i in items) ...[
      if (i != items.first) small,
      Expanded(
        child: panel(
          stack([
            glyph(i.$3, 18, lime),
            small,
            label(i.$1, 20),
            FittedBox(child: note(i.$2, 12)),
          ]),
          pad: 13,
        ),
      ),
    ],
  ],
);
Future<void> popup(
  BuildContext context,
  String title,
  Widget Function(BuildContext, StateSetter) content,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: surface,
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
        child: stack([
          rowTitle(
            title,
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close),
            ),
          ),
          gap,
          StatefulBuilder(builder: content),
        ]),
      ),
    ),
  ),
);
Widget mobile(
  BuildContext context,
  List<Widget> body, {
  String? title,
  Widget? pinned,
  bool center = false,
  List<Widget>? actions,
}) {
  final s = context.data;
  final tabs = s.admin ? adminTabs : learnerTabs;
  return Scaffold(
    appBar: title == null
        ? null
        : AppBar(
            backgroundColor: bg,
            surfaceTintColor: bg,
            titleSpacing: 0,
            title: label(title, 18),
            leading: IconButton(
              tooltip: 'Back',
              onPressed: s.back,
              icon: glyph('ArrowLeft200', 18),
            ),
            actions: actions,
          ),
    body: SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (_, box) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, box.maxHeight - 44),
            ),
            child: Column(
              mainAxisAlignment: center
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: body,
            ),
          ),
        ),
      ),
    ),
    bottomNavigationBar: pinned != null
        ? SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 15),
              child: pinned,
            ),
          )
        : tabs.contains(s.page)
        ? bottom(s)
        : null,
  );
}

Widget bottom(Store s) {
  final tabs = s.admin ? adminTabs : learnerTabs;
  final index = tabs.indexOf(s.page);
  return Material(
    color: surface,
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 78,
        child: LearnerTabs(
          index: index,
          admin: s.admin,
          onSelect: (i) {
            if (!s.admin && i == 2) s.vocabulary = false;
            s.go(tabs[i]);
          },
        ),
      ),
    ),
  );
}
