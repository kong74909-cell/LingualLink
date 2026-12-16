part of '../../demo.dart';

void startMatch(BuildContext context) {
  final s = context.data;
  if (!s.settings['Auto-Matching']!) {
    context.toast('Matching is paused by the admin.');
    return;
  }
  final available = friends.where((p) => !s.blocked.contains(p));
  if (available.isEmpty) {
    context.toast('No available partners. Check blocked users.');
    return;
  }
  if (s.live.isEmpty) {
    context.toast('No published missions available.');
    return;
  }
  s.partner = available.first;
  if (!s.live.contains(s.current)) s.current = s.live.first;
  s.matchFrom = s.page;
  s.go(PageId.search);
}

Widget findPartner(BuildContext context) {
  final s = context.data;
  return mobile(context, [
    label('Find a partner', 26),
    gap,
    note(
      'Practise with fluent speakers or fellow learners. Both of you accept before any call starts.',
      16,
    ),
    gap,
    for (final quick in [true, false]) ...[
      tapCard(
        () => quick ? startMatch(context) : s.go(PageId.preferences),
        stack([
          CircleAvatar(
            backgroundColor: quick ? lime : violet,
            radius: 25,
            child: glyph(
              quick ? 'Zap1507' : 'SlidersHorizontal743',
              23,
              quick ? bg : Colors.white,
            ),
          ),
          gap,
          label(quick ? 'Quick Match' : 'Preference Match', 19),
          small,
          note(
            quick
                ? 'Instantly find someone available for ${s.language}.'
                : 'Choose level, interests and exchange type.',
          ),
        ]),
        pad: 21,
      ),
      gap,
    ],
    panel(
      Row(
        children: [
          glyph('Shield743', 18, lime),
          small,
          Expanded(
            child: note(
              'You can report, block or leave any call instantly.',
              13,
            ),
          ),
        ],
      ),
    ),
  ]);
}

Widget preferences(BuildContext context) {
  final s = context.data;
  return mobile(
    context,
    [
      note('Exchange type'),
      small,
      for (int i = 0; i < 3; i++) ...[
        tapCard(
          () {
            s.exchange = exchanges[i];
            s.update();
          },
          Row(
            children: [
              if (s.exchange == exchanges[i])
                CircleAvatar(
                  backgroundColor: lime,
                  radius: 11,
                  child: glyph('Check914', 13, bg),
                )
              else
                const Icon(Icons.radio_button_unchecked, color: muted),
              small,
              Expanded(
                child: stack([
                  label(exchanges[i]),
                  note(
                    [
                      'Practise ${s.language} with a fluent speaker',
                      '5 min English ↔ 5 min ${s.language}',
                      'Practise with another ${s.language} learner',
                    ][i],
                    12,
                  ),
                ]),
              ),
            ],
          ),
          selected: s.exchange == exchanges[i],
        ),
        small,
      ],
      gap,
      section(
        'Target language',
        chips({'Japanese', 'Korean', s.language}.toList(), {s.language}, (v) {
          s.language = v;
          s.update();
        }),
      ),
      section(
        'Partner level',
        chips(['Any', 'Fluent', 'Intermediate'], {s.partnerLevel}, (v) {
          s.partnerLevel = v;
          s.update();
        }, color: violet),
      ),
      section(
        'Topics',
        chips(['Food', 'Travel', 'Anime', 'Daily life'], s.topics, (v) {
          toggle(s.topics, v);
          s.update();
        }, outline: true),
      ),
    ],
    title: 'Matching preferences',
    pinned: cta('Start matching', () => startMatch(context)),
  );
}

String clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

class Matching extends StatefulWidget {
  const Matching({super.key});
  @override
  State<Matching> createState() => _Matching();
}

