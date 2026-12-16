import 'dart:async';
import 'dart:ui' show PictureRecorder, ImageByteFormat;

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lingual_link/main.dart';
import 'package:lingual_link/widgets/avatar_camera.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestCamera extends CameraPlatform {
  bool deny = false;
  int requests = 0, closed = 0;
  String? device;
  bool? audio;
  @override
  Future<List<CameraDescription>> availableCameras() async {
    requests++;
    if (deny) throw CameraException('CameraAccessDenied', 'Permission denied');
    return const [
      CameraDescription(
        name: 'rear',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      ),
      CameraDescription(
        name: 'selfie',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 90,
      ),
    ];
  }

  @override
  Future<int> createCameraWithSettings(
    CameraDescription description,
    MediaSettings settings,
  ) async {
    device = description.name;
    audio = settings.enableAudio;
    return 1;
  }

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => Stream.value(
    const CameraInitializedEvent(
      1,
      640,
      480,
      ExposureMode.auto,
      false,
      FocusMode.auto,
      false,
    ),
  );
  @override
  Stream<CameraErrorEvent> onCameraError(int id) =>
      StreamController<CameraErrorEvent>().stream;
  @override
  Future<void> initializeCamera(
    int id, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}
  @override
  Widget buildPreview(int id) => const ColoredBox(color: Colors.green);
  @override
  Future<void> dispose(int id) async {
    closed++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Book book;
  setUpAll(() async {
    book = await Book.load();
  });
  late TestCamera camera;
  late CameraPlatform original;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = CameraPlatform.instance;
    camera = TestCamera();
    CameraPlatform.instance = camera;
  });
  tearDown(() {
    CameraPlatform.instance = original;
  });
  testWidgets(
    'Profile asks only on Take photo, handles denial and retry without audio',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(LinkApp(book, initial: '25:1019'));
      await t.tapAt(const Offset(51, 83));
      await t.pumpAndSettle();
      expect(camera.requests, 0);
      camera.deny = true;
      await t.tap(find.text('Take photo'));
      await t.pumpAndSettle();
      expect(camera.requests, 1);
      expect(find.text('Retry'), findsOneWidget);
      camera.deny = false;
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(camera.device, 'selfie');
      expect(camera.audio, false);
      await t.tap(find.byTooltip('Switch camera'));
      await t.pumpAndSettle();
      expect(camera.device, 'rear');
      await t.tap(find.byTooltip('Cancel'));
      await t.pumpAndSettle();
      expect(camera.closed, 2);
      expect(find.text('Aina'), findsOneWidget);
    },
  );
  testWidgets('Image is square, saved across launches and removable', (
    t,
  ) async {
    final bytes = await t.runAsync(() async {
      final recorder = PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(480, 360);
      final png = await image.toByteData(format: ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      return squareAvatar(png!.buffer.asUint8List());
    });
    final header = ByteData.sublistView(bytes!);
    expect(header.getUint32(16), 256);
    expect(header.getUint32(20), 256);
    final store = AvatarStore();
    await store.save(bytes);
    final restored = AvatarStore();
    await restored.restore();
    expect(restored.value, bytes);
    await restored.save(null);
    await store.restore();
    expect(restored.value, isNull);
    final after = AvatarStore();
    await after.restore();
    expect(after.value, isNull);
  });
}
