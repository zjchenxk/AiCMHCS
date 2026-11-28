import 'dart:async';

import 'package:client/main.dart' as app;
import 'package:client/models/child_sidebar.dart';
import 'package:client/models/current_child.dart';
import 'package:client/models/menu_item.dart';
import 'package:client/models/sidebar_tab.dart';
import 'package:client/services/account_service.dart';
import 'package:client/services/child_service.dart';
import 'package:client/services/time_service.dart';
import 'package:client/utils/log_helper.dart';
import 'package:client/utils/menu_icons.dart';
import 'package:common/model.dart';
import 'package:material_ui/material_ui.dart';

class MainViewModel extends ChangeNotifier {
  /// 可选注入账户/儿童服务（便于测试替换）；为空时运行期经 getIt 解析。
  MainViewModel({AccountService? accountService, ChildService? childService}) : _accountService = accountService, _childService = childService;

  final AccountService? _accountService;

  final ChildService? _childService;
  // 登录用户角色
  List<Map<String, String>> _roles = const [];
  List<Map<String, String>> get roles => _roles;

  void setRoles(List<Map<String, String>> roles) {
    _roles = roles;
    notifyListeners();
  }

  // 登录用户信息（登录前为空占位，登录成功后经 syncLoginUser 刷新为真实身份；
  // 医院/院区/科室均为登录接口关联下发的真实数据，未设置的字段保持 null，
  // 由界面按需隐藏对应展示项）
  LoginUser loginUser = const LoginUser(
    id: '',
    userCode: '',
    userName: '',
    userType: '',
    roleId: '',
  );

  /// 登录成功后以全局 loginUser 刷新工作副本；同时把右侧侧边栏复位为
  /// 收起态 + 当前儿童 TAB（登录后默认收起，需要时经活动条图标展开）。
  void syncLoginUser() {
    final user = app.loginUser;
    if (user == null) return;
    loginUser = user;
    _childSidebarCollapsed = true;
    _childSidebarTab = SidebarTab.current;
    notifyListeners();
  }

  // 当前儿童上下文（默认空占位；主界面顶部搜索框精确检索选中后写入，
  // 随 BasePage 分发到各功能页，儿童建档页据此自动载入整档）
  CurrentChild child = _emptyChild();

  /// 未选定儿童的空占位（epoch 0 明确「无值」语义；占位值从不参与
  /// 年龄计算与展示，选定真实档案后经 setCurrentChild 整体覆盖）。
  static CurrentChild _emptyChild() => CurrentChild(
    visitCardNo: '',
    patientId: '',
    name: '',
    gender: '',
    birthDate: DateTime.fromMillisecondsSinceEpoch(0),
    phone: '',
  );

  /// 是否已选定当前儿童（id 非空即视为已选定）。
  bool get hasCurrentChild => child.id.isNotEmpty;

  /// 顶部搜索框精确检索儿童（姓名/就诊卡号/证件号码/电话号码任一精确
  /// 命中，服务端按医院隔离并解密下发）。
  ///param keyword: 搜索关键词（同一关键词同时投给多个条件）
  ///returns: 命中的儿童简要档案列表；接口失败时抛出原异常（调用方提示）
  Future<List<ChildInfo>> searchChildren(String keyword) async {
    final kw = keyword.trim();
    final service = _childService ?? app.getIt<ChildService>();
    return service.search(name: kw, visitCardNo: kw, certificateNo: kw, phone: kw);
  }

  // 右侧儿童信息侧边栏：先以基础档案即时出栏，随后并行载入儿童扩展
  // 档案、最近一次拍照头像与 CHILD_HIGH_RISK_FACTOR 已保存高危因素后
  // 重建（五色分级/因素列表来自数据库，见 child_sidebar.dart）。
  ChildSidebarData? _childSidebarData;
  ChildSidebarData? get childSidebarData => _childSidebarData;

  /// 侧边栏扩展信息/头像/高危因素是否加载中（顶部细进度条）。
  bool _childSidebarLoading = false;
  bool get childSidebarLoading => _childSidebarLoading;

