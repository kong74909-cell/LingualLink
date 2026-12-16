part of 'main.dart';

class _Session {
  final blocked = <String>{},
      invited = <String>{},
      words = <String>{},
      reports = <String>[];
  bool allowInvites = true, visible = true;
  List<Layer>? preferences;
  int rating = 0;
  String name = 'Aina';
}

const _missions = {
  'Asking for Directions': [
    'Ask where the station is',
    'Understand left and right',
    'Confirm the walking time',
    'Where is the station?',
    'Should I turn left here?',
    'How many minutes on foot?',
    '駅  eki',
    'station',
    '左  hidari',
    'left',
    '右  migi',
    'right',
    '徒歩  toho',
    'on foot',
  ],
  'Weekend Plans': [
    'Ask about weekend plans',
    'Suggest an activity',
    'Agree on a meeting time',
    'What are you doing this weekend?',
    'Would you like to watch a film?',
    'What time shall we meet?',
    '週末  shūmatsu',
    'weekend',
    '映画  eiga',
    'film',
    '明日  ashita',
    'tomorrow',
    '時間  jikan',
    'time',
  ],
  'Restaurant essentials': [
    'Read the menu',
    'Order a drink',
    'Request a receipt',
    'May I see the menu?',
    'Can I have some water?',
    'May I have a receipt?',
    '水  mizu',
    'water',
    '料理  ryōri',
    'dish',
    '領収書  ryōshūsho',
    'receipt',
    'お茶  ocha',
    'tea',
  ],
};

extension _Destinations on StudioState {
  void go(String target, {bool reset = false}) =>
      _refresh(() => open(target, fresh: reset));
  void message(String text) {
    toastTimer?.cancel();
    _refresh(() => notice = text);
    toastTimer = Timer(const Duration(seconds: 2), () {
      _refresh(() => notice = null);
    });
  }

