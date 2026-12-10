import 'dart:typed_data';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';

Future<void> saveInspectionDocument(
    String filename, Uint8List bytes, Rect shareOrigin) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'text/html', name: filename)],
    fileNameOverrides: [filename],
    sharePositionOrigin: shareOrigin,
  ));
}
