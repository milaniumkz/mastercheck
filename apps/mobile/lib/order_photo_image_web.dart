import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

Widget orderPhotoImage(Uint8List bytes, String label) =>
    HtmlElementView.fromTagName(
      tagName: 'img',
      onElementCreated: (element) {
        final image = element as web.HTMLImageElement;
        image
          ..src = 'data:image/jpeg;base64,${base64Encode(bytes)}'
          ..alt = label;
        image.style
          ..width = '100%'
          ..height = '100%'
          ..objectFit = 'cover'
          ..borderRadius = '12px';
      },
    );
