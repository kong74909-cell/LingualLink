import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/widgets/widgets.dart';
import '../onboarding/data/countries.dart';
import 'location_problem.dart';
import 'locator.dart';

/// The country of a profile, found with the phone's location when the member
/// taps the field. Only the country leaves this widget, never the position.
///
/// A list to choose from appears after the phone could not tell, because
/// nobody can finish signing up without a country.
class CountryField extends StatefulWidget {
  const CountryField({
    super.key,
    required this.country,
    required this.onChanged,
  });

  /// In English, as in [countries]. Empty when there is none yet.
  final String country;
  final ValueChanged<String> onChanged;

  @override
  State<CountryField> createState() => _CountryFieldState();
}

class _CountryFieldState extends State<CountryField> {
  late final _text = TextEditingController(text: tr(widget.country));
  bool _busy = false;
  LocationProblem? _problem;

  @override
  void didUpdateWidget(CountryField old) {
    super.didUpdateWidget(old);
    if (old.country != widget.country && !_busy) {
      _text.text = tr(widget.country);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
      // Makes room for the hint, which says what is going on.
      _text.text = '';
    });
    String? found;
    LocationProblem? problem;
    try {
      found = (await context.read<Locator>().locateArea()).country;
    } on LocationException catch (e) {
      problem = e.problem;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
      _text.text = tr(found ?? widget.country);
    });
    if (found != null) widget.onChanged(found);
  }

  Future<void> _choose() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CountrySheet(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _problem = null;
      _text.text = tr(picked);
    });
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: tr('Country'),
        fieldKey: const ValueKey('about-country'),
        controller: _text,
        hint: _busy
            ? tr('Finding your country…')
            : tr('Tap to find your country'),
        readOnly: true,
        onTap: _find,
        suffix: _busy
            ? const Center(
                widthFactor: 1,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            : const Icon(Icons.my_location_rounded),
      ),
      if (_problem case final problem?) ...[
        const SizedBox(height: 12),
        LocationProblemBanner(problem),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('country-list'),
            onPressed: _choose,
            icon: const Icon(Icons.list_rounded, size: 20),
            label: Text(tr('Choose from a list')),
          ),
        ),
      ] else ...[
        const SizedBox(height: 8),
        Text(
          tr(
            'Your phone’s location is used once, when you tap here. Only the '
            'country is saved, and partners see it when you match.',
          ),
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet();
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = countries
        .where(
          (c) => '$c ${tr(c)}'.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Search countries'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: matches.isEmpty
                ? Center(child: Text(tr('No country matches that search.')))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(tr(matches[i])),
                      onTap: () => Navigator.pop(context, matches[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
