/// Toolbox for the elements a teacher inserts into a printed sheet: picked
/// pictures and the predefined shape palette (lines, rectangles, arrows,
/// flowchart symbols and teaching aids).
///
/// Shared by the plan settings panel and the summary print screen; every
/// change is reported through [onChanged] and saved with the settings.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../data/sheet_insert_image_cache.dart';
import '../../domain/models/sheet_insert.dart';

/// The three offered sizes in PDF points: (width, height) — still the
/// starting size of newly added elements.
const List<(double, double)> sheetInsertSizes = <(double, double)>[
  (100, 44),
  (160, 64),
  (240, 96),
];

/// Free-resize width range offered by the size slider, in PDF points.
const double _minInsertWidth = 40;
const double _maxInsertWidth = 480;

class SheetInsertControls extends StatelessWidget {
  const SheetInsertControls({
    super.key,
    required this.inserts,
    required this.onChanged,
    this.title = 'عناصر مُدرجة في الورقة',
    this.hint,
  });

  /// Current inserts of the sheet settings.
  final List<SheetInsert> inserts;

  /// Reports the whole list after any add/remove/resize.
  final ValueChanged<List<SheetInsert>> onChanged;

  final String title;

  /// Optional caption under the list (how to drag/resize on the sheet).
  final String? hint;

  /// Opens the system picture picker, copies the file into the app
  /// documents directory (settings store paths, never bytes) and appends a
  /// new image insert.
  Future<void> _pickImage() async {
    final picked = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'صورة',
          extensions: <String>['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: <String>['image/png', 'image/jpeg', 'image/webp'],
        ),
      ],
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final directory = await getApplicationDocumentsDirectory();
    final id = 'img_${DateTime.now().microsecondsSinceEpoch}';
    final lowerName = picked.name.toLowerCase();
    final extension = lowerName.endsWith('.png')
        ? '.png'
        : lowerName.endsWith('.webp')
            ? '.webp'
            : lowerName.endsWith('.jpeg')
                ? '.jpeg'
                : '.jpg';
    final destination = '${directory.path}/sheet_insert_$id$extension';
    await File(destination).writeAsBytes(bytes, flush: true);
    final insert = SheetInsert(
      id: id,
      kind: SheetInsertKind.image,
      imagePath: destination,
      widthPt: sheetInsertSizes[1].$1,
      heightPt: sheetInsertSizes[1].$2,
    );
    onChanged(<SheetInsert>[...inserts, insert]);
    // Decode right away so the sheet swaps its placeholder for the picture
    // as soon as the cache version bumps.
    await SheetInsertImageCache.warm(<SheetInsert>[insert]);
  }

  void _addShape(SheetShape shape) {
    final size = shape == SheetShape.line
        ? (160.0, 40.0)
        : (sheetInsertSizes[1].$1, sheetInsertSizes[1].$2);
    onChanged(<SheetInsert>[
      ...inserts,
      SheetInsert(
        id: 'shape_${DateTime.now().microsecondsSinceEpoch}',
        kind: SheetInsertKind.shape,
        shape: shape,
        widthPt: size.$1,
        heightPt: size.$2,
      ),
    ]);
  }

  /// Freely resizes [insert] horizontally, keeping its aspect ratio.
  void _resizeWidth(SheetInsert insert, double width) {
    final w = width.clamp(_minInsertWidth, _maxInsertWidth).toDouble();
    onChanged(<SheetInsert>[
      for (final item in inserts)
        item.id == insert.id
            ? item.copyWith(
                widthPt: w,
                heightPt:
                    item.widthPt <= 0 ? item.heightPt : item.heightPt * (w / item.widthPt),
              )
            : item,
    ]);
  }

  void _remove(SheetInsert insert) {
    SheetInsertImageCache.invalidate(insert.id);
    onChanged(inserts.where((item) => item.id != insert.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.add_photo_alternate_outlined,
                size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            FilledButton.tonalIcon(
              key: const ValueKey<String>('sheet-insert-add-image'),
              onPressed: _pickImage,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: const Text('إدراج صورة'),
            ),
            // PopupMenuButton has no `label` parameter: show a tooltip
            // next to the icon so the action stays discoverable.
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PopupMenuButton<SheetShape>(
                  key: const ValueKey<String>('sheet-insert-add-shape'),
                  tooltip: 'إدراج شكل',
                  onSelected: _addShape,
                  icon: const Icon(Icons.category_outlined),
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<SheetShape>>[
                    for (final shape in SheetShape.values)
                      PopupMenuItem<SheetShape>(
                        value: shape,
                        child: Text(shape.label),
                      ),
                  ],
                ),
                Text('إدراج شكل',
                    style: theme.textTheme.labelLarge),
                const SizedBox(width: AppSpacing.xs),
              ],
            ),
          ],
        ),
        for (final insert in inserts) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          _InsertRow(
            key: ValueKey<String>('sheet-insert-item-${insert.id}'),
            insert: insert,
            onResize: (double width) => _resizeWidth(insert, width),
            onRemove: () => _remove(insert),
          ),
        ],
        if (hint != null) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Text(
            hint!,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _InsertRow extends StatelessWidget {
  const _InsertRow({
    super.key,
    required this.insert,
    required this.onResize,
    required this.onRemove,
  });

  final SheetInsert insert;

  /// Reports a new width in PDF points; the caller keeps the aspect ratio.
  final ValueChanged<double> onResize;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = insert.widthPt.clamp(_minInsertWidth, _maxInsertWidth).toDouble();
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const SizedBox(width: AppSpacing.sm),
              Icon(
                insert.kind == SheetInsertKind.image
                    ? Icons.image_outlined
                    : Icons.shape_line_outlined,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  insert.label,
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // The free width and the resulting box, in Arabic-Indic
              // digits like the rest of the sheet.
              Text(
                '${toArabicDigits(insert.widthPt.round())}'
                '×${toArabicDigits(insert.heightPt.round())}',
                key: ValueKey<String>('sheet-insert-size-${insert.id}'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(width: AppSpacing.xs),
              IconButton(
                key: ValueKey<String>('sheet-insert-remove-${insert.id}'),
                tooltip: 'حذف',
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          Slider(
            key: ValueKey<String>('sheet-insert-scale-${insert.id}'),
            value: width,
            min: _minInsertWidth,
            max: _maxInsertWidth,
            onChanged: onResize,
          ),
        ],
      ),
    );
  }
}