  /// 侧边栏是否收起（收起为 48 宽竖条，仅保留活动条竖排 TAB 与展开按钮；
  /// 登录成功后默认收起）。
  bool _childSidebarCollapsed = false;
  bool get childSidebarCollapsed => _childSidebarCollapsed;

  /// 侧边栏激活 TAB（登录/切角色/重新登录后复位为当前儿童）。
  SidebarTab _childSidebarTab = SidebarTab.current;
  SidebarTab get childSidebarTab => _childSidebarTab;

  /// 切换侧边栏激活 TAB（活动条点击；进入初筛列表的惰性加载由视图处理）。
  ///param tab: 目标 TAB
  void switchChildSidebarTab(SidebarTab tab) {
    if (_childSidebarTab == tab) return;
    _childSidebarTab = tab;
    notifyListeners();
  }

  /// 展开侧边栏并切到当前儿童 TAB（顶部快速搜索/高级搜索选定儿童后
  /// 调用；已展开时仅切 TAB）。
  void showCurrentChildTab() {
    _childSidebarCollapsed = false;
    _childSidebarTab = SidebarTab.current;
    notifyListeners();
  }

  /// 侧边栏加载请求序号：切换儿童/注销后丢弃过期响应。
  int _childSidebarRequestId = 0;

  /// 收起/展开右侧儿童信息侧边栏。
  void toggleChildSidebar() {
    _childSidebarCollapsed = !_childSidebarCollapsed;
    notifyListeners();
  }

  /// 重新加载当前儿童侧边栏数据（高危因素加载失败时的重试入口）。
  Future<void> refreshChildSidebar() async {
    final id = child.id;
    if (id.isEmpty || _childSidebarLoading) return;
    await _loadChildSidebar(id);
  }

  /// 将选中的儿童档案写入当前儿童上下文（显示字段由档案字段映射，
  /// 实际年龄按出生日期实时计算），并触发右侧侧边栏扩展信息加载。
  ///param info: 检索/保存得到的儿童档案（服务端已解密的明文）
  void setCurrentChild(ChildInfo info) {
    final birth = DateTime.tryParse(info.birthDate) ?? DateTime.fromMillisecondsSinceEpoch(0);
    child = CurrentChild(
      id: info.id,
      visitCardNo: info.visitCardNo ?? '',
      patientId: info.patientId ?? '',
      name: info.name,
      gender: switch (info.sex) {
        '1' => '男',
        '2' => '女',
        _ => '',
      },
      birthDate: birth,
      actualAge: _formatAge(birth),
      phone: info.phone ?? '',
    );
    // 基础信息立即可见；扩展档案/高危因素/检查记录随后异步补全
    _childSidebarData = ChildSidebarData.build(
      child: child,
      ext: null,
      avatarBase64: null,
      highRiskFactors: const [],
      factorsLoaded: false,
      factorsLoadFailed: false,
      checkRecords: const [],
      checkRecordsLoaded: false,
      checkRecordsLoadFailed: false,
      now: _now(),
    );
    _childSidebarLoading = info.id.isNotEmpty;
    notifyListeners();
    unawaited(_loadChildSidebar(info.id));
  }

