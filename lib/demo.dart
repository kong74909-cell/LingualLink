import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'widgets/learner_tabs.dart';
part 'theme/app_theme.dart';
part 'widgets/pip_mascot_3d.dart';
part 'models/store.dart';
part 'screens/learner/home.dart';
part 'screens/learner/practice.dart';
part 'screens/learner/library.dart';
part 'screens/admin/shell.dart';
part 'screens/admin/dashboard.dart';
part 'screens/admin/management.dart';

void main() => runApp(const LinguaLink());

class LinguaLink extends StatefulWidget {
  const LinguaLink({super.key});
  @override
  State<LinguaLink> createState() => _LinguaLinkState();
}

class _LinguaLinkState extends State<LinguaLink> {
  final store = Store();
  final navigator = GlobalKey<NavigatorState>();
  void switchMode(bool admin) {
    navigator.currentState?.popUntil((r) => r.isFirst);
    store.go(admin ? PageId.adminLogin : PageId.welcome);
  }

  @override
  void dispose() {
    store.pointer.dispose();
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreScope(
    notifier: store,
    child: MaterialApp(
      navigatorKey: navigator,
      title: 'LinguaLink',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      builder: (ctx, child) {
        final media = MediaQuery.of(ctx);
        final app = LayoutBuilder(
          builder: (_, constraints) {
            void reset(PointerEvent e) => store.gazeDirection = Offset.zero;
            void track(PointerEvent e) {
              double zone(double v, double span) => v < span / 3
                  ? -1
                  : v < 2 * span / 3
                  ? 0
                  : 1;
              store.pointer.value = e.position;
              store.gazeDirection = Offset(
                zone(e.localPosition.dx, constraints.maxWidth),
                zone(e.localPosition.dy, constraints.maxHeight),
              );
            }

            return MouseRegion(
              onExit: reset,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: track,
                onPointerMove: track,
                onPointerHover: track,
                onPointerUp: reset,
                onPointerCancel: reset,
                child: child,
              ),
            );
          },
        );
        if (media.size.width < 640) return app;
        final admin = ctx.data.admin;
        return Material(
          color: const Color(0xff15151c),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final mode in [false, true])
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                backgroundColor: admin == mode ? edge : bg,
                                foregroundColor: admin == mode ? lime : muted,
                              ),
                              onPressed: () => switchMode(mode),
                              icon: Icon(
                                mode
                                    ? Icons.admin_panel_settings_outlined
                                    : Icons.school_outlined,
                                size: 18,
                              ),
                              label: Text(
                                mode ? 'Admin Mobile App' : 'Learner App',
                              ),
                            ),
                        ],
                      ),
                    ),
                    gap,
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xff313139),
                        borderRadius: BorderRadius.circular(51),
                        border: Border.all(color: Colors.white24),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black54,
                            blurRadius: 32,
                            offset: Offset(0, 12),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(43),
                        child: SizedBox(
                          width: 412,
                          height: 892,
                          child: MediaQuery(
                            data: media.copyWith(
                              size: const Size(412, 892),
                              padding: const EdgeInsets.only(
                                top: 24,
                                bottom: 15,
                              ),
                              viewPadding: const EdgeInsets.only(
                                top: 24,
                                bottom: 15,
                              ),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                app,
                                Positioned(
                                  bottom: 6,
                                  left: 144,
                                  right: 144,
                                  child: IgnorePointer(
                                    child: Container(
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: Colors.white54,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      home: const MobileApp(),
    ),
  );
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required super.notifier, required super.child});
}

extension Access on BuildContext {
  Store get data => dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  void toast(String s) => ScaffoldMessenger.of(this)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        margin: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          data.page == PageId.call ? 90 : 12,
        ),
        duration: const Duration(seconds: 2),
        content: Text(s),
      ),
    );
}

class MobileApp extends StatelessWidget {
  const MobileApp({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.data;
    final screen = s.page;
    return PopScope(
      canPop: s.backPage == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) s.back();
      },
      child: KeyedSubtree(
        key: ValueKey(screen),
        child: switch (screen) {
          PageId.welcome => welcome(context),
          PageId.login || PageId.adminLogin => Login(admin: s.admin),
          PageId.setup => setup(context),
          PageId.home => home(context),
          PageId.match => findPartner(context),
          PageId.preferences => preferences(context),
          PageId.search || PageId.found => const Matching(),
          PageId.call => const CallScreen(),
          PageId.mission => missionPage(context),
          PageId.summary => summary(context),
          PageId.learn => learn(context),
          PageId.progress => progress(context),
          PageId.profile => profile(context),
          _ => const AdminShell(),
        },
      ),
    );
  }
}
