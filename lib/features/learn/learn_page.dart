import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../match/match_page.dart';
import '../profile/data/models.dart';
import 'catalog.dart';
import 'learn_cubit.dart';

const _gap = SizedBox(height: 14);

class LearnTab extends StatefulWidget {
  const LearnTab({super.key});
  @override
  State<LearnTab> createState() => _LearnTabState();
}

class _LearnTabState extends State<LearnTab> {
  bool vocab = false;
  String query = '';
  final revealed = <String>{};

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (book.profile.learning.isEmpty) {
      return const Center(child: Text('Add a learning language in Profile.'));
    }
    final target = book.target;
    final cards = book.words.where((w) => w['code'] == target.code).toList();
    final shown = cards
        .where(
          (w) => [
            w['term'],
            w['meaning'],
            w['reading'],
            w['source'],
          ].join(' ').toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    Widget tile(Lesson lesson) {
      final deck = lesson.deck;
      final count = book.count('${target.code}:${lesson.id}');
      final goals = lesson.goals.length;
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Panel(
          padding: EdgeInsets.zero,
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: CircleAvatar(
              radius: 21,
              backgroundColor: Palette.darkViolet,
              // Glyph/Target, as on every tile of the Figma Learn screen.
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
            title: Text(
              lesson.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${lesson.level} · ${lesson.minutes} min${deck || count == 0
                  ? ''
                  : count == goals
                  ? ' · Completed'
                  : ' · $count/$goals'}',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            onTap: () => openMission(context, lesson, target),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await book.sync();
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
                        'Learn',
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    if (book.profile.learning.length > 1)
                      DropdownButton<LanguageSkill>(
                        value: target,
                        items: [
                          for (final skill in book.profile.learning)
                            DropdownMenuItem(
                              value: skill,
                              child: Text(skill.name),
                            ),
                        ],
                        onChanged: (skill) {
                          if (skill != null) {
                            book.select(skill);
                            setState(() {
                              revealed.clear();
                              query = '';
                            });
                          }
                        },
                      )
                    else
                      Pill(target.name),
                  ],
                ),
                _gap,
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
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
                                  minimumSize: const Size(0, 38),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () => setState(() {
                                  vocab = v;
                                  query = '';
                                  revealed.clear();
                                }),
                                child: Text(v ? 'My vocabulary' : 'Missions'),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                _gap,
                const _Status(),
                if (!vocab) ...[
                  for (final lesson in book.missions) tile(lesson),
                  if (book.catalogLoaded && book.missions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No missions are published yet. Pull down to check again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  if (book.decks.isNotEmpty) ...[
                    _gap,
                    Text(
                      'Vocabulary decks',
                      style: theme.textTheme.titleMedium,
                    ),
                    _gap,
                    for (final deck in book.decks) tile(deck),
                  ],
                ] else if (book.loaded) ...[
                  Text(
                    '${cards.length} ${cards.length == 1 ? 'word' : 'words'} saved · Tap a card to reveal',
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
                          decoration: const InputDecoration(
                            hintText: 'Search words',
                            isDense: true,
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add word',
                        onPressed: book.busy
                            ? null
                            : () => editWord(context, target),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  _gap,
                  if (cards.isEmpty)
                    const Panel(
                      child: Text(
                        'Bookmark words in a mission, long press a chat message or tap + to add your first card.',
                      ),
                    )
                  else if (shown.isEmpty)
                    const Text('No matching words.'),
                  for (final card in shown) _wordCard(card, target),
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
                                  card['source'],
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
                Pill(visible ? 'Hide' : 'Reveal', color: scheme.onSurface),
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
                        title: const Text('Remove word?'),
                        content: Text(term),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Remove'),
                          ),
                        ],
                      ),
                    );
                    if (yes == true) {
                      await book.remove(target.code, term);
                      revealed.remove(term);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'remove', child: Text('Remove')),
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

class _Status extends StatelessWidget {
  const _Status();
  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    if (book.busy) return const LinearProgressIndicator(minHeight: 2);
    if (book.error != null) {
      return Row(
        children: [
          Expanded(child: Text(book.error!)),
          TextButton(onPressed: book.retry, child: const Text('Retry')),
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
    final words = wordsFor(lesson, skill.code, book.native);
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
        title: Text(deck ? 'Vocabulary deck' : 'Conversation mission'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const _Status(),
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
                            Pill(lesson.level, color: Palette.darkViolet),
                            const SizedBox(width: 8),
                            Pill(skill.name),
                          ],
                        ),
                        _gap,
                        Text(
                          lesson.title,
                          style: theme.textTheme.headlineMedium,
                        ),
                        Text(
                          '≈ ${lesson.minutes} minutes',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        if (!deck) ...[
                          heading(
                            book.count(key) == lesson.goals.length
                                ? 'OBJECTIVES · COMPLETED'
                                : 'OBJECTIVES',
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
                          heading('SUGGESTED QUESTIONS'),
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
                          heading('USEFUL VOCABULARY'),
                        if (words.isEmpty && deck)
                          Text(
                            'This deck has no ${skill.name} words yet.',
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
                                      ? 'Remove bookmark'
                                      : 'Save word',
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
                          heading('PRIVATE NOTES'),
                          Panel(
                            child: InkWell(
                              onTap: enabled
                                  ? () => _editNote(context, book, key, note)
                                  : null,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      note.isEmpty ? 'Add a note' : note,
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
                        ? 'Return to call'
                        : 'Practise with a partner',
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
      title: const Text('Private notes'),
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
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, text),
          child: const Text('Save'),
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
        '${skill.name} · ${existing == null ? 'Add word' : 'Edit word'}',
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
              decoration: const InputDecoration(labelText: 'Word or phrase'),
              validator: (v) => term.trim().isEmpty || term.trim().length > 150
                  ? 'Enter 1–150 characters'
                  : existing == null && book.saved(skill.code, term.trim())
                  ? 'Already saved'
                  : null,
            ),
            TextFormField(
              initialValue: reading,
              maxLength: 150,
              onChanged: (v) => reading = v,
              decoration: const InputDecoration(
                labelText: 'Pronunciation (optional)',
              ),
            ),
            TextFormField(
              initialValue: meaning,
              maxLength: 500,
              onChanged: (v) => meaning = v,
              decoration: const InputDecoration(labelText: 'Meaning'),
              validator: (v) =>
                  meaning.trim().isEmpty ? 'Enter a meaning' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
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
          child: const Text('Save'),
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
          ok ? 'Saved to My vocabulary' : book.error ?? 'Please try again.',
        ),
      ),
    );
  }
}
