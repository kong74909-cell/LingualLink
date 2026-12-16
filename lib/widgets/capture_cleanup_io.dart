import 'dart:io';

Future<void> discardCapture(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    /* Temporary cache may already be gone. */
  }
}
