import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:app_settings/app_settings.dart';

import '../../git/repo_meta.dart';
import '../../utils/markdown_plain_text.dart';
import '../image_actions.dart';

/// 分享卡片：标题 + 首段摘要 + 来源仓库的 4:5 竖版 PNG。
///
/// 用 Canvas + TextPainter 离屏绘制，不依赖正文渲染引擎：原生阅读器与
/// WebView 阅读器共用同一份实现，输出完全一致。
class ShareCard {
  const ShareCard._();

  static const _width = 860.0;
  static const _height = 1075.0;
  static const _padding = 72.0;

  /// 卡片日期行：2026-10-27 形式。
  static String dateLabel(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// 仓库来源名：优先 .meta 里记录的 clone 来源，否则用目录名。
  static String sourceLabel(String repoRoot) =>
      RepoMeta.read(repoRoot)?.source ??
      repoRoot.split(Platform.pathSeparator).last;

  /// 由正文源码直接生成卡片 PNG（不读取文件）。
  static Future<Uint8List> render({
    required String markdown,
    required String title,
    required String repoRoot,
    required ColorScheme scheme,
    required TextTheme textTheme,
    required double dpr,
  }) {
    return renderFromParts(
      title: title,
      summary: firstParagraphOfMarkdown(markdown),
      source: sourceLabel(repoRoot),
      date: dateLabel(DateTime.now()),
      scheme: scheme,
      textTheme: textTheme,
      dpr: dpr,
    );
  }

  /// 离屏绘制。860×1075 逻辑像素（4:5），按 dpr 放大保证清晰度。
  static Future<Uint8List> renderFromParts({
    required String title,
    required String summary,
    required String source,
    required String date,
    required ColorScheme scheme,
    required TextTheme textTheme,
    required double dpr,
  }) async {
    const w = _width;
    const h = _height;
    const pad = _padding;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);

    // 配色跟随亮暗主题：表面底色 + onSurface 标题 + onSurfaceVariant 摘要，
    // 品牌点缀用 primary（Colors.teal 种子色派生的松绿）
    final fg = scheme.onSurface;
    final sub = scheme.onSurfaceVariant;
    final brand = scheme.primary;
    canvas.drawRect(
      Offset.zero & const Size(w, h),
      ui.Paint()..color = scheme.surface,
    );

    // 只布局不绘制：由调用处决定落笔位置
    TextPainter layout(
      String text, {
      required double fontSize,
      required Color color,
      FontWeight weight = FontWeight.w400,
      double height = 1.4,
      int maxLines = 1,
    }) {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: textTheme.bodyMedium!.copyWith(
            fontSize: fontSize,
            color: color,
            fontWeight: weight,
            height: height,
          ),
        ),
        maxLines: maxLines,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - pad * 2);
    }

    // 顶部品牌字
    final brandTp = layout(
      'PullRead 拉读',
      fontSize: 28,
      color: brand,
      weight: FontWeight.w600,
    );
    brandTp.paint(canvas, Offset(pad, pad));

    // 品牌条 + 标题
    var y = pad + brandTp.height + 64;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, y, 56, 10),
        const Radius.circular(5),
      ),
      ui.Paint()..color = brand,
    );
    y += 38;
    final titleTp = layout(
      title,
      fontSize: 56,
      color: fg,
      weight: FontWeight.w700,
      height: 1.3,
      maxLines: 4,
    );
    titleTp.paint(canvas, Offset(pad, y));
    y += titleTp.height + 36;

    // 首段摘要（可缺：纯代码/列表文档没有 <p> 段落）
    if (summary.isNotEmpty) {
      final summaryTp = layout(
        summary,
        fontSize: 32,
        color: sub,
        height: 1.6,
        maxLines: 5,
      );
      summaryTp.paint(canvas, Offset(pad, y));
    }

    // 底部：细分隔线 + 来源行（锚定到底边）
    final lineY = h - pad - 76;
    canvas.drawRect(
      Rect.fromLTWH(pad, lineY, w - pad * 2, 1),
      ui.Paint()..color = scheme.outlineVariant,
    );
    final sourceTp = layout('$source · $date', fontSize: 26, color: sub);
    sourceTp.paint(canvas, Offset(pad, lineY + 32));

    final picture = recorder.endRecording();
    final image = picture.toImageSync((w * dpr).round(), (h * dpr).round());
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }

  /// 产物落地：存入系统相册「PullRead」（保存失败只提示，不阻断分享），
  /// 再调起系统分享。
  static Future<void> saveAndShare(
    Uint8List png,
    ScaffoldMessengerState messenger, {
    required String name,
    String? text,
  }) async {
    final outcome = await saveImageBytesToGallery(png, name: name);
    if (outcome == GallerySaveOutcome.saved) {
      messenger.showSnackBar(const SnackBar(content: Text('已保存到相册「PullRead」')));
    } else if (outcome == GallerySaveOutcome.denied) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('未获得相册权限，仅生成分享文件'),
          action: SnackBarAction(
            label: '去设置',
            onPressed: () => AppSettings.openAppSettings(),
          ),
        ),
      );
    }
    await shareImageBytes(png, name: name, text: text, extension: '.png');
  }
}