  /// 并行加载侧边栏所需的扩展档案、最近一次拍照头像、已保存高危因素
  /// 与检查记录汇总。
  ///
  /// 四路请求各自捕获异常：单路失败不阻断其余数据展示；高危因素/检查
  /// 记录失败时分别以 [ChildSidebarData.factorsLoadFailed] /
  /// [ChildSidebarData.examsLoadFailed] 告知界面（提供重试），未完成前
  /// 对应的 Loaded 标志为 false。
  ///param childId: 当前儿童档案 ID（空串直接结束）
  Future<void> _loadChildSidebar(String childId) async {
    if (childId.isEmpty) {
      _childSidebarLoading = false;
      notifyListeners();
      return;
    }
    final requestId = ++_childSidebarRequestId;
    if (!_childSidebarLoading) {
      _childSidebarLoading = true;
      notifyListeners();
    }
    try {
      final service = _childService ?? app.getIt<ChildService>();
      final results = await Future.wait<Object?>([
        _tryLoadArchive(service, childId),
        _tryLatestPhoto(service, childId),
        _tryHighRiskFactors(service, childId),
        _tryCheckRecords(service, childId),
      ]);
      if (!_isCurrentSidebarRequest(requestId, childId)) return;

      final archive = results[0] as ChildArchive?;
      final photo = results[1] as ChildPhoto?;
      final factors = results[2] as List<ChildHighRiskFactor>?;
      final checkRecords = results[3] as List<ChildCheckRecord>?;
      _childSidebarData = ChildSidebarData.build(
        child: child,
        ext: archive?.$2,
        avatarBase64: photo?.avatarBase64,
        highRiskFactors: factors ?? const [],
        factorsLoaded: factors != null,
        factorsLoadFailed: factors == null,
        checkRecords: checkRecords ?? const [],
        checkRecordsLoaded: checkRecords != null,
        checkRecordsLoadFailed: checkRecords == null,
        now: _now(),
      );
    } catch (e) {
      // 服务未注册等未预期异常：记日志并保留基础信息，不向调用方抛出
      // （三路请求各自的失败已在 _try* 内降级处理）
      unawaited(LogHelper.warn('client:MainViewModel._loadChildSidebar', content: '儿童侧边栏信息加载失败：$e'));
    } finally {
      if (requestId == _childSidebarRequestId) {
        _childSidebarLoading = false;
        notifyListeners();
      }
    }
  }

  /// 载入儿童整档（扩展信息等）；失败记日志并返回 null。
  Future<ChildArchive?> _tryLoadArchive(ChildService service, String childId) async {
    try {
      return await service.load(childId);
    } catch (e) {
      unawaited(LogHelper.warn('client:MainViewModel._loadChildSidebar(archive)', content: '儿童扩展信息加载失败：$e'));
      return null;
    }
  }

  /// 载入最近一次拍照头像；失败记日志并返回 null。
  Future<ChildPhoto?> _tryLatestPhoto(ChildService service, String childId) async {
    try {
      return await service.latestPhoto(childId);
    } catch (e) {
      unawaited(LogHelper.warn('client:MainViewModel._loadChildSidebar(photo)', content: '儿童头像加载失败：$e'));
      return null;
    }
  }

  /// 载入已保存高危因素；失败记日志并返回 null（界面显示失败态）。
  Future<List<ChildHighRiskFactor>?> _tryHighRiskFactors(ChildService service, String childId) async {
    try {
      return await service.highRiskFactors(childId);
    } catch (e) {
      unawaited(LogHelper.warn('client:MainViewModel._loadChildSidebar(highRisk)', content: '儿童高危因素加载失败：$e'));
      return null;
    }
  }

  /// 载入儿童检查记录汇总；失败记日志并返回 null（界面显示失败态）。
  Future<List<ChildCheckRecord>?> _tryCheckRecords(ChildService service, String childId) async {
    try {
      return await service.checkRecords(childId);
    } catch (e) {
      unawaited(LogHelper.warn('client:MainViewModel._loadChildSidebar(checkRecord)', content: '儿童检查记录加载失败：$e'));
      return null;
    }
  }

  /// 该请求是否仍对应当前儿童（防切换儿童后过期响应覆盖新数据）。
  bool _isCurrentSidebarRequest(int requestId, String childId) => requestId == _childSidebarRequestId && child.id == childId;

  /// 当前时间（全局时间服务口径，见 time_service.dart）。
  static DateTime _now() => app.getIt<TimeService>().now();

