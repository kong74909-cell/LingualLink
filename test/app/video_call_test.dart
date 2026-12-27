import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/call/video_call.dart';
import 'package:lingual_link/features/match/match_controller.dart';

/// Stands in for the native half of the WebRTC plugin on a phone.
class FakePhone {
  FakePhone() {
    messenger.setMockMethodCallHandler(_plugin, _answer);
    for (final name in ['peerConnectionEventpc', 'dataChannelEventpcstate']) {
      _events('FlutterWebRTC/$name');
    }
    addTearDown(() => messenger.setMockMethodCallHandler(_plugin, null));
  }

  static const _plugin = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  int _made = 0;

  /// The cameras in use by the app: at most one.
  final cameras = <String>[];

  /// Which way the last opened camera looks.
  String? facing;

  /// Another app has taken the camera, so it cannot be opened.
  bool taken = false;
  Completer<void>? slow;
  final enabled = <String, bool>{};

  /// What the partner receives.
  String? sent;

  /// The video track in each renderer: 1 is the own picture, 2 the partner's.
  final shown = <int, String?>{};
  final _streams = <String, String?>{}, _remoteTracks = <String>{};

  /// The mic and camera state the partner was told last.
  Json? told;

  void _events(String name) => messenger.setMockMethodCallHandler(
    MethodChannel(name),
    (_) async => null,
  );

  Map<String, Object?> _track(String id, String kind) => {
    'id': id,
    'label': kind,
    'kind': kind,
    'enabled': true,
  };

  Future<Object?> _answer(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'getUserMedia':
        await slow?.future;
        if (taken) throw PlatformException(code: 'getUserMedia');
        final wanted = args['constraints'] as Map, n = ++_made;
        facing = (wanted['video'] as Map)['facingMode'] as String;
        cameras.add('video$n');
        enabled['video$n'] = true;
        _streams['stream$n'] = 'video$n';
        return {
          'streamId': 'stream$n',
          'audioTracks': [
            if (wanted['audio'] == true) _track('audio$n', 'audio'),
          ],
          'videoTracks': [_track('video$n', 'video')],
        };
      case 'createVideoRenderer':
        final id = shown.length + 1;
        shown[id] = null;
        _events('FlutterWebRTC/Texture$id');
        return {'textureId': id};
      case 'videoRendererSetSrcObject':
        // Like the plugin: a track is found by its id, or through a stream
        // that has already been announced.
        final track = args['trackId'] as String?;
        shown[args['textureId'] as int] = _remoteTracks.contains(track)
            ? track
            : _streams[args['streamId']];
      case 'createPeerConnection':
        return {'peerConnectionId': 'pc'};
      case 'createDataChannel':
        return {'id': 1, 'flutterId': 'state'};
      case 'addTrack':
        final id = args['trackId'] as String;
        if (id.startsWith('video')) sent = id;
        return {
          'senderId': id,
          'track': _track(id, id.startsWith('video') ? 'video' : 'audio'),
          'ownsTrack': true,
          'rtpParameters': _parameters,
        };
      case 'rtpSenderReplaceTrack':
        expect(args['rtpSenderId'], 'video1');
        sent = args['trackId'] as String;
      case 'mediaStreamTrackSetEnable':
        enabled[args['trackId'] as String] = args['enabled'] as bool;
      case 'trackDispose':
        cameras.remove(args['trackId']);
      case 'createOffer':
        return {'type': 'offer', 'sdp': 'offer'};
      case 'dataChannelSend':
        told = jsonDecode(args['data'] as String) as Json;
    }
    return null;
  }

  static const _parameters = {
    'transactionId': 't',
    'rtcp': {'cname': '', 'reducedSize': true},
    'headerExtensions': <Object?>[],
    'encodings': <Object?>[],
    'codecs': <Object?>[],
  };

  Future<void> _event(String channel, Json event) async {
    await messenger.handlePlatformMessage(
      'FlutterWebRTC/$channel',
      const StandardMethodCodec().encodeSuccessEnvelope(event),
      (_) {},
    );
    await idle();
  }

  /// The partner's sound and picture arrive, in the order of the plugin: the
  /// app hears of the tracks before it is told about their stream.
  Future<void> partnerArrives({required bool streamKnown}) async {
    if (streamKnown) _streams['theirs'] = 'their-video';
    for (final kind in ['audio', 'video']) {
      _remoteTracks.add('their-$kind');
      await _event('peerConnectionEventpc', {
        'event': 'onTrack',
        'track': _track('their-$kind', kind),
        'streams': [
          {
            'streamId': 'theirs',
            'ownerTag': 'pc',
            'audioTracks': [_track('their-audio', 'audio')],
            'videoTracks': [_track('their-video', 'video')],
          },
        ],
        'receiver': {
          'receiverId': kind,
          'track': _track('their-$kind', kind),
          'rtpParameters': _parameters,
        },
      });
    }
    _streams['theirs'] = 'their-video';
  }

  Future<void> connection(String state) => _event('peerConnectionEventpc', {
    'event': 'peerConnectionState',
    'state': state,
  });

  Future<void> channelOpens() => _event('dataChannelEventpcstate', {
    'event': 'dataChannelStateChanged',
    'id': 1,
    'state': 'open',
  });
}

