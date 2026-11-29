import 'dart:convert';

import 'package:common/model.dart';

import 'package:client/utils/asd_printing.dart';

/// 孤独症初筛打印 HTML 生成器：把打印数据包渲染为打印用 HTML 文本
/// （真文本矢量渲染——打印清晰、「另存为 PDF」后文字可复制）。
///
/// 两类单据：
/// - [buildRecordSheetHtml]：初筛记录表（国家规范表 2 婴儿期 3/6/8/12、
///   表 3 幼儿期 18/24/30/36、表 4 学龄前期 48/60/72，黑边框表格）；
/// - [buildReferralNoteHtml]：初筛转诊单（附件 3，上下两联 + 中间虚线
///   裁切线）。
///
/// 数据口径见需求 3.6~3.16 / 4.4~4.16：编号 17 格 ← HEALTH_NO（逐字符
/// 分格，空则空框）；姓名/性别（码值转汉字）/出生日期 ← CHILD_INFO；
/// 身份证 18 格 ← CERTIFICATE_NO（服务端解密下发）；家长姓名/电话 ←
/// 监护人（ORDER=1 或关系母亲/父亲优先，电话回退儿童本人）；各栏勾选
/// ← ASD_INITIAL_SCREENING 对应字段；医生签名 = 姓名 + SIGNATURE_IMAGE
/// （base64 图片，高度约 10mm）；医疗机构 ← HOSP_NAME。
class AsdPrintHtml {
  AsdPrintHtml._();

  /// HTML 转义（儿童姓名/保健号等用户数据防注入）。
  static String _esc(String value) => HtmlEscape().convert(value);

