import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';

part 'home_feed_cards.dart';
part 'home_feed_entries.dart';
part 'home_feed_controls.dart';

/// 「最近阅读」聚合与展示组件（首页「继续阅读」与设置 → 最近阅读共用）。
///
/// 本地文件夹镜像（`<docs>/local/<name>`）与 Git 仓库（`<docs>/repos/<name>`）
/// 共用同一套元数据：最近阅读按来源根目录（`<root>/.meta/recents.json`）各存
/// 一份、带时间戳。这里跨两类来源合并，按时间倒序去重后取前 [limit] 条。

// ── 视觉 token（全页只有一套，深浅色成对） ─────────────────────────────────

@immutable
class HomeTokens {
  const HomeTokens({
    required this.paper,
    required this.card,
    required this.border,
    required this.divider,
    required this.heroDivider,
    required this.green,
    required this.greenTint,
    required this.title,
    required this.secondary,
    required this.meta,
    required this.section,
    required this.pin,
    required this.red,
    required this.segment,
    required this.icon,
    required this.chevron,
  });

  final Color paper;
  final Color card;
  final Color border;
  final Color divider;
  final Color heroDivider;
  final Color green;
  final Color greenTint;
  final Color title;
  final Color secondary;
  final Color meta;
  final Color section;
  final Color pin;
  final Color red;
  final Color segment;
  final Color icon;
  final Color chevron;

  static const light = HomeTokens(
    paper: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    border: Color(0xFFE5E2D8),
    divider: Color(0xFFF2F0E8),
    heroDivider: Color(0xFFEFEDE5),
    green: Color(0xFF1F6F54),
    greenTint: Color(0xFFEDF5F0),
    title: Color(0xFF26241E),
    secondary: Color(0xFF3A382F),
    meta: Color(0xFFA5A296),
    section: Color(0xFF8A887E),
    pin: Color(0xFFC99A2E),
    red: Color(0xFFE5443B),
    segment: Color(0xFFECEAE2),
    icon: Color(0xFF4A4840),
    chevron: Color(0xFFB8B5AA),
  );

  static const dark = HomeTokens(
    paper: Color(0xFF141512),
    card: Color(0xFF1D1F1B),
    border: Color(0xFF34362F),
    divider: Color(0xFF2A2C26),
    heroDivider: Color(0xFF2A2C26),
    green: Color(0xFF74C7A4),
    greenTint: Color(0xFF22352C),
    title: Color(0xFFF2F0E8),
    secondary: Color(0xFFD8D5C9),
    meta: Color(0xFF8F8C82),
    section: Color(0xFF9A978C),
    pin: Color(0xFFD8AD4E),
    red: Color(0xFFF06B62),
    segment: Color(0xFF24261F),
    icon: Color(0xFFD8D5C9),
    chevron: Color(0xFF6E6B62),
  );

  static HomeTokens of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}