class FakeSession extends Fake implements MatchController {
  @override
  final Json state = {'host': true, 'iceServers': <Object?>[]};
  final sent = <Json>[];

  /// The API is out of reach for this kind of message.
  String? lost;
  @override
  Future<void> send(Json event) async {
    if (event['type'] == lost) throw StateError('lost');
    sent.add(event);
  }
}

Future<void> idle() async {
  for (int i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePhone phone;
  late FakeSession session;
  late VideoCall call;

  /// A call with sound and picture both ways, unless [connect] is false.
  Future<void> start({bool connect = true}) async {
    phone = FakePhone();
    session = FakeSession();
    call = VideoCall(session);
    addTearDown(() async {
      call.dispose();
      await idle();
      expect(phone.cameras, isEmpty, reason: 'the camera stays on');
    });
    await call.join();
    if (!connect) return;
    await phone.channelOpens();
    await phone.partnerArrives(streamKnown: true);
    await phone.connection('connected');
  }

  void live() {
    expect((call.camera, call.mic), (true, true));
    expect(phone.cameras, [phone.sent]);
    expect(phone.shown[1], phone.sent);
    expect(phone.enabled[phone.sent], isTrue);
    expect(phone.enabled['audio1'] ?? true, isTrue);
    expect(phone.told, {'mic': true, 'camera': true});
  }

  test('shows the partner even when their stream is announced late', () async {
    await start(connect: false);
    await phone.partnerArrives(streamKnown: false);
    expect(phone.shown[2], 'their-video');
    await phone.connection('connected');
    expect(phone.shown[2], 'their-video');
  });

  test('closes the camera in the background and opens it again', () async {
    await start();
    live();
    call.pause();
    await idle();
    expect((call.camera, call.mic), (false, false));
    expect(phone.cameras, isEmpty);
    expect(phone.shown[1], isNull);
    expect(phone.enabled['audio1'], isFalse);
    expect(phone.told, {'mic': false, 'camera': false});

    call.resume();
    await idle();
    expect(phone.sent, 'video2');
    live();
  });

  test('coming back right away also leaves the camera on', () async {
    await start();
    call
      ..pause()
      ..resume();
    await idle();
    live();
  });

  test('the permission window does not leave the camera off', () async {
    phone = FakePhone();
    session = FakeSession();
    call = VideoCall(session);
    phone.slow = Completer();
    final joining = call.join();
    await idle();
    call.pause();
    phone.slow!.complete();
    await joining;
    await phone.channelOpens();
    expect((call.camera, call.mic), (false, false));
    call.resume();
    await idle();
    live();
    call.dispose();
    await idle();
    expect(phone.cameras, isEmpty);
  });

  test('what the member turned off stays off', () async {
    await start();
    call
      ..toggleCamera()
      ..toggleMic();
    await idle();
    expect(phone.cameras, isEmpty);
    call.pause();
    await idle();
    call.resume();
    await idle();
    expect((call.camera, call.mic), (false, false));
    expect(phone.cameras, isEmpty);

    call
      ..toggleCamera()
      ..toggleMic();
    await idle();
    live();
  });

  test('a camera that cannot be opened can be tried again', () async {
    await start();
    call.pause();
    await idle();
    phone.taken = true;
    call.resume();
    await idle();
    expect((call.camera, call.mic), (false, true));
    expect(phone.told, {'mic': true, 'camera': false});

    phone.taken = false;
    call.toggleCamera();
    expect(call.opening, isTrue);
    await idle();
    expect(call.opening, isFalse);
    live();
  });

  test('a call that connects after all has sound and picture', () async {
    await start(connect: false);
    session.lost = 'offer';
    call.receive({'type': 'ready'});
    await idle();
    expect(call.error, isNotNull);
    expect((call.camera, call.mic), (false, false));
    await phone.channelOpens();
    await phone.connection('connected');
    expect(call.error, isNull);
    live();
  });

  test('hanging up while the camera opens closes it', () async {
    await start();
    call.pause();
    await idle();
    phone.slow = Completer();
    call.resume();
    await idle();
    // Ends the call: the tear-down checks the camera.
    unawaited(Future(() => phone.slow!.complete()));
  });
}
