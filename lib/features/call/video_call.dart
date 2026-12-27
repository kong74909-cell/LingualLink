import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/language/language.dart';
import '../match/match_controller.dart';

class VideoCall extends ChangeNotifier {
  VideoCall(this.session) : host = session.state['host'] == true;
  final MatchController session;
  final bool host;
  var local = RTCVideoRenderer();
  var remote = RTCVideoRenderer();
  final _pending = <RTCIceCandidate>[];
  RTCPeerConnection? _pc;
  RTCDataChannel? _mediaChannel;
  MediaStream? _media;

  /// The open camera: first the one in [_media], later a stream of its own.
  /// Null while the camera is closed.
  MediaStream? _lens;
  RTCRtpSender? _videoSender;
  ({MediaStream stream, String track})? _partner;
  Future<void> _chain = Future.value(), _cameraWork = Future.value();

  /// The app is in the background.
  bool _away = false;

  /// Turned off by the app instead of the member, so turned on again later.
  bool _micHeld = false, _cameraHeld = false;
  bool _ended = false,
      _localReady = false,
      _peerReady = false,
      _hasRemote = false,
      _offered = false;
  bool joining = false,
      connected = false,
      mic = true,
      camera = true,
      front = true;
  bool peerMic = true, peerCamera = true;
  String? error;
  Timer? _timeout;
  int _sequence = 0;
  Future<void> _notifyMedia(bool active, int sequence) async {
    for (int i = 0; i < 3 && !_ended && sequence == _sequence; i++) {
      try {
        await session.send({
          'type': 'media',
          'sequence': sequence,
          'connected': active,
          'offset': DateTime.now().timeZoneOffset.inMinutes,
        });
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  final elapsed = Stopwatch();
  bool get joined => _localReady;

  /// The camera is on but has no picture yet.
  bool get opening => joined && camera && _lens == null;
  String get status =>
      error ??
      (joining
          ? tr('Opening camera…')
          : !joined
          ? (_peerReady ? tr('Video invitation') : tr('Match confirmed'))
          : !_peerReady
          ? tr('Waiting for your partner…')
          : tr('Connecting…'));

  void _changed() {
    if (!_ended) notifyListeners();
  }

  static Map<String, Object> _picture(bool front) => {
    'facingMode': front ? 'user' : 'environment',
    'width': 640,
    'height': 480,
    'frameRate': 24,
  };

  Future<void> join() async {
    if (joining || joined || _ended) return;
    joining = true;
    error = null;
    _changed();
    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _picture(true),
      });
      if (_ended) {
        await _stop(stream);
        return;
      }
      _media = _lens = stream;
      await Future.wait([local.initialize(), remote.initialize()]);
      if (_ended) {
        await local.dispose();
        await remote.dispose();
        return;
      }
      local.srcObject = stream;
      final pc = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        'iceServers': session.state['iceServers'] ?? [],
      });
      if (_ended) {
        await pc.close();
        await pc.dispose();
        return;
      }
      _pc = pc;
      pc.onDataChannel = _attachMediaChannel;
      if (host) {
        // A reliable, ordered WebRTC channel carries the live mic and camera
        // state directly to the other participant.
        final channel = await pc.createDataChannel(
          'media-state',
          RTCDataChannelInit(),
        );
        _attachMediaChannel(channel);
      }
      if (_ended) return;
      pc.onTrack = (event) {
        final track = event.track.id;
        if (event.track.kind != 'video' || event.streams.isEmpty) return;
        if (track == null) return;
        _partner = (stream: event.streams.first, track: track);
        unawaited(_showPartner());
      };
      pc.onIceCandidate = (ice) async {
        if (_ended ||
            ice.candidate?.isNotEmpty != true ||
            (ice.sdpMLineIndex ?? 0) < 0) {
          return;
        }
        try {
          await session.send({
            'type': 'ice',
            'candidate': ice.candidate,
            'mid': ice.sdpMid,
            'index': ice.sdpMLineIndex,
          });
        } catch (_) {
          /* Other candidates can still connect. */
        }
      };
      pc.onConnectionState = (state) {
        if (_ended) return;
        final previous = connected;
        connected =
            state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
        if (connected != previous) {
          unawaited(_notifyMedia(connected, ++_sequence));
        }
        if (connected) {
          elapsed.start();
          error = null;
          _timeout?.cancel();
          _restore();
          unawaited(_showPartner());
        } else {
          elapsed.stop();
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            _failed();
          }
        }
        _changed();
      };
      for (final track in stream.getTracks()) {
        final sender = await pc.addTrack(track, stream);
        if (track.kind == 'video') _videoSender = sender;
      }
      if (_ended) return;
      await session.send({'type': 'ready'});
      if (_ended) return;
      _localReady = true;
      if (_away) _hold();
      if (!_ended) _queue(_negotiate);
    } catch (_) {
      if (_ended) return;
      if (_media == null) {
        error = tr('Allow camera and microphone access to join video.');
      } else {
        await _release();
        if (_ended) return;
        local = RTCVideoRenderer();
        remote = RTCVideoRenderer();
        _media = _lens = null;
        _pc = null;
        _videoSender = null;
        _failed();
      }
    } finally {
      joining = false;
      _changed();
    }
  }

  /// Shows the partner's video. It is looked up by its track, because WebRTC
  /// announces the track before the stream is known to the renderer: with the
  /// stream alone the picture sometimes stayed empty for the whole call.
  Future<void> _showPartner() async {
    final partner = _partner;
    if (_ended || partner == null) return;
    try {
      await remote.setSrcObject(stream: partner.stream, trackId: partner.track);
    } catch (_) {
      return; // Tried again when the call connects.
    }
    _changed();
  }

  // Keep SDP and candidate updates in order even when HTTP responses overlap.
  void _queue(Future<void> Function() work) {
    _chain = _chain
        .then((_) async {
          if (!_ended) await work();
        })
        .catchError((Object e) {
          if (!_ended) _failed();
        });
  }

  Future<void> _negotiate() async {
    if (!_localReady || !_peerReady || _ended) return;
    _timeout ??= Timer(const Duration(seconds: 30), () {
      if (!connected && !_ended) _failed();
    });
    if (!host || _offered) return;
    _offered = true;
    await _describe(await _pc!.createOffer());
  }

  Future<void> _describe(RTCSessionDescription desc) async {
    if (_ended) return;
    await _pc!.setLocalDescription(desc);
    if (!_ended) await session.send({'type': desc.type, 'sdp': desc.sdp});
  }

  void receive(Json event) => _queue(() async {
    final type = event['type'] as String;
    if (type == 'ready') {
      _peerReady = true;
      _changed();
      await _negotiate();
      return;
    }
    final pc = _pc;
    if (pc == null) return;
    if (type == 'ice') {
      final ice = RTCIceCandidate(
        event['candidate'] as String,
        event['mid'] as String?,
        event['index'] as int?,
      );
      if (_hasRemote) {
        await _addCandidate(pc, ice);
      } else {
        _pending.add(ice);
      }
      return;
    }
    if (type != 'offer' && type != 'answer') return;
    await pc.setRemoteDescription(
      RTCSessionDescription(event['sdp'] as String, type),
    );
    _hasRemote = true;
    for (final ice in _pending) {
      await _addCandidate(pc, ice);
    }
    _pending.clear();
    if (type == 'offer') await _describe(await pc.createAnswer());
  });

  Future<void> _addCandidate(RTCPeerConnection pc, RTCIceCandidate ice) async {
    try {
      await pc.addCandidate(ice);
    } catch (_) {
      // A rejected network path must not prevent sending the SDP answer.
    }
  }

  void _attachMediaChannel(RTCDataChannel channel) {
    if (_ended || channel.label != 'media-state') {
      unawaited(channel.close());
      return;
    }
    _mediaChannel = channel;
    channel.onMessage = (message) {
      if (_ended || message.isBinary) return;
      try {
        final state = jsonDecode(message.text);
        if (state is! Map<String, dynamic> ||
            state['mic'] is! bool ||
            state['camera'] is! bool) {
          return;
        }
        peerMic = state['mic'] as bool;
        peerCamera = state['camera'] as bool;
        _changed();
      } on FormatException {
        // Ignore malformed messages from an incompatible client.
      }
    };
    channel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        unawaited(_sendMediaState());
      }
    };
    // The incoming channel may already be open when it is delivered to Dart.
    unawaited(_sendMediaState());
  }

  Future<void> _sendMediaState() async {
    final channel = _mediaChannel;
    if (_ended || channel?.state != RTCDataChannelState.RTCDataChannelOpen) {
      return;
    }
    try {
      await channel!.send(
        RTCDataChannelMessage(
          jsonEncode({'mic': mic, 'camera': camera && !opening}),
        ),
      );
    } catch (_) {
      // A channel that has closed cannot deliver state. Media controls still
      // affect the actual local tracks.
    }
  }

  void toggleMic() {
    _micHeld = false;
    _setMic(!mic);
  }

  void toggleCamera() {
    _cameraHeld = false;
    _setCamera(!camera);
  }

  void _setMic(bool on) {
    mic = on;
    for (final t in _media!.getAudioTracks()) {
      t.enabled = on;
    }
    _changed();
    unawaited(_sendMediaState());
  }

  void _setCamera(bool on) {
    camera = on;
    for (final t in _lens?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
    _changed();
    unawaited(_sendMediaState());
    _cameraWork = _cameraWork
        .then((_) => camera ? _open() : _close())
        .catchError((Object _) {});
  }

  /// Releases the camera, so that another app can use it. One that is only
  /// covered stays black for good once another app has taken it.
  Future<void> _close() async {
    final lens = _lens;
    if (_ended || lens == null) return;
    _lens = null;
    try {
      local.srcObject = null;
      for (final track in lens.getVideoTracks()) {
        await track.stop();
      }
      if (!identical(lens, _media)) await lens.dispose();
    } catch (_) {
      // It is already closed.
    }
  }

  Future<void> _open() async {
    if (_ended || _lens != null) return;
    MediaStream? lens;
    try {
      lens = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': _picture(front),
      });
      if (!_ended) {
        final track = lens.getVideoTracks().first..enabled = camera;
        await _videoSender!.replaceTrack(track);
      }
      if (_ended) return await _stop(lens);
      _lens = lens;
      local.srcObject = lens;
    } catch (_) {
      if (lens != null) await _stop(lens);
      if (_ended) return;
      // The camera button turns it on again.
      _lens = null;
      camera = _cameraHeld = false;
    }
    _changed();
    unawaited(_sendMediaState());
  }

  Future<void> flip() async {
    final track = _lens?.getVideoTracks().firstOrNull;
    if (track == null) return;
    try {
      front = await Helper.switchCamera(track);
      _changed();
    } catch (_) {
      /* Keep the current lens on a single-camera device. */
    }
  }

  /// The app went to the background: nobody is seen or heard there.
  void pause() {
    _away = true;
    _hold();
  }

  /// The app is back: what was on when it left is on again.
  void resume() {
    _away = false;
    _restore();
  }

  void _hold() {
    if (!joined || _ended) return;
    if (camera) {
      _cameraHeld = true;
      _setCamera(false);
    }
    if (mic) {
      _micHeld = true;
      _setMic(false);
    }
  }

  void _restore() {
    if (!joined || _ended || _away || error != null) return;
    if (_cameraHeld) toggleCamera();
    if (_micHeld) toggleMic();
  }

  void _failed() {
    if (_ended) return;
    error = tr('Video unavailable. Keep chatting or start a new match.');
    _hold();
    _changed();
  }

  static Future<void> _stop(MediaStream stream) async {
    for (final track in stream.getTracks()) {
      await track.stop();
    }
    await stream.dispose();
  }

  Future<void> _release() async {
    final pc = _pc;
    final media = _media, lens = _lens;
    for (final track in [...?media?.getTracks(), ...?lens?.getTracks()]) {
      track.enabled = false;
    }
    final channel = _mediaChannel;
    _mediaChannel = null;
    if (channel != null) {
      channel.onMessage = null;
      channel.onDataChannelState = null;
      try {
        await channel.close();
      } catch (_) {
        // The peer connection may already be closed.
      }
    }
    if (media != null) await _stop(media);
    if (lens != null && !identical(lens, media)) await _stop(lens);
    if (pc != null) {
      await pc.close();
      await pc.dispose();
    }
    if (local.textureId != null) await local.dispose();
    if (remote.textureId != null) await remote.dispose();
  }

  @override
  void dispose() {
    _ended = true;
    _timeout?.cancel();
    elapsed.stop();
    unawaited(_release());
    super.dispose();
  }
}