  Future<void> panel(
    String title,
    List<Widget> Function(StateSetter) content,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,

      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 21,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...content(update),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget option(String title, VoidCallback next, {String? detail}) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: detail == null ? null : Text(detail),
    trailing: Icon(Icons.chevron_right, color: accentText(context)),
    onTap: () {
      Navigator.pop(context);
      next();
    },
  );
  void blockedUsers() => panel(
    'Blocked users',
    (update) => [
      if (_session.blocked.isEmpty) const Text('No blocked users.'),
      for (final person in _session.blocked)
        ListTile(
          title: Text(person),
          trailing: TextButton(
            onPressed: () {
              update(() => _session.blocked.remove(person));
              _refresh(() {});
            },
            child: const Text('Unblock'),
          ),
        ),
    ],
  );
  void block(String person) => panel(
    'Block $person?',
    (_) => [
      const Text(
        'Invitations to this partner will be disabled for this session.',
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () {
          Navigator.pop(context);
          _refresh(() {
            _session.blocked.add(person);
            _session.invited.remove(person);
          });
          message('$person blocked');
        },
        child: const Text('Block user'),
      ),
    ],
  );
  void report(String person) {
    String reason = 'Unwanted messages', note = '';
    panel(
      'Report $person',
      (update) => [
        for (final item in [
          'Unwanted messages',
          'Harassment',
          'Spam or scam',
          'Other',
        ])
          ListTile(
            title: Text(item),
            leading: Icon(
              reason == item
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
              color: accentText(context),
            ),
            onTap: () => update(() => reason = item),
          ),
        TextField(
          onChanged: (s) => note = s,
          maxLines: 2,
          decoration: const InputDecoration(hintText: 'Optional details'),
        ),
        const SizedBox(height: 14),
        const Text('Saved locally for this session only.'),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () {
            _session.reports.add('$person · $reason\n$note');
            Navigator.pop(context);
            message('Report saved locally');
          },
          child: const Text('Save report'),
        ),
      ],
    );
  }

  void privacy() => panel(
    'Privacy & safety',
    (update) => [
      SwitchListTile(
        title: const Text('Allow invitations'),
        value: _session.allowInvites,
        onChanged: (v) => update(() => _session.allowInvites = v),
      ),
      SwitchListTile(
        title: const Text('Show profile in matching'),
        value: _session.visible,
        onChanged: (v) => update(() => _session.visible = v),
      ),
      option('Blocked users', blockedUsers),
      option(
        'My reports',
        () => panel(
          'My reports',
          (_) => [
            if (_session.reports.isEmpty) const Text('No reports saved.'),
            for (final s in _session.reports) ListTile(title: Text(s)),
          ],
        ),
      ),
    ],
  );
  Widget initials() => Center(
    child: Text(
      _session.name.characters.first.toUpperCase(),
      style: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: isLight(context) ? ink : Colors.white,
      ),
    ),
  );
  Future<void> editPhoto() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Profile photo',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 21),
              ),
              const SizedBox(height: 14),
              if (_avatar.value != null)
                ClipOval(
                  child: Image.memory(
                    _avatar.value!,
                    width: 104,
                    height: 104,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.person),
                  ),
                ),
              const Text(
                'Take a photo with your camera. Your photo stays on this device.',
                textAlign: TextAlign.center,
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Take photo'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              if (_avatar.value != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remove photo'),
                  onTap: () => Navigator.pop(ctx, 'remove'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'camera') {
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => AvatarCamera(store: _avatar)),
      );
      if (mounted && saved == true) message('Profile photo updated');
    } else {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove profile photo?'),
          content: const Text('Your initials will be shown instead.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (!mounted || confirm != true) return;
      try {
        await _avatar.save(null);
        if (mounted) message('Profile photo removed');
      } catch (_) {
        if (mounted) message('Could not remove photo');
      }
    }
  }

  void account() {
    String name = _session.name;
    panel(
      'Account settings',
      (_) => [
        option('Profile photo', editPhoto),
        const ThemeControl(),
        TextFormField(
          initialValue: name,
          maxLength: 24,
          decoration: const InputDecoration(labelText: 'Display name'),
          onChanged: (s) => name = s,
        ),
        FilledButton(
          onPressed: () {
            if (name.trim().isEmpty) return;
            _refresh(() => _session.name = name.trim());
            Navigator.pop(context);
            message('Name updated');
          },
          child: const Text('Save changes'),
        ),
        option('Language preferences', () => go('21:388')),
        option('Admin sign in', () => go('76:2077')),
        option('Log out', () {
          fields.clear();
          saved.clear();
          toggles.clear();
          _session = _Session();
          show = false;
          go('21:273', reset: true);
        }),
      ],
    );
  }

  void partner(String person, {bool invite = false, String? detail}) {
    panel(
      invite ? 'Invite $person' : person,
      (_) => [
        Text(detail ?? 'Japanese · English language exchange'),
        if (_session.blocked.contains(person))
          option('Blocked users', blockedUsers)
        else ...[
          option(
            _session.invited.contains(person)
                ? 'Cancel invitation'
                : 'Send invitation',
            () {
              _refresh(() {
                if (!_session.invited.add(person)) {
                  _session.invited.remove(person);
                }
              });
              message(
                _session.invited.contains(person)
                    ? 'Invitation saved for this session'
                    : 'Invitation cancelled',
              );
            },
          ),
          option('Block', () => block(person)),
        ],
        option('Report', () => report(person)),
      ],
    );
  }

  void library() {
    _refresh(() {
      open('25:828');
      change(
        rows.firstWhere((l) => l.name == 'Missions' && l.action != null),
        '24:314',
      );
    });
  }

  Layer rename(Layer r, String name) => Layer([
    ...r.data.sublist(0, 7),
    name,
    ...r.data.sublist(8),
  ], r.rect.topLeft - bounds(r.data).topLeft);
  void mission(String title) {
    final data = _missions[title];
    _refresh(() {
      open('23:766');
      if (data == null) return;
      final text = rows.where((l) => l.size > 0).map((l) => l.name).toList();
      final replacements = <String, String>{
        text[4]: title,
        text[5]: title == 'Restaurant essentials'
            ? '≈ 5 minutes'
            : '≈ 8 minutes',
      };
      for (final (i, index) in [
        7,
        8,
        9,
        11,
        12,
        13,
        15,
        16,
        17,
        18,
        19,
        20,
        21,
        22,
      ].indexed) {
        replacements[text[index]] = data[i];
      }
      rows = [
        for (final r in rows)
          if (r.size > 0 && replacements.containsKey(r.name))
            rename(r, replacements[r.name]!)
          else
            r,
      ];
    });
  }

  void vocabulary() => panel(
    'Saved vocabulary',
    (_) => [
      if (_session.words.isEmpty)
        const Text('Bookmark a word from a mission to save it here.'),
      for (final word in _session.words) ListTile(title: Text(word)),
    ],
  );
  void notifications() => panel(
    'Notifications',
    (_) => [
      option(
        'Open reports',
        () => go('74:1995'),
        detail: 'Review learner feedback',
      ),
      option('Chat flag queue', () => go('74:2757')),
      option('Pending appeals', () => go('74:3022')),
    ],
  );
  void sortTable(Layer header) {
    final records =
        rows.where((l) => RegExp(r'^Record \d+$').hasMatch(l.name)).toList()
          ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
    if (records.length < 2) {
      message('No other records to sort');
      return;
    }
    final col = header.rect;
    String value(Layer row) {
      final texts = rows.where(
        (l) =>
            l.size > 0 &&
            inside(row.rect, l.rect) &&
            l.rect.center.dx >= col.left &&
            l.rect.center.dx <= col.right &&
            l.name.length > 1,
      );
      if (texts.isNotEmpty) return texts.first.name;
      return rows.any(
            (l) =>
                inside(row.rect, l.rect) &&
                l.name == 'Switch' &&
                l.paint == lime,
          )
          ? '1'
          : '0';
    }

    final key = '$id:${header.name}';
    final ascending = sortKey != key || !sortUp;
    final sorted = [...records]
      ..sort((a, b) {
        final x = value(a), y = value(b);
        final p = int.tryParse(x.split(RegExp(r'[^0-9]')).first),
            q = int.tryParse(y.split(RegExp(r'[^0-9]')).first);
        final cmp = p != null && q != null ? p.compareTo(q) : x.compareTo(y);
        return (ascending ? 1 : -1) * cmp;
      });
    final shifts = <Layer, Offset>{};
    for (int i = 0; i < sorted.length; i++) {
      final from = sorted[i];
      for (final item in rows.where((r) => inside(from.rect, r.rect))) {
        shifts[item] = records[i].rect.topLeft - from.rect.topLeft;
      }
    }
    _refresh(() {
      sortKey = key;
      sortUp = ascending;
      rows = [
        for (final l in rows)
          if (shifts.containsKey(l)) l.move(shifts[l]!) else l,
      ];
    });
  }

  String labelFor(Layer l) {
    final n = l.name;
    if (n == 'Aina' || n == 'おはよう, Aina') {
      return n.replaceFirst('Aina', _session.name);
    }
    if (id == '25:729' && n == '3') return _session.words.length.toString();
    if (id == '25:828' &&
        n.contains('words saved') &&
        _session.words.isNotEmpty) {
      return 'View saved words (${_session.words.length})  →';
    }
    if (n == 'Show' && show) return 'Hide';
    if (n == 'Invite') {
      final who = personFor(l);
      if (_session.blocked.contains(who)) return 'Blocked';
      if (_session.invited.contains(who)) return 'Invited';
    }
    if (n.contains('↕') && sortKey == '$id:$n') {
      return n.replaceFirst('↕', sortUp ? '↑' : '↓');
    }
    if (id == '21:388' && n == 'Finish setup' && fromProfile) {
      return 'Save preferences';
    }
    if (id == '23:766' && n == 'Practise with a partner' && fromCall) {
      return 'Return to call';
    }
    if (id == '84:3699' && n.contains('new tab')) {
      return 'Open the learner welcome screen.';
    }
    if (id == '25:729' && n == 'Rate your partner' && _session.rating > 0) {
      return 'Your rating · ${_session.rating}/5';
    }
    return saved[n] ?? n;
  }

  String personFor(Layer l) => rows
      .firstWhere(
        (r) =>
            ['Haruto', 'Yui', 'Kenji'].contains(r.name) &&
            (r.rect.center.dy - l.rect.center.dy).abs() < 29,
      )
      .name;
  bool get fromProfile => history.isNotEmpty && history.last.$1 == '25:1019';
  bool get fromCall => history.isNotEmpty && history.last.$1 == '23:691';
  void extras(Layer l, List<Widget> widgets, List<Widget> clicks) {
    final r = l.rect, n = l.name;
    void bind(Rect rect, String label, VoidCallback f) =>
        clicks.add(hit(rect, label, f));
    void mark() => widgets.add(
      position(
        r.inflate(3),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: accentText(context), width: 2),
          ),
        ),
      ),
    );
    if (id == '21:454' && l.size == 0) {
      if (n == 'Speaking' || n == 'Streak') bind(r, n, () => go('25:904'));
      if (n == 'Missions') bind(r, n, library);
      if (n == 'Row' && r.width == 346 && r.top == 676) {
        bind(
          r,
          'Asking for Directions',
          () => mission('Asking for Directions'),
        );
      }
    }
    if ((id == '21:454' || id == '25:1019' || id == '25:904') && l.size > 0) {
      if (n == 'Invite') {
        bind(
          Rect.fromLTWH(270, r.center.dy - 21, 92, 42),
          n,
          () => partner(personFor(l), invite: true),
        );
      }
      if (['Haruto', 'Yui', 'Kenji'].contains(n)) {
        final date = rows.firstWhere(
          (t) =>
              t.size > 0 &&
              t.name.contains('·') &&
              (t.rect.center.dy - r.center.dy).abs() < 25,
          orElse: () => l,
        );
        bind(
          Rect.fromLTWH(22, r.top - 8, id == '25:904' ? 346 : 240, 38),
          n,
          () => partner(n, detail: date == l ? null : date.name),
        );
      }
    }
    if (id == '25:1019' && l.size > 0) {
      final action = {
        'Privacy & safety': privacy,
        'Blocked users': blockedUsers,
        'Account settings': account,
      }[n];
      if (action != null) {
        bind(Rect.fromLTWH(29, r.center.dy - 20, 334, 40), n, action);
      }
      if (n == 'Aina') bind(const Rect.fromLTWH(94, 54, 268, 68), n, account);
    }
    if (id == '25:904') {
      if (n == 'Missions done' && l.size == 0) bind(r, n, library);
      if (n == 'Japanese level') {
        bind(const Rect.fromLTWH(22, 423, 346, 103), n, () => go('21:388'));
      }
      if (n == 'Total speaking' && l.size == 0) {
        bind(
          r,
          n,
          () => panel(
            'Speaking history',
            (_) => [
              for (final t in rows.where(
                (t) => ['Haruto', 'Yui', 'Kenji'].contains(t.name),
              ))
                option(
                  t.name,
                  () => partner(t.name),
                  detail: rows[rows.indexOf(t) + 1].name,
                ),
            ],
          ),
        );
      }
    }
    if (id == '25:828' && n == 'Learn' && l.size > 0) {
      const slot = Rect.fromLTWH(202, 57, 166, 39);
      widgets.add(
        position(
          slot,
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Saved vocabulary  →',
              style: TextStyle(
                color: accentText(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
      bind(slot, 'Saved vocabulary', vocabulary);
    }
    if (id == '23:766' && l.size > 0 && r.top > 270 && r.top < 370) {
      bind(Rect.fromLTWH(18, r.center.dy - 16, 354, 32), n, () {
        final check = rows.firstWhere(
          (t) =>
              t.action != null && (t.rect.center.dy - r.center.dy).abs() < 10,
        );
        followLink(check);
      });
    }
    if (id == '25:729' && n.startsWith('Mark “')) {
      bind(
        r,
        n,
        () => followLink(
          rows.firstWhere((t) => t.action != null && t.rect.top == 331),
        ),
      );
    }
    if (id == '25:828' && l.size > 0) {
      if (n == 'Ordering Food at a Restaurant' || _missions.containsKey(n)) {
        bind(Rect.fromLTWH(22, r.top - 17, 346, 72), n, () => mission(n));
      }
      if (n.contains('words saved')) bind(r.inflate(6), n, vocabulary);
    }
    if (id == '23:766' && n == 'Glyph/Bookmark') {
      final i = rows.indexOf(l),
          word = '${rows[i - 2].name} · ${rows[i - 1].name}'.replaceAll(
            '  ',
            ' ',
          );
      if (_session.words.contains(word)) mark();
      bind(Rect.fromLTWH(22, r.center.dy - 17, 352, 34), word, () {
        _refresh(() {
          if (!_session.words.add(word)) _session.words.remove(word);
        });
        message(
          _session.words.contains(word) ? 'Word saved' : 'Bookmark removed',
        );
      });
    }
    if (id == '23:569' && n == 'Row' && r.height == 68) {
      bind(
        r,
        'Select exchange type',
        () => _refresh(() {
          final boxes = rows
              .where(
                (t) => t.name == 'Objective' || t.name.startsWith('Checked='),
              )
              .toList();
          for (final box in boxes) {
            change(box, inside(r, box.rect) ? '18:396' : '18:395');
          }
          rows = [
            for (final t in rows)
              if (t.name == 'Row' && t.rect.height == 68)
                Layer([
                  ...t.data.sublist(0, 5),
                  t.rect == r ? 0xffa3e635 : 0xff272732,
                  ...t.data.sublist(6),
                ])
              else
                t,
          ];
        }),
      );
    }
    if (id == '25:729') {
      if (n == 'Glyph/Star') {
        final rating = ((r.left - 43) / 40).round() + 1;
        if (_session.rating >= rating) mark();
        bind(
          r.inflate(3),
          'Rate $rating',
          () => _refresh(() => _session.rating = rating),
        );
      }
      if (n == 'Report') {
        bind(const Rect.fromLTWH(36, 498, 101, 40), n, () => report('Haruto'));
      }
      if (n == 'Block') {
        bind(const Rect.fromLTWH(138, 498, 98, 40), n, () => block('Haruto'));
      }
      if (n == 'Words saved' && l.size == 0) bind(r, n, vocabulary);
      if (n == 'Objectives' && l.size == 0) bind(r, n, () => go('23:766'));
    }
    if (id == '23:691') {
      if (n == 'Glyph/Flag' || n == 'Report') {
        bind(r.inflate(10), 'Report', () => report('Haruto'));
      }
      if (n == 'End call') bind(r.inflate(5), n, () => go('25:729'));
      if (n == 'Ordering Food at a Restaurant') {
        bind(
          Rect.fromLTWH(12, r.top - 16, 288, 42),
          'Mission details',
          () => go('23:766'),
        );
      }
      if (n == 'Mic' || n == 'Camera' || n == 'Captions') {
        final key = {
          'Mic': 'Glyph/Mic',
          'Camera': 'Glyph/Video',
          'Captions': 'Glyph/MessageSquare',
        }[n]!;
        bind(
          r.inflate(5),
          n,
          () => _refresh(() {
            if (!toggles.add(key)) toggles.remove(key);
          }),
        );
      }
    }
    if (book.screens[id]![1] == 1440) {
      if (n == 'Glyph/Bell') {
        bind(r.inflate(10), 'Notifications', notifications);
      }
      if (n.contains('↕')) {
        bind(
          Rect.fromLTWH(r.left, r.center.dy - 17, r.width, 34),
          n,
          () => sortTable(l),
        );
      }
      if (n == 'Avatar' && r.left < 100) {
        bind(
          const Rect.fromLTWH(14, 774, 214, 54),
          'Administrator',
          () => go('74:2384'),
        );
      }
      if (['‹', '›', '1'].contains(n) && l.size == 0 && r.top > 760) {
        bind(r, n, () => message('All results are on this page.'));
      }
    }
  }
}
