import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/widgets.dart';
import '../learn/learn_cubit.dart';
import '../learn/learn_page.dart' show editWord;
import '../safety/safety_repository.dart';
import '../safety/safety_sheets.dart';
import 'friend_chat.dart';

/// When a message was sent: the time today, otherwise the day.
String messageTime(BuildContext context, DateTime at) =>
    DateUtils.isSameDay(at, DateTime.now())
    ? _clock(context, at)
    : displayDay(at);

String _clock(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// A message on its way, or one that could not be sent.
class _Outgoing {
  _Outgoing(this.text);
  final String text;
  final id = newMessageId();
  final at = DateTime.now();
  bool failed = false;
}

/// The chat with one friend. While it is open, new messages arrive by
/// themselves and count as read.
class FriendChatPage extends StatefulWidget {
  const FriendChatPage({super.key, required this.id, this.learn});

  /// The id of the friendship.
  final String id;

  /// Where a long pressed message is saved as a word.
  final LearnCubit? learn;

  @override
  State<FriendChatPage> createState() => _FriendChatPageState();
}

class _FriendChatPageState extends State<FriendChatPage>
    with WidgetsBindingObserver {
  late final FriendChatRepository repository;
  late final ChatInbox? inbox;
  late final LearnCubit? learn;
  final draft = TextEditingController();
  final scroll = ScrollController();

  OpenChat? chat;
  final messages = SplayTreeMap<int, ChatMessage>();
  final outgoing = <_Outgoing>[];
  bool more = false, loadingOlder = false, sending = false, offline = false;

  /// Why the chat could not be opened, or why it is over.
  String? error, ended;

  /// The last message that arrived in order. One the member sent can be newer:
  /// the friend may have written something just before it.
  int _cursor = 0;

  /// Goes up when the page stops listening, so an old answer is ignored.
  int _run = 0;
  int _failures = 0;
  bool _paused = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    repository = context.read<FriendChatRepository>();
    inbox = context.read<ChatInbox?>();
    learn = widget.learn;
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(() {
      if (scroll.position.extentAfter < 400) _loadOlder();
    });
    _listen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    draft.dispose();
    scroll.dispose();
    inbox?.chatClosed(
      widget.id,
      messages.isEmpty ? null : messages[messages.lastKey()],
    );
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Nobody is looking, so nothing may count as read.
      _paused = true;
      _run++;
      _retry?.cancel();
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      if (ended == null) _listen();
    }
  }

  /// Opens the chat, then waits for one message after the other.
  Future<void> _listen() async {
    final run = ++_run;
    _retry?.cancel();
    bool stopped() => !mounted || run != _run;
    if (error != null) setState(() => error = null);
    while (!stopped()) {
      try {
        if (chat == null) {
          final opened = await repository.open(widget.id);
          if (stopped()) return;
          setState(() {
            chat = opened;
            more = opened.more;
            _arrived(opened.messages);
          });
        } else {
          // After a lost connection, an answer at once shows that it is back.
          final news = await repository.follow(
            widget.id,
            _cursor,
            wait: !offline,
          );
          if (stopped()) return;
          if (news.isNotEmpty || offline) {
            setState(() {
              offline = false;
              _arrived(news);
            });
          }
        }
        _failures = 0;
      } on ApiException catch (e) {
        if (stopped()) return;
        if (e.code == 'chat_unavailable') return _end(e);
        if (chat == null) return setState(() => error = e.message);
        setState(() => offline = true);
        _retry = Timer(Duration(seconds: min(15, 3 * ++_failures)), _listen);
        return;
      }
    }
  }

  void _end(ApiException e) => setState(() => ended = e.message);

  void _arrived(List<ChatMessage> news) {
    _keep(news);
    if (news.isNotEmpty) _cursor = max(_cursor, news.last.id);
  }

  void _keep(List<ChatMessage> list) {
    for (final m in list) {
      messages[m.id] = m;
      // It did arrive, even if the answer to sending it was lost.
      if (m.clientId != null) outgoing.removeWhere((o) => o.id == m.clientId);
    }
  }

  Future<void> _loadOlder() async {
    if (!more || loadingOlder || messages.isEmpty) return;
    loadingOlder = true;
    try {
      final page = await repository.older(widget.id, messages.firstKey()!);
      if (!mounted) return;
      setState(() {
        more = page.more;
        _keep(page.messages);
      });
    } on ApiException {
      // Scrolling on tries again.
    } finally {
      loadingOlder = false;
    }
  }

  void _write() {
    final text = draft.text.trim();
    if (text.isEmpty) return;
    draft.clear();
    setState(() => outgoing.add(_Outgoing(text)));
    if (scroll.hasClients) scroll.jumpTo(0);
    _send();
  }

  /// Sends what is waiting, in the order it was written.
  Future<void> _send() async {
    if (sending) return;
    sending = true;
    while (mounted) {
      final next = outgoing.where((o) => !o.failed).firstOrNull;
      if (next == null) break;
      try {
        final sent = await repository.send(widget.id, next.text, next.id);
        if (!mounted) return;
        setState(() {
          outgoing.remove(next);
          _keep([sent]);
        });
        // The connection is back, so there is no need to wait for the retry.
        if (offline) _listen();
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() => next.failed = true);
        if (e.code == 'chat_unavailable') _end(e);
      }
    }
    sending = false;
  }

  void _again(_Outgoing message) {
    setState(() => message.failed = false);
    _send();
  }

  Future<void> _safety(String action) async {
    final repository = context.read<SafetyRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final name = chat!.name, sessionId = chat!.sessionId!;
    if (action == 'block') {
      final done = await confirmBlock(
        context,
        repository: repository,
        sessionId: sessionId,
        name: name,
        friend: true,
      );
      if (done && mounted) context.pop();
      return;
    }
    final outcome = await showReportSheet(
      context,
      repository: repository,
      sessionId: sessionId,
      name: name,
      friend: true,
    );
    if (outcome == null || !mounted) return;
    final blocked = outcome == ReportOutcome.reportedAndBlocked;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          blocked
              ? tr('Report sent and {name} is blocked.', {'name': name})
              : tr('Report sent. Thank you.'),
        ),
      ),
    );
    if (blocked) context.pop();
  }

  void _saveWord(String text) {
    final book = learn;
    if (book == null || book.profile.learning.isEmpty) return;
    editWord(_words.currentContext!, book.target, message: text);
  }

  /// A place below the learner's word list, which the dialog reads.
  final _words = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final chat = this.chat;
    final page = Scaffold(
      key: _words,
      appBar: AppBar(
        titleSpacing: 0,
        title: chat == null
            ? null
            : Row(
                children: [
                  UserAvatar(name: chat.name, url: chat.avatarUrl, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          chat.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
        actions: [
          if (chat?.sessionId != null &&
              ended == null &&
              context.read<SafetyRepository?>() != null)
            PopupMenuButton<String>(
              tooltip: tr('More'),
              onSelected: _safety,
              itemBuilder: (_) => [
                PopupMenuItem(value: 'report', child: Text(tr('Report'))),
                PopupMenuItem(value: 'block', child: Text(tr('Block'))),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: chat == null
            ? Center(
                child: ended != null || error != null
                    ? LoadFailure(
                        message: ended ?? error!,
                        onRetry: ended == null ? _listen : null,
                      )
                    : const CircularProgressIndicator(),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    children: [
                      if (offline && ended == null) _offline(context),
                      Expanded(child: _list(context, chat)),
                      if (ended != null) _over(context) else _composer(context),
                    ],
                  ),
                ),
              ),
      ),
    );
    final book = learn;
    return book == null ? page : BlocProvider.value(value: book, child: page);
  }

  Widget _offline(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        color: scheme.error.withValues(alpha: .12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          tr("Can't reach LinguaLink. Trying again…"),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13),
        ),
      ),
    );
  }

  Widget _over(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
    child: ErrorBanner(ended!),
  );

  Widget _list(BuildContext context, OpenChat chat) {
    final sent = messages.values.toList();
    final count = sent.length + outgoing.length;
    final muted = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final note = Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
      child: Text(
        tr(
          'Messages are encrypted on our server. They are deleted for both of you when you stop being friends.',
        ),
        textAlign: TextAlign.center,
        style: muted,
      ),
    );
    if (count == 0) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              UserAvatar(name: chat.name, url: chat.avatarUrl, size: 72),
              const SizedBox(height: 14),
              Text(
                tr(
                  'Say hello to {name}!\nLong press a message to save a word.',
                  {'name': chat.name},
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
              note,
            ],
          ),
        ),
      );
    }
    DateTime at(int i) =>
        i < sent.length ? sent[i].at : outgoing[i - sent.length].at;
    bool mine(int i) => i >= sent.length || sent[i].mine;

    return ListView.builder(
      reverse: true,
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      // One more at the top: what happens to messages, or older ones loading.
      itemCount: count + 1,
      itemBuilder: (context, index) {
        final i = count - 1 - index;
        if (i < 0) {
          return more
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              : note;
        }
        final newDay = i == 0 || !DateUtils.isSameDay(at(i - 1), at(i));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
                child: Text(
                  _day(at(i)),
                  textAlign: TextAlign.center,
                  style: muted.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(
                top: newDay || mine(i - 1) == mine(i) ? 4 : 12,
              ),
              child: i < sent.length
                  ? _bubble(context, sent[i])
                  : _pending(context, outgoing[i - sent.length]),
            ),
          ],
        );
      },
    );
  }

  static String _day(DateTime at) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(at, now)) return tr('Today');
    if (DateUtils.isSameDay(at, DateUtils.addDaysToDate(now, -1))) {
      return tr('Yesterday');
    }
    return at.year == now.year ? displayDay(at) : displayDate(at);
  }

  Widget _bubble(BuildContext context, ChatMessage m) => _Bubble(
    key: ValueKey('message-${m.id}'),
    mine: m.mine,
    text: m.text ?? tr("This message can't be read any more."),
    unreadable: m.text == null,
    from: m.mine ? tr('You') : chat!.name,
    footer: _clock(context, m.at),
    onLongPress: m.text == null || learn == null
        ? null
        : () => _saveWord(m.text!),
  );

  Widget _pending(BuildContext context, _Outgoing o) => _Bubble(
    key: ValueKey('outgoing-${o.id}'),
    mine: true,
    text: o.text,
    from: tr('You'),
    footer: o.failed ? tr('Not sent. Tap to try again.') : tr('Sending…'),
    failed: o.failed,
    onTap: o.failed && ended == null ? () => _again(o) : null,
  );

  Widget _composer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 8, 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: draft,
            maxLength: 1000,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: tr('Message…'),
              counterText: '',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          tooltip: tr('Send'),
          onPressed: _write,
          icon: const Icon(Icons.send_rounded),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.mine,
    required this.text,
    required this.from,
    required this.footer,
    this.unreadable = false,
    this.failed = false,
    this.onTap,
    this.onLongPress,
  });

  final bool mine, unreadable, failed;
  final String text, from, footer;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = mine ? Colors.white : scheme.onSurface;
    const round = Radius.circular(17), corner = Radius.circular(5);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Semantics(
        label: '$from: $text, $footer',
        excludeSemantics: true,
        button: onTap != null,
        onTap: onTap,
        onLongPress: onLongPress,
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Container(
                constraints: BoxConstraints(
                  maxWidth: min(MediaQuery.sizeOf(context).width, 640) * .76,
                ),
                padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
                decoration: BoxDecoration(
                  color: mine
                      ? const Color(0xff7e22ce)
                      : scheme.surfaceContainer,
                  border: mine ? null : Border.all(color: scheme.outline),
                  borderRadius: BorderRadius.only(
                    topLeft: round,
                    topRight: round,
                    bottomLeft: mine ? round : corner,
                    bottomRight: mine ? corner : round,
                  ),
                ),
                // The text starts on the left and the time ends on the right,
                // in a bubble as wide as the longer of the two.
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          color: color,
                          fontStyle: unreadable ? FontStyle.italic : null,
                        ),
                      ),
                      if (!failed)
                        Text(
                          footer,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 11,
                            color: mine
                                ? const Color(0xffe9d5ff)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (failed)
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: 4),
                  child: Text(
                    footer,
                    style: TextStyle(fontSize: 12, color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
