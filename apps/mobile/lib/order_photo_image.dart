import 'dart:typed_data';

import 'package:flutter/material.dart';

Widget orderPhotoImage(Uint8List bytes, String label) => Image.memory(
      bytes,
      width: double.infinity,
      fit: BoxFit.cover,
      semanticLabel: label,
    );
