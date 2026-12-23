import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import 'course.dart';
import 'course_path.dart';
import 'learn_cubit.dart';
import 'speak_page.dart';

/// The team's own word lists, by level and unit, as pronunciation practice:
/// a word is ticked once the member has said it and the phone understood it.
/// Any word can also be kept in My words.
class CourseWords extends StatelessWidget {
  const CourseWords({
    super.key,
    required this.query,
    required this.level,
    required this.onLevel,
  });

  /// Shows only the words that contain this, in either shown language and in
  /// every level.
  final String query;

  /// The level whose units are shown.
  final String level;
  final ValueChanged<String> onLevel;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final course = book.course;
    if (course == null) return const SizedBox.shrink();
    final code = book.target.code;

    if (query.isNotEmpty) {
      final search = query.toLowerCase();
      final found = [
        for (final unit in course.units)
          for (final word in unit.words)
            if ([
              word.term(code),
              word.reading(code),
              word.term(book.meanings),
            ].any((t) => t.toLowerCase().contains(search)))
              _WordRow(unit, word),
      ];
      if (found.isEmpty) return Text(tr('No matching words.'));
      return Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: found),
      );
    }
    int said(CourseUnit unit) =>
        unit.words.where((w) => book.said(unit, w)).length;
    final units = course.level(level);
    final next = units.where((u) => said(u) < u.words.length).firstOrNull;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LevelCards(
          level: level,
          onLevel: onLevel,
          done: (l) => course.level(l).fold(0, (n, u) => n + said(u)),
          total: (l) => course.level(l).fold(0, (n, u) => n + u.words.length),
          about: '{done} of {total} words said',
        ),
        const SizedBox(height: 14),
        if (units.isNotEmpty)
          TapPanel(
            key: const ValueKey('speak-next'),
            color: Color.alphaBlend(
              Palette.darkViolet.withValues(alpha: .14),
              scheme.surfaceContainer,
            ),
            onTap: () => openSpeaking(context, next ?? units.first),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 22,
                  backgroundColor: Palette.darkViolet,
                  child: Icon(Icons.mic_rounded, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        next == null
                            ? tr('Practise again')
                            : tr('Say the next words'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          'Listen to a word, then say it. It is done when your phone understands you.',
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        for (final unit in units)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _UnitCard(unit),
          ),
      ],
    );
  }
}

/// A unit: its microphone starts the practice, and a tap shows its words.
class _UnitCard extends StatelessWidget {
  const _UnitCard(this.unit);
  final CourseUnit unit;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final total = unit.words.length;
    final said = unit.words.where((w) => book.said(unit, w)).length;
    return Panel(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: PageStorageKey('words-${book.target.code}-${unit.id}'),
        shape: const Border(),
        tilePadding: const EdgeInsets.only(left: 16, right: 10),
        leading: Text(unit.emoji, style: const TextStyle(fontSize: 24)),
        title: Text(
          tr(unit.title),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('{done} of {total} words said', {
                'done': said,
                'total': total,
              }),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: said / total,
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                color: Palette.lime,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filled(
              key: ValueKey('speak-${unit.id}'),
              tooltip: tr('Practise saying {words}', {'words': tr(unit.title)}),
              onPressed: book.loaded ? () => openSpeaking(context, unit) : null,
              icon: Icon(
                said == total ? Icons.replay_rounded : Icons.mic_rounded,
                // The tile would make it grey.
                color: scheme.onPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.unfold_more_rounded, color: scheme.onSurfaceVariant),
          ],
        ),
        children: [for (final word in unit.words) _WordRow(unit, word)],
      ),
    );
  }
}

class _WordRow extends StatelessWidget {
  const _WordRow(this.unit, this.word);
  final CourseUnit unit;
  final CourseWord word;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final code = book.target.code;
    final term = word.term(code);
    final reading = word.reading(code);
    final saved = book.saved(code, term);
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 18, right: 6),
      leading: Text(word.emoji, style: const TextStyle(fontSize: 20)),
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: term,
              style: inLanguage(
                code,
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (reading.isNotEmpty)
              TextSpan(
                text: '  $reading',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            if (book.said(unit, word))
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.check_circle,
                    size: 16,
                    color: scheme.tertiary,
                    semanticLabel: tr('Said correctly'),
                  ),
                ),
              ),
          ],
        ),
      ),
      subtitle: Text(
        word.term(book.meanings),
        style: inLanguage(
          book.meanings,
          TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: tr('Practise saying {words}', {'words': term}),
            onPressed: book.loaded
                ? () => openSpeaking(context, unit, [word])
                : null,
            icon: Icon(Icons.mic_none_rounded, color: scheme.secondary),
          ),
          IconButton(
            tooltip: saved
                ? tr('Remove from My words')
                : tr('Keep in My words'),
            onPressed: book.busy || !book.loaded
                ? null
                : () => saved
                      ? book.remove(code, term)
                      : book.save(
                          code,
                          word.card(code, book.meanings),
                          unit.title,
                        ),
            icon: Icon(
              saved ? Icons.bookmark : Icons.bookmark_border,
              color: scheme.tertiary,
            ),
          ),
        ],
      ),
    );
  }
}
