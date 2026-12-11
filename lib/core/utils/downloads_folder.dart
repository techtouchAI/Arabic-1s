/// Where a downloaded Windows package is copied so the teacher can find it
/// after the app closes: the platform's Downloads folder when it exists.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Copies [source] into `<downloads>/bayan/` and returns the copy, or null
/// when the platform cannot provide a Downloads folder (the caller then keeps
/// using [source]).
Future<File?> saveToDownloadsFolder(File source, String fileName) async {
  if (kIsWeb) return null;
  try {
    final Directory? base = await getDownloadsDirectory();
    if (base == null) return null;
    final Directory target = Directory('${base.path}/bayan');
    await target.create(recursive: true);
    return await source.copy('${target.path}/$fileName');
  } catch (error) {
    debugPrint('[update] saving to Downloads failed: $error');
    return null;
  }
}
