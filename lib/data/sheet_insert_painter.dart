/// Vector drawing of the predefined sheet shapes.
///
/// One painter serves every renderer — the live A4 composer, the PNG
/// rasterizer and the Word/summary-PDF image exporter — so a shape looks
/// identical everywhere.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../domain/models/sheet_insert.dart';

/// Ink colour matching the plan composer's body text.
const ui.Color sheetInsertInk = ui.Color(0xff232229);

/// Draws [insert]'s shape inside [rect] on [canvas].
///
/// Only valid for [SheetInsertKind.shape]; pictures are drawn by their own
/// contain-fit path.
void drawSheetInsert(ui.Canvas canvas, ui.Rect rect, SheetInsert insert) {
  final paint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeCap = ui.StrokeCap.round
    ..strokeJoin = ui.StrokeJoin.round
    ..color = sheetInsertInk;
  final left = rect.left;
  final right = rect.right;
  final top = rect.top;
  final bottom = rect.bottom;
  final cx = rect.center.dx;
  final cy = rect.center.dy;

  switch (insert.shape) {
    case SheetShape.line:
      canvas.drawLine(ui.Offset(left, cy), ui.Offset(right, cy), paint);
    case SheetShape.rectangle:
    case SheetShape.flowProcess:
      canvas.drawRect(rect, paint);
    case SheetShape.ellipse:
      canvas.drawOval(rect, paint);
    case SheetShape.triangle:
      final path = ui.Path()
        ..moveTo(cx, top)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..close();
      canvas.drawPath(path, paint);
    case SheetShape.arrowRight:
      _arrowHead(canvas, paint,
        tip: ui.Offset(right, cy),
        from: ui.Offset(left, cy),
        axis: const ui.Offset(1, 0),
        size: math.min(rect.height * 0.45, rect.width * 0.3));
    case SheetShape.arrowLeft:
      _arrowHead(canvas, paint,
        tip: ui.Offset(left, cy),
        from: ui.Offset(right, cy),
        axis: const ui.Offset(-1, 0),
        size: math.min(rect.height * 0.45, rect.width * 0.3));
    case SheetShape.arrowUp:
      _arrowHead(canvas, paint,
        tip: ui.Offset(cx, top),
        from: ui.Offset(cx, bottom),
        axis: const ui.Offset(0, -1),
        size: math.min(rect.width * 0.45, rect.height * 0.3));
    case SheetShape.arrowDown:
      _arrowHead(canvas, paint,
        tip: ui.Offset(cx, bottom),
        from: ui.Offset(cx, top),
        axis: const ui.Offset(0, 1),
        size: math.min(rect.width * 0.45, rect.height * 0.3));
    case SheetShape.flowDecision:
      final path = ui.Path()
        ..moveTo(cx, top)
        ..lineTo(right, cy)
        ..lineTo(cx, bottom)
        ..lineTo(left, cy)
        ..close();
      canvas.drawPath(path, paint);
    case SheetShape.flowData:
      final skew = rect.width * 0.18;
      final path = ui.Path()
        ..moveTo(left + skew, top)
        ..lineTo(right, top)
        ..lineTo(right - skew, bottom)
        ..lineTo(left, bottom)
        ..close();
      canvas.drawPath(path, paint);
    case SheetShape.flowDocument:
      final path = ui.Path()
        ..moveTo(left, top)
        ..lineTo(right, top)
        ..lineTo(right, bottom - rect.height * 0.18)
        ..quadraticBezierTo(cx + rect.width * 0.25, bottom - rect.height * 0.34,
            cx, bottom - rect.height * 0.1)
        ..quadraticBezierTo(cx - rect.width * 0.25, bottom + rect.height * 0.12,
            left, bottom - rect.height * 0.18)
        ..close();
      canvas.drawPath(path, paint);
    case SheetShape.aidBook:
      // Open book: outer cover, spine and two page tops.
      canvas.drawRect(rect, paint);
      canvas.drawLine(ui.Offset(cx, top), ui.Offset(cx, bottom), paint);
      canvas.drawLine(
          ui.Offset(left + rect.width * 0.12, top + rect.height * 0.3),
          ui.Offset(cx - rect.width * 0.08, top + rect.height * 0.3), paint);
      canvas.drawLine(
          ui.Offset(cx + rect.width * 0.08, top + rect.height * 0.3),
          ui.Offset(right - rect.width * 0.12, top + rect.height * 0.3), paint);
    case SheetShape.aidBoard:
      // Blackboard with chalk tray and legs.
      final board = ui.Rect.fromLTRB(left, top, right, bottom - rect.height * 0.22);
      canvas.drawRect(board, paint);
      canvas.drawLine(
          ui.Offset(left, board.bottom), ui.Offset(right, board.bottom), paint);
      canvas.drawLine(
          ui.Offset(left + rect.width * 0.18, board.bottom),
          ui.Offset(left + rect.width * 0.1, bottom), paint);
      canvas.drawLine(
          ui.Offset(right - rect.width * 0.18, board.bottom),
          ui.Offset(right - rect.width * 0.1, bottom), paint);
    case SheetShape.aidScreen:
      // Presentation screen on a stand.
      final screen = ui.Rect.fromLTRB(left, top, right, bottom - rect.height * 0.3);
      canvas.drawRect(screen, paint);
      canvas.drawLine(
          ui.Offset(cx, screen.bottom), ui.Offset(cx, bottom - rect.height * 0.08),
          paint);
      canvas.drawLine(
          ui.Offset(cx - rect.width * 0.2, bottom),
          ui.Offset(cx + rect.width * 0.2, bottom), paint);
  }
}

