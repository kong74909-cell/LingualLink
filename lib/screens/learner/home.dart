part of '../../demo.dart';

Widget welcome(BuildContext context) {
  final s = context.data;
  return mobile(context, [
    const LinguaLinkLogo(),
    small,
    const PipMascot3D(),
    small,
    label(
      'Speak a new language with real people.',
      28,
      Colors.white,
      FontWeight.w700,
    ),
    small,
    note(
      'Match with fluent speakers or fellow learners, talk face to face and learn with guided missions.',
      15,
    ),
    const SizedBox(height: 16),
    cta('Create account', () {
      s.setupFrom = s.page;
      s.go(PageId.setup);
    }),
    small,
    cta('I already have an account', () => s.go(PageId.login), dark: true),
    TextButton(
      onPressed: () => s.go(PageId.adminLogin),
      child: label('Admin Mode', 13, muted),
    ),
  ], center: true);
}

class Login extends StatefulWidget {
  final bool admin;
  const Login({super.key, required this.admin});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  late final mail = TextEditingController(
    text: widget.admin ? '' : 'aina@university.edu',
  );
  late final pass = TextEditingController(
    text: widget.admin ? '' : 'lingualink',
  );
  bool hide = true;
  String error = '';
  @override
  void dispose() {
    mail.dispose();
    pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.data;
    void login() {
      final address = mail.text.trim().toLowerCase();
      if (widget.admin) {
        if (address != 'admin@lingualink.test' || pass.text != 'Pip12345') {
          setState(() => error = 'Use the demo credentials below.');
          return;
        }
        s.go(PageId.overview);
        return;
      }
      if (!validEmail(address) || pass.text.length < 6) {
        setState(
          () =>
              error = 'Use a valid email and at least six password characters.',
        );
        return;
      }
      final member = s.members
          .where((m) => m.email.toLowerCase() == address)
          .firstOrNull;
      if (member?.suspended == true) {
        setState(() => error = 'This account is suspended.');
        return;
      }
      if (s.email != address) {
        s.name = member?.name.split(' ').first ?? address.split('@').first;
        s.language = member?.language ?? s.language;
      }
      s.email = address;
      s.go(PageId.home);
    }

    final form = stack([
      label(widget.admin ? 'Admin sign in' : 'Welcome back 👋', 26),
      gap,
      note(
        widget.admin
            ? 'Manage members, missions and reports.'
            : 'Log in to continue your practice streak.',
      ),
      const SizedBox(height: 26),
      TextField(
        controller: mail,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'Email'),
      ),
      gap,
      TextField(
        controller: pass,
        obscureText: hide,
        onSubmitted: (_) => login(),
        decoration: InputDecoration(
          labelText: 'Password',
          suffixIcon: IconButton(
            tooltip: hide ? 'Show password' : 'Hide password',
            onPressed: () => setState(() => hide = !hide),
            icon: Icon(
              hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            ),
          ),
        ),
      ),
      if (error.isNotEmpty) ...[small, label(error, 13, Colors.redAccent)],
      gap,
      cta(widget.admin ? 'Sign In' : 'Log in', login),
      if (widget.admin)
        Center(
          child: TextButton(
            onPressed: () {
              mail.text = 'admin@lingualink.test';
              pass.text = 'Pip12345';
              setState(() => error = '');
            },
            child: const Text('Fill demo credentials'),
          ),
        )
      else
        Center(
          child: TextButton(
            onPressed: () {
              s.setupFrom = s.page;
              s.go(PageId.setup);
            },
            child: const Text('New here? Register · 18+ only'),
          ),
        ),
    ]);
    return mobile(
      context,
      [
        if (widget.admin) ...[
          const LinguaLinkLogo(),
          const SizedBox(height: 36),
          panel(form, pad: 22),
        ] else
          form,
        gap,
        TextButton(
          onPressed: () =>
              s.go(widget.admin ? PageId.login : PageId.adminLogin),
          child: note(
            widget.admin ? 'Switch to Learner App' : 'Switch to Admin App',
          ),
        ),
      ],
      title: '',
      center: widget.admin,
    );
  }
}

