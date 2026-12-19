import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/widgets/brand.dart';
import 'course.dart';

// One view per kind of exercise. Each reports through onAnswer whether the
// answer given so far is right, or null while there is none.

/// The word or sentence a question is about.
class _Prompt extends StatelessWidget {
  const _Prompt(
    this.text,
    this.code, {
    this.reading = '',
    this.hint = '',
    this.hintCode = '',
  });
  final String text, code, reading, hint, hintCode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 15, color: scheme.onSurfaceVariant);
    return Panel(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: inLanguage(
              code,
              TextStyle(
                fontSize: text.length > 16 ? 20 : 28,
                height: 1.35,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (reading.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(reading, style: muted),
          ],
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: inLanguage(hintCode, muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A bordered answer that can be tapped.
class _Answer extends StatelessWidget {
  const _Answer({
    super.key,
    required this.text,
    required this.code,
    this.reading = '',
    this.color,
    this.faded = false,
    this.selected = false,
    this.tile = false,
    required this.onTap,
  });
  final String text, code, reading;

  /// Border and tint of an answer that is chosen, right or wrong.
  final Color? color;
  final bool faded, selected;

  /// A small word tile instead of a full-width answer.
  final bool tile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: Opacity(
        opacity: faded ? .35 : 1,
        child: Material(
          color: color == null
              ? scheme.surfaceContainer
              : Color.alphaBlend(
                  color!.withValues(alpha: .14),
                  scheme.surfaceContainer,
                ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tile ? 12 : 16),
            side: BorderSide(
              color: color ?? scheme.outline,
              width: color == null ? 1 : 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: tile
                  ? const EdgeInsets.symmetric(horizontal: 13, vertical: 9)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: inLanguage(
                      code,
                      const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (reading.isNotEmpty)
                    Text(
                      reading,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class IntroView extends StatelessWidget {
  const IntroView(this.exercise, this.code, this.meanings, {super.key});
  final IntroExercise exercise;
  final String code, meanings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final word in exercise.words)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      word.emoji,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 28),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          word.term(code),
                          style: inLanguage(
                            code,
                            const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (word.reading(code).isNotEmpty)
                          Text(
                            word.reading(code),
                            style: TextStyle(color: scheme.tertiary),
                          ),
                        Text(
                          word.term(meanings),
                          style: inLanguage(
                            meanings,
                            TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class ChoiceView extends StatefulWidget {
  const ChoiceView(
    this.exercise,
    this.code,
    this.meanings, {
    super.key,
    required this.checked,
    required this.onAnswer,
  });
  final ChoiceExercise exercise;
  final String code, meanings;
  final bool checked;
  final ValueChanged<bool?> onAnswer;

  @override
  State<ChoiceView> createState() => _ChoiceViewState();
}

class _ChoiceViewState extends State<ChoiceView> {
  int? chosen;

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    final scheme = Theme.of(context).colorScheme;
    Color? color(int i) {
      if (widget.checked && i == e.answer) return scheme.tertiary;
      if (i != chosen) return null;
      return widget.checked ? scheme.error : scheme.secondary;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Prompt(
          e.prompt,
          e.promptInTarget ? widget.code : widget.meanings,
          reading: e.promptReading,
          hint: e.hint,
          hintCode: widget.meanings,
        ),
        const SizedBox(height: 18),
        for (final (i, option) in e.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Answer(
              key: ValueKey('option-$i'),
              text: option.text,
              reading: option.reading,
              code: e.optionsInTarget ? widget.code : widget.meanings,
              selected: i == chosen,
              color: color(i),
              onTap: widget.checked
                  ? null
                  : () {
                      setState(() => chosen = i);
                      widget.onAnswer(i == e.answer);
                    },
            ),
          ),
      ],
    );
  }
}

class TypeView extends StatelessWidget {
  const TypeView(
    this.exercise,
    this.meanings, {
    super.key,
    required this.checked,
    required this.onAnswer,
    required this.onSubmit,
  });
  final TypeExercise exercise;
  final String meanings;
  final bool checked;
  final ValueChanged<bool?> onAnswer;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Prompt(exercise.prompt, meanings),
      const SizedBox(height: 18),
      TextField(
        key: const ValueKey('type-answer'),
        autofocus: true,
        readOnly: checked,
        // Suggestions would give the answer away.
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.done,
        onChanged: (v) =>
            onAnswer(v.trim().isEmpty ? null : exercise.accepts(v)),
        onSubmitted: (_) => onSubmit(),
        decoration: InputDecoration(hintText: tr('Your answer')),
      ),
      const SizedBox(height: 8),
      Text(
        tr('Hint: {clue}', {'clue': exercise.clue}),
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

class MatchView extends StatefulWidget {
  const MatchView(
    this.exercise,
    this.code,
    this.meanings, {
    super.key,
    required this.onAnswer,
  });
  final MatchExercise exercise;
  final String code, meanings;
  final ValueChanged<bool?> onAnswer;

  @override
  State<MatchView> createState() => _MatchViewState();
}

class _MatchViewState extends State<MatchView> {
  int? left, right;

  /// Places on the left whose meaning was found.
  final found = <int>{};

  /// The last wrong pair, red until the next tap.
  (int, int)? miss;
  bool clean = true;

  void _tap({int? l, int? r}) {
    setState(() {
      miss = null;
      left = l ?? left;
      right = r ?? right;
      if (left == null || right == null) return;
      if (widget.exercise.pairs[left!] == right) {
        found.add(left!);
        HapticFeedback.selectionClick();
      } else {
        clean = false;
        miss = (left!, right!);
        HapticFeedback.heavyImpact();
      }
      left = right = null;
    });
    if (found.length == widget.exercise.left.length) widget.onAnswer(clean);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    final scheme = Theme.of(context).colorScheme;
    Widget word(int i, {required bool onLeft}) {
      final done = onLeft
          ? found.contains(i)
          : found.any((l) => e.pairs[l] == i);
      final chosen = (onLeft ? left : right) == i;
      final missed = (onLeft ? miss?.$1 : miss?.$2) == i;
      return _Answer(
        key: ValueKey('${onLeft ? 'left' : 'right'}-$i'),
        text: onLeft ? e.left[i] : e.right[i],
        code: onLeft ? widget.code : widget.meanings,
        faded: done,
        selected: chosen,
        color: done
            ? scheme.tertiary
            : missed
            ? scheme.error
            : chosen
            ? scheme.secondary
            : null,
        onTap: done ? null : () => onLeft ? _tap(l: i) : _tap(r: i),
      );
    }

    // Row by row, so that a long word keeps both sides level.
    return Column(
      children: [
        for (var i = 0; i < e.left.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: word(i, onLeft: true)),
                  const SizedBox(width: 12),
                  Expanded(child: word(i, onLeft: false)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class OrderView extends StatefulWidget {
  const OrderView(
    this.exercise,
    this.meanings, {
    super.key,
    required this.checked,
    required this.onAnswer,
  });
  final OrderExercise exercise;
  final String meanings;
  final bool checked;
  final ValueChanged<bool?> onAnswer;

  @override
  State<OrderView> createState() => _OrderViewState();
}

class _OrderViewState extends State<OrderView> {
  /// Places in the bank, in the order they were tapped.
  final line = <int>[];

  void _change(void Function() change) {
    setState(change);
    final e = widget.exercise;
    widget.onAnswer(
      line.isEmpty ? null : e.accepts([for (final i in line) e.bank[i].text]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    final scheme = Theme.of(context).colorScheme;
    Widget tile(int i, {bool placed = false}) {
      final used = !placed && line.contains(i);
      return _Answer(
        key: ValueKey('${placed ? 'placed' : 'tile'}-$i'),
        text: e.bank[i].text,
        reading: e.bank[i].reading,
        code: e.code,
        tile: true,
        faded: used,
        onTap: used || widget.checked
            ? null
            : () => _change(() => placed ? line.remove(i) : line.add(i)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Prompt(e.prompt, widget.meanings),
        const SizedBox(height: 18),
        Container(
          constraints: const BoxConstraints(minHeight: 76),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: scheme.outline, width: 2),
            ),
          ),
          child: line.isEmpty
              ? Text(
                  tr('Tap the words in order'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final i in line) tile(i, placed: true)],
                ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [for (var i = 0; i < e.bank.length; i++) tile(i)],
        ),
      ],
    );
  }
}
