part of '../../demo.dart';

void saveWord(BuildContext context, Word w) {
  final s = context.data;
  s.saved.add(w);
  if (s.inCall) s.sessionWords.add(w);
  s.update();
  context.toast('${w.$1} saved to My vocabulary');
}

Widget missionPage(BuildContext context) {
  final s = context.data, m = s.current;
  return mobile(
    context,
    [
      Align(alignment: Alignment.centerLeft, child: badge(m.level, lavender)),
      small,
      label(m.title, 25),
      note('≈ ${m.minutes} minutes'),
      gap,
      if (!m.deck) ...[
        section(
          'OBJECTIVES',
          stack([
            for (int i = 0; i < m.goals.length; i++)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                checkboxShape: const CircleBorder(),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(m.goals[i]),
                value: m.checked.contains(i),
                onChanged: (_) {
                  m.goalsEdited = true;
                  toggle(m.checked, i);
                  s.update();
                },
              ),
          ]),
        ),
        section(
          'SUGGESTED QUESTIONS',
          stack([
            for (final q in m.questions) ...[
              panel(
                label(q, 14, Colors.white, FontWeight.w400),
                color: card,
                pad: 12,
              ),
              small,
            ],
          ]),
        ),
      ],
      note('USEFUL VOCABULARY', 13),
      small,
      for (final w in m.words)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${w.$1}  ${w.$2}'),
          subtitle: Text(w.$3),
          trailing: s.saved.contains(w)
              ? const Icon(Icons.bookmark, color: lime)
              : glyph('Bookmark1463', 18, lime),
          onTap: () => saveWord(context, w),
        ),
    ],
    title: m.deck ? 'Vocabulary deck' : 'Conversation mission',
    pinned: m.deck
        ? null
        : cta(
            s.inCall ? 'Return to call' : 'Practise with a partner',
            () => s.inCall ? s.back() : startMatch(context),
          ),
  );
}

Widget summary(BuildContext context) {
  final s = context.data, m = s.current;
  return mobile(context, [
    label('Great session! 🎉', 26),
    small,
    note('You practised with ${s.partner} 🇯🇵'),
    gap,
    stats([
      ('10:12', 'Duration', 'Clock507'),
      ('${m.checked.length}/${m.goals.length}', 'Objectives', 'Target507'),
      ('${s.sessionWords.length}', 'Words saved', 'Bookmark1463'),
    ]),
    gap,
    panel(
      stack([
        label('Split: 🇯🇵 5:04 · 🇬🇧 5:08'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          checkboxShape: const CircleBorder(),
          value: s.completed.contains(m),
          onChanged: (_) {
            toggle(s.completed, m);
            s.update();
          },
          title: Text('Mark “${m.title.split(" at ").first}” complete'),
        ),
      ]),
      color: card,
    ),
    gap,
    panel(
      stack([
        label('Rate your partner'),
        small,
        Row(
          children: [
            for (int i = 1; i <= 5; i++)
              Flexible(
                child: IconButton(
                  tooltip: '$i stars',
                  onPressed: () {
                    s.rating = i;
                    s.update();
                  },
                  icon: glyph('Star1659', 27, i <= s.rating ? violet : muted),
                ),
              ),
          ],
        ),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: () => reportPartner(context),
              icon: glyph('Flag1659', 15),
              label: note('Report'),
            ),
            TextButton.icon(
              onPressed: () {
                if (s.blocked.contains(s.partner)) {
                  s.blocked.remove(s.partner);
                  s.update();
                } else {
                  blockPartner(context);
                }
              },
              icon: glyph('Ban1659', 15),
              label: note(s.blocked.contains(s.partner) ? 'Unblock' : 'Block'),
            ),
          ],
        ),
      ]),
      color: card,
    ),
    gap,
    Row(
      children: [
        if (!s.blocked.contains(s.partner)) ...[
          Expanded(
            child: OutlinedButton.icon(
              icon: glyph('RefreshCw1659', 15),
              label: const Text('Reconnect later'),
              onPressed: () {
                s.invites.add(s.partner);
                s.go(PageId.profile);
              },
            ),
          ),
          gap,
        ],
        Expanded(child: cta('Done', () => s.go(PageId.home))),
      ],
    ),
  ]);
}

Widget learn(BuildContext context) {
  final s = context.data;
  return mobile(context, [
    label('Learn', 26),
    gap,
    Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: edge,
        borderRadius: BorderRadius.circular(25),
      ),
      child: Row(
        children: [
          for (final v in [false, true])
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: s.vocabulary == v ? surface : null,
                  foregroundColor: s.vocabulary == v ? Colors.white : muted,
                ),
                onPressed: () {
                  s.vocabulary = v;
                  s.update();
                },
                child: Text(v ? 'My vocabulary' : 'Missions'),
              ),
            ),
        ],
      ),
    ),
    gap,
    if (!s.vocabulary) ...[
      for (final m in s.live) missionTile(s, m),
      gap,
      label('Vocabulary decks', 18),
      gap,
      for (final m in s.missions.where((m) => m.deck && m.published))
        missionTile(s, m),
    ] else ...[
      note('${s.saved.length} words saved · Tap a card to reveal', 13),
      gap,
      for (final w in s.saved) ...[
        tapCard(
          () {
            toggle(s.revealed, w);
            s.update();
          },
          Row(
            children: [
              Expanded(
                child: stack([
                  label(w.$1, 21),
                  small,
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      s.revealed.contains(w)
                          ? '${w.$2} · ${w.$3}'
                          : w.$1 == '駅'
                          ? 'Yui · Directions'
                          : w.$1 == '週末'
                          ? 'Kenji · Hobbies'
                          : 'Haruto · Practice',
                      key: ValueKey(s.revealed.contains(w)),
                      style: const TextStyle(color: muted),
                    ),
                  ),
                ]),
              ),
              badge(s.revealed.contains(w) ? 'Hide' : 'Reveal', lavender),
            ],
          ),
        ),
        small,
      ],
    ],
  ]);
}

