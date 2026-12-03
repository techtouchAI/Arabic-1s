/// An element the teacher inserts into a printed sheet (plan or summary):
/// a picked picture or one of the predefined drawing shapes.
///
/// Inserts are stored with the sheet settings, drawn in flow at the end of
/// the composed content, and embedded as rasterized pictures in the Word and
/// summary-PDF exports so every renderer shows the same element.
library;

/// What the insert renders from.
enum SheetInsertKind {
  /// A picture picked from the device, stored as a file path.
  image,

  /// A vector shape drawn natively on the sheet canvas.
  shape,
}

/// The predefined shape palette offered by the insert toolbox.
enum SheetShape {
  line('خط'),
  rectangle('مستطيل'),
  ellipse('دائرة'),
  triangle('مثلث'),
  arrowRight('سهم يميناً'),
  arrowLeft('سهم يساراً'),
  arrowUp('سهم لأعلى'),
  arrowDown('سهم لأسفل'),
  flowProcess('مخطط: عملية'),
  flowDecision('مخطط: قرار'),
  flowDocument('مخطط: وثيقة'),
  flowData('مخطط: بيانات'),
  aidBook('وسيلة: كتاب'),
  aidBoard('وسيلة: سبورة'),
  aidScreen('وسيلة: شاشة');

  const SheetShape(this.label);

  /// Short Arabic name shown on the toolbox chip and in the inserts list.
  final String label;
}

/// One inserted element: its kind, geometry in PDF points, and either the
/// shape to draw or the picture file to show.
class SheetInsert {
  const SheetInsert({
    required this.id,
    required this.kind,
    this.shape = SheetShape.rectangle,
    this.imagePath = '',
    this.widthPt = 160,
    this.heightPt = 60,
  });

  factory SheetInsert.fromJson(Map<String, dynamic> json) {
    final kind = SheetInsertKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => SheetInsertKind.shape,
    );
    final shapeName = json['shape'] as String?;
    return SheetInsert(
      id: (json['id'] as String?) ?? '',
      kind: kind,
      shape: SheetShape.values.firstWhere(
        (s) => s.name == shapeName,
        orElse: () => SheetShape.rectangle,
      ),
      imagePath: (json['imagePath'] as String?) ?? '',
      widthPt: (json['widthPt'] as num?)?.toDouble() ?? 160,
      heightPt: (json['heightPt'] as num?)?.toDouble() ?? 60,
    );
  }

  final String id;
  final SheetInsertKind kind;

  /// The shape to draw; always non-null (defaults to a rectangle) so a
  /// malformed saved value still renders something sensible.
  final SheetShape shape;

  /// File path of the picked picture for [SheetInsertKind.image].
  final String imagePath;

  /// Target width in PDF points.
  final double widthPt;

  /// Target height in PDF points.
  final double heightPt;

  bool get isValid =>
      id.isNotEmpty &&
      widthPt > 0 &&
      heightPt > 0 &&
      (kind == SheetInsertKind.shape || imagePath.isNotEmpty);

  /// Short Arabic name for the inserts list.
  String get label => kind == SheetInsertKind.image ? 'صورة' : shape.label;

  SheetInsert copyWith({
    String? id,
    SheetInsertKind? kind,
    SheetShape? shape,
    String? imagePath,
    double? widthPt,
    double? heightPt,
  }) =>
      SheetInsert(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        shape: shape ?? this.shape,
        imagePath: imagePath ?? this.imagePath,
        widthPt: widthPt ?? this.widthPt,
        heightPt: heightPt ?? this.heightPt,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'shape': shape.name,
        'imagePath': imagePath,
        'widthPt': widthPt,
        'heightPt': heightPt,
      };

  @override
  bool operator ==(Object other) =>
      other is SheetInsert &&
      other.id == id &&
      other.kind == kind &&
      other.shape == shape &&
      other.imagePath == imagePath &&
      other.widthPt == widthPt &&
      other.heightPt == heightPt;

  @override
  int get hashCode =>
      Object.hash(id, kind, shape, imagePath, widthPt, heightPt);
}
