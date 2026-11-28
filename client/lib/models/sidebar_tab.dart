import 'package:material_ui/material_ui.dart';

/// 右侧侧边栏垂直 TAB（VS Code 活动条样式：最右缘 5 个图标位）。
///
/// 激活 TAB 状态存于 MainViewModel（登录/切角色后复位为当前儿童），
/// 顶部搜索/高级搜索选定儿童后经 `MainViewModel.showCurrentChildTab`
/// 编程式展开并切回当前儿童页；图标/标题单一来源，视图与 VM 共用。
enum SidebarTab {
  current('当前儿童', Icons.child_care_outlined),
  initial('初筛儿童', Icons.fact_check_outlined),
  rescreen('复筛儿童', Icons.event_repeat_outlined),
  diagnosis('诊断儿童', Icons.monitor_heart_outlined),
  intervention('干预儿童', Icons.volunteer_activism_outlined);

  const SidebarTab(this.title, this.icon);

  /// TAB 标题（标题栏展示）。
  final String title;

  /// 活动条图标（outlined 系列）。
  final IconData icon;
}