Widget progress(BuildContext context) {
  final s = context.data;
  const mins = [25, 40, 20, 35, 45, 50, 10];
  return mobile(context, [
    label('Your progress', 26),
    gap,
    stats([
      ('${s.minutes}m', 'Total speaking', 'Clock507'),
      ('${18 + s.completed.length}', 'Missions done', 'Target507'),
    ]),
    gap,
    panel(
      stack([
        label('This week · ${225 + s.minutes - 342} min', 16),
        gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (int i = 0; i < 7; i++)
              Expanded(
                child: Tooltip(
                  message: '${mins[i] + (i == 6 ? s.minutes - 342 : 0)} min',
                  child: Column(
                    children: [
                      Container(
                        width: 17,
                        height: math.min(
                          110,
                          (mins[i] + (i == 6 ? s.minutes - 342 : 0)) * 1.8,
                        ),
                        decoration: BoxDecoration(
                          color: i == 6 ? lime : violet,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      small,
                      note('MTWTFSS'[i], 12),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ]),
      color: card,
    ),
    gap,
    panel(
      stack([
        label('${s.language} level', 16),
        gap,
        const LinearProgressIndicator(
          value: .62,
          color: violet,
          minHeight: 8,
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
        small,
        note(
          '${s.level} → 62% to ${[...levels, "Fluent"][levels.indexOf(s.level) + 1]}',
          13,
        ),
      ]),
      color: card,
    ),
    gap,
    label('History', 17),
    small,
    for (final entry in s.history) ...[
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Text('🇯🇵'),
        title: Text(entry.split(' · ').first),
        trailing: note(entry.split(' · ').skip(1).join(' · '), 13),
      ),
      const Divider(height: 1, color: edge),
    ],
  ]);
}

List<Widget> connections(BuildContext context) {
  final s = context.data;
  return [
    for (final p in friends)
      if (!s.blocked.contains(p)) ...[
        panel(
          Row(
            children: [
              label('🇯🇵', 19),
              small,
              Expanded(
                child: stack([
                  label(p),
                  note(
                    [
                      'Mutual exchange · Today',
                      'One-way practice · 2 days ago',
                      'Fellow learner · Last week',
                    ][friends.indexOf(p)],
                    11,
                  ),
                ]),
              ),
              TextButton.icon(
                icon: glyph('RefreshCw2266', 13),
                onPressed: () {
                  toggle(s.invites, p);
                  s.update();
                  context.toast(
                    s.invites.contains(p)
                        ? 'Invitation sent to $p'
                        : 'Invitation cancelled',
                  );
                },
                label: Text(s.invites.contains(p) ? 'Invited' : 'Invite'),
              ),
            ],
          ),
          color: card,
          pad: 12,
        ),
        small,
      ],
  ];
}

Widget profile(BuildContext context) {
  final s = context.data;
  void options(String title) {
    if (title == 'Language preferences') {
      s.setupFrom = s.page;
      s.go(PageId.setup);
      return;
    }
    String name = s.name;
    popup(
      context,
      title,
      (ctx, set) => stack([
        if (title == 'Privacy & safety')
          SwitchListTile(
            value: s.discoverable,
            title: const Text('Show my profile to other learners'),
            onChanged: (v) {
              s.discoverable = v;
              s.update();
              set(() {});
            },
          ),
        if (title == 'Blocked users') ...[
          if (s.blocked.isEmpty) note('No blocked users'),
          for (final p in s.blocked)
            ListTile(
              title: Text(p),
              trailing: TextButton(
                onPressed: () {
                  s.blocked.remove(p);
                  s.update();
                  set(() {});
                },
                child: const Text('Unblock'),
              ),
            ),
        ],
        if (title == 'Account settings') ...[
          note(s.email),
          gap,
          field('Display name', name, (v) => name = v.trim()),
          gap,
          cta('Save', () {
            if (name.isEmpty) return;
            s.name = name;
            s.update();
            Navigator.pop(ctx);
          }),
          gap,
          cta('Log out', () {
            Navigator.pop(ctx);
            s.go(PageId.welcome);
          }, dark: true),
        ],
      ]),
    );
  }

  return mobile(context, [
    Row(
      children: [
        CircleAvatar(
          backgroundColor: violet,
          radius: 32,
          child: label(s.name[0].toUpperCase(), 24),
        ),
        gap,
        Expanded(
          child: stack([
            label(s.name, 25),
            note('🇲🇾 Malaysia · Joined Sep 2026', 13),
          ]),
        ),
      ],
    ),
    gap,
    panel(
      stack([
        label('Speaks: ${s.fluent.join(", ")}'),
        small,
        label('Learning: ${s.language} (${s.level})'),
        small,
        Wrap(
          spacing: 6,
          runSpacing: 5,
          children: [for (final v in s.interests) badge(v, lavender)],
        ),
      ]),
      color: card,
    ),
    gap,
    label('Connections', 17),
    small,
    ...connections(context),
    gap,
    panel(
      stack([
        for (final (name, icon) in [
          ('Privacy & safety', 'Shield2266'),
          ('Blocked users', 'Ban2266'),
          ('Language preferences', 'Languages2266'),
          ('Account settings', 'User2266'),
        ])
          ListTile(
            leading: glyph(icon, 18, lime),
            title: Text(name),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => options(name),
          ),
      ]),
      pad: 0,
      color: card,
    ),
    gap,
    cta('Switch to Admin App', () => s.go(PageId.adminLogin), dark: true),
  ]);
}