class _Matching extends State<Matching> with SingleTickerProviderStateMixin {
  late final AnimationController pulse;
  Timer? timer;
  int left = 24;
  @override
  void initState() {
    super.initState();
    pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = context.data;
      final screen = s.page;
      if (screen == PageId.search) {
        pulse.repeat(reverse: true);
        timer = Timer(const Duration(milliseconds: 2500), () {
          if (mounted && s.page == screen) s.go(PageId.found);
        });
      } else {
        timer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted || s.page != screen) {
            t.cancel();
            return;
          }
          if (left <= 1) {
            s.back();
          } else {
            setState(() => left--);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.data;
    if (s.page == PageId.search) {
      return mobile(context, [
        SizedBox(
          height: 230,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final radius in [106.0, 80.0])
                ScaleTransition(
                  scale: Tween(begin: .72, end: 1.0).animate(
                    CurvedAnimation(parent: pulse, curve: Curves.easeInOut),
                  ),
                  child: CircleAvatar(
                    radius: radius,
                    backgroundColor: lime.withAlpha(radius == 80 ? 42 : 12),
                  ),
                ),
              CircleAvatar(
                radius: 40,
                backgroundColor: lime,
                child: glyph('Languages2630', 32, bg),
              ),
            ],
          ),
        ),
        Center(child: label('Looking for a partner...', 21)),
        small,
        Text(
          [s.language, s.exchange, s.partnerLevel, ...s.topics].join(' · '),
          style: const TextStyle(color: muted),
          textAlign: TextAlign.center,
        ),
        gap,
        Center(child: note('Average wait ~ 20 seconds', 13)),
        gap,
        Center(
          child: OutlinedButton(onPressed: s.back, child: const Text('Cancel')),
        ),
      ], center: true);
    }
    return mobile(context, [
      Center(child: badge('MATCH FOUND')),
      gap,
      panel(
        Column(
          children: [
            CircleAvatar(
              radius: 42,
              backgroundColor: violet,
              child: label('🇯🇵', 28),
            ),
            gap,
            label(s.partner, 25),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                note('Japan · '),
                glyph('Star1128', 14, muted),
                note(' 4.9 · 37 sessions'),
              ],
            ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: panel(
                    stack([
                      note('Speaks', 12),
                      label('${s.language} (native)', 13),
                    ]),
                    pad: 10,
                  ),
                ),
                small,
                Expanded(
                  child: panel(
                    stack([
                      note('Learning', 12),
                      label('English · Intermediate', 13),
                    ]),
                    pad: 10,
                  ),
                ),
              ],
            ),
            gap,
            Wrap(
              spacing: 6,
              children: [
                for (final v in ['Food', 'Travel', 'Music']) badge(v, lavender),
              ],
            ),
            gap,
            panel(
              Row(
                children: [
                  glyph('Icon1128', 16, lavender),
                  small,
                  Expanded(
                    child: label(
                      '${s.exchange} · 10 min${s.exchange == exchanges[1] ? ' · switch at 5 min' : ''}',
                      12,
                    ),
                  ),
                ],
              ),
              pad: 12,
              color: violet.withAlpha(32),
            ),
          ],
        ),
        color: card,
        pad: 20,
      ),
      gap,
      Center(
        child: note(
          'The call starts when you both accept · ${clock(left)} left',
          12,
        ),
      ),
      gap,
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: s.back,
              icon: const Icon(Icons.close),
              label: const Text('Decline'),
            ),
          ),
          gap,
          Expanded(
            child: FilledButton.icon(
              onPressed: s.startCall,
              icon: glyph('Check1128', 18, bg),
              label: const Text('Accept'),
            ),
          ),
        ],
      ),
    ], center: true);
  }
}

void reportPartner(BuildContext context) {
  final s = context.data;
  String reason = 'Harassment';
  popup(
    context,
    'Report ${s.partner}',
    (ctx, set) => stack([
      choice('Reason', reason, [
        'Harassment',
        'Spam',
        'Inappropriate content',
        'Other',
      ], (v) => set(() => reason = v)),
      gap,
      cta('Submit report', () {
        s.reports.insert(
          0,
          Report(
            'Call with ${s.partner}',
            '${s.name} reported $reason during a practice call.',
            'High',
          ),
        );
        s.update('New call report');
        Navigator.pop(ctx);
        context.toast('Report submitted');
      }),
    ]),
  );
}

void blockPartner(BuildContext context) {
  final s = context.data;
  s.blocked.add(s.partner);
  s.invites.remove(s.partner);
  if (s.inCall) {
    s.endCall();
  } else {
    s.update();
  }
  context.toast('${s.partner} blocked');
}

void safety(BuildContext context) {
  final s = context.data;
  popup(
    context,
    'Safety tools',
    (ctx, _) => stack([
      ListTile(
        leading: glyph('Flag1659'),
        title: const Text('Report'),
        onTap: () {
          Navigator.pop(ctx);
          reportPartner(context);
        },
      ),
      ListTile(
        leading: glyph('Ban1659'),
        title: Text('Block ${s.partner} and end call'),
        onTap: () {
          Navigator.pop(ctx);
          blockPartner(context);
        },
      ),
    ]),
  );
}

