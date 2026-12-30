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
import '../auth/session/session_cubit.dart';
import '../location/member_location.dart';
import '../location/partner_place.dart';

/// What can be open below the videos.
enum _Panel { chat, mission }

class CallPage extends StatefulWidget {
  const CallPage({super.key, required this.controller, required this.onEnd});
  final MatchController controller;

  /// Called once when the call ends, by either person.
  final void Function(CallSummary summary) onEnd;
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final video = VideoCall(widget.controller);
  late final info = widget.controller.state;
  late final partner = info['partner'] as Json;
  late final String name =
      partner['nickname'] as String? ?? tr('LinguaLink member');
  late final place = PartnerPlace(partner).label ?? '';

  /// The member's own place, as the partner sees it.
  late final myPlace = switch (context.read<SessionCubit?>()?.state.profile) {
    final me? => me.location?.label ?? countryLabel(me.country ?? '').trim(),
    null => '',
  };
  late final StreamSubscription<Json> subscription;
  late final StreamSubscription<Json> states;
  late final int wordsBefore;
  bool ended = false;
  final draft = TextEditingController();
  final messages = <Json>[];
  final scroll = ScrollController();
  late final Timer ticker;
  bool sending = false;
  String? sendError;

  /// What is open below the videos, or null when they have all the room.
  _Panel? panel = _Panel.chat;

  /// The panel that was opened last. It is still drawn while it slides away.
  _Panel shown = _Panel.chat;

  /// What the mission took the place of, to go back to.
  _Panel? beforeMission;

  bool get chatOpen => panel == _Panel.chat;
  bool get missionOpen => panel == _Panel.mission;

  /// Messages from the partner that came while the chat was closed.
  int unread = 0;

  /// How far the panel is pulled down: 0 is open, 1 is out of sight.
  late final pull = AnimationController(vsync: this, duration: _slide);

  /// The videos: 0 is side by side above the panel, 1 is without it.
  late final spread = AnimationController(vsync: this, duration: _slide);
  static const _slide = Duration(milliseconds: 250);

  /// How many pixels the panel moves until it is out of sight.
  double _way = 1;

  void show(_Panel? next) {
    if (next != _Panel.chat) FocusScope.of(context).unfocus();
    setState(() {
      if (next == _Panel.mission && !missionOpen) beforeMission = panel;
      if (next != null) shown = next;
      if (next == _Panel.chat) unread = 0;
      panel = next;
    });
    _settle(pull, next == null ? 1 : 0);
    _settle(spread, next == null ? 1 : 0);
  }

  void _settle(AnimationController part, double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      part.value = target;
    } else {
      part.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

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
        if (!chatOpen && event['mine'] != true) unread++;
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    } else {
      video.receive(event);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) video.pause();
    if (state == AppLifecycleState.resumed) video.resume();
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
    pull.dispose();
    spread.dispose();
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

  void toggleMission() => show(missionOpen ? beforeMission : _Panel.mission);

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

