part of '../../demo.dart';

void editMember(BuildContext context, [Member? member]) {
  final s = context.data;
  String name = member?.name ?? '',
      email = member?.email ?? '',
      role = member?.role ?? 'Learner',
      language = member?.language ?? 'Korean',
      error = '';
  popup(
    context,
    member == null ? 'Add User' : 'Edit User',
    (ctx, set) => stack([
      field('Name', name, (v) => name = v.trim()),
      gap,
      field('Email', email, (v) => email = v.trim()),
      gap,
      choice('Target language', language, languages, (v) => language = v),
      gap,
      choice('Role', role, ['Learner', 'Tutor'], (v) => role = v),
      gap,
      if (error.isNotEmpty) label(error, 13, Colors.redAccent),
      action('Save user', () {
        if (name.isEmpty ||
            !validEmail(email) ||
            s.members.any(
              (m) =>
                  m != member && m.email.toLowerCase() == email.toLowerCase(),
            )) {
          set(() => error = 'Enter a name and a valid, unique email.');
          return;
        }
        if (member == null) {
          s.members.insert(0, Member(name, email, language, role));
        } else {
          member
            ..name = name
            ..email = email
            ..language = language
            ..role = role;
        }
        s.update('$name ${member == null ? 'added' : 'updated'}');
        Navigator.pop(ctx);
        context.toast('User saved');
      }, Icons.check),
    ]),
  );
}

class Users extends StatefulWidget {
  const Users({super.key});
  @override
  State<Users> createState() => _Users();
}

class _Users extends State<Users> {
  String query = '', filter = 'All';
  @override
  Widget build(BuildContext context) {
    final s = context.data;
    final users = s.members.where(
      (m) =>
          '${m.name} ${m.email}'.toLowerCase().contains(query) &&
          (filter == 'All' ||
              filter == '${m.role}s' ||
              filter == 'Suspended' && m.suspended),
    );
    return stack([
      TextField(
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Search by name or email',
        ),
        onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
      ),
      gap,
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: chips(
          ['All', 'Learners', 'Tutors', 'Suspended'],
          {filter},
          (v) => setState(() => filter = v),
        ),
      ),
      gap,
      cta('Add User', () => editMember(context)),
      gap,
      if (users.isEmpty) note('No matching users'),
      for (final m in users) ...[
        panel(
          stack([
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: violet,
                  child: label(m.name[0], 18),
                ),
                small,
                Expanded(child: stack([label(m.name, 16), note(m.email, 12)])),
                IconButton(
                  tooltip: 'Edit User',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => editMember(context, m),
                ),
              ],
            ),
            small,
            note('${m.language} · ${m.role}'),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                badge(
                  m.suspended ? 'Suspended' : 'Active',
                  m.suspended ? lavender : lime,
                ),
                TextButton(
                  onPressed: () {
                    m.suspended = !m.suspended;
                    s.update(
                      '${m.name} ${m.suspended ? 'suspended' : 'activated'}',
                    );
                  },
                  child: Text(m.suspended ? 'Activate' : 'Suspend'),
                ),
              ],
            ),
          ]),
          color: card,
        ),
        small,
      ],
    ]);
  }
}

