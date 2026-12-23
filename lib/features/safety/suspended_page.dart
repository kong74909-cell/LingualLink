import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import 'safety_repository.dart';

/// The only page a suspended member can open: why and until when, and one
/// appeal for each suspension.
class SuspendedPage extends StatefulWidget {
  const SuspendedPage({super.key});

  @override
  State<SuspendedPage> createState() => _SuspendedPageState();
}

class _SuspendedPageState extends State<SuspendedPage> {
  final _message = TextEditingController();
  late final _safety = context.read<SafetyRepository>();
  late final AppLifecycleListener _lifecycle;
  Suspension? _suspension;

  /// Whether the API has answered; without a suspension it is over by then.
  bool _known = false;
  bool _checking = false, _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // It may have ended, or been decided, while the app was in the background.
    _lifecycle = AppLifecycleListener(onResume: () => _check(quiet: _known));
    _check();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _message.dispose();
    super.dispose();
  }

  /// [quiet] leaves the page as it is when the API cannot be reached.
  Future<void> _check({bool quiet = false}) async {
    if (_checking || _sending) return;
    setState(() {
      _checking = true;
      if (!quiet) _error = null;
    });
    try {
      final suspension = await _safety.suspension();
      if (mounted) _show(suspension);
    } on ApiException catch (e) {
      if (mounted && !quiet) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _show(Suspension? suspension) => setState(() {
    _suspension = suspension;
    _known = true;
    _error = null;
  });

  Future<void> _send() async {
    if (_sending || _message.text.trim().isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final suspension = await _safety.appeal(_message.text.trim());
      if (mounted) _show(suspension);
    } on ApiException catch (e) {
      if (!mounted) return;
      _sending = false;
      // Already sent, lifted or replaced meanwhile: show how it is now.
      if (e.status == 409) return _check();
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.read<SessionCubit>();
    final suspension = _suspension;
    final over = _known && suspension == null;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: PageBody(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    over ? Icons.check_circle_outline : Icons.block_rounded,
                    size: 52,
                    color: over ? scheme.primary : scheme.error,
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(
                      over
                          ? tr('Your suspension is over')
                          : tr('Your account is suspended'),
                      style: Theme.of(context).textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    over
                        ? tr('Welcome back. You can match and chat again.')
                        : _known && suspension!.endsAt == null
                        ? tr(
                            'A moderator suspended this account for breaking '
                            'the community guidelines. You cannot match or '
                            'chat any more.',
                          )
                        : tr(
                            'A moderator suspended this account for breaking '
                            'the community guidelines. You cannot match or '
                            'chat until the suspension ends.',
                          ),
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                  const SizedBox(height: 24),
                  if (suspension != null) ...[
                    _Facts(suspension),
                    const SizedBox(height: 24),
                    if (suspension.appeal case final appeal?)
                      _SentAppeal(appeal)
                    else if (suspension.canAppeal)
                      ..._form(muted),
                    const SizedBox(height: 16),
                  ],
                  if (_error != null) ...[
                    ErrorBanner(_error!),
                    const SizedBox(height: 16),
                  ],
                  if (over)
                    PrimaryButton(
                      label: tr('Continue'),
                      onPressed: session.loadProfile,
                    )
                  else ...[
                    OutlinedButton(
                      onPressed: _checking || _sending ? null : _check,
                      child: Text(
                        _checking ? tr('Checking…') : tr('Check again'),
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: _sending ? null : session.signOut,
                      child: Text(tr('Log out')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _form(TextStyle muted) => [
    Semantics(
      header: true,
      child: Text(
        tr('Think this is a mistake?'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ),
    const SizedBox(height: 6),
    Text(
      tr('Tell the moderators why. You can appeal each suspension once.'),
      style: muted,
    ),
    const SizedBox(height: 12),
    TextField(
      key: const ValueKey('appeal-message'),
      controller: _message,
      enabled: !_sending,
      maxLength: 1000,
      minLines: 4,
      maxLines: 8,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: tr('Why should this decision change?'),
      ),
    ),
    const SizedBox(height: 8),
    PrimaryButton(
      label: tr('Send appeal'),
      loading: _sending,
      onPressed: _message.text.trim().isEmpty ? null : _send,
    ),
  ];
}

/// As in the report form, except for the one that says nothing on its own.
String? _reasonFor(String? reason) {
  if (reason == 'other') return tr('Breaking the community guidelines');
  for (final (code, label) in reportReasons) {
    if (code == reason) return tr(label);
  }
  return null;
}

/// Why, since when and until when.
class _Facts extends StatelessWidget {
  const _Facts(this.suspension);
  final Suspension suspension;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ends = suspension.endsAt;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, value) in [
            if (_reasonFor(suspension.reason) case final reason?)
              (tr('Reason'), reason),
            if (suspension.since case final since?)
              (tr('Suspended on'), displayDate(since)),
            (
              tr('Ends'),
              ends == null
                  ? tr('No end date')
                  : tr('{date}, {time}', {
                      'date': displayDate(ends),
                      'time': displayTime(context, ends),
                    }),
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      label,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Text(
                      value,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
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
    );
  }
}

/// The appeal that was sent and what became of it.
class _SentAppeal extends StatelessWidget {
  const _SentAppeal(this.appeal);
  final Appeal appeal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    Widget quote(String label, String text) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted.copyWith(fontSize: 12.5)),
          const SizedBox(height: 4),
          Text(text, style: const TextStyle(height: 1.4)),
        ],
      ),
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                appeal.rejected ? Icons.gavel_rounded : Icons.schedule_rounded,
                size: 20,
                color: scheme.tertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  appeal.rejected
                      ? tr('Your appeal was not accepted')
                      : tr('Your appeal is being reviewed'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            appeal.rejected
                ? tr('Reviewed on {date}. The suspension stays in place.', {
                    'date': displayDate(appeal.reviewedAt ?? appeal.sentAt),
                  })
                : tr('Sent on {date}. The decision will show here.', {
                    'date': displayDate(appeal.sentAt),
                  }),
            style: muted,
          ),
          if (appeal.reply case final reply? when appeal.rejected)
            quote(tr('Reply from the moderators'), reply),
          quote(tr('What you wrote'), appeal.message),
        ],
      ),
    );
  }
}