void chat(BuildContext context) {
  final s = context.data;
  String message = '';
  popup(
    context,
    'Captions & chat',
    (ctx, set) => stack([
      SwitchListTile(
        title: const Text('Live captions'),
        value: s.captions,
        onChanged: (v) {
          s.captions = v;
          s.update();
          set(() {});
        },
      ),
      for (final m in s.messages) ...[label(m), small],
      gap,
      KeyedSubtree(
        key: ValueKey(s.messages.length),
        child: field('Message', message, (v) => message = v.trim()),
      ),
      gap,
      cta('Send', () {
        if (message.isEmpty) return;
        set(() {
          s.messages.add('You · $message');
          message = '';
        });
      }),
    ]),
  );
}

class CallScreen extends StatefulWidget {
  const CallScreen({super.key});
  @override
  State<CallScreen> createState() => _CallState();
}

class _CallState extends State<CallScreen> {
  bool open = true;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.data, m = s.current;
    Widget control(
      String name,
      Widget icon,
      VoidCallback run, {
      Color color = edge,
    }) => IconButton.filled(
      tooltip: name,
      style: IconButton.styleFrom(
        backgroundColor: color,
        minimumSize: const Size(46, 46),
      ),
      onPressed: run,
      icon: icon,
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, box) => Column(
            children: [
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xff7648b7), Color(0xff28274b)],
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(child: Center(child: label('🇯🇵', 62))),
                      Positioned(
                        left: 12,
                        top: 10,
                        right: 12,
                        child: Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: bg.withAlpha(190),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: label(
                                  '${s.partner} · ${clock(283 + s.watch.elapsed.inSeconds)}',
                                  13,
                                ),
                              ),
                            ),
                            small,
                            FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(90, 35),
                              ),
                              onPressed: () =>
                                  setState(() => s.english = !s.english),
                              child: Text(
                                'Now: ${s.english ? 'English' : s.language}',
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 14,
                        bottom: 14,
                        child: SizedBox(
                          width: 78,
                          height: math.min(108, box.maxHeight * .16),
                          child: panel(
                            Center(
                              child: s.camera
                                  ? label('You')
                                  : const Icon(Icons.videocam_off),
                            ),
                            color: card,
                            pad: 6,
                          ),
                        ),
                      ),
                      if (s.captions)
                        Positioned(
                          bottom: 16,
                          left: 12,
                          right: 100,
                          child: panel(label(m.questions.first, 12), pad: 8),
                        ),
                    ],
                  ),
                ),
              ),
              Material(
                color: card,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: Column(
                  children: [
                    InkWell(
                      onTap: () => setState(() => open = !open),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 6, 0),
                        child: Row(
                          children: [
                            Icon(
                              open
                                  ? Icons.keyboard_arrow_down
                                  : Icons.keyboard_arrow_up,
                              color: muted,
                            ),
                            Expanded(
                              child: Text(
                                m.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            TextButton(
                              onPressed: () => s.openMission(m),
                              child: const Text('Open'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (open)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .34,
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: stack([
                            for (final q in m.questions) ...[
                              panel(
                                label(
                                  '“$q”',
                                  12,
                                  Colors.white,
                                  FontWeight.w400,
                                ),
                                pad: 9,
                              ),
                              small,
                            ],
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final w in m.words)
                                  ActionChip(
                                    avatar: s.saved.contains(w)
                                        ? const Icon(
                                            Icons.bookmark,
                                            size: 14,
                                            color: Colors.white,
                                          )
                                        : null,
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: violet,
                                    side: BorderSide.none,
                                    label: Text(
                                      '${w.$1} ${w.$2} · ${w.$3}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () => saveWord(context, w),
                                  ),
                              ],
                            ),
                          ]),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          control(
                            s.mutedMic ? 'Unmute' : 'Mute',
                            s.mutedMic
                                ? const Icon(Icons.mic_off)
                                : glyph('Mic1287'),
                            () {
                              s.mutedMic = !s.mutedMic;
                              s.update();
                            },
                          ),
                          control(
                            'Camera',
                            s.camera
                                ? glyph('Video1287')
                                : const Icon(Icons.videocam_off),
                            () {
                              s.camera = !s.camera;
                              s.update();
                            },
                          ),
                          control(
                            'End call',
                            glyph('PhoneOff1287', 25),
                            s.endCall,
                            color: const Color(0xffeb2436),
                          ),
                          control(
                            'Captions & chat',
                            glyph('MessageSquare1287'),
                            () => chat(context),
                          ),
                          control(
                            'Safety',
                            glyph('Target1287', 20, bg),
                            () => safety(context),
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

