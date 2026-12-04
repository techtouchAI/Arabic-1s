/// Decoded pictures of the sheet inserts, shared by every composed sheet.
///
/// Inserts are stored as file paths (never bytes, so the settings stay
/// small in SharedPreferences); images are decoded once here and the cache
/// version doubles as a change token — sheets include it in their inputs so
/// a newly picked picture triggers an immediate recomposition.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../domain/models/sheet_insert.dart';

abstract final class SheetInsertImageCache {
  static final Map<String, ui.Image> _images = <String, ui.Image>{};
  static final Set<String> _failed = <String>{};
  static int _version = 0;

  /// Bumped every time a picture lands in (or fails) the cache.
  static int get version => _version;

  /// The decoded picture of [id], or null while it is loading/missing.
  static ui.Image? lookup(String id) => _images[id];

  /// Whether the last load of [id] failed (missing/unreadable file).
  static bool isFailed(String id) => _failed.contains(id);

  /// Decodes every not-yet-known picture of [inserts] and bumps [version]
  /// when anything changed. Invalid and shape inserts are ignored.
  static Future<void> warm(Iterable<SheetInsert> inserts) async {
    var changed = false;
    for (final insert in inserts) {
      if (insert.kind != SheetInsertKind.image || insert.id.isEmpty) continue;
      if (_images.containsKey(insert.id) || _failed.contains(insert.id)) {
        continue;
      }
      if (insert.imagePath.isEmpty) {
        _failed.add(insert.id);
        changed = true;
        continue;
      }
      try {
        final bytes = await File(insert.imagePath).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        _images[insert.id] = frame.image;
        changed = true;
      } catch (_) {
        _failed.add(insert.id);
        changed = true;
      }
    }
    if (changed) _version++;
  }

  /// Drops a picture so the next sheet reloads it from disk (used after an
  /// insert's file is replaced).
  static void invalidate(String id) {
    if (_images.remove(id) != null || _failed.remove(id)) _version++;
  }

  /// Releases every decoded picture. Test-only teardown; also bumps
  /// [version] so any live sheet recomposes.
  @visibleForTesting
  static void reset() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _failed.clear();
    _version++;
  }
}