  /// 按出生日期格式化实际年龄（x岁/x岁y个月/y个月，未满月为 0个月）。
  String _formatAge(DateTime birth) {
    // 「现在」取全局时间服务（服务端口径），避免终端本地时钟不一致
    // 影响实际年龄展示
    final now = _now();
    var months = (now.year - birth.year) * 12 + now.month - birth.month;
    if (now.day < birth.day) months--;
    if (months < 0) months = 0;
    final years = months ~/ 12;
    final rest = months % 12;
    if (years > 0) {
      return rest > 0 ? '$years岁$rest个月' : '$years岁';
    }
    return '$rest个月';
  }

  // 功能菜单（登录成功后经 setRoleMenus 以所选角色的权限菜单构建，
  // 数据源为登录响应下发的 SYS_ROLE_PERMISSION ∩ SYS_MENU 可见模块/菜单）
  List<MenuItem> _menus = const [];
  List<MenuItem> get menus => _menus;

  /// 以登录响应下发的角色菜单构建侧边栏树：模块（ITEM_TYPE=1）为一级
  /// 项目、菜单（ITEM_TYPE=2）挂其下，各层按 ITEM_CODE 排序；上级模块
  /// 未授权的散落菜单兜底挂根级（权限数据异常时不丢失入口）。图标经
  /// iconMap 解析、查不到按项目类型回退，与角色管理权限树同一套规则。
  void setRoleMenus(List<Menu> roleMenus) {
    final sorted = [...roleMenus]..sort((a, b) => a.itemCode.compareTo(b.itemCode));

    final hasParent = <String>{};
    for (final m in sorted) {
      final p = m.parentId?.trim() ?? '';
      if (p.isNotEmpty) hasParent.add(m.id);
    }

    final childrenByParent = <String, List<MenuItem>>{};
    for (final m in sorted) {
      final p = m.parentId?.trim() ?? '';
      if (p.isEmpty) continue;
      childrenByParent.putIfAbsent(p, () => []).add(_menuToItem(m));
    }

    // 顶层 = 没有 parentId 的项（无论 itemType），按编码顺序输出
    final result = <MenuItem>[];
    for (final m in sorted) {
      final p = m.parentId?.trim() ?? '';
      if (p.isEmpty) {
        result.add(_menuToItem(m, childrenByParent[m.id] ?? []));
      }
    }

    _menus = result;
    // 菜单集已整体更换：清空选中项、展开态与搜索过滤缓存
    _selectedMenuId = null;
    _breadcrumbs = [];
    _expandedIds.clear();
    _filterCacheKey = '';
    _cachedFilteredMenus = null;
    notifyListeners();
  }

  /// 数据库菜单项目转侧边栏菜单项（图标名解析失败时按项目类型回退）。
  MenuItem _menuToItem(Menu menu, [List<MenuItem> children = const []]) => MenuItem(
    id: menu.id,
    title: menu.itemName,
    icon: menuIconOrFallback(menu.menuIcon, fallback: menuItemTypeIcon(menu.itemType)),
    route: menu.menuRoute,
    children: children,
  );

  // 状态
  String? _selectedMenuId;
  String? get selectedMenuId => _selectedMenuId;

  String? get selectedMenuTitle {
    for (final m in menus) {
      if (m.id == _selectedMenuId) return m.title;
      for (final c in m.children) {
        if (c.id == _selectedMenuId) return c.title;
      }
    }
    return null;
  }

  List<String> _breadcrumbs = [];
  List<String> get breadcrumbs => _breadcrumbs;

  String _searchKeyword = '';
  String get searchKeyword => _searchKeyword;

  String _filterCacheKey = ''; // 上次计算时使用的关键词
  List<MenuItem>? _cachedFilteredMenus; // 上次过滤的结果

  bool _collapsed = false;
  bool get collapsed => _collapsed;

  final Set<String> _expandedIds = {};

  String get userName => loginUser.userName;

  /// 当前登录角色名称：优先取登录接口按所选「角色-科室」授权组合下发的
  /// roleName；未下发时回退按当前角色 ID 从角色组合列表解析（列表未加载、
  /// 角色 ID 为空或不在列表中时为 null，界面按需隐藏）。
  String? get roleName {
    final granted = loginUser.roleName?.trim() ?? '';
    if (granted.isNotEmpty) return granted;
    final roleId = loginUser.roleId;
    if (roleId.isEmpty) return null;
    for (final role in _roles) {
      if (role['id'] == roleId) return role['roleName'];
    }
    return null;
  }