void newMission(BuildContext context) {
  final s = context.data;
  String name = '',
      level = levels.first,
      type = 'Mission',
      goal = '',
      question = '',
      words = '',
      error = '',
      duration = '10';
  popup(
    context,
    'Create New Mission',
    (ctx, set) => stack([
      choice('Content type', type, [
        'Mission',
        'Vocabulary deck',
      ], (v) => set(() => type = v)),
      gap,
      field('Title', name, (v) => name = v.trim()),
      gap,
      choice('Level', level, levels, (v) => level = v),
      gap,
      field('Minutes', duration, (v) => duration = v),
      gap,
      if (type == 'Mission') ...[
        field('Objective', goal, (v) => goal = v.trim()),
        gap,
        field('Suggested question', question, (v) => question = v.trim()),
        gap,
      ],
      TextFormField(
        initialValue: words,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(
          labelText: 'Vocabulary',
          helperText: 'One per line • word / reading / meaning',
        ),
        onChanged: (v) => words = v.trim(),
      ),
      gap,
      if (error.isNotEmpty) label(error, 13, Colors.redAccent),
      cta('Create draft', () {
        final deck = type != 'Mission';
        final length = int.tryParse(duration) ?? 0;
        final items = words
            .split('\n')
            .map((l) => l.split('/').map((v) => v.trim()).toList())
            .toList();
        if (name.isEmpty || length <= 0) {
          set(() => error = 'Enter a title and positive duration.');
          return;
        }
        if ((deck || words.isNotEmpty) &&
            items.any((l) => l.length != 3 || l.contains(''))) {
          set(() => error = 'Use word / reading / meaning for each entry.');
          return;
        }
        s.missions.insert(
          0,
          Mission(
            name,
            length,
            [goal.isEmpty ? 'Practise $name' : goal],
            [question.isEmpty ? 'What can you tell me about $name?' : question],
            words.isEmpty ? [] : [for (final a in items) (a[0], a[1], a[2])],
            level: level,
            deck: deck,
            published: false,
          ),
        );
        s.update('$name created');
        Navigator.pop(ctx);
        context.toast('Draft created');
      }),
    ]),
  );
}

Widget manageMissions(BuildContext context) {
  final s = context.data;
  return stack([
    cta('Create New Mission', () => newMission(context)),
    gap,
    for (final deck in [false, true]) ...[
      label(deck ? 'Vocabulary decks' : 'Guided missions', 17),
      small,
      for (final m in s.missions.where((m) => m.deck == deck)) ...[
        panel(
          stack([
            label(m.title, 16),
            small,
            note('${m.level} · ${m.minutes} min · ${m.words.length} words', 13),
            Row(
              children: [
                badge(
                  m.published ? 'Published' : 'Draft',
                  m.published ? lime : lavender,
                ),
                const Spacer(),
                Switch(
                  value: m.published,
                  onChanged: (v) {
                    m.published = v;
                    s.update('${m.title} ${v ? 'published' : 'unpublished'}');
                  },
                ),
              ],
            ),
          ]),
          color: card,
        ),
        small,
      ],
    ],
    gap,
  ]);
}

Widget moderation(BuildContext context) {
  final s = context.data;
  void close(Report r, bool resolved) {
    s.reports.remove(r);
    final result = resolved ? 'resolved' : 'dismissed';
    s.update('${r.title} $result');
    context.toast('Report $result');
  }

  void details(Report r) => popup(
    context,
    r.title,
    (ctx, _) => stack([
      badge(r.priority, r.priority == 'High' ? lavender : lime),
      gap,
      note(r.details),
      gap,
      cta('Resolve', () {
        Navigator.pop(ctx);
        close(r, true);
      }),
      small,
      cta('Dismiss', () {
        Navigator.pop(ctx);
        close(r, false);
      }, dark: true),
    ]),
  );
  return stack([
    note('${s.reports.length} open reports'),
    small,
    note('Swipe right to resolve or left to dismiss.', 12),
    gap,
    for (final r in s.reports) ...[
      Dismissible(
        key: ObjectKey(r),
        onDismissed: (d) => close(r, d == DismissDirection.startToEnd),
        background: Container(
          alignment: Alignment.centerLeft,
          color: lime,
          child: label('  Resolve', 15, bg),
        ),
        secondaryBackground: Container(
          alignment: Alignment.centerRight,
          color: violet,
          child: label('Dismiss  '),
        ),
        child: tapCard(
          () => details(r),
          stack([
            rowTitle(
              r.title,
              badge(r.priority, r.priority == 'High' ? lavender : lime),
            ),
            small,
            note(r.details, 13),
          ]),
        ),
      ),
      gap,
    ],
    if (s.reports.isEmpty) label('Queue cleared', 17),
  ]);
}

