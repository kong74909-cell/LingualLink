import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';

/// "Step 3 of 7", the step title and one line of help. The progress bar sits
/// above it in the FlowTopBar.
class StepHeader extends StatelessWidget {
  const StepHeader({
    super.key,
    required this.step,
    required this.of,
    required this.title,
    required this.subtitle,
    this.section = false,
  });

  final int step;
  final int of;
  final String title;
  final String subtitle;

  /// Counts sections of the profile instead of sign-up steps.
  final bool section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final place = tr(
      section ? 'Section {n} of {total}' : 'Step {n} of {total}',
      {'n': step, 'total': of},
    );
    return Semantics(
      header: true,
      label: '$place. $title',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              place,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scheme.tertiary,
              ),
            ),
            const SizedBox(height: 8),
            Text(title, style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