  @override
  Widget build(BuildContext context) => PopScope(
    // Back closes the mission first. Otherwise it ends the call and shows the
    // summary, like End call.
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      missionOpen ? toggleMission() : end();
    },
    child: Scaffold(
      backgroundColor: Palette.ink,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: video,
          builder: (context, _) => LayoutBuilder(
            builder: (context, size) {
              // The Scaffold consumes the bottom inset in its body. Read it
              // from the page context, before that inset is removed.
              final keyboard = MediaQuery.viewInsetsOf(this.context).bottom > 0;
              if (panel != null && keyboard && size.maxHeight < 165) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(height: 200, child: _lower()),
                );
              }
              // Leave room for the message history and composer on a small
              // screen when the keyboard is open.
              final panelOnly =
                  panel != null && keyboard && size.maxHeight < 310;
              return Column(
                children: [
                  if (!panelOnly) _callHeader(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: panelOnly ? _lower() : _stage(),
                    ),
                  ),
                  if (!keyboard) _controls(),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _callHeader() {
    final elapsed = video.elapsed.elapsed;
    final time =
        '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final languages = info['languages'] as List;
    final language = languages.isEmpty
        ? null
        : languages[(elapsed.inMinutes ~/ 5) % languages.length];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: video.connected ? Palette.lime : Palette.darkMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(time, style: const TextStyle(color: Colors.white)),
          const SizedBox(width: 10),
          if (language != null)
            Expanded(
              child: Text(
                tr('Now: {language}', {'language': tr(language as String)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Palette.lime,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            )
          else
            const Spacer(),
          TextButton(
            onPressed: missionOpen || (lesson != null && skill != null)
                ? toggleMission
                : null,
            style: TextButton.styleFrom(foregroundColor: Palette.lime),
            child: Text(missionOpen ? tr('Hide mission') : tr('View mission')),
          ),
        ],
      ),
    );
  }

  /// The two videos, and the chat or the mission below them. The partner and
  /// local preview always have separate, equally sized video panels: the local
  /// camera never covers the partner's video. They are side by side above the
  /// panel, and one above the other once it is closed.
  Widget _stage() {
    const gap = 8.0;
    final partnerVideo = _partnerVideo(), ownVideo = _ownVideo();
    final lower = _lower();
    return LayoutBuilder(
      builder: (context, box) {
        final Size(width: w, height: h) = box.biggest;
        Rect left(double height) => Rect.fromLTWH(0, 0, (w - gap) / 2, height);
        Rect right(double height) => left(height).translate((w + gap) / 2, 0);
        final top = (h - gap) * .4, half = (h - gap) / 2;
        // Two short, wide panels would only make the videos smaller.
        final wide = w > h;
        final lowerTop = top + gap;
        _way = h - lowerTop;
        return AnimatedBuilder(
          animation: Listenable.merge([pull, spread]),
          builder: (context, _) => Stack(
            children: [
              Positioned.fromRect(
                rect: Rect.lerp(
                  left(top),
                  wide ? left(h) : Rect.fromLTWH(0, 0, w, half),
                  spread.value,
                )!,
                child: partnerVideo,
              ),
              Positioned.fromRect(
                rect: Rect.lerp(
                  right(top),
                  wide ? right(h) : Rect.fromLTWH(0, half + gap, w, half),
                  spread.value,
                )!,
                child: ownVideo,
              ),
              // Still there while a finger holds it all the way down.
              if (panel != null || pull.value < 1)
                Positioned(
                  left: 0,
                  right: 0,
                  top: lowerTop + _way * pull.value,
                  height: _way,
                  child: lower,
                ),
            ],
          ),
        );
      },
    );
  }

  static const _fit = RTCVideoViewObjectFit.RTCVideoViewObjectFitContain;

  Widget _partnerVideo() {
    final ready =
        video.peerCamera && video.connected && video.remote.srcObject != null;
    return _videoPanel(
      key: const ValueKey('partnerVideo'),
      label: name,
      place: place,
      muted: !video.peerMic,
      cameraOff: !video.peerCamera,
      child: ready
          ? RTCVideoView(video.remote, objectFit: _fit)
          : _videoPlaceholder(
              icon: video.peerCamera
                  ? Icons.person_outline_rounded
                  : Icons.videocam_off_outlined,
              status: video.peerCamera ? video.status : tr('Cam off'),
              avatar: video.peerCamera,
            ),
    );
  }

  Widget _ownVideo() => _videoPanel(
    key: const ValueKey('localVideo'),
    label: tr('You'),
    place: myPlace,
    muted: video.joined && !video.mic,
    cameraOff: video.joined && !video.camera,
    child: video.joined && video.camera && !video.opening
        ? RTCVideoView(video.local, mirror: video.front, objectFit: _fit)
        : _videoPlaceholder(
            icon: video.opening
                ? Icons.videocam_outlined
                : Icons.videocam_off_outlined,
            status: video.opening
                ? tr('Opening camera…')
                : video.joined
                ? tr('Cam off')
                : null,
            join: !video.joined,
          ),
  );

  Widget _videoPanel({
    required Key key,
    required String label,
    required String place,
    required bool muted,
    required bool cameraOff,
    required Widget child,
  }) => ClipRRect(
    key: key,
    borderRadius: BorderRadius.circular(14),
    child: ColoredBox(
      color: Palette.darkSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Palette.darkCard,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Palette.darkText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Also when it is empty: both videos stay equally big.
                      Text(
                        place,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Palette.darkMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                if (muted) _mediaBadge(Icons.mic_off_rounded, tr('Muted')),
                if (cameraOff)
                  _mediaBadge(Icons.videocam_off_outlined, tr('Cam off')),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
  );

  Widget _mediaBadge(IconData icon, String label) => Padding(
    padding: const EdgeInsets.only(left: 5),
    child: Tooltip(
      message: label,
      child: Icon(icon, color: Palette.darkError, size: 16),
    ),
  );

  Widget _videoPlaceholder({
    required IconData icon,
    String? status,
    bool avatar = false,
    bool join = false,
  }) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xff28213c), Color(0xff17171f)],
      ),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 120;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (avatar && !compact)
                  UserAvatar(
                    name: name,
                    url: partner['avatarUrl'] as String?,
                    size: 42,
                  )
                else if (!compact || (!join && status == null))
                  Icon(icon, color: Palette.darkMuted, size: 32),
                if (status != null) ...[
                  if (!compact) const SizedBox(height: 8),
                  Text(
                    status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Palette.darkText,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (join) ...[
                  if (!compact) const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 40),
                      textStyle: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    onPressed: video.joining
                        ? null
                        : () async {
                            FocusScope.of(context).unfocus();
                            await video.join();
                          },
                    child: Text(tr('Join video'), textAlign: TextAlign.center),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  /// Swiping down on [child] closes the panel. The list of messages is not
  /// part of this: there, swiping down shows older messages.
  Widget _pullable(Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragUpdate: (drag) => pull.value += drag.primaryDelta! / _way,
    onVerticalDragEnd: (drag) {
      final speed = drag.primaryVelocity ?? 0;
      // A quick swipe decides by itself; otherwise it takes a third of the way.
      final open = speed.abs() > 500 ? speed < 0 : pull.value < 1 / 3;
      show(open ? shown : null);
    },
    child: child,
  );

  Widget _panelHeader(String title, String closeTip) => Column(
    children: [
      Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 4),
        decoration: BoxDecoration(
          color: Palette.darkEdge,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xffdab5ff),
                fontWeight: FontWeight.bold,
                fontSize: 12,
                letterSpacing: 1,
              ),
            ),
          ),
          IconButton(
            onPressed: () => show(null),
            tooltip: closeTip,
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 32),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Palette.darkMuted,
            ),
          ),
        ],
      ),
    ],
  );

  Widget _lower() => shown == _Panel.mission ? _mission() : _chat();

  /// The mission in the place of the chat, so that both videos stay in view.
  Widget _mission() {
    final target = skill, current = lesson;
    return Theme(
      data: buildLinguaTheme(Brightness.dark),
      child: Material(
        key: const ValueKey('callMission'),
        color: Palette.darkCard,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
              child: _pullable(_panelHeader(tr('MISSION'), tr('Hide mission'))),
            ),
            const Divider(height: 1, color: Palette.darkEdge),
            const LearnStatus(),
            if (target != null && current != null)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  children: [MissionBody(current, target, compact: true)],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chat() => Theme(
    data: buildLinguaTheme(Brightness.dark),
    child: Material(
      key: const ValueKey('liveChat'),
      color: Palette.darkCard,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Column(
          children: [
            _pullable(_panelHeader(tr('LIVE CHAT'), tr('Close chat'))),
            const Divider(height: 1, color: Palette.darkEdge),
            const SizedBox(height: 8),
            Expanded(
              child: messages.isEmpty
                  ? _pullable(
                      Center(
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    mine ? tr('You') : name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: mine
                                          ? const Color(0xfff3e8ff)
                                          : Palette.lime,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    event['text'] as String,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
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
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: sending ? null : send,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 40),
                  ),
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
      IconData icon = Icons.cameraswitch_outlined,
      String? hint,
      bool off = false,
      bool end = false,
      bool news = false,
    }) => Expanded(
      child: Tooltip(
        message: hint ?? label,
        child: InkWell(
          onTap: tap,
          child: Column(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: end
                    ? const Color(0xfff02945)
                    : news
                    ? Palette.lime
                    : off
                    ? Colors.white
                    : const Color(0xff34343e),
                child: asset == null
                    ? Icon(
                        icon,
                        color: tap == null
                            ? Colors.white38
                            : off || news
                            ? Palette.ink
                            : Colors.white,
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
              // One line, also in a long language on a small phone.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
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
            tr('Flip'),
            null,
            video.joined && video.camera ? video.flip : null,
          ),
          control(
            unread > 0 ? tr('Chat ({n})', {'n': unread}) : tr('Chat'),
            null,
            () => show(chatOpen ? null : _Panel.chat),
            icon: Icons.chat_bubble_outline_rounded,
            hint: chatOpen ? tr('Close chat') : tr('Open chat'),
            off: !chatOpen,
            news: unread > 0,
          ),
        ],
      ),
    );
  }
}