  /// 打印页公共样式：宋体/雅黑矢量文本、黑边框（@page 纸型由 [_wrap]
  /// 按单据注入：记录表/转诊单 A4、报告单 A4/A5）。表格经 `.fill` 撑到
  /// 固定高（Chromium 把多余高度按行分摊），使整表充满 A4。
  static const String _commonStyle = '''
  * { box-sizing: border-box; }
  body { font-family: SimSun, "Microsoft YaHei", serif; font-size: 10.5pt;
         color: #000; margin: 0; }
  h1, h2 { text-align: center; margin: 0 0 3mm 0; font-weight: bold; }
  h1 { font-size: 14pt; }
  h2 { font-size: 12pt; }
  .sheet { width: 100%; }
  .boxes span { display: inline-block; width: 4mm; height: 4.6mm;
                border: 1px solid #000; margin-right: 0.8mm;
                text-align: center; font-size: 8pt; line-height: 4.6mm; }
  .u { display: inline-block; border-bottom: 1px solid #000;
       text-align: center; font-weight: bold; }
  .row { margin: 3mm 0; }
  table { width: 100%; border-collapse: collapse; table-layout: fixed; }
  /* 外框 3px：表格右缘落在小数像素位置（内容宽 190mm≈718.11px），1px
     细线会被拆分抗锯齿成淡发丝线；加粗后拆分仍有实心深色核心，同时
     「粗外框 + 细内格」也更贴近国标样表的原有风格。 */
  table.fill { height: 222mm; border: 3px solid #000; }
  td, th { border: 1px solid #000; padding: 2mm 1.6mm; vertical-align: top;
           font-size: 10.5pt; text-align: left; }
  th { text-align: center; font-size: 12pt; font-weight: bold; height: 9mm; }
  .lbl { text-align: center; vertical-align: middle; }
  .opt { display: block; position: relative; padding: 1mm 0 1mm 6mm; }
  .opt .mark { position: absolute; left: 0; top: 1.3mm; width: 6mm; }
  /* 转诊单（附件 3）作用域：行距放宽至 1.8，使上下两联如样表般充满一页
     A4。1.9 实测在有医生签名图（10mm 高）时总高超内容区 ~4mm 会溢出
     第二页，1.8 连同签名图约 270mm，仍留 ~5mm 防溢出保险。 */
  .slip { line-height: 1.8; }
  /* 上联容器高度定值：裁切虚线落位 A4 对折线——纸面中线 148.5mm，
     减页边距 10mm、减分割线上边距 5mm，得内容区 133.5mm。顶部留
     10mm 抬头边距（border-box 定高不影响落位），上联内容自然高度约
     100~110mm，长条目换行仍有余量不会溢出容器。 */
  .slip-fold { height: 133.5mm; padding-top: 10mm; }
  .note { font-size: 8.5pt; margin-top: 3mm; line-height: 1.6; }
  .divider { border-top: 1px dashed #000; margin: 5mm 0 10mm 0; }
  .bold { font-weight: bold; }
  /* ===== 初筛报告单（需求 2.2~2.17，A4/A5 同版式异纸型） ===== */
  /* fixed + colgroup 百分比：A5 窄内容区下 auto 布局会被长编号/标签
     撑破容器（曾实测溢出），fixed 锁定列宽让超长内容格内折行。 */
  .rpt { border-collapse: collapse; width: 100%; table-layout: fixed; }
  /* 内容格全部垂直居中（用户 2026-11-28 红字意见）；break-all 让 A5
     窄纸下 17 位编号等长数字串格内折行而非溢出格线。 */
  .rpt td { border: 1px solid #000; padding: 2mm 1.6mm; vertical-align: middle;
            text-align: left; word-break: break-all; }
  .rpt .lbl { text-align: center; vertical-align: middle; font-weight: bold; }
  /* 报告单抬头：独立于表格的 flex 块（用户 2026-11-28 意见去四周与
     LOGO 格边框——脱离表格后天然无边框），LOGO 列 8% 与表体首列
     colgroup 对齐；定高防止 A4 定高分摊时抬头被拉走多余高度。 */
  .rpt-head { display: flex; align-items: center; height: 28mm;
              margin-bottom: 2mm; }
  .rpt-head .rpt-logo { width: 8%; text-align: center; }
  .rpt-head .rpt-title { width: 92%; text-align: center; }
  .rpt-logo img { max-width: 30mm; max-height: 22mm; object-fit: contain; }
  .rpt-hosp { font-weight: bold; margin-bottom: 2mm; }
  .rpt-name { font-weight: bold; }
  /* 初筛年龄段行（CHECK_MONTH，全角括号+阿拉伯数字如「（3月龄）」）：
     抬头第三行，字号与报告单名称一致（用户 2026-11-29 意见）。 */
  .rpt-month { margin-top: 1mm; }
  .rpt-a4 .rpt-month { font-size: 22px; }
  .rpt-a5 .rpt-month { font-size: 16px; }
  .rpt-a4 .rpt-hosp { font-size: 32px; }
  .rpt-a4 .rpt-name { font-size: 22px; }
  /* A5 抬头医院名 20px：16 字名居中后左缘 ~29mm，避开 LOGO 右缘
     （~21mm）——26px 时左缘 ~16mm 与 LOGO 叠压（用户打印稿实测）。 */
  .rpt-a5 .rpt-hosp { font-size: 20px; }
  /* A5 报告单名/年龄段 16px（用户 2026-11-29 意见缩小，两行同字号）。 */
  .rpt-a5 .rpt-name { font-size: 16px; }
  /* A4 逐行定高（用户 2026-11-29 意见，与 A5 同口径）：7 行各自显式
     定高「N 行汉字 × 7.62mm 行距（12pt×1.8）+ 3mm 上下边距」，表格
     高度=各行之和（237.36mm）完全确定，换儿童后行高一致。规格：编号
     2 行/预警 4 行/语言 4 行/初筛结果 2 行/指导建议 10 行/转诊 2 行/
     检查医院 2 行。行高为下限，内容超规格时该行仍会撑高（如指导建议
     超 10 行）——属数据驱动例外；垂直内边距 1.5mm（2mm 时总高 +
     印章下弧会越内容区，曾以 242mm 定高规避，逐行定高后一并收紧）。 */
  .rpt-a4 .rpt tr:nth-child(1) { height: 18.24mm; }
  .rpt-a4 .rpt tr:nth-child(2) { height: 33.48mm; }
  .rpt-a4 .rpt tr:nth-child(3) { height: 33.48mm; }
  .rpt-a4 .rpt tr:nth-child(4) { height: 18.24mm; }
  .rpt-a4 .rpt tr:nth-child(5) { height: 79.2mm; }
  .rpt-a4 .rpt tr:nth-child(6) { height: 18.24mm; }
  .rpt-a4 .rpt tr:nth-child(7) { height: 18.24mm; }
  .rpt-a4 td { font-size: 12pt; line-height: 1.8; padding: 1.5mm 1.2mm; }
  /* A5 逐行定高（用户 2026-11-29 意见：换儿童后各行高度不一致——表格
     定高时 Chromium 按内容比例分摊余量，分摊结果随儿童内容行数浮动；
     改为 7 行各自显式定高「N 行汉字 × 6.35mm 行距 + 3mm 上下边距」，
     表格高度=各行之和（154.65mm）完全确定）。行高为下限，内容超规格
     时该行仍会撑高（如指导建议超 7 行）——属数据驱动例外。规格：
     编号 2 行/预警 4 行/语言 2 行/初筛结果 2 行/指导建议 7 行/转诊
     2 行/检查医院 2 行。字号 10pt（较 A4 12pt 稍小）+ 行距 1.8；
     列宽见构建函数 A5 分支注释（名称列窄、两字一行自然换行）。 */
  .rpt-a5 .rpt tr:nth-child(1) { height: 15.7mm; }
  .rpt-a5 .rpt tr:nth-child(2) { height: 28.4mm; }
  .rpt-a5 .rpt tr:nth-child(3) { height: 15.7mm; }
  .rpt-a5 .rpt tr:nth-child(4) { height: 15.7mm; }
  .rpt-a5 .rpt tr:nth-child(5) { height: 47.45mm; }
  .rpt-a5 .rpt tr:nth-child(6) { height: 15.7mm; }
  .rpt-a5 .rpt tr:nth-child(7) { height: 15.7mm; }
  .rpt-a5 td { font-size: 10pt; line-height: 1.8; padding: 1.5mm 1.4mm; }
  /* A5 转诊建议行：16 字医院名下划线 + 前后文字在 10pt 下整行 ~128mm
     超 c2..c8 可用宽（~117mm）会折行（设计稿为一行），该行作用域降
     9pt 并压缩选项间距 → 整行 ~113mm 单行放下。 */
  .rpt-a5 .rpt-ref { font-size: 9pt; }
  .rpt-a5 .rpt-ref .rpt-opt { margin-right: 2mm; }
  .rpt-opt { display: inline-block; margin-right: 4mm; }
  .rpt-guidance { white-space: pre-wrap; }
  /* 检查医生格：姓名居中，手写签名图（13mm）浮于姓名上方略偏右，与
     姓名间距为一个汉字高度的下探（用户 2026-11-29 意见：下移一汉字，
     top -13.5 → -9.3mm，签名下缘与姓名字形上缘轻微搭接呈签署感）；
     mix-blend-mode: multiply 兼容白底签名图。 */
  .rpt-doc { display: inline-block; width: 100%; position: relative;
             text-align: center; }
  .rpt-doc img { position: absolute; height: 13mm; max-width: 20mm;
                 left: 50%; top: -9.3mm; transform: translateX(-40%);
                 object-fit: contain; mix-blend-mode: multiply; }
  .rpt-a5 .rpt-doc img { height: 10mm; top: -7.3mm; }
  /* 报告单水印：纸面 80% 衬底（A4 168×237.6mm / A5 118.4×168mm），15%
     透明度呈浅灰水印观感；multiply 兼容白底水印图；置于定位层 z-index:0，
     抬头与表格抬到 z-index:1 之上保证文字压在水印上。
     定位必须满足三个约束（各踩过一次坑）：① **勿用 transform 居中**——
     transform 只影响绘制不影响分页，Chromium 按变换前布局框计页（框自
     top:50% 起算高 237.6mm，下缘深越内容区近百毫米），打印必生成空白第
     二页（headless 打印复现 + 移除水印即单页定位实锤）→ 用显式坐标
     （A4 sheet 定高 267.36mm，居中偏移可精确算出；A5 同为定高 184.65mm）；
     ② **勿用 background-image / 伪元素背景承载**——Chrome 打印对话框
     默认不勾「背景图形」，背景图整类不打印（用户实测水印消失），`<img>`
     元素不受该开关影响；③ 尺寸经 width/height + object-fit:contain
     （勿只用 max-width/max-height——绝对定位下不约束盒子）。 */
  .rpt-a4, .rpt-a5 { position: relative; }
  .rpt-wm { position: absolute; z-index: 0; object-fit: contain;
            opacity: 0.15; mix-blend-mode: multiply; }
  .rpt-a4 > .rpt-wm { left: 11mm; top: 14.9mm; width: 168mm; height: 237.6mm; }
  .rpt-a5 > .rpt-wm { left: 6.8mm; top: 8.3mm; width: 118.4mm; height: 168mm; }
  .rpt-head, .rpt { position: relative; z-index: 1; }
  /* 医院印章：绝对定位浮于「检查医院」名称上（水平居中、底缘锚定行下
     缘下方 4mm），40mm 见方上缘浮进指导建议乐队段、下弧压住表格下缘呈
     盖表效果（用户 2026-11-29 两轮意见：加大、不要嵌入单元格、浮于表
     格上面）。底缘锚定而非居中定位：医院行高度随整表分摊浮动
     （17~26mm），按格中心定位时下弧最深可越出内容区 8mm；配合 body
     锁高裁剪（见 _wrap）双重防空白第二页。白底图经 multiply 融入纸面。 */
  .rpt td.rpt-seal-cell { position: relative; }
  .rpt-seal { position: absolute; left: 50%; bottom: -4mm;
              transform: translateX(-50%); width: 40mm; height: 40mm;
              object-fit: contain; opacity: 0.9; mix-blend-mode: multiply; }
  .rpt-a5 .rpt-seal { width: 28mm; height: 28mm; }
''';

