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
              // The Scaffold consumes the bottom inset in its body. Read it
              // from the page context, before that inset is removed.
              final keyboard = MediaQuery.viewInsetsOf(this.context).bottom > 0;
              if (keyboard && size.maxHeight < 165) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(height: 200, child: _chat()),
                );
              }
              // Leave room for the message history and composer on a small
              // screen when the keyboard is open.
              final chatOnly = keyboard && size.maxHeight < 310;
              return Column(
                children: [
                  if (!chatOnly) _callHeader(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!chatOnly) ...[
                            Expanded(flex: 4, child: _stage()),
                            const SizedBox(height: 8),
                          ],
                          Expanded(flex: 6, child: _chat()),
                        ],
                      ),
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
            onPressed: mission,
            style: TextButton.styleFrom(foregroundColor: Palette.lime),
            child: Text(tr('View mission')),
          ),
        ],
      ),
    );
  }

  /// The partner and local preview always occupy separate, equally sized
  /// video panels. The local camera never covers the partner's video.
  Widget _stage() {
    const fit = RTCVideoViewObjectFit.RTCVideoViewObjectFitContain;
    final remoteReady =
        video.peerCamera && video.connected && video.remote.srcObject != null;
    final localReady = video.joined && video.camera;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _videoPanel(
            key: const ValueKey('partnerVideo'),
            label: name,
            place: place,
            muted: !video.peerMic,
            cameraOff: !video.peerCamera,
            child: remoteReady
                ? RTCVideoView(video.remote, objectFit: fit)
                : _videoPlaceholder(
                    icon: video.peerCamera
                        ? Icons.person_outline_rounded
                        : Icons.videocam_off_outlined,
                    status: video.peerCamera ? video.status : tr('Cam off'),
                    avatar: video.peerCamera,
                  ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _videoPanel(
            key: const ValueKey('localVideo'),
            label: tr('You'),
            place: myPlace,
            muted: video.joined && !video.mic,
            cameraOff: video.joined && !video.camera,
            child: localReady
                ? RTCVideoView(video.local, mirror: video.front, objectFit: fit)
                : _videoPlaceholder(
                    icon: Icons.videocam_off_outlined,
                    status: video.joined ? tr('Cam off') : null,
                    join: !video.joined,
                  ),
          ),
        ),
      ],
    );
  }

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
              ],
            ),
            const Divider(height: 1, color: Palette.darkEdge),
            const SizedBox(height: 8),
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
            tr('Flip'),
            null,
            video.joined && video.camera ? video.flip : null,
          ),
        ],
      ),
    );
  }
}