  // 方法
  void selectMenu(MenuItem menu, List<String> path) {
    _selectedMenuId = menu.id;
    _breadcrumbs = path;
    notifyListeners();
  }

  void setSearchKeyword(String keyword) {
    _searchKeyword = keyword;
    if (keyword.isNotEmpty) _collectParentIds(menus);
    notifyListeners();
  }

  void toggleCollapse() {
    _collapsed = !_collapsed;
    notifyListeners();
  }

  void toggleExpand(String menuId) {
    _expandedIds.contains(menuId) ? _expandedIds.remove(menuId) : _expandedIds.add(menuId);
    notifyListeners();
  }

  bool isExpanded(String menuId) => _expandedIds.contains(menuId);

  List<MenuItem> get filteredMenus {
    // 关键词没变 → 直接返回缓存，不再递归过滤
    if (_filterCacheKey == _searchKeyword && _cachedFilteredMenus != null) {
      return _cachedFilteredMenus!;
    }
    // 关键词变了 → 重新计算并更新缓存
    _filterCacheKey = _searchKeyword;
    _cachedFilteredMenus = _searchKeyword.isEmpty ? menus : _filterMenus(menus, _searchKeyword);
    return _cachedFilteredMenus!;
  }

  List<MenuItem> _filterMenus(List<MenuItem> menus, String keyword) {
    final result = <MenuItem>[];
    for (final menu in menus) {
      final children = _filterMenus(menu.children, keyword);
      if (menu.title.contains(keyword) || children.isNotEmpty) {
        result.add(
          MenuItem(
            id: menu.id,
            title: menu.title,
            icon: menu.icon,
            children: children,
          ),
        );
      }
    }
    return result;
  }

  void _collectParentIds(List<MenuItem> menus) {
    for (final menu in menus) {
      if (menu.children.isNotEmpty) {
        _expandedIds.add(menu.id);
        _collectParentIds(menu.children);
      }
    }
  }

  MenuItem? findMenuById(String? id) {
    if (id == null) return null;

    MenuItem? find(List<MenuItem> list) {
      for (final m in list) {
        if (m.id == id) return m;
        final r = find(m.children);
        if (r != null) return r;
      }
      return null;
    }

    return find(menus);
  }

  // 切换角色
  bool _switchingRole = false;
  bool get switchingRole => _switchingRole;

  String? _errorMsg;
  String? get errorMsg => _errorMsg;

