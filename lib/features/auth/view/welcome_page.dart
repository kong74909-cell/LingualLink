import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';

/// Figma "01 Welcome": logo, greeting circle, Pip saying hello in a few
/// languages, and the two ways in.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});
  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  static const phrases = [
    ('Annyeong! (안녕)', 'Hello in Korean!'),
    ('Konnichiwa!', 'Hello in Japanese!'),
    ('¡Hola!', 'Hello in Spanish!'),
    ('Bonjour !', 'Hello in French!'),
    ('Nǐ hǎo! (你好)', 'Hello in Mandarin!'),
    ('Apa khabar?', 'Hello in Malay!'),
  ];
  static const gazes = [
    Offset.zero,
    Offset(-1, -.4),
    Offset(1, -.2),
    Offset(.2, .8),
  ];

  late final Timer _timer;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 2600), (_) => _next());
  }

  void _next() => setState(() => _tick++);

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (phrase, meaning) = phrases[_tick % phrases.length];

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: PageBody(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: LinguaLogo(),
                      ),
                      const Spacer(),
                      const SizedBox(height: 12),
                      const Center(child: _GreetingCircle()),
                      const SizedBox(height: 6),
                      PipWithBubble(
                        gaze: gazes[_tick % gazes.length],
                        bubble: SpeechBubble(
                          key: ValueKey(phrase),
                          title: phrase,
                          subtitle: meaning,
                          onTap: _next,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Speak a new language with real people.',
                        style: TextStyle(
                          fontSize: 28,
                          height: 1.2,
                          letterSpacing: -1.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Match with fluent speakers or fellow learners, talk '
                        'face to face, and keep the words you learn.',
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: 22),
                      PrimaryButton(
                        label: 'Create account',
                        onPressed: () => context.push(Routes.register),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () => context.push(Routes.login),
                        child: const Text('I already have an account'),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'For adults 18+. Calls are between you and your partner.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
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
    );
  }
}

/// The round card with "hello" in a few languages.
class _GreetingCircle extends StatelessWidget {
  const _GreetingCircle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: 168,
        height: 168,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.surfaceContainer,
          border: Border.all(color: scheme.outline),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'こんにちは',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Hola · 안녕 · Bonjour',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Text(
              'Hello',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w700,
                letterSpacing: -.8,
                color: scheme.tertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
