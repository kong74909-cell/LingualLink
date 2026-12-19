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
  Future<void> _chain = Future.value();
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

  Future<void> join() async {
    if (joining || joined || _ended) return;
    joining = true;
    error = null;
    _changed();
    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': 'user',
          'width': 640,
          'height': 480,
          'frameRate': 24,
        },
      });
      if (_ended) {
        await _stop(stream);
        return;
      }
      _media = stream;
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
        if (_ended || event.streams.isEmpty) return;
        remote.srcObject = event.streams.first;
        _changed();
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
        } else {
          elapsed.stop();
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            _failed();
          }
        }
        _changed();
      };
      for (final track in stream.getTracks()) {
        await pc.addTrack(track, stream);
      }
      if (_ended) return;
      await session.send({'type': 'ready'});
      if (_ended) return;
      _localReady = true;
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        pause();
      }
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
        _media = null;
        _pc = null;
        _failed();
      }
    } finally {
      joining = false;
      _changed();
    }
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
        RTCDataChannelMessage(jsonEncode({'mic': mic, 'camera': camera})),
      );
    } catch (_) {
      // A channel that has closed cannot deliver state. Media controls still
      // affect the actual local tracks.
    }
  }

  void toggleMic() {
    mic = !mic;
    for (final t in _media!.getAudioTracks()) {
      t.enabled = mic;
    }
    _changed();
    unawaited(_sendMediaState());
  }

  void toggleCamera() {
    camera = !camera;
    for (final t in _media!.getVideoTracks()) {
      t.enabled = camera;
    }
    _changed();
    unawaited(_sendMediaState());
  }

  Future<void> flip() async {
    try {
      front = await Helper.switchCamera(_media!.getVideoTracks().first);
      _changed();
    } catch (_) {
      /* Keep the current lens on a single-camera device. */
    }
  }

  void pause() {
    if (!joined || _ended) return;
    if (camera) toggleCamera();
    if (mic) toggleMic();
  }

  void _failed() {
    if (_ended) return;
    error = tr('Video unavailable. Keep chatting or start a new match.');
    pause();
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
    final media = _media;
    if (media != null) {
      for (final track in media.getTracks()) {
        track.enabled = false;
      }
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
