import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../match/match_page.dart';
import '../profile/data/models.dart';
import 'catalog.dart';
import 'course_path.dart';
import 'course_words.dart';
import 'learn_cubit.dart';

const _gap = SizedBox(height: 14);

class LearnTab extends StatefulWidget {
  const LearnTab({super.key});
  @override
  State<LearnTab> createState() => _LearnTabState();
}

class _LearnTabState extends State<LearnTab> {
  bool vocab = false;

  /// In Vocabulary: the learner's own saved words instead of the course's.
  bool mine = false;

  /// The level chosen by hand; otherwise the one being worked on.
  String? level;
  String query = '';
  final revealed = <String>{};

  /// The language of the choices above. Home and Progress can change it too.
  String? _code;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (book.profile.learning.isEmpty) {
      return Center(child: Text(tr('Add a learning language in Profile.')));
    }
    final target = book.target;
    if (_code != target.code) {
      _code = target.code;
      level = null;
      query = '';
      revealed.clear();
    }
    final cards = book.words.where((w) => w['code'] == target.code).toList();
    final shown = cards
        .where(
          (w) => [
            w['term'],
            w['meaning'],
            w['reading'],
            tr(w['source'] as String? ?? ''),
          ].join(' ').toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    Widget tile(Lesson lesson) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MissionCard(lesson),
    );

    final course = book.hasCourse ? book.course : null;
    final shownLevel =
        level ??
        course?.currentLevel(book.lessons, target.level, target.code) ??
        target.level;
    // Beside the lessons of a level only the missions of that level are shown.
    // What is still to do comes first.
    bool finished(Lesson m) =>
        book.count('${target.code}:${m.id}') >= m.goals.length;
    final here = book.missions.where(
      (m) => course == null || m.level.toLowerCase() == shownLevel,
    );
    final missions = [
      ...here.where((m) => !finished(m)),
      ...here.where(finished),
    ];

