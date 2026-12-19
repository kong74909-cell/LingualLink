import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/language/language.dart';
import 'capture_cleanup.dart' if (dart.library.io) 'capture_cleanup_io.dart';

class AvatarStore extends ValueNotifier<Uint8List?> {
  AvatarStore() : super(null);
  static const key = 'lingualink.learner.avatar.v1';
  bool _closed = false;
  int _revision = 0;
  Future<void> restore() async {
    final version = _revision;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      if (!_closed && version == _revision && raw != null) {
        value = base64Decode(raw);
      }
    } catch (_) {
      /* Keep initials if storage is unavailable. */
    }
  }

  Future<void> save(Uint8List? photo) async {
    final version = ++_revision;
    final prefs = await SharedPreferences.getInstance();
    final ok = photo == null
        ? await prefs.remove(key)
        : await prefs.setString(key, base64Encode(photo));
    if (!ok) throw StateError('Avatar storage is unavailable');
    if (!_closed && version == _revision) value = photo;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

// Re-encode just the square avatar, without the original file or its location metadata.
Future<Uint8List> squareAvatar(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final size = image.width < image.height ? image.width : image.height;
      final source = Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: size.toDouble(),
        height: size.toDouble(),
      );
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        image,
        source,
        const Rect.fromLTWH(0, 0, 256, 256),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final picture = recorder.endRecording();
      try {
        final output = await picture.toImage(256, 256);
        try {
          final data = await output.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('Photo conversion failed');
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } finally {
          output.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class AvatarCamera extends StatefulWidget {
  const AvatarCamera({super.key, required this.store});
  final AvatarStore store;
  @override
  State<AvatarCamera> createState() => _CameraState();
}

class _CameraState extends State<AvatarCamera> with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> cameras = [];
  int index = 0;
  Uint8List? photo;
  bool busy = false, denied = false, opening = false;
  String? error;
  int generation = 0;
  Future<void> _closing = Future.value();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(start());
  }

  Future<void> release() {
    final old = _controller;
    _controller = null;
    if (old != null) {
      _closing = old.dispose().catchError((Object _) {});
    }
    return _closing;
  }

  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(release());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (photo != null || error != null) return;
    if (state == AppLifecycleState.inactive && opening) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      generation++;
      opening = false;
      busy = false;
      unawaited(release());
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed &&
        !opening &&
        _controller == null) {
      unawaited(start());
    }
  }

  Future<void> start({bool flip = false}) async {
    if (opening || busy) return;
    final token = ++generation;
    setState(() {
      opening = true;
      error = null;
      denied = false;
      photo = null;
    });
    try {
      await release();
      if (!mounted || token != generation) return;
      if (cameras.isEmpty) {
        final available = await availableCameras();
        if (!mounted || token != generation) return;
        cameras = available;
        if (available.isEmpty) {
          throw CameraException('NoCamera', 'No camera available');
        }
        index = available.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
        );
        if (index < 0) index = 0;
      } else if (flip) {
        index = (index + 1) % cameras.length;
      }
      final device = CameraController(
        cameras[index],
        ResolutionPreset.medium,
        enableAudio: false,
      );
      _controller = device;
      await device.initialize();
      if (!mounted || token != generation) return;
      setState(() => opening = false);
    } catch (e) {
      if (!mounted || token != generation) return;
      unawaited(release());
      final reason = e.toString().toLowerCase();
      setState(() {
        opening = false;
        denied =
            reason.contains('denied') ||
            reason.contains('notallowed') ||
            reason.contains('restricted') ||
            reason.contains('permission');
        error = denied
            ? (kIsWeb
                  ? tr(
                      'Allow camera access in browser site settings, then retry.',
                    )
                  : tr(
                      'Allow camera access in Settings → Permissions → Camera, then retry.',
                    ))
            : kIsWeb
            ? tr(
                'Camera unavailable. Use HTTPS or localhost and check that the camera is free.',
              )
            : tr(
                'Camera unavailable. Check the camera and close other apps using it.',
              );
      });
    }
  }

  Future<void> capture() async {
    final device = _controller;
    if (device == null || !device.value.isInitialized || busy) return;
    final token = generation;
    setState(() => busy = true);
    try {
      final file = await device.takePicture();
      late final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } finally {
        await discardCapture(file.path);
      }
      if (!mounted || token != generation) return;
      final cropped = await squareAvatar(bytes);
      if (!mounted || token != generation) return;
      setState(() {
        photo = cropped;
        busy = false;
      });
      unawaited(release());
    } catch (_) {
      if (mounted && token == generation) {
        unawaited(release());
        setState(() {
          error = tr('Could not take this photo. Please try again.');
          busy = false;
        });
      }
    }
  }

  Future<void> save() async {
    if (busy || photo == null) return;
    setState(() => busy = true);
    try {
      await widget.store.save(photo);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Could not save photo. Check available storage.')),
        ),
      );
    }
  }

  Future<void> settings() async {
    try {
      await const MethodChannel('lingual_link/app_settings')
          .invokeMethod<void>('open');
    } on PlatformException {
      if (mounted) {
        setState(
          () => error = tr(
            'Open Settings → Apps → LinguaLink → Permissions → Camera.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _controller;
    final ready = camera != null && camera.value.isInitialized && !opening;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          photo == null ? tr('Take profile photo') : tr('Review photo'),
        ),
        leading: IconButton(
          tooltip: tr('Cancel'),
          icon: const Icon(Icons.close),
          onPressed: busy ? null : () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null) ...[
                    const Icon(Icons.no_photography_outlined, size: 50),
                    const SizedBox(height: 18),
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 18),
                    if (denied &&
                        !kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android)
                      FilledButton(
                        onPressed: settings,
                        child: Text(tr('Open settings')),
                      ),
                    OutlinedButton(
                      onPressed: () => start(),
                      child: Text(tr('Retry')),
                    ),
                  ] else ...[
                    AspectRatio(
                      aspectRatio: 1,
                      child: ClipOval(
                        child: ColoredBox(
                          color: Colors.black,
                          child: photo != null
                              ? Image.memory(photo!, fit: BoxFit.cover)
                              : ready
                              ? ValueListenableBuilder<CameraValue>(
                                  valueListenable: camera,
                                  builder: (ctx, value, _) {
                                    if (value.hasError) {
                                      return Center(
                                        child: TextButton(
                                          onPressed: () => start(),
                                          child: Text(
                                            tr('Camera interrupted · Retry'),
                                          ),
                                        ),
                                      );
                                    }
                                    final ratio =
                                        value.deviceOrientation ==
                                                DeviceOrientation.portraitUp ||
                                            value.deviceOrientation ==
                                                DeviceOrientation.portraitDown
                                        ? 1 / value.aspectRatio
                                        : value.aspectRatio;
                                    return FittedBox(
                                      fit: BoxFit.cover,
                                      child: SizedBox(
                                        width: 600 * ratio,
                                        height: 600,
                                        child: CameraPreview(camera),
                                      ),
                                    );
                                  },
                                )
                              : const Center(
                                  child: CircularProgressIndicator(),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      photo == null
                          ? tr('Centre your face in the circle.')
                          : tr(
                              'Only the cropped photo is saved on this device.',
                            ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 22),
                    if (busy)
                      const CircularProgressIndicator()
                    else if (photo != null)
                      Wrap(
                        spacing: 16,
                        children: [
                          OutlinedButton(
                            onPressed: () => start(),
                            child: Text(tr('Retake')),
                          ),
                          FilledButton(
                            onPressed: save,
                            child: Text(tr('Use photo')),
                          ),
                        ],
                      )
                    else if (ready)
                      Wrap(
                        spacing: 14,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: capture,
                            icon: const Icon(Icons.camera_alt),
                            label: Text(tr('Capture')),
                          ),
                          if (cameras.length > 1)
                            IconButton(
                              tooltip: tr('Switch camera'),
                              onPressed: () => start(flip: true),
                              icon: const Icon(Icons.cameraswitch_outlined),
                            ),
                        ],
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
}
