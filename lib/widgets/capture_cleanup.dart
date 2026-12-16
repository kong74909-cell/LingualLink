// On web the camera returns a browser-managed object URL.
import 'dart:js_interop';

@JS('URL.revokeObjectURL')
external void _revoke(JSString url);
Future<void> discardCapture(String path) async {
  if (path.startsWith('blob:')) _revoke(path.toJS);
}
