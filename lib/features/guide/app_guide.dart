import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';

/// The tour of the tabs for a member's first time in the app. The state is the
/// tab it is at, or null while it is closed.
class AppGuide extends Cubit<int?> {
  AppGuide(this._prefs) : super(null);
  final SharedPreferences _prefs;

  static String key(String member) => 'lingualink.guide.$member';

  /// Starts by itself once for every member on this phone.
  void begin(String member) {
    if (state == null && _prefs.getBool(key(member)) != true) emit(0);
  }

  void show(int tab) => emit(tab);
  void replay() => emit(0);

  Future<void> finish(String member) async {
    emit(null);
    await _prefs.setBool(key(member), true);
  }
}

/// Lies over the tabs. It explains the tab behind it and lets only one thing
/// through: a tap on the next tab, so that members find their own way.
class GuideOverlay extends StatelessWidget {
  const GuideOverlay({
    super.key,
    required this.tab,
    required this.tabs,
    required this.onTab,
    required this.onClose,
  });

  final int tab;
  final List<TabSpec> tabs;

  /// The next tab was tapped.
  final ValueChanged<int> onTab;
  final VoidCallback onClose;

  /// What to say about each tab, in the order of the bar.
  static List<(String, String)> get _texts => [
    (
      tr('Welcome to LinguaLink!'),
      tr('This is Home. It shows what to practise next.'),
    ),
    (
      tr('Meet a partner'),
      tr('Quick Match finds someone to talk to. You both accept first.'),
    ),
    (
      tr('Follow the path'),
      tr('Each lesson opens the next one. Missions are further down.'),
    ),
    (
      tr('Watch yourself improve'),
      tr('Your streak, XP and past calls are here.'),
    ),
    (
      tr('Make it yours'),
      tr('Change your languages, photo and settings here.'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (title, body) = _texts[tab];
    final last = tab == tabs.length - 1;
    return LayoutBuilder(
      builder: (context, box) {
        final bottom = MediaQuery.viewPaddingOf(context).bottom;
        final bar = math.min(box.maxWidth, LinguaTabBar.maxWidth);
        final width = bar / tabs.length;
        final target = Rect.fromLTWH(
          (box.maxWidth - bar) / 2 + width * (tab + 1),
          box.maxHeight - bottom - LinguaTabBar.height,
          width,
          LinguaTabBar.height,
        );
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: CustomPaint(painter: _Shade(last ? null : target)),
              ),
            ),
            if (!last)
              Positioned.fromRect(
                rect: target,
                child: Semantics(
                  button: true,
                  label: tr(tabs[tab + 1].label),
                  child: GestureDetector(
                    key: const ValueKey('guide-next'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTab(tab + 1),
                    child: const _Pulse(),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: bottom + LinguaTabBar.height + 14,
              child: SafeArea(
                bottom: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: PageBody(
                    child: Material(
                      key: const ValueKey('guide-card'),
                      color: scheme.surfaceContainer,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                        side: BorderSide(color: scheme.tertiary, width: 1.5),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 10, 10, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                for (var i = 0; i < tabs.length; i++)
                                  Container(
                                    width: i == tab ? 18 : 7,
                                    height: 7,
                                    margin: const EdgeInsets.only(right: 5),
                                    decoration: BoxDecoration(
                                      color: i <= tab
                                          ? scheme.tertiary
                                          : scheme.outline,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                const Spacer(),
                                if (last)
                                  const SizedBox(height: 48)
                                else
                                  TextButton(
                                    onPressed: onClose,
                                    child: Text(tr('Skip')),
                                  ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Semantics(
                                liveRegion: true,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      body,
                                      style: TextStyle(
                                        height: 1.4,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    if (last)
                                      PrimaryButton(
                                        label: tr('Start practising'),
                                        onPressed: onClose,
                                      )
                                    else
                                      Text(
                                        tr('Now tap {tab} below.', {
                                          'tab': tr(tabs[tab + 1].label),
                                        }),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: scheme.tertiary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Darkens everything but the tab to tap. The page stays readable.
class _Shade extends CustomPainter {
  const _Shade(this.hole);
  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (hole case final hole?) {
      shade.addRRect(
        RRect.fromRectAndRadius(hole.deflate(4), const Radius.circular(18)),
      );
    }
    canvas.drawPath(shade, Paint()..color = const Color(0x8c000000));
  }

  @override
  bool shouldRepaint(_Shade old) => old.hole != hole;
}

/// A ring around the tab to tap. It beats a few times, then rests.
class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.value = 0;
    } else if (!_beat.isAnimating && _beat.value == 0) {
      unawaited(
        _beat.repeat(reverse: true, count: 8).orCancel.catchError((_) {}),
      );
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _beat,
    builder: (context, _) => Container(
      margin: EdgeInsets.all(4 + 3 * _beat.value),
      decoration: BoxDecoration(
        border: Border.all(color: Palette.lime, width: 2.5),
        borderRadius: BorderRadius.circular(18),
      ),
    ),
  );
}