  /// 包装为完整打印 HTML 文档：head 内含公共样式与自动打印脚本
  /// （文档 onload 延时 300ms 后 focus + print，由浏览器矢量渲染，
  /// 「另存为 PDF」导出的文字可复制）。
  ///param pageSize: @page size 值（记录表/转诊单 A4 portrait、报告单可
  ///  为 A4 portrait / A5 portrait）。
  ///param contentHeight: 页内容区高度（页高−上下页边距）。body 高度锁定
  ///  为该值并裁剪溢出——布局总高即使被 Chromium 打印的混合图层光栅/
  ///  亚像素差顶出内容区零点几毫米也会生成**空白第二页**（用户打印稿
  ///  实测两次），锁定后物理性杜绝；所有单据均按单页设计，裁剪无副作用。
  ///  A4 留 0.5mm 再保险（276.5 < 277），A5 同理。
  static String _wrap(String body, {String pageSize = 'A4 portrait; margin: 10mm;', String contentHeight = '276.5mm'}) =>
      '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  @page { size: $pageSize }
  body { height: $contentHeight; overflow: hidden; }
$_commonStyle</style>
<script>
window.onload = function () {
  setTimeout(function () { window.focus(); window.print(); }, 300);
};
</script>
</head>
<body>
$body
</body>
</html>''';

  /// 勾选标记：checked 为真显示 ☑（方框内勾），否则 □；order 非空时显示
  /// 「序号 名称」，为空仅显示名称（记录表各栏选项）。
  static String _opt(String order, String label, bool checked, {bool withOrder = true}) {
    final mark = checked ? '☑' : '□';
    final num = (withOrder && order.isNotEmpty) ? '$order ' : '';
    return '<span class="opt"><span class="mark">$mark</span>$num$label</span>';
  }

  /// 下划线字段：标签 + 值（下划线上方居中加粗，与原件手写感一致）。
  static String _uField(String label, String value, String width, {bool bold = false}) {
    final labelHtml = bold ? '<b>$label</b>' : label;
    return '<span style="margin-right:1.5mm">$labelHtml　<span class="u" '
        'style="min-width:$width">$value</span></span>';
  }

  /// 下划线值（无标签）。
  static String _uText(String value, String width) {
    return '<span class="u" style="min-width:$width">$value</span>';
  }

  /// 编号行（17 格：HEALTH_NO 逐字符分格，空则空框；center 为真时整行
  /// 居中——初筛记录表表头两行按国家样表居中排布）。
  static String _noRow(String label, String healthNo, {bool center = false}) {
    final cells = StringBuffer();
    for (var i = 0; i < 17; i++) {
      final ch = i < healthNo.length ? _esc(healthNo[i]) : '';
      cells.write('<span>$ch</span>');
    }
    return '<div class="row"${center ? ' style="text-align:center"' : ''}>'
        '<b>$label</b>　<span class="boxes">$cells</span></div>';
  }

  /// 检查/填写日期：___年___月___日（数字与年月日间不留空格、下划线收窄，
  /// 保证转诊单底部行单行不换行）。
  static String _dateLine(String? date) {
    final d = DateTime.tryParse(date ?? '');
    return '${_uText(d == null ? '' : '${d.year}', '8mm')}年'
        '${_uText(d == null ? '' : '${d.month}', '4mm')}月'
        '${_uText(d == null ? '' : '${d.day}', '4mm')}日';
  }

  /// ===== 初筛记录表（表 2/3/4） =====

  /// 月龄表头（48/60/72 → 4/5/6 岁）。
  static String _monthHeader(int month) => switch (month) {
    48 => '4 岁',
    60 => '5 岁',
    72 => '6 岁',
    _ => '$month 月龄',
  };

  /// 初筛年龄段抬头行（CHECK_MONTH 口径）：阿拉伯数字 + 全角括号，
  /// 如「（3月龄）」「（4岁）」（48/60/72 换算岁）。
  static String _monthBadge(int month) => switch (month) {
    48 => '（4岁）',
    60 => '（5岁）',
    72 => '（6岁）',
    _ => '（$month月龄）',
  };

  /// 初筛记录表打印 HTML。
  ///param months: 本表覆盖的月龄组（[3,6,8,12] / [18,24,30,36] / [48,60,72]）
  ///param stageTitle: 阶段标题（婴儿期（0～1岁）等）
  static String buildRecordSheetHtml({
    required PrintBundle bundle,
    required List<int> months,
    required String stageTitle,
  }) {
    final child = bundle.child;
    final birth = DateTime.tryParse(child.birthDate);
    final headers = months.map((m) => '<th>${_monthHeader(m)}</th>').join();

    // 各月龄列的四个栏目
    final warningCells = months.map((m) => '<td>${_warningOptions(bundle, m)}</td>').join();
    final languageCells = months.map((m) => '<td>${_languageOptions(bundle, m)}</td>').join();
    final resultCells = months.map((m) {
      final value = bundle.recordOf(m)?.checkResult ?? '';
      return '<td>${_opt('1', '未见异常', value == '未见异常')}${_opt('2', '异常', value == '异常')}</td>';
    }).join();
    final referralCells = months.map((m) => '<td>${_referralBlock(bundle, m)}</td>').join();
    final dateCells = months.map((m) {
      final date = bundle.recordOf(m)?.checkDate ?? '';
      return '<td>${_dateLine(date)}</td>';
    }).join();
    final signatureCells = months.map((m) {
      final r = bundle.recordOf(m);
      final sig = r == null ? null : bundle.doctorSignatures[r.doctorId];
      final sigImg = (sig == null || sig.isEmpty) ? '' : '<img src="data:image/jpeg;base64,$sig" style="height:10mm;vertical-align:middle;margin-left:2mm">';
      return '<td style="height:12mm">${r == null ? '' : '${_esc(r.doctorName)}$sigImg'}</td>';
    }).join();
    final hospitalCells = months.map((m) {
      final r = bundle.recordOf(m);
      return '<td>${r == null ? '' : _esc(r.hospName)}</td>';
    }).join();

    return _wrap('''
<div class="sheet">
  <h1>0～6岁儿童心理行为发育初筛记录表</h1>
  <h2>$stageTitle</h2>
  ${_noRow('编号', child.healthNo ?? '', center: true)}
  <div class="row" style="text-align:center">
    ${_uField('儿童姓名', _esc(child.name), '30mm', bold: true)}
    ${_uField('性别', _sexLabel(child.sex), '18mm', bold: true)}
    <span><b>出生日期</b>　${_uText(birth == null ? '' : '${birth.year}', '12mm')} 年 ${_uText(birth == null ? '' : '${birth.month}', '8mm')} 月 ${_uText(birth == null ? '' : '${birth.day}', '8mm')} 日</span>
  </div>
  <table class="fill">
    <colgroup><col style="width:8mm"><col style="width:17mm">${months.map((_) => '<col>').join()}</colgroup>
    <tr><th colspan="2">项目</th>$headers</tr>
    <tr>
      <td rowspan="2" style="text-align:center;vertical-align:middle"><b>心<br>理<br>行<br>为<br>发<br>育<br>初<br>筛</b></td>
      <td class="lbl"><b>预警征象筛查</b></td>
      $warningCells
    </tr>
    <tr><td class="lbl"><b>语言功能和社会交往能力询问</b></td>$languageCells</tr>
    <tr><td colspan="2" class="lbl"><b>初筛结果</b></td>$resultCells</tr>
    <tr><td colspan="2" class="lbl"><b>转诊建议</b></td>$referralCells</tr>
    <tr><td colspan="2" class="lbl"><b>检查日期</b></td>$dateCells</tr>
    <tr><td colspan="2" class="lbl"><b>医生签名</b></td>$signatureCells</tr>
    <tr><td colspan="2" class="lbl"><b>医疗机构<br>名称</b></td>$hospitalCells</tr>
  </table>
  <div class="note">注：心理行为发育初筛“预警征象筛查”、“语言功能和社会交往能力询问”、“初筛结果”以及“转诊建议”部分，检查时发现相应情况在“□”内打“√”。检查日期介于两个月龄段之间的按最近的小月龄内容进行测查和记录。</div>
</div>''');
  }

  /// 预警征象选项（需求 3.10）：第一项【0 未见异常】；其余取 SCALE_WSCMBD
  /// 条目（序号 ITEM_ORDER、名称 ITEM_NAME）；按 WARNING_SIGN_RESULT 勾选。
  static String _warningOptions(PrintBundle bundle, int month) {
    final warning = bundle.recordOf(month)?.warningSignResult.trim() ?? '';
    final normal = warning == '未见异常';
    final items = bundle.scaleByMonth[month] ?? const <WscmbdItem>[];
    return [
      _opt('0', '未见异常', normal),
      for (final item in items) _opt('${item.itemOrder}', _esc(item.itemName), warning.contains(item.itemName)),
    ].join();
  }

  /// 语言功能和社会交往能力询问选项（需求 3.11）。
  static String _languageOptions(PrintBundle bundle, int month) {
    final value = bundle.recordOf(month)?.languageSocialCommunicationResult.trim() ?? '';
    String item(int order, String label) => _opt('$order', label, value.contains(label));
    return [
      item(1, '未见异常'),
      item(2, '语言功能障碍或倒退'),
      item(3, '社会交往能力障碍或倒退'),
    ].join();
  }

  /// 转诊建议块（需求 3.13）：无 / 有 + 机构名下划线（下划线为样表常显
  /// 栏——未转诊时留空待手写；协议中无转诊时 referralHospName 存「无」，
  /// 不回显到下划线上）。未录入的时段整栏留空，不勾选任何项。
  static String _referralBlock(PrintBundle bundle, int month) {
    final record = bundle.recordOf(month);
    if (record == null) {
      return '${_opt('1', '无', false)}${_opt('2', '有，上转接诊医疗机构名称', false)}'
          '<div style="margin:2mm 0 0 6mm">${_uText('', '30mm')}</div>';
    }
    final has = record.hasReferral == '1';
    final hosp = has ? record.referralHospName : '';
    return '${_opt('1', '无', !has)}${_opt('2', '有，上转接诊医疗机构名称', has)}'
        '<div style="margin:2mm 0 0 6mm">${_uText(_esc(hosp), '30mm')}</div>';
  }

  /// ===== 初筛报告单（需求 2.2~2.17，A4/A5 同版式异纸型） =====

  /// 行内勾选项（报告单选项流式排列，与记录表的块级悬挂缩进不同）。
  static String _optInline(String label, bool checked) => '<span class="rpt-opt">${checked ? '☑' : '□'} $label</span>';

  /// 初筛报告单打印 HTML（当前时段单页报告单）。
  ///param month: 当前时段月龄（取该时段初筛记录渲染）
  ///param paper: 纸型（'A4' / 'A5'，同版式异纸型）
  ///
  /// 版式：**统一 8 列网格** `[名称 11.4%,值 13.6%]×4` 贯穿全部行——
  /// 性别列≡检查医生列、女值列≡医生姓名列、出生日期列≡检查日期列、
  /// 两日期值列互相对齐，「预警征象筛查/语言功能询问」标签横跨第 2~3
  /// 列使其右缘与「儿童姓名」列右缘同线（用户 2026-11-29 对齐意见）；
  /// 名称列宽按 4 汉字单行 + ≥1.6mm 打印安全余量设计（屏幕与打印渲染
  /// 存在亚像素差，余量小于 ~0.5mm 会在打印侧折行，曾实测）。抬头为
  /// 无边框 flex 块；水印 80% 纸面居中衬底、印章 34mm 浮出医院行盖于
  /// 名称上、签名 13mm 浮于居中姓名上方偏右。
  ///
  /// 数据口径：医院名称/检查医院/检查日期 ← ASD_INITIAL_SCREENING
  /// HOSP_NAME/CHECK_DATE；编号 ← CHILD_INFO.HEALTH_NO；姓名/性别（码值
  /// 转汉字）/出生日期 ← CHILD_INFO；医院 LOGO/水印/印章 ←
  /// SYS_HOSPITAL.LOGO_IMAGE/WATERMARK_IMAGE/SEAL_IMAGE；预警征象选项 ←
  /// SCALE_WSCMBD（ITEM_ORDER 升序）按 WARNING_SIGN_RESULT 勾选；语言
  /// 询问三项按 LANGUAGE_SOCIAL_COMMUNICATION_RESULT 勾选；初筛结果 ←
  /// CHECK_RESULT；指导建议 ← GUIDANCE（多行保留换行）；转诊建议 ←
  /// HAS_REFERRAL（有转诊时下划线显示 REFERRAL_HOSP_NAME）；检查医生 ←
  /// DOCTOR_NAME + SYS_USER.SIGNATURE_IMAGE 手写签名图。
  static String buildReportSheetHtml({
    required PrintBundle bundle,
    required int month,
    required String paper,
  }) {
    final child = bundle.child;
    final record = bundle.recordOf(month);
    final hospName = _esc(record?.hospName ?? '');
    final logo = bundle.hospitalLogo;
    final logoImg = (logo == null || logo.isEmpty) ? '' : '<img src="data:image/jpeg;base64,$logo">';
    // 水印/印章（base64，未配置不输出；浏览器按图片内容解码，mime 不严格）。
    // 水印为 <img> 显式坐标定位（约束见样式表说明），印章为 <img> 浮层。
    final wm = bundle.watermarkImage;
    final wmImg = (wm == null || wm.isEmpty) ? '' : '<img class="rpt-wm" src="data:image/png;base64,$wm">';
    final seal = bundle.sealImage;
    final sealImg = (seal == null || seal.isEmpty) ? '' : '<img class="rpt-seal" src="data:image/png;base64,$seal">';
    // 预警征象选项：第一项未见异常，其余取 SCALE_WSCMBD 条目按序勾选
    final warning = record?.warningSignResult.trim() ?? '';
    final warningNormal = warning == '未见异常';
    final warningOpts = [
      _optInline('未见异常', warningNormal),
      for (final item in bundle.scaleByMonth[month] ?? const <WscmbdItem>[]) _optInline(_esc(item.itemName), warning.contains(item.itemName)),
    ].join();
    // 语言功能和社会交往能力询问三项
    final language = record?.languageSocialCommunicationResult.trim() ?? '';
    String langOpt(String label) => _optInline(label, language.contains(label));
    // 初筛结果
    final result = record?.checkResult.trim() ?? '';
    // 转诊建议（协议中无转诊时 referralHospName 存「无」，不回显到下划线）
    final has = record?.hasReferral == '1';
    final referralHosp = has ? _esc(record?.referralHospName ?? '') : '';
    // 检查医生 + 手写签名图
    final sig = record == null ? null : bundle.doctorSignatures[record.doctorId];
    final sigImg = (sig == null || sig.isEmpty) ? '' : '<img src="data:image/jpeg;base64,$sig">';
    final doctorName = record?.doctorName ?? '';
    final guidance = record?.guidance ?? '';
    // A5 网格与跨列（用户 2026-11-29 设计稿）：**预警/语言标签独占第 2 列**
    // （与编号值列同列同宽——与 A4 的「跨 2~3 列对齐儿童姓名列右缘」不同，
    // A5 靠 c2 加宽至 21.82%（28.8mm）容纳「语言功能和社会交往能力询问」
    // 13 字两行（7 字/行）与「预警征象筛查」6 字单行）；名称列 9~12mm 靠
    // word-break 自然两字一行换行（儿童姓名/出生日期/检查医院等均两行，
    // 与设计稿一致）；c8 16.83% 容日期单行（余量 1.8mm）。A4 分支保持原
    // 网格不动。所有列宽已按 ≥0.8mm 打印安全余量核算（屏幕/打印亚像素差）。
    final isA5 = paper.toUpperCase() == 'A5';
    final cols = isA5
        ? const [9.09, 22.60, 8.33, 13.85, 9.09, 11.85, 8.33, 16.86]
        : const [11.4, 13.6, 11.4, 13.6, 11.4, 13.6, 11.4, 13.6];
    final lblSpan = isA5 ? 1 : 2; // 预警/语言标签跨列数
    final optSpan = isA5 ? 6 : 5; // 选项区跨列数
    // A5 名称列两字一行（用户 2026-11-29 口径），全角空格展开的「编　号/
    // 性　别」在窄列会折成「编　/号」，A5 改用无空格两字形态。
    final lblNo = isA5 ? '编号' : '编　号';
    final lblSex = isA5 ? '性别' : '性　别';

    return _wrap(
      '''
<div class="sheet rpt-${paper.toLowerCase()}">
  $wmImg
  <div class="rpt-head">
    <div class="rpt-logo">$logoImg</div>
    <div class="rpt-title">
      <div class="rpt-hosp">$hospName</div>
      <div class="rpt-name">0～6岁儿童心理行为发育初筛报告单</div>
      <div class="rpt-month">${_monthBadge(month)}</div>
    </div>
  </div>
  <table class="rpt">
    <colgroup>${cols.map((w) => '<col style="width:$w%">').join()}</colgroup>
    <tr>
      <td class="lbl">$lblNo</td>
      <td style="text-align:center">${_esc(child.healthNo ?? '')}</td>
      <td class="lbl">儿童姓名</td>
      <td style="text-align:center">${_esc(child.name)}</td>
      <td class="lbl">$lblSex</td>
      <td style="text-align:center">${_sexLabel(child.sex)}</td>
      <td class="lbl">出生日期</td>
      <td style="text-align:center">${_esc(child.birthDate)}</td>
    </tr>
    <tr>
      <td rowspan="2" class="lbl">心理行为<br>发育初筛</td>
      <td colspan="$lblSpan" class="lbl">预警征象筛查</td>
      <td colspan="$optSpan">$warningOpts</td>
    </tr>
    <tr>
      <td colspan="$lblSpan" class="lbl">语言功能和社会交往能力询问</td>
      <td colspan="$optSpan">${langOpt('未见异常')}${langOpt('语言功能障碍或倒退')}${langOpt('社会交往能力障碍或倒退')}</td>
    </tr>
    <tr>
      <td class="lbl">初筛结果</td>
      <td colspan="7">${_optInline('未见异常', result == '未见异常')}${_optInline('异常', result == '异常')}</td>
    </tr>
    <tr>
      <td class="lbl">指导建议</td>
      <td colspan="7" class="rpt-guidance">${_esc(guidance)}</td>
    </tr>
    <tr>
      <td class="lbl">转诊建议</td>
      <td colspan="7" class="rpt-ref">${_optInline('无', record != null && !has)}<span style="margin-right:1mm">${has ? '☑' : '□'} 有，建议转诊到</span><span class="u" style="min-width:40mm">$referralHosp</span> 进一步接受复筛</td>
    </tr>
    <tr>
      <td class="lbl">检查医院</td>
      <td colspan="3" class="rpt-seal-cell" style="text-align:center">$hospName$sealImg</td>
      <td class="lbl">检查医生</td>
      <td style="text-align:center"><span class="rpt-doc">${_esc(doctorName)}$sigImg</span></td>
      <td class="lbl">检查日期</td>
      <td style="text-align:center">${_esc(record?.checkDate ?? '')}</td>
    </tr>
  </table>
</div>''',
      pageSize: paper.toUpperCase() == 'A5' ? 'A5 portrait; margin: 8mm;' : 'A4 portrait; margin: 10mm;',
      contentHeight: paper.toUpperCase() == 'A5' ? '193.5mm' : '276.5mm',
    );
  }

  /// ===== 初筛转诊单（附件 3，上下两联） =====

  /// 初筛转诊单打印 HTML（两联，中间虚线裁切线）。
  ///param month: 当前时段月龄（转诊单按该时段初筛记录渲染，需求 7）。
  static String buildReferralNoteHtml({required PrintBundle bundle, required int month}) {
    final slip1 = _slip(bundle, month, '（第一联 乡镇卫生院或社区卫生服务中心留存）');
    final slip2 = _slip(
      bundle,
      month,
      '（第二联 由家长携带至县级接诊机构）',
      extraNote: '备注：就诊时须携带本转诊单',
    );
    return _wrap('<div class="slip-fold">$slip1</div><div class="divider"></div>$slip2');
  }

  /// 单联转诊单（附件 3 样式：转诊原因左右两栏对齐、「异常」具体项目
  /// 紧跟行内下划线、语言询问三项同行；上下两联须同在一页 A4）。
  ///param month: 当前时段月龄（按该时段初筛记录渲染）。
  static String _slip(PrintBundle bundle, int month, String subtitle, {String? extraNote}) {
    final child = bundle.child;
    final guardian = bundle.preferredGuardian;
    final guardianPhone = guardian?.phone ?? '';
    final phone = guardianPhone.isNotEmpty ? guardianPhone : (child.phone ?? '');
    final record = bundle.recordOf(month);
    final birth = DateTime.tryParse(child.birthDate);
    final cert = child.certificateNo?.trim() ?? '';

    // 转诊原因：预警征象筛查结果（未见异常勾首项，否则勾「异常」并在行内
    // 下划线注明全部未通过项目）；语言功能及社会交往功能询问三项同行勾选。
    final warning = record?.warningSignResult.trim() ?? '';
    final warningNormal = warning == '未见异常';
    final language = record?.languageSocialCommunicationResult.trim() ?? '';
    // 无序号行内勾选项（间距对齐样表的三项横排）。
    String opt(String label, bool checked) => '<span style="margin-right:7mm">${checked ? '☑' : '□'} $label</span>';

    return '''
<div class="sheet slip">
  <h1>0～6岁儿童心理行为发育初筛转诊单</h1>
  <h2>$subtitle</h2>
  ${extraNote == null ? '' : '<div style="text-align:center"><b>$extraNote</b></div>'}
  ${_noRow('编　　号', child.healthNo ?? '')}
  <div class="row">
    ${_uField('儿童姓名', _esc(child.name), '26mm', bold: true)}
    ${_uField('性别', _sexLabel(child.sex), '26mm', bold: true)}
    <span><b>出生日期</b>　${_uText(birth == null ? '' : '${birth.year}', '12mm')} 年 ${_uText(birth == null ? '' : '${birth.month}', '8mm')} 月 ${_uText(birth == null ? '' : '${birth.day}', '8mm')} 日</span>
  </div>
  <div class="row"><b>身份证号</b>　<span class="boxes">${[
      for (var i = 0; i < 18; i++) '<span>${i < cert.length ? _esc(cert[i]) : ''}</span>',
    ].join()}</span></div>
  <div class="row">
    ${_uField('家长姓名', _esc(guardian?.name ?? ''), '26mm', bold: true)}
    ${_uField('联系电话', _esc(phone), '30mm', bold: true)}
  </div>
  <div class="row">
    <b style="display:inline-block;width:24mm">转诊原因</b><span style="display:inline-block;width:56mm">1 预警征象筛查结果</span>${opt('未见异常', warningNormal)}
    <div style="padding-left:80mm">${opt('异常，具体注明未通过项目', !warningNormal)}${_uText(_esc(warningNormal ? '' : warning), '36mm')}</div>
    <div style="padding-left:24mm">2 语言功能及社会交往功能询问</div>
    <div style="padding-left:30mm">${opt('未见异常', language.contains('未见异常'))}${opt('语言功能障碍或倒退', language.contains('语言功能障碍或倒退'))}${opt('社会交往能力障碍或倒退', language.contains('社会交往能力障碍或倒退'))}</div>
  </div>
  <div class="row bold">儿童存在以上情况，建议转诊到 <span class="u" style="min-width:40mm">${_esc(record?.referralHospName ?? '')}</span> 医疗机构进一步接受复筛。</div>
  <div class="row">
    ${_uField('医疗机构', _esc(record?.hospName ?? ''), '20mm', bold: true)}
    <span style="margin-right:1.5mm"><b>医生签字</b>　<span class="u" style="min-width:32mm;text-align:left;position:relative">${record == null ? '' : _esc(record.doctorName)}${_signatureImg(record, bundle)}</span></span>
    <span><b>填写日期</b>　${_dateLine(record?.checkDate)}</span>
  </div>
</div>''';
  }

  /// 签名图（内联 base64 图片）：绝对定位浮于下划线右段（姓名左对齐、
  /// 签名靠右，中间自然留白互不遮挡）；不占行内空间，不撑高所在行。
  /// max-width 限宽防超宽签名图左移压到姓名。
  static String _signatureImg(InitialScreening? record, PrintBundle bundle) {
    if (record == null) return '';
    final base64 = bundle.doctorSignatures[record.doctorId];
    if (base64 == null || base64.isEmpty) return '';
    return '<img src="data:image/jpeg;base64,$base64" '
        'style="position:absolute;height:10mm;max-width:18mm;right:0;bottom:-2mm;object-fit:contain">';
  }

  /// 性别码值转汉字（1-男，2-女）。
  static String _sexLabel(String sex) => switch (sex.trim()) {
    '1' => '男',
    '2' => '女',
    _ => '',
  };
}
