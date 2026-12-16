part of '../../demo.dart';

class AdminShell extends StatelessWidget {
  const AdminShell({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.data;
    if (s.page == PageId.settings) return const SettingsScreen();
    return mobile(context, [
      Row(
        children: [
          const Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: LinguaLinkLogo(),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => s.go(PageId.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: () => s.go(PageId.adminLogin),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      gap,
      label(
        ['Overview', 'Users', 'Missions', 'Reports'][adminTabs.indexOf(s.page)],
        26,
      ),
      gap,
      switch (s.page) {
        PageId.overview => overview(context),
        PageId.users => const Users(),
        PageId.missions => manageMissions(context),
        _ => moderation(context),
      },
    ]);
  }
}

Widget overview(BuildContext context) {
  final s = context.data;
  final values = [
    (
      'Total Learners',
      s.members.where((m) => m.role == 'Learner').length.toString(),
      Icons.groups_outlined,
    ),
    ('Active Missions', s.live.length.toString(), Icons.track_changes),
    ('Live Calls Now', '12', Icons.videocam_outlined),
    ('Completion Rate', '84%', Icons.task_alt),
  ];
  return stack([
    flow([
      for (final (title, n, icon) in values)
        panel(
          stack([
            Icon(icon, color: title == 'Live Calls Now' ? lavender : lime),
            small,
            label(n, 26),
            FittedBox(child: note(title, 13)),
          ]),
          color: card,
          pad: 14,
        ),
    ], min: 130),
    gap,
    const _Chart(false),
    gap,
    const _Chart(true),
    gap,
    label('Recent activity', 18),
    gap,
    for (final a in s.activity.take(6)) ...[
      panel(
        Row(
          children: [
            const Icon(Icons.history, color: lavender),
            gap,
            Expanded(child: label(a)),
          ],
        ),
      ),
      small,
    ],
  ]);
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _Settings();
}

class _Settings extends State<SettingsScreen> {
  Map<String, bool>? changes;
  @override
  Widget build(BuildContext context) {
    final s = context.data;
    final draft = changes ??= Map.of(s.settings);
    return mobile(
      context,
      [
        section('Practice', panel(setting(draft, 'Auto-Matching'), pad: 0)),
        section(
          'Safety',
          panel(
            stack([
              setting(draft, '18+ Verification'),
              const Divider(height: 1),
              setting(draft, 'Call Recording Safety'),
            ]),
            pad: 0,
          ),
        ),
        note(
          'These demo settings apply to this session. Calls are simulated and no audio or video is recorded.',
        ),
        gap,
        cta('Switch to Learner App', () => s.go(PageId.welcome), dark: true),
      ],
      title: 'System settings',
      pinned: cta('Save', () {
        s.settings.addAll(draft);
        s.update('Settings updated');
        context.toast('Changes saved');
      }),
    );
  }

  Widget setting(Map<String, bool> draft, String k) => SwitchListTile(
    title: Text(k),
    value: draft[k]!,
    onChanged: (v) => setState(() => draft[k] = v),
  );
}

