import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/widgets/brand.dart';
import '../profile/data/models.dart';
import 'course.dart';
import 'learn_cubit.dart';

/// The team's own word lists, by level and unit. Words of finished lessons
/// are ticked, and any word can be kept in My words.
class CourseWords extends StatelessWidget {
  const CourseWords({super.key, required this.query});

  /// Shows only the words that contain this, in either shown language.
  final String query;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final course = book.course;
    if (course == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final code = book.target.code;
    bool learned(CourseUnit unit, CourseWord word) => book.lessons.containsKey(
      Course.key(code, unit.id, unit.wordsIn(1).contains(word) ? 1 : 2),
    );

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
              _WordRow(unit, word, learned(unit, word)),
      ];
      if (found.isEmpty) return Text(tr('No matching words.'));
      return Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: found),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final level in courseLevels) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 10),
            child: Text(
              levelName(level),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final unit in course.level(level))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  key: PageStorageKey('words-$code-${unit.id}'),
                  shape: const Border(),
                  leading: Text(
                    unit.emoji,
                    style: const TextStyle(fontSize: 24),
                  ),
                  title: Text(
                    tr(unit.title),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    tr('{done} of {total} words learned', {
                      'done': unit.words.where((w) => learned(unit, w)).length,
                      'total': unit.words.length,
                    }),
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    for (final word in unit.words)
                      _WordRow(unit, word, learned(unit, word)),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _WordRow extends StatelessWidget {
  const _WordRow(this.unit, this.word, this.learned);
  final CourseUnit unit;
  final CourseWord word;
  final bool learned;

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
            if (learned)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.check_circle,
                    size: 16,
                    color: scheme.tertiary,
                    semanticLabel: tr('Learned'),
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
      trailing: IconButton(
        tooltip: saved ? tr('Remove from My words') : tr('Keep in My words'),
        onPressed: book.busy || !book.loaded
            ? null
            : () => saved
                  ? book.remove(code, term)
                  : book.save(code, word.card(code, book.meanings), unit.title),
        icon: Icon(
          saved ? Icons.bookmark : Icons.bookmark_border,
          color: scheme.tertiary,
        ),
      ),
    );
  }
}
