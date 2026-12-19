import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/widgets.dart';
import '../learn/learn_cubit.dart';
import '../learn/learn_page.dart';
import '../learn/catalog.dart';
import '../match/match_controller.dart';
import '../profile/data/models.dart';
import 'session_summary.dart';
import 'video_call.dart';

class CallPage extends StatefulWidget {
  const CallPage({super.key, required this.controller, required this.onEnd});
  final MatchController controller;

  /// Called once when the call ends, by either person.
  final void Function(CallSummary summary) onEnd;
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> with WidgetsBindingObserver {
  late final video = VideoCall(widget.controller);
  late final info = widget.controller.state;
  late final partner = info['partner'] as Json;
  late final String name =
      partner['nickname'] as String? ?? tr('LinguaLink member');
  late final StreamSubscription<Json> subscription;
  late final StreamSubscription<Json> states;
  late final int wordsBefore;
  bool ended = false;
  final draft = TextEditingController();
  final messages = <Json>[];
  final scroll = ScrollController();
  late final Timer ticker;
  bool chat = true, sending = false;
  int unread = 0;
  String? sendError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    subscription = widget.controller.events.listen(_receive);
    wordsBefore = context.read<LearnCubit>().added;
    // The partner hung up, or the match expired.
    states = widget.controller.stream.listen((data) {
      if (data['state'] != 'confirmed') {
        end(partnerLeft: data['state'] == 'left');
      }
    });
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (video.connected) setState(() {});
    });
  }

  void _receive(Json event) {
    if (!mounted) return;

    if (event['type'] == 'chat') {
      setState(() {
        messages.add(event);
        if (messages.length > 200) messages.removeAt(0);
        if (!chat && event['mine'] != true) unread++;
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    } else {
      video.receive(event);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) video.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.cancel();
    subscription.cancel();
    states.cancel();
    video.dispose();
    draft.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = draft.text.trim();
    if (text.isEmpty || sending) return;
    setState(() {
      sending = true;
      sendError = null;
    });
    try {
      await widget.controller.send({'type': 'chat', 'text': text});
      if (mounted && draft.text.trim() == text) draft.clear();
    } catch (_) {
      if (mounted) {
        setState(() => sendError = tr('Message not sent. Try again.'));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  /// The mission both partners chose, or the first published one.
  Lesson? get lesson =>
      context.read<LearnCubit>().mission(info['lesson'] as String?);

  /// The learning language this call practises, if the user has one.
  LanguageSkill? get skill {
    final book = context.read<LearnCubit>();
    if (book.profile.learning.isEmpty) return null;
    return book.profile.learning
            .where((skill) => (info['languages'] as List).contains(skill.name))
            .firstOrNull ??
        book.target;
  }

  void mission() {
    final target = skill, current = lesson;
    if (target != null && current != null) {
      openMission(context, current, target, inCall: true);
    }
  }

  void end({bool partnerLeft = false}) {
    if (ended) return;
    ended = true;
    video.elapsed.stop();
    widget.onEnd(
      CallSummary(
        partner: partner,
        sessionId: info['sessionId'] as String?,
        connected: video.elapsed.elapsed,
        lesson: lesson,
        skill: skill,
        wordsAdded: context.read<LearnCubit>().added - wordsBefore,
        partnerLeft: partnerLeft,
      ),
    );
  }

  void toggleChat() {
    FocusScope.of(context).unfocus();
    setState(() {
      chat = !chat;
      unread = 0;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Back ends the call and shows the summary, like End call.
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) end();
    },
    child: Scaffold(
      backgroundColor: Palette.ink,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: video,
          builder: (context, _) => LayoutBuilder(
            builder: (context, size) {
              final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
              if (size.maxHeight < 280 && chat) {
                return SingleChildScrollView(
                  child: SizedBox(height: 280, child: _chat()),
                );
              }
              final sheetHeight = keyboard
                  ? size.maxHeight * .77
                  : (size.maxHeight * .38).clamp(155.0, 330.0);
              return Column(
                children: [
                  Expanded(child: _stage()),
                  Container(
                    decoration: const BoxDecoration(
                      color: Palette.darkCard,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    child: Column(
                      children: [
                        if (chat) SizedBox(height: sheetHeight, child: _chat()),
                        if (!keyboard || !chat) _controls(),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _stage() {
    final elapsed = video.elapsed.elapsed;
    final time =
        '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final languages = info['languages'] as List;
    final language = languages[(elapsed.inMinutes ~/ 5) % languages.length];
    const fit = RTCVideoViewObjectFit.RTCVideoViewObjectFitCover;
    Widget badge(String text, bool bright) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bright ? Palette.lime : Palette.ink,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: bright ? Palette.ink : Colors.white,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, size) {
        final compact =
            size.maxHeight < 190 &&
            (video.joined || MediaQuery.viewInsetsOf(context).bottom > 0);
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff7846a9), Color(0xff342951)],
                ),
              ),
            ),
            if (video.connected && video.remote.srcObject != null)
              RTCVideoView(video.remote, objectFit: fit)
            else if (!compact)
              Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: video.joined ? 94 : 24,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UserAvatar(
                          name: name,
                          url: partner['avatarUrl'] as String?,
                          size: size.maxHeight < 220 ? 30 : 70,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          video.status,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!video.joined) ...[
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: video.joining
                                ? null
                                : () async {
                                    FocusScope.of(context).unfocus();
                                    await video.join();
                                    if (mounted && video.joined) {
                                      setState(() => chat = false);
                                    }
                                  },
                            child: Text(tr('Join video')),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: badge('$name · $time', false)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: badge(
                      tr('Now: {language}', {
                        'language': tr(language as String),
                      }),
                      true,
                    ),
                  ),
                ],
              ),
            ),
            if (!compact && video.joined)
              Positioned(
                bottom: 12,
                right: 16,
                width: 88,
                height: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: ColoredBox(
                    color: const Color(0xff24213b),
                    child: video.camera
                        ? RTCVideoView(
                            video.local,
                            mirror: video.front,
                            objectFit: fit,
                          )
                        : Center(
                            child: Text(
                              tr('You'),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                  ),
                ),
              ),
            if (!compact && !chat)
              Positioned(
                left: 16,
                bottom: 16,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: Palette.ink,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: mission,
                  child: Text(tr('View mission')),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _chat() => Theme(
    data: buildLinguaTheme(Brightness.dark),
    child: Material(
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Column(
          children: [
            Container(
              height: 4,
              width: 42,
              decoration: BoxDecoration(
                color: Palette.darkMuted,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('LIVE CHAT'),
                    style: const TextStyle(
                      color: Color(0xffdab5ff),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: mission,
                  child: Text(
                    tr('View mission'),
                    style: const TextStyle(color: Palette.lime),
                  ),
                ),
                TextButton(
                  onPressed: toggleChat,
                  child: Text(
                    tr('Close'),
                    style: const TextStyle(color: Palette.lime),
                  ),
                ),
              ],
            ),
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: Text(
                        tr(
                          'Say hello to {name}!\nLong press a message to save a word.',
                          {'name': name},
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Palette.darkMuted,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : ListView.builder(
                      reverse: true,
                      controller: scroll,
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final event = messages[messages.length - index - 1];
                        final mine = event['mine'] == true;
                        return Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: GestureDetector(
                            onLongPress: () {
                              final book = context.read<LearnCubit>();
                              if (book.profile.learning.isEmpty) return;
                              final skill =
                                  book.profile.learning
                                      .where(
                                        (s) => (info['languages'] as List)
                                            .contains(s.name),
                                      )
                                      .firstOrNull ??
                                  book.target;
                              editWord(
                                context,
                                skill,
                                message: event['text'] as String,
                              );
                            },
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * .72,
                              ),
                              margin: const EdgeInsets.only(bottom: 7),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: mine
                                    ? const Color(0xff7e22ce)
                                    : Palette.darkSurface,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Text(
                                event['text'] as String,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (sendError != null)
              Text(
                sendError!,
                style: const TextStyle(color: Palette.darkError),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: draft,
                    maxLength: 1000,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(),
                    decoration: InputDecoration(
                      hintText: tr('Message…'),
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: sending ? null : send,
                  child: Text(
                    sending ? '…' : tr('Send'),
                    style: const TextStyle(color: Palette.lime),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _controls() {
    Widget control(
      String label,
      String? asset,
      VoidCallback? tap, {
      bool off = false,
      bool end = false,
    }) => Expanded(
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: tap,
          child: Column(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: end
                    ? const Color(0xfff02945)
                    : off
                    ? Colors.white
                    : const Color(0xff34343e),
                child: asset == null
                    ? Icon(
                        Icons.cameraswitch_outlined,
                        color: tap == null ? Colors.white38 : Colors.white,
                        size: 21,
                      )
                    : SvgPicture.asset(
                        'assets/design/$asset.svg',
                        width: 21,
                        height: 21,
                        colorFilter: ColorFilter.mode(
                          tap == null
                              ? Colors.white38
                              : off
                              ? Palette.ink
                              : Colors.white,
                          BlendMode.srcIn,
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 11),
      child: Row(
        children: [
          control(
            video.mic ? tr('Mic') : tr('Muted'),
            '2993294b7b05e583',
            video.joined ? video.toggleMic : null,
            off: !video.mic,
          ),
          control(
            video.camera ? tr('Camera') : tr('Cam off'),
            '1e46dd5c14cd1933',
            video.joined ? video.toggleCamera : null,
            off: !video.camera,
          ),
          control(tr('End call'), 'f0d4deda2a0e5324', end, end: true),
          control(
            unread > 0 ? tr('Chat ({n})', {'n': unread}) : tr('Chat'),
            '59fd865deeb0b784',
            toggleChat,
            off: chat,
          ),
          control(
            tr('Flip'),
            null,
            video.joined && video.camera ? video.flip : null,
          ),
        ],
      ),
    );
  }
}