/// Draws a straight shaft from [from] to [tip] with an arrowhead whose
/// barbs sit at [size] from the tip along [axis].
void _arrowHead(
  ui.Canvas canvas,
  ui.Paint paint, {
  required ui.Offset tip,
  required ui.Offset from,
  required ui.Offset axis,
  required double size,
}) {
  canvas.drawLine(from, tip, paint);
  final barbA = tip - ui.Offset(axis.dx * size + axis.dy * size * 0.6,
      axis.dy * size - axis.dx * size * 0.6);
  final barbB = tip - ui.Offset(axis.dx * size - axis.dy * size * 0.6,
      axis.dy * size + axis.dx * size * 0.6);
  canvas.drawLine(tip, barbA, paint);
  canvas.drawLine(tip, barbB, paint);
}

/// Renders [insert] to PNG bytes at two points per PDF point for embedding
/// in Word and summary-PDF exports. Picture inserts are decoded from their
/// file and contain-fit; a missing file falls back to the placeholder box.
Future<List<int>> renderSheetInsertPng(SheetInsert insert) async {
  final widthPt = insert.widthPt;
  final heightPt = insert.heightPt;
  const scale = 2.0;
  final width = math.max(1, (widthPt * scale).round());
  final height = math.max(1, (heightPt * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final rect = ui.Rect.fromLTWH(0, 0, widthPt, heightPt);
  ui.Image? photo;
  if (insert.kind == SheetInsertKind.image) {
    photo = await _decodeInsertImage(insert);
  }
  canvas.save();
  canvas.scale(scale, scale);
  if (insert.kind == SheetInsertKind.shape) {
    drawSheetInsert(canvas, rect, insert);
  } else if (photo != null) {
    final fit = math.min(widthPt / photo.width, heightPt / photo.height);
    final drawWidth = photo.width * fit;
    final drawHeight = photo.height * fit;
    canvas.drawImageRect(
      photo,
      ui.Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
      ui.Rect.fromLTWH(
        (widthPt - drawWidth) / 2,
        (heightPt - drawHeight) / 2,
        drawWidth,
        drawHeight,
      ),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  } else {
    final paint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = const ui.Color(0xff94a3b8);
    canvas.drawRect(rect, paint);
  }
  canvas.restore();
  final picture = recorder.endRecording();
  ui.Image? raster;
  try {
    raster = await picture.toImage(width, height);
    final bytes =
        await raster.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      throw StateError('تعذر ترميز العنصر المُدرج.');
    }
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    raster?.dispose();
    picture.dispose();
    photo?.dispose();
  }
}

Future<ui.Image?> _decodeInsertImage(SheetInsert insert) async {
  if (insert.imagePath.isEmpty) return null;
  try {
    final bytes = await File(insert.imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}
