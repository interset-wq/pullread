import 'dart:math';

/// 批注高亮颜色。存为稳定的字符串 id，便于跨版本读取。
enum AnnotationColor { yellow, green, blue, pink }

/// 一条文章内批注/高亮。
///
/// 锚点同时保存可复现的原文上下文（[quote] + [prefix]/[suffix]）与结构化
/// 位置（[blockPath]/[startOffset]/[endOffset]），DOM 重新渲染或正文小改后
/// 由 WebView 前端按「块路径 → 精确引文 → 前后缀近似」逐级重定位；找不到
/// 时仍保留批注数据并在列表/导出中展示，不静默丢弃。
class Annotation {
  const Annotation({
    required this.id,
    required this.relativePath,
    required this.quote,
    this.prefix = '',
    this.suffix = '',
    this.blockPath = const [],
    this.startOffset = 0,
    this.endOffset = 0,
    this.endBlockPath = const [],
    this.endBlockOffset = 0,
    this.heading,
    this.headingIndex,
    this.fraction = 0,
    this.note = '',
    this.color = AnnotationColor.yellow,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// 仓库相对路径（`/` 分隔）。
  final String relativePath;

  /// 选中的精确引文（扁平化正文文本的连续片段）。
  final String quote;

  /// 引文前/后的上下文，用于正文变化后重新定位。
  final String prefix;
  final String suffix;

  /// 选区起点所在块的 DOM 子节点索引路径（从 `#content` 起）。
  final List<int> blockPath;

  /// 选区起点/终点相对所在块文本的字符偏移。
  final int startOffset;
  final int endOffset;

  /// 跨块选区终点的块路径与偏移；单块选区时等于起点所在块。
  final List<int> endBlockPath;
  final int endBlockOffset;

  /// 选区所在章节标题（可为空）。
  final String? heading;

  /// 章节在目录里的下标；定位不到时为 null。
  final int? headingIndex;

  /// 选区时的全篇滚动比例（0~1），作为最后的兜底定位。
  final double fraction;

  /// 用户写的批注文本，可为空。
  final String note;

  final AnnotationColor color;
  final DateTime createdAt;
  final DateTime updatedAt;

  Annotation copyWith({
    String? quote,
    String? prefix,
    String? suffix,
    List<int>? blockPath,
    int? startOffset,
    int? endOffset,
    List<int>? endBlockPath,
    int? endBlockOffset,
    String? heading,
    int? headingIndex,
    double? fraction,
    String? note,
    AnnotationColor? color,
    DateTime? updatedAt,
  }) {
    return Annotation(
      id: id,
      relativePath: relativePath,
      quote: quote ?? this.quote,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
      blockPath: blockPath ?? this.blockPath,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      endBlockPath: endBlockPath ?? this.endBlockPath,
      endBlockOffset: endBlockOffset ?? this.endBlockOffset,
      heading: heading ?? this.heading,
      headingIndex: headingIndex ?? this.headingIndex,
      fraction: fraction ?? this.fraction,
      note: note ?? this.note,
      color: color ?? this.color,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'path': relativePath,
    'quote': quote,
    'prefix': prefix,
    'suffix': suffix,
    'blockPath': blockPath,
    'startOffset': startOffset,
    'endOffset': endOffset,
    'endBlockPath': endBlockPath,
    'endBlockOffset': endBlockOffset,
    if (heading != null && heading!.isNotEmpty) 'heading': heading,
    if (headingIndex != null && headingIndex! >= 0)
      'headingIndex': headingIndex,
    'fraction': fraction,
    'note': note,
    'color': color.name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  static Annotation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final path = raw['path'];
    final quote = raw['quote'];
    if (id is! String || id.isEmpty) return null;
    if (path is! String || path.isEmpty) return null;
    if (quote is! String || quote.isEmpty) return null;
    final createdAt =
        DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final updatedAt =
        DateTime.tryParse(raw['updatedAt'] as String? ?? '') ?? createdAt;
    final heading = raw['heading'];
    return Annotation(
      id: id,
      relativePath: path.replaceAll('\\', '/'),
      quote: quote,
      prefix: raw['prefix'] is String ? raw['prefix'] as String : '',
      suffix: raw['suffix'] is String ? raw['suffix'] as String : '',
      blockPath: _intList(raw['blockPath']),
      startOffset: _nonNegativeInt(raw['startOffset']),
      endOffset: _nonNegativeInt(raw['endOffset']),
      endBlockPath: _intList(raw['endBlockPath']),
      endBlockOffset: _nonNegativeInt(raw['endBlockOffset']),
      heading: heading is String && heading.isNotEmpty ? heading : null,
      headingIndex:
          raw['headingIndex'] is int && (raw['headingIndex'] as int) >= 0
          ? raw['headingIndex'] as int
          : null,
      fraction: raw['fraction'] is num
          ? (raw['fraction'] as num).clamp(0.0, 1.0).toDouble()
          : 0,
      note: raw['note'] is String ? raw['note'] as String : '',
      color: _parseColor(raw['color']),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static List<int> _intList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is num && item >= 0) item.toInt(),
    ];
  }

  static int _nonNegativeInt(Object? raw) =>
      raw is num && raw >= 0 ? raw.toInt() : 0;

  static AnnotationColor _parseColor(Object? raw) {
    final name = raw is String ? raw : '';
    for (final color in AnnotationColor.values) {
      if (color.name == name) return color;
    }
    return AnnotationColor.yellow;
  }

  static final Random _random = Random();
  static int _idCounter = 0;

  /// 生成批注 id：时间戳 + 递增计数 + 随机数，离线本地唯一。
  static String newId([DateTime? now]) {
    final stamp = (now ?? DateTime.now()).microsecondsSinceEpoch.toRadixString(
      36,
    );
    final seq = (_idCounter++ & 0xffff).toRadixString(36);
    final rand = _random.nextInt(1 << 30).toRadixString(36);
    return 'a$stamp$seq$rand';
  }
}