Widget setup(BuildContext context) {
  final s = context.data;
  return mobile(
    context,
    [
      const LinearProgressIndicator(
        value: .67,
        borderRadius: BorderRadius.all(Radius.circular(6)),
        minHeight: 6,
      ),
      gap,
      label('Build your language profile', 26),
      gap,
      panel(
        stack([
          note('I speak fluently'),
          small,
          chips(['English', 'Malay'], s.fluent, (v) {
            if (s.fluent.length > 1 || !s.fluent.contains(v)) {
              toggle(s.fluent, v);
            }
            s.update();
          }),
        ]),
        color: card,
      ),
      gap,
      section(
        'I want to learn',
        chips(languages, {s.language}, (v) {
          s.language = v;
          s.update();
        }),
      ),
      section(
        'My ${s.language} level',
        chips(levels, {s.level}, (v) {
          s.level = v;
          s.update();
        }, color: violet),
      ),
      section(
        'Interests',
        chips(
          ['Travel', 'Anime', 'Food', 'Music', 'Tech', 'Sports'],
          s.interests,
          (v) {
            toggle(s.interests, v);
            s.update();
          },
          outline: true,
        ),
      ),
    ],
    title: '',
    pinned: cta('Finish setup', () {
      final user = s.members.where((m) => m.email == s.email).firstOrNull;
      user?.language = s.language;
      s.go(s.setupFrom == PageId.profile ? PageId.profile : PageId.home);
    }),
  );
}

Widget missionTile(Store s, Mission m) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: tapCard(
    () => s.openMission(m),
    Row(
      children: [
        CircleAvatar(
          backgroundColor: violet,
          radius: 22,
          child: glyph('Target1507', 20, Colors.white),
        ),
        gap,
        Expanded(
          child: stack([
            label(m.title),
            note('${m.level} · ${m.minutes} min', 12),
          ]),
        ),
        if (s.completed.contains(m))
          const Icon(Icons.check_circle, color: lime),
      ],
    ),
    pad: 13,
  ),
);
Widget home(BuildContext context) {
  final s = context.data;
  return mobile(context, [
    Row(
      children: [
        Expanded(
          child: stack([
            note('おはよう, ${s.name}'),
            label('Ready to talk today?', 23),
          ]),
        ),
        IconButton(
          onPressed: () => s.go(PageId.profile),
          icon: CircleAvatar(
            backgroundColor: violet,
            child: label(s.name[0].toUpperCase(), 18),
          ),
        ),
      ],
    ),
    const PipMascot3D(compact: true),
    small,
    Container(
      padding: const EdgeInsets.all(21),
      decoration: BoxDecoration(
        color: lime,
        borderRadius: BorderRadius.circular(28),
      ),
      child: stack([
        label('Learning ${s.language} · ${s.level}', 13, bg, FontWeight.w400),
        small,
        label('Find a speaking partner now', 22, bg, FontWeight.bold),
        small,
        label('24 ${s.language} speakers online', 13, bg, FontWeight.w400),
        gap,
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: Colors.white,
            minimumSize: const Size(140, 42),
          ),
          onPressed: () => startMatch(context),
          icon: glyph('Zap507', 17, Colors.white),
          label: const Text('Quick Match'),
        ),
      ]),
    ),
    gap,
    stats([
      ('${s.minutes}m', 'Speaking', 'Clock507'),
      ('${18 + s.completed.length}', 'Missions', 'Target507'),
      ('6d', 'Streak', 'Flame507'),
    ]),
    small,
    rowTitle(
      'Recommended missions',
      TextButton(
        onPressed: () {
          s.vocabulary = false;
          s.go(PageId.learn);
        },
        child: const Text('See all'),
      ),
    ),
    for (final m in s.live.take(2)) missionTile(s, m),
    gap,
    label('Recent partners', 17),
    small,
    ...connections(context),
  ]);
}

