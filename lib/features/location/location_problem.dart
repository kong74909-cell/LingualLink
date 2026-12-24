import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/widgets/widgets.dart';
import 'locator.dart';

/// Why the location could not be used, with the settings that help.
class LocationProblemBanner extends StatelessWidget {
  const LocationProblemBanner(this.problem, {super.key, this.instead});
  final LocationProblem problem;

  /// What the member can do without it.
  final String? instead;

  @override
  Widget build(BuildContext context) => ErrorBanner(
    [
      switch (problem) {
        LocationProblem.refused => tr('LinguaLink may not use your location.'),
        LocationProblem.blocked => tr(
          'Location is turned off for LinguaLink. Allow it in Settings.',
        ),
        LocationProblem.off => tr(
          'Location is turned off on this phone. Turn it on and try again.',
        ),
        LocationProblem.notFound => tr(
          'Your phone could not find its location. Try again near a window.',
        ),
        LocationProblem.approximate => tr(
          'Your phone could not find its approximate location. Allow precise '
          'location in Settings and try again.',
        ),
        LocationProblem.unknownArea => tr(
          'Your area could not be looked up. Check your connection and try '
          'again.',
        ),
      },
      ?instead,
    ].join(' '),
    action: switch (problem) {
      LocationProblem.blocked ||
      LocationProblem.off ||
      LocationProblem.approximate => TextButton(
        onPressed: () => context.read<Locator>().openSettings(problem),
        child: Text(tr('Open settings')),
      ),
      _ => null,
    },
  );
}
