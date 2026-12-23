import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/widgets/widgets.dart';
import 'safety_repository.dart';

/// What the user did from the report sheet.
enum ReportOutcome { reported, reportedAndBlocked }

/// The report form as a bottom sheet. Returns null if the user closed it.
Future<ReportOutcome?> showReportSheet(
  BuildContext context, {
  required SafetyRepository repository,
  required String sessionId,
  required String name,
  bool friend = false,
}) => showModalBottomSheet<ReportOutcome>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ReportSheet(
    repository: repository,
    sessionId: sessionId,
    name: name,
    friend: friend,
  ),
);

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.repository,
    required this.sessionId,
    required this.name,
    required this.friend,
  });
  final SafetyRepository repository;
  final String sessionId, name;

  /// Reported from the chat with a friend instead of after a call.
  final bool friend;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final details = TextEditingController();
  String? reason;
  bool block = true, sending = false;
  String? error;

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (reason == null || sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.repository.report(
        sessionId: widget.sessionId,
        reason: reason!,
        details: details.text,
        block: block,
      );
      if (mounted) {
        Navigator.pop(
          context,
          block ? ReportOutcome.reportedAndBlocked : ReportOutcome.reported,
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                tr('Report {name}', {'name': widget.name}),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.friend
                  ? tr(
                      "Your report goes to the LinguaLink team. {name} isn't "
                      "told who reported them. The team doesn't see your "
                      'messages, so add anything they should know.',
                      {'name': widget.name},
                    )
                  : tr(
                      "Your report goes to the LinguaLink team. {name} isn't "
                      'told who reported them. Chat, audio and video are never '
                      'recorded, so add anything the team should know.',
                      {'name': widget.name},
                    ),
              style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            RadioGroup<String>(
              groupValue: reason,
              onChanged: (value) => setState(() => reason = value),
              child: Column(
                children: [
                  for (final (code, label) in reportReasons)
                    RadioListTile<String>(
                      key: ValueKey('reason-$code'),
                      value: code,
                      enabled: !sending,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr(label)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: details,
              enabled: !sending,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: tr('What happened? (optional)'),
              ),
            ),
            CheckboxListTile(
              value: block,
              onChanged: sending ? null : (v) => setState(() => block = v!),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(tr('Also block {name}', {'name': widget.name})),
              subtitle: Text(
                widget.friend
                    ? tr(
                        'You stop being friends, and your messages are deleted.',
                      )
                    : tr("You won't be matched with each other again."),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(error!, style: TextStyle(color: scheme.error)),
              ),
            const SizedBox(height: 6),
            PrimaryButton(
              label: tr('Send report'),
              loading: sending,
              onPressed: reason == null ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks before blocking. Returns true once the block is saved.
Future<bool> confirmBlock(
  BuildContext context, {
  required SafetyRepository repository,
  required String sessionId,
  required String name,
  bool friend = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Block {name}?', {'name': name})),
      content: Text(
        [
          if (friend)
            tr('You stop being friends, and your messages are deleted.'),
          tr(
            "You won't be matched with each other again, and {name} isn't told. "
            'You can unblock them in Profile → Privacy & safety.',
            {'name': name},
          ),
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Block')),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  try {
    await repository.block(sessionId);
    messenger.showSnackBar(
      SnackBar(content: Text(tr('{name} is blocked.', {'name': name}))),
    );
    return true;
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}
