import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../notifications/notices.dart';
import 'safety_repository.dart';

/// The warnings the signed-in member has not confirmed yet, the oldest first.
class Warnings extends Cubit<List<MemberWarning>> {
  Warnings(this._safety) : super(const []);

  final SafetyRepository? _safety;
  String? _member;

  /// The API could not be asked the last time.
  bool _missed = false;

  /// Confirmed since the app started: an answer that was already on its way
  /// must not show them again. [_unsent] are those the API has not heard about.
  final _confirmed = <String>{}, _unsent = <String>{};

  /// Someone can use the app, or nobody can when [member] is null.
  Future<void> memberChanged(String? member) async {
    if (member == _member) return;
    _member = member;
    emit(const []);
    await refresh();
  }

  Future<void> refresh() async {
    final member = _member;
    final safety = _safety;
    if (member == null || safety == null) return;
    try {
      for (final id in [..._unsent]) {
        await _send(safety, id);
      }
      final waiting = await safety.warnings();
      if (isClosed || member != _member) return;
      _missed = false;
      emit([
        for (final w in waiting)
          if (!_confirmed.contains(w.id)) w,
      ]);
    } on ApiException {
      _missed = true;
    }
  }

  /// The API answered something else: catch up on what it missed.
  void reconnected() {
    if (_missed || _unsent.isNotEmpty) refresh();
  }

  /// "I understand". It closes at once, also without a connection, and the
  /// API hears about it as soon as it can be reached.
  Future<void> confirm(String id) async {
    final safety = _safety;
    if (safety == null) return;
    _confirmed.add(id);
    _unsent.add(id);
    emit([
      for (final w in state)
        if (w.id != id) w,
    ]);
    try {
      await _send(safety, id);
    } on ApiException {
      // Sent again with the next refresh.
    }
  }

  Future<void> _send(SafetyRepository safety, String id) async {
    try {
      await safety.confirmWarning(id);
    } on ApiException catch (e) {
      if (e.isConnectionProblem) rethrow;
      // Refused: asking again would not change that.
    }
    _unsent.remove(id);
  }
}

/// One warning over all tabs. It has no way out but the button.
class WarningPage extends StatelessWidget {
  const WarningPage(this.warning, {super.key});
  final MemberWarning warning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: PageBody(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 52,
                    color: scheme.error,
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(
                      tr('A warning from the moderators'),
                      style: Theme.of(context).textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      'You did something that breaks the community guidelines. '
                      'If it happens again, your account can be suspended.',
                    ),
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                  const SizedBox(height: 24),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (reasonForMember(warning.reason) case final reason?)
                          FactRow(tr('Reason'), reason),
                        FactRow(tr('Date'), displayDate(warning.sentAt)),
                        const SizedBox(height: 4),
                        Text(
                          tr('Message from the moderators'),
                          style: muted.copyWith(fontSize: 12.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          warning.message,
                          style: const TextStyle(height: 1.4),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => showGuidelines(context),
                          child: Text(tr('Community guidelines')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  PrimaryButton(
                    label: tr('I understand'),
                    onPressed: () {
                      final notices = context.read<Notices>();
                      // It is under the bell too, and no longer new there.
                      context
                          .read<Warnings>()
                          .confirm(warning.id)
                          .then((_) => notices.refresh());
                    },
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