    return RefreshIndicator(
      onRefresh: () async {
        await book.refresh();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          PageBody(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Learn'),
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    if (course != null) const LearnScore(),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (book.profile.learning.length > 1)
                      _LanguageMenu(book: book)
                    else
                      Pill(tr(target.name)),
                    if (book.hasCourse) MeaningsMenu(book: book),
                  ],
                ),
                _gap,
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Padding(
                    // The buttons bring the space above and below themselves.
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        for (final v in [false, true])
                          Expanded(
                            child: Semantics(
                              selected: vocab == v,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor: vocab == v
                                      ? scheme.surface
                                      : Colors.transparent,
                                  foregroundColor: vocab == v
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                  minimumSize: const Size(0, 40),
                                  tapTargetSize: MaterialTapTargetSize.padded,
                                ),
                                onPressed: () => setState(() {
                                  vocab = v;
                                  query = '';
                                  revealed.clear();
                                }),
                                child: Text(
                                  v ? tr('Vocabulary') : tr('Missions'),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                _gap,
                const LearnStatus(),
                if (!vocab) ...[
                  if (book.catalogLoaded) ...[
                    CoursePath(
                      level: shownLevel,
                      onLevel: (v) => setState(() => level = v),
                    ),
                    _gap,
                    if (missions.isNotEmpty)
                      SectionHeading(tr('Speak with a partner')),
                  ],
                  for (final lesson in missions) tile(lesson),
                  if (book.catalogLoaded && book.missions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        tr(
                          'No missions are published yet. Pull down to check again.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ] else if (book.loaded) ...[
                  if (course != null) ...[
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final v in [false, true])
                          SelectChip(
                            label: v
                                ? tr('My words ({n})', {'n': cards.length})
                                : tr('Course words'),
                            selected: mine == v,
                            onTap: () => setState(() {
                              mine = v;
                              query = '';
                              revealed.clear();
                            }),
                          ),
                      ],
                    ),
                    _gap,
                  ],
                  // Without lessons there are no course words either.
                  if (course != null && !mine) ...[
                    TextField(
                      key: ValueKey('course-${target.code}'),
                      onChanged: (v) => setState(() => query = v.trim()),
                      decoration: InputDecoration(
                        hintText: tr('Search course words'),
                        isDense: true,
                        prefixIcon: const Icon(Icons.search),
                      ),
                    ),
                    _gap,
                    CourseWords(
                      query: query,
                      level: shownLevel,
                      onLevel: (v) => setState(() => level = v),
                    ),
                  ] else ...[
                    Text(
                      tr(
                        cards.length == 1
                            ? '{n} word saved · Tap a card to reveal'
                            : '{n} words saved · Tap a card to reveal',
                        {'n': cards.length},
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    _gap,
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: ValueKey(target.code),
                            onChanged: (v) => setState(() => query = v.trim()),
                            decoration: InputDecoration(
                              hintText: tr('Search words'),
                              isDense: true,
                              prefixIcon: const Icon(Icons.search),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Add word'),
                          onPressed: book.busy
                              ? null
                              : () => editWord(context, target),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                    _gap,
                    if (cards.isEmpty)
                      Panel(
                        child: Text(
                          tr(
                            'Bookmark a word in a word list or mission, long press a chat message or tap + to add your first card.',
                          ),
                        ),
                      )
                    else if (shown.isEmpty)
                      Text(tr('No matching words.')),
                    for (final card in shown) _wordCard(card, target),
                  ],
                  // Lists that admins published in the admin panel.
                  if (book.decks.isNotEmpty &&
                      query.isEmpty &&
                      (course == null || !mine)) ...[
                    _gap,
                    SectionHeading(tr('Vocabulary decks')),
                    for (final deck in book.decks) tile(deck),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _wordCard(LibraryData card, LanguageSkill target) {
    final term = card['term'] as String;
    final visible = revealed.contains(term);
    final scheme = Theme.of(context).colorScheme;
    final book = context.read<LearnCubit>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Panel(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => setState(() {
            if (!revealed.add(term)) revealed.remove(term);
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 4, 15),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        term,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: Text(
                          visible
                              ? card['meaning'] as String
                              : [
                                  card['reading'],
                                  tr(card['source'] as String? ?? ''),
                                ].where((s) => s != '').join(' · '),
                          key: ValueKey(visible),
                          style: TextStyle(
                            color: visible
                                ? scheme.tertiary
                                : scheme.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Pill(
                  visible ? tr('Hide') : tr('Reveal'),
                  color: scheme.onSurface,
                ),
                PopupMenuButton<String>(
                  enabled: !book.busy,
                  onSelected: (v) async {
                    if (v == 'edit') {
                      editWord(context, target, existing: card);
                      return;
                    }
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(tr('Remove word?')),
                        content: Text(term),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: Text(tr('Cancel')),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(tr('Remove')),
                          ),
                        ],
                      ),
                    );
                    if (yes == true) {
                      await book.remove(target.code, term);
                      revealed.remove(term);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                    PopupMenuItem(value: 'remove', child: Text(tr('Remove'))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The language being learned, for members who learn more than one.
class _LanguageMenu extends StatelessWidget {
  const _LanguageMenu({required this.book});
  final LearnCubit book;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        // A little lower than the area that can be tapped.
        Positioned.fill(
          top: 4,
          bottom: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.tertiary.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        ),
        DropdownButtonHideUnderline(
          child: DropdownButton<LanguageSkill>(
            value: book.target,
            isDense: true,
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            borderRadius: BorderRadius.circular(16),
            iconEnabledColor: scheme.tertiary,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: scheme.tertiary,
            ),
            items: [
              for (final skill in book.profile.learning)
                DropdownMenuItem(value: skill, child: Text(tr(skill.name))),
            ],
            onChanged: (skill) {
              if (skill != null) book.select(skill);
            },
          ),
        ),
      ],
    );
  }
}

/// A line while Learn loads, or what went wrong and a way to try again.
class LearnStatus extends StatelessWidget {
  const LearnStatus({super.key});
  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    if (book.busy) return const LinearProgressIndicator(minHeight: 2);
    if (book.error != null) {
      return Row(
        children: [
          Expanded(child: Text(book.error!)),
          TextButton(onPressed: book.retry, child: Text(tr('Retry'))),
        ],
      );
    }
    return const SizedBox.shrink();
  }
}

void openMission(
  BuildContext context,
  Lesson lesson,
  LanguageSkill skill, {
  bool inCall = false,
}) {
  final book = context.read<LearnCubit>();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider.value(
        value: book,
        child: _Mission(lesson, skill, inCall),
      ),
    ),
  );
}

class _Mission extends StatelessWidget {
  const _Mission(this.lesson, this.skill, this.inCall);
  final Lesson lesson;
  final LanguageSkill skill;
  final bool inCall;
  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final key = '${skill.code}:${lesson.id}';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = book.notes[key] ?? '';
    final enabled = book.loaded && !book.busy;
    final deck = lesson.deck;
    final words = wordsFor(lesson, skill.code, book.nativeFor(skill.code));
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 17, bottom: 9),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(deck ? tr('Vocabulary deck') : tr('Conversation mission')),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const LearnStatus(),
            Expanded(
              child: ListView(
                children: [
                  PageBody(
                    padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Pill(tr(lesson.level), color: Palette.darkViolet),
                            const SizedBox(width: 8),
                            Pill(tr(skill.name)),
                          ],
                        ),
                        _gap,
                        Text(
                          lesson.title,
                          style: theme.textTheme.headlineMedium,
                        ),
                        Text(
                          tr('≈ {n} minutes', {'n': lesson.minutes}),
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        if (!deck) ...[
                          heading(
                            book.count(key) == lesson.goals.length
                                ? tr('OBJECTIVES · COMPLETED')
                                : tr('OBJECTIVES'),
                          ),
                          for (int i = 0; i < lesson.goals.length; i++)
                            CheckboxListTile(
                              value: book.done.contains('$key:$i'),
                              onChanged: !enabled
                                  ? null
                                  : (v) => book.sync({
                                      'type': 'objective',
                                      'mission': key,
                                      'index': i,
                                      'done': v,
                                    }),
                              checkboxShape: const CircleBorder(),
                              activeColor: Palette.lime,
                              checkColor: Palette.ink,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                              title: Text(lesson.goals[i]),
                            ),
                          heading(tr('SUGGESTED QUESTIONS')),
                          for (final q in lesson.prompts)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Panel(
                                radius: 15,
                                padding: const EdgeInsets.all(12),
                                child: SelectableText(q),
                              ),
                            ),
                        ],
                        if (words.isNotEmpty || deck)
                          heading(tr('USEFUL VOCABULARY')),
                        if (words.isEmpty && deck)
                          Text(
                            tr('This deck has no {language} words yet.', {
                              'language': tr(skill.name),
                            }),
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        for (final word in words)
                          Builder(
                            builder: (c) {
                              final saved = book.saved(skill.code, word.term);
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(
                                  '${word.term}  ${word.reading}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(word.meaning),
                                trailing: Tooltip(
                                  message: saved
                                      ? tr('Remove bookmark')
                                      : tr('Save word'),
                                  child: saved
                                      ? Icon(
                                          Icons.bookmark,
                                          color: scheme.tertiary,
                                        )
                                      : SvgPicture.asset(
                                          'assets/design/7912385232d811f9.svg',
                                          width: 18,
                                          height: 18,
                                          colorFilter: ColorFilter.mode(
                                            scheme.tertiary,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                ),
                                onTap: !enabled
                                    ? null
                                    : () => saved
                                          ? book.remove(skill.code, word.term)
                                          : book.save(
                                              skill.code,
                                              word,
                                              lesson.title,
                                            ),
                              );
                            },
                          ),
                        if (!deck) ...[
                          heading(tr('PRIVATE NOTES')),
                          Panel(
                            child: InkWell(
                              onTap: enabled
                                  ? () => _editNote(context, book, key, note)
                                  : null,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      note.isEmpty ? tr('Add a note') : note,
                                    ),
                                  ),
                                  const Icon(Icons.edit_outlined, size: 20),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!deck)
              PageBody(
                child: SizedBox(
                  width: double.infinity,
                  child: PrimaryButton(
                    label: inCall
                        ? tr('Return to call')
                        : tr('Practise with a partner'),
                    onPressed: () => inCall
                        ? Navigator.pop(context)
                        : practise(context, skill, lesson.id, lesson.title),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _editNote(
  BuildContext context,
  LearnCubit book,
  String key,
  String initial,
) async {
  var text = initial;
  final value = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Private notes')),
      scrollable: true,
      content: TextFormField(
        initialValue: initial,
        maxLines: 6,
        maxLength: 2000,
        onChanged: (v) => text = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(tr('Cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, text),
          child: Text(tr('Save')),
        ),
      ],
    ),
  );
  if (value != null) {
    await book.sync({'type': 'note', 'mission': key, 'text': value});
  }
}

Future<void> editWord(
  BuildContext context,
  LanguageSkill skill, {
  LibraryData? existing,
  String? message,
}) async {
  final book = context.read<LearnCubit>();
  var term = existing?['term'] as String? ?? message ?? '';
  var meaning = existing?['meaning'] as String? ?? '';
  var reading = existing?['reading'] as String? ?? '';
  final form = GlobalKey<FormState>();
  final word = await showDialog<Word>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text(
        '${tr(skill.name)} · ${existing == null ? tr('Add word') : tr('Edit word')}',
      ),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: term,
              readOnly: existing != null,
              maxLength: 150,
              onChanged: (v) => term = v,
              decoration: InputDecoration(labelText: tr('Word or phrase')),
              validator: (v) => term.trim().isEmpty || term.trim().length > 150
                  ? tr('Enter 1–150 characters')
                  : existing == null && book.saved(skill.code, term.trim())
                  ? tr('Already saved')
                  : null,
            ),
            TextFormField(
              initialValue: reading,
              maxLength: 150,
              onChanged: (v) => reading = v,
              decoration: InputDecoration(
                labelText: tr('Pronunciation (optional)'),
              ),
            ),
            TextFormField(
              initialValue: meaning,
              maxLength: 500,
              onChanged: (v) => meaning = v,
              decoration: InputDecoration(labelText: tr('Meaning')),
              validator: (v) =>
                  meaning.trim().isEmpty ? tr('Enter a meaning') : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(tr('Cancel')),
        ),
        TextButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(c, (
                term: term.trim(),
                meaning: meaning.trim(),
                reading: reading.trim(),
              ));
            }
          },
          child: Text(tr('Save')),
        ),
      ],
    ),
  );
  if (word == null || !context.mounted) return;
  final ok = await book.save(
    skill.code,
    word,
    existing?['source'] as String? ??
        (message == null ? 'My words' : 'Live chat'),
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? tr('Saved to My words') : book.error ?? tr('Please try again.'),
        ),
      ),
    );
  }
}

/// A conversation mission to do with a partner, or a word list. A tap opens it.
class MissionCard extends StatelessWidget {
  const MissionCard(this.mission, {super.key});
  final Lesson mission;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final count = mission.deck
        ? 0
        : book.count('${book.target.code}:${mission.id}');
    final done = count > 0 && count == mission.goals.length;
    return TapPanel(
      key: ValueKey('mission-${mission.id}'),
      onTap: () => openMission(context, mission, book.target),
      child: Row(
        children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: Palette.darkViolet,
            child: SvgPicture.asset(
              'assets/design/763e975037c34126.svg',
              width: 21,
              height: 21,
              colorFilter: const ColorFilter.mode(
                Colors.white,
                BlendMode.srcIn,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mission.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    tr(mission.level),
                    tr('{n} min', {'n': mission.minutes}),
                    if (done)
                      tr('Completed')
                    else if (count > 0)
                      '$count/${mission.goals.length}',
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            done ? Icons.check_circle : Icons.chevron_right_rounded,
            color: done ? scheme.tertiary : scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
