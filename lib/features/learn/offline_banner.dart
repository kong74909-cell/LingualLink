import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/validation/validators.dart';
import 'learn_cubit.dart';

/// Above the tabs while the API cannot be reached: how old the content is and
/// what is still to be uploaded. Takes no space while everything is saved.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final at = book.savedAt;
    final waiting = book.waiting > 0 && (book.offline || !book.busy);
    final lines = [
      if (book.offline && at != null)
        tr(
          "Can't reach LinguaLink. Showing what was saved on {date}, {time}.",
          {
            'date': displayDay(at),
            'time': TimeOfDay.fromDateTime(at).format(context),
          },
        ),
      if (waiting) tr('Waiting to upload: {n}', {'n': book.waiting}),
      if (book.refused case final why?)
        tr('Something you did offline could not be saved. {error}', {
          'error': tr(why),
        }),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('offline-banner'),
        width: double.infinity,
        color: scheme.surfaceContainerHighest,
        padding: const EdgeInsets.fromLTRB(22, 6, 10, 6),
        child: Row(
          children: [
            Icon(
              book.offline
                  ? Icons.cloud_off_rounded
                  : Icons.cloud_upload_outlined,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                lines.join('\n'),
                style: const TextStyle(fontSize: 13, height: 1.35),
              ),
            ),
            if (book.offline || waiting)
              TextButton(onPressed: book.reconnect, child: Text(tr('Retry')))
            else
              TextButton(onPressed: book.dismissRefused, child: Text(tr('OK'))),
          ],
        ),
      ),
    );
  }
}

/// Under the result of a lesson that is only on this phone so far.
class SavedOnPhone extends StatelessWidget {
  const SavedOnPhone({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.watch<LearnCubit>().waiting == 0) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        tr('Saved on this phone. It uploads when you are back online.'),
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}