  /// 切换「角色-科室」授权组合：调后端校验目标组合归属并更新会话身份
  /// 上下文，成功后以响应下发的用户信息（角色/科室/院区/医院）与角色
  /// 权限菜单刷新全局登录用户与侧边栏（菜单集整体更换，选中/展开/搜索
  /// 态由 setRoleMenus 清空，随后与登录同口径默认打开首页——新角色未
  /// 授权首页菜单时维持「请从左侧选择功能菜单」占位）；当前儿童与右侧
  /// 信息侧边栏一并清空——儿童归属旧授权组合的科室/医院，切组合
  /// （尤其跨院）后沿用必失配。
  ///param roleId: 目标角色 ID
  ///param deptId: 目标角色适用科室 ID（空/缺省表示存量未指定科室的哨兵组合）
  ///returns: 是否切换成功（失败时 errorMsg 带提示，原会话与菜单不变）
  Future<bool> switchRole(String roleId, {String? deptId}) async {
    if (_switchingRole) return false;
    _switchingRole = true;
    _errorMsg = null;
    notifyListeners();

    try {
      final service = _accountService ?? app.getIt<AccountService>();
      final result = await service.switchRole(roleId, deptId: deptId);

      // 更新全局登录用户（携带新角色 ID，供主界面信息栏与各业务页取用）
      app.loginUser = result.user;
      // 以全局值同步工作副本——替换整个实例而非改字段，否则
      // Selector<MainViewModel, LoginUser> 因引用未变不会刷新顶部显示
      loginUser = result.user;

      // 清空当前儿童并复位右侧信息侧边栏（使在途侧边栏加载一并失效；
      // TAB 回到当前儿童，避免沿用旧授权组合下打开的初筛等列表）：
      // 儿童归属旧授权组合的科室/医院，切换组合（尤其跨院）后沿用必失配，
      // 未选儿童时各业务页经各自监听回落到「未选儿童」空态
      _childSidebarRequestId++;
      child = _emptyChild();
      _childSidebarData = null;
      _childSidebarLoading = false;
      _childSidebarTab = SidebarTab.current;

      // 以新角色下发的菜单重建侧边栏，随后与登录同口径默认打开首页：
      // 身份上下文（医院/院区/科室/角色）整体变化后回落 Dashboard，
      // 避免内容区停在「请从左侧选择功能菜单」空占位；新角色未授权
      // 首页菜单时 openDefaultMenu 不动，维持占位
      setRoleMenus(result.menus);
      openDefaultMenu();

      return true;
    } catch (e, st) {
      LogHelper.error('client:MainViewModel.switchRole', e, st);
      _errorMsg = e.toString().replaceFirst(RegExp(r'^\w*(Exception|Error):\s*'), '');
      return false;
    } finally {
      _switchingRole = false;
      notifyListeners();
    }
  }

  /// 重新登录前的状态清理
  void resetForRelogin() {
    _selectedMenuId = null;
    _breadcrumbs = [];
    _searchKeyword = '';
    _filterCacheKey = '';
    _cachedFilteredMenus = null;
    _expandedIds.clear();
    _collapsed = false;
    _menus = const [];
    child = _emptyChild();
    // 侧边栏一并清空，并使在途加载请求失效
    _childSidebarRequestId++;
    _childSidebarData = null;
    _childSidebarLoading = false;
    _childSidebarCollapsed = false;
    _childSidebarTab = SidebarTab.current;
    notifyListeners();
  }

  /// 打开帮助中心（伪菜单 id，不出现在侧边栏，仅驱动内容区）
  void openHelpCenter() {
    _selectedMenuId = 'help-center';
    _breadcrumbs = ['帮助中心'];
    notifyListeners();
  }

  /// 登录成功后默认打开首页：在角色菜单树中递归找 route 为 '/home' 的
  /// 叶子菜单并按侧边栏点击同口径选中（含面包屑）；角色未授权首页菜单
  /// 时不动，内容区维持「请从左侧选择功能菜单」占位。
  void openDefaultMenu() {
    openMenuByRoute('/home');
  }

  /// 按路由打开功能菜单（递归搜索角色已授权菜单树，命中叶子菜单即选中
  /// 并刷新内容区，同时展开其全部祖先模块——与手工逐级点击菜单一致，
  /// 供侧边栏初筛列表双击记录等编程式导航使用；未授权/未找到时保持
  /// 当前内容区不变）。
  ///param route: 菜单路由（如 '/asd/initialScreening'）
  void openMenuByRoute(String route) {
    MenuItem? found;
    var path = <String>[];
    var ancestors = <String>[];

    void search(List<MenuItem> list, List<String> parentPath, List<String> parentIds) {
      for (final menu in list) {
        if (found != null) return;
        final p = [...parentPath, menu.title];
        if (menu.children.isEmpty) {
          if (menu.route == route) {
            found = menu;
            path = p;
            ancestors = parentIds;
          }
        } else {
          search(menu.children, p, [...parentIds, menu.id]);
        }
      }
    }

    search(menus, [], []);
    if (found == null) return;
    // 展开祖先模块（已展开的重复加入无害；子菜单可见性由搜索态兜底）
    _expandedIds.addAll(ancestors);
    selectMenu(found!, path);
  }
}
