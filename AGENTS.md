# AGENTS.md

面向 AI 编码代理的项目指南。项目详情见根目录 `README.md`，本文件聚焦「如何正确地在本仓库写代码」。

## 项目概述

AiCMHCS（智慧儿童孤独症管理系统）：为满足国家信创要求，技术栈已从 Serverpod + PostgreSQL 整体迁移为 **Dart Frog + 达梦 DM8**。现为 Dart Workspace 组织的三个子包（client / server / common），不再依赖 Serverpod、Redis 或 Docker。注释、文档、提交信息一律使用**中文**。

- DM8 没有官方/社区 Dart 驱动，后端通过 **DPI 原生接口（`dart:ffi` 直绑 `dmdpi.dll`）** 访问数据库；
- 数据访问层已抽象为 `DatabaseGateway` 三实现：**网络版达梦 DM8（DPI）/ 单机版 SQLite**（`package:sqlite3`）/ **PostgreSQL**（`package:postgres` 纯 Dart 驱动，无信创要求医院可选发行档），由环境变量 `AICMHCS_DB_DRIVER`（dm 默认 / sqlite / postgres）切换；
- 业务表主键统一为**应用侧生成的 UUID v7（CHAR(36)）**：`server/lib/utils/uuid_util.dart` 的 `newUuid()`（48 位毫秒时间戳前缀 + 同毫秒单调计数器，字符串序=生成序，`ORDER BY ID` 语义与自增时代一致；仅 SYS_LOGIN_LOG / SYS_OPERATION_LOG 仍自增）——INSERT 前置生成、无自增回读环节，多进程 / 多 isolate 并发写入无冲突；
- 运行后端需本机安装 DM8（默认 `C:\dmdbms`，实例端口 5236；`AICMHCS_DB_DRIVER=sqlite` / `postgres` 时无需 DM8），并安装 dart_frog CLI：`dart pub global activate dart_frog_cli`。

## 仓库结构与生成物

```
client/   Flutter 应用（MVVM，原 aicmhcs_flutter 更名并入）
server/   Dart Frog 后端：routes / lib(database(engine, migrator), services, utils, models) / tool / test
common/   前后端共享包：lib/models（basic 行政区划 / system 医院、登录用户）+ lib/utils（SecurePayload 报文加解密）
database/         DBA 级初始化脚本：01_init_schema.sql（DM8 表空间+账号，SYSDBA 执行）、01_init_postgres.sql（PostgreSQL 建库+应用角色，超级用户 psql 执行）；建表与结构变更在代码中（server/lib/database/migrator/migrations/，三方言迁移）
tools/            init_db.sh / start_backend.sh / serve_frontend.sh / deploy_test.sh / start_backend_test.sh / serve_frontend_test.sh（Git Bash 运行）。deploy_test.sh 一键发布测试环境到 `D:\AiCMHCS-Test`：后端镜像副本 backend/server/build × backend/common（相对结构与仓库一致，产物零改写）+ 前端副本，与 server/build 解耦——**测试环境运行中不阻塞 dart_frog build / F5**；结束自动经计划任务重新拉起 8090/5273
```

**禁止手动编辑**（生成物，改动会被覆盖）：

- `server/build/**`、`server/.dart_frog/**` — `dart_frog build/dev` 的产物；
- `client/{android,ios,linux,macos,windows}/flutter/generated_*` 等平台生成文件。

## 常用命令

```bash
# 依赖（必须在仓库根目录执行，Workspace 会解析三个子包）
flutter pub get

# 初始化达梦数据库（Git Bash；建表空间/账号 → 结构迁移 → 演示账号，可重复执行）
# ⚠️ 内部会 DROP USER AICMHCS CASCADE，清空应用模式全部数据；SKIP_SEED=1 跳过迁移与演示数据
./tools/init_db.sh

# 重灌演示账号（改了演示账号后；结构变更走迁移，见「口令与数据库对象」）
cd server && dart run tool/seed_demo_data.dart                                  # 达梦（默认）
cd server && AICMHCS_DB_DRIVER=sqlite dart run tool/seed_demo_data.dart         # 单机版
cd server && AICMHCS_DB_DRIVER=postgres dart run tool/seed_demo_data.dart       # PostgreSQL（先跑 database/01_init_postgres.sql）

# 启动后端（http://localhost:8080；dart_frog dev 需要交互终端，支持热重载）
cd server && dart_frog dev
# 无终端环境（后台/CI）用生产模式（build 后必须跑修复脚本，
# 否则 dart_frog 生成的 workspace 共享包 path 有误、服务起不来）：
cd server && dart_frog build && dart run tool/fix_build_overrides.dart && dart run build/bin/server.dart
# 一键脚本（旧进程清理 + 构建 + 修复 + 启动）：
./tools/start_backend.sh

# 启动前端（Web 调试）
cd client && flutter run -d chrome      # 或 -d web-server --web-port 5173

# 检查（提交前执行；后端测试为纯单元测试，无需数据库）
cd server && dart analyze && dart format --set-exit-if-changed . && dart test
cd client && flutter analyze && dart format --set-exit-if-changed . && flutter test
```

端口约定：后端 API `8080`（端口由 dart_frog 标准环境变量 `PORT` 覆盖，`dev` 与 `build` 产物均生效）、前端静态托管 `5173`、DM8 `5236`。

环境变量（后端 `lib/app_config.dart` 读取，默认值对准本机开发环境）：`AICMHCS_DB_DRIVER`（dm 默认 / sqlite 单机版 / postgres 开源库版）、`AICMHCS_DB_HOST`（LOCALHOST）、`AICMHCS_DB_PORT`（达梦 5236 / PostgreSQL 5432，未配置时按驱动取默认）、`AICMHCS_DB_USER`（达梦 AICMHCS / PostgreSQL aicmhcs，最小权限应用账号，不用 SYSDBA/postgres）、`AICMHCS_DB_PASSWORD`（Aicmhcs@2026）、`AICMHCS_DB_FILE`（SQLite 数据文件，默认 data/aicmhcs.db）、`AICMHCS_DB_NAME`（PostgreSQL 数据库名，默认 aicmhcs）、`AICMHCS_DB_SSL`（PostgreSQL 库连接 SSL 模式，`disable` 默认 / `require`——内网直连默认关闭，业务报文保密性由信封加密承担；达梦 DPI / SQLite 无此概念）、`AICMHCS_SQLITE3_DLL`（sqlite3.dll 路径，默认 exe 同目录 → 系统 winsqlite3.dll）、`AICMHCS_FIELD_MASTER_KEY`（字段加密主密钥，base64 的 32 字节；未设时走密钥文件，生产/等保环境必须以本变量注入实现密钥与数据分离）、`AICMHCS_FIELD_KEY_FILE`（字段加密密钥文件，默认 data/aicmhcs.field.key，首启自动生成——单机版交付依赖此机制，密钥文件须单独备份，丢失即无法解密存量数据）、`DM_HOME`（定位 `dmdpi.dll`）、`AICMHCS_DEEPSEEK_API_KEY`（初筛 AI 建议的 DeepSeek Key，生产必须经此注入、勿落版本库）/`AICMHCS_DEEPSEEK_BASE_URL`（默认官方地址，可指内网代理）/`AICMHCS_DEEPSEEK_MODEL`（默认 deepseek-chat）。初始化脚本另有 `DM_HOST`/`DM_PORT`/`DM_SYSDBA_PWD`/`APP_DB_PWD`，见 `tools/init_db.sh` 头部注释。

演示账号：`admin/Admin@123`（系统管理员）、`doctor01/Doctor@123`（儿童心理医生）、`teacher01/Teacher@123`（教师）、`parent01/Parent@123`（家长）。

## 架构与代码约定

### 后端（server，Dart Frog）

分层：`routes/`（HTTP 适配，文件路径即 URL）→ `services/`（业务逻辑）→ `lib/database/`（数据访问层，分两块：`engine/` 为网关抽象与达梦/SQLite/PostgreSQL 三实现，`migrator/` 为结构迁移——`schema_migrator.dart` 执行器 + `migrations/` 逐版本迁移文件与注册表）；达梦 FFI 绑定在 `lib/database/engine/dm/`（DPI / DmGateway）、SQLite 实现在 `lib/database/engine/sqlite/`、PostgreSQL 实现在 `lib/database/engine/postgres/`（三者共用 `engine/worker_gateway.dart` 的独立隔离区串行架构），字段加密工具 `FieldCipher` 与主键生成 `uuid_util.dart` 在 `lib/utils/`、API 请求体模型在 `lib/models/`；共享业务模型在 `common/lib/models/`（统一经 `package:common/model.dart` barrel 导入），DB 行解析（`fromRow` 类函数）留在服务层。**没有 ORM/代码生成环节**（协议就是手写 JSON + 手写模型；数据库结构走**手写版本化迁移**，见「口令与数据库对象」）。

- **入口注入**：`main.dart` 自定义 `run()` 在启动时按 `AICMHCS_DB_DRIVER` 经 `openDatabaseGateway()`（`lib/database/engine/db_factory.dart`）打开网关（dm → `DmGateway` / sqlite → `SqliteGateway` / postgres → `PostgresGateway`，三者共用 `worker_gateway.dart` 的独立隔离区串行架构）、经 `FieldCipher.fromConfig()` 解析字段加密密钥、带密钥跑 `SchemaMigrator.migrate()` 对齐结构、创建 `AuthService`，经 `handler.use(provider<T>(...))` 注入管线（现有 `DatabaseGateway` / `FieldCipher` / `AuthService` / `AdminDivisionService` / `OperationLogService`，操作日志另经 `LogHelper.service` 静态注入供无 context 位置调用）；路由内 `context.read<T>()` 获取。新增单例服务照此在 `main.dart` 注册；
- **统一响应**：`{'code': 0|非0, 'message': '...', 'data': ...}`，`code == 0` 表示成功。业务码与 HTTP 状态对应：40001/40002→400、40101/40102/40103→401、40301→403、40500→405、50000→500（全局兜底）。参照 `routes/api/auth/login.dart` 的 `_error` helper。响应报文会被 `/api` 加密中间件整体封入信封（见「安全层现状」）；
- **业务异常模式**：service 层抛带 `httpStatus/code/message` 的异常（现有 `AuthException`，新模块可仿建），路由 `catch` 后转错误响应；用户不存在与口令错误统一提示，避免账号枚举；
- **中间件**：全局 `routes/_middleware.dart`（CORS `*` 供 Flutter Web 跨域 + 未捕获异常兜底 500 并落操作日志）；报文加解密与会话校验的共用实现抽在 `server/lib/middlewares/api_secure_middleware.dart`（`apiSecureMiddleware`），**由各叶子路由段的 `_middleware.dart` 引用**（现挂 `routes/api/auth/`、`routes/api/adminDivision/`、`routes/api/hospital/`、`routes/api/campus/`、`routes/api/department/`、`routes/api/menu/`、`routes/api/role/`、`routes/api/user/` 与 `routes/api/logs/`）。⚠️ 加密中间件**不能挂在会被路径穿越的段**（如 `routes/api/`）：dart_frog Router 对 mount 内层路由不命中时会回退尝试下一个 mount，且重建 context 时丢弃 shelf request context——路径穿越段先读掉 body 流后，最终命中段的中间件再读 body 会因 shelf 请求体只能读一次而报错，非 GET 请求全部 400。新增 API 模块时在其目录下建 `_middleware.dart` 一行引用 `apiSecureMiddleware` 即可（详见「安全层现状」）；
- **鉴权**：`Authorization: Bearer <token>`。令牌为内存会话（64 位十六进制，2 小时滑动续期，重启失效——生产环境应落库或接缓存）；登录同时下发会话密钥 `sessionKey`（`LoginSession` 持有，与 token 同生命周期），非白名单 `/api` 请求由加密中间件统一 `verifySession` 校验。登录审计 IP 经 `routes/api/auth/login.dart` 的 `_clientIp` 解析：`X-Forwarded-For` 优先（多级取第一段）、缺失时回退 TCP 连接对端真实地址（直连场景浏览器/客户端不带 XFF，勿删回退逻辑）；生产经 nginx 部署须配置 `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;`（否则只能记录到代理地址），且直连客户端理论上可伪造 XFF 头——等保审计如需强校验，可后续演进为「仅信任已知代理网段传来的 XFF」。

### 数据库访问约定（信创核心约束，务必遵守）

- 业务代码统一经 `DatabaseGateway`（`lib/database/engine/database_gateway.dart`）访问数据库，**不要直接使用 `Dpi` / `DmConnection` / sqlite3 / postgres 包**（FFI 调用同步阻塞，会卡住 HTTP 事件循环）；三个实现（`DmGateway` / `SqliteGateway` / `PostgresGateway`）共用 `lib/database/engine/worker_gateway.dart` 的 isolate 工作区基类：连接在独立 isolate 串行执行，默认 30 秒超时；达梦/PostgreSQL 侧 `query`/`ping` 失败自动重连并重试一次，`execute`/`executeDirect` **不重试**（防重复写入）。`Dpi.open()` 已处理 DLL 依赖链多轮加载（`dmdpi → dmcomm → libcrypto`），勿重复造轮子；PostgreSQL 网关把业务 SQL 的 `?` 占位符自动改写为 `$n` 位置参数、结果列名统一转大写返回（PG 将未加引号标识符折叠为小写），详见 `postgres_gateway.dart` 头注释；
- **字符集**：达梦全程走 DPI 的 W 系列（UTF-16）接口，GB18030 实例由 DPI 自动转码，Dart 侧始终处理 Unicode。`dpi_bind_param` 无宽字符版本——**绑定参数只支持 ASCII**；该限制已下沉到 `DmGateway`（`lib/database/engine/dm/dm_param_rewrite.dart` 自动把非 ASCII 参数转义内联、ASCII 照常绑定），**业务层直接写参数化 SQL，中文参数照常传，不要手拼 SQL 字面量**（SQLite / PostgreSQL 网关无此限制，统一走参数绑定）；
- SQL 占位符 `?` 各库通用；`DbResult` 所有列以字符串返回（NULL 为 null；PostgreSQL 网关将 DATE/TIMESTAMP 列格式化为 `yyyy-MM-dd` / `yyyy-MM-dd HH:MM:SS` 本地时间口径，与达梦 DPI 字符串口径一致），数值/时间由模型层按需转换（参照 `AuthService._loginUserFromRow`）；
- **敏感字段加密存储（等保）**：`SYS_USER.PHONE` / `SYS_USER.ID_CARD_NO` 等敏感个人信息列存 `FieldCipher`（`lib/utils/field_cipher.dart`）的 AES-256-GCM 密文（`v1:` 版本前缀 + base64，同明文每次密文不同），配套冗余哈希列 `PHONE_HMAC` / `ID_CARD_NO_HMAC`（HMAC-SHA256 盲索引，应用侧密钥防穷举）供精确查询——查询一律在应用侧 `cipher.mac(purpose, 明文)` 后 `WHERE <字段>_HMAC = ?` 绑定，**不支持 LIKE 模糊查询/排序**；写入经 `seal`、读出经 `open`（不带版本前缀的存量明文原样返回兜底）；purpose 按字段区分（现有 `FieldCipher.phonePurpose` / `FieldCipher.idCardNoPurpose`），新敏感字段选新 purpose 即可派生独立子钥；密文与 HMAC 均为 ASCII，天然满足达梦绑定参数限制；**日志与异常信息中不得输出解密后的明文**；
- **时间列**：统一在 Dart 侧用 `formatTimestamp(DateTime.now())` 生成后作为参数绑定写入（达梦/PostgreSQL 隐式转 TIMESTAMP(0)，PostgreSQL 参数以 unspecified OID 下发由服务端推断；SQLite 的 `CURRENT_TIMESTAMP` 是 UTC，且 Windows 系统 winsqlite3.dll 的 `'localtime'` 修饰符返回 NULL，SQL 端时间函数不可依赖）；
- SQLite 网关（`lib/database/engine/sqlite/sqlite_gateway.dart`）：Windows 原生库解析顺序 `AICMHCS_SQLITE3_DLL` → exe 同目录 `sqlite3.dll` → 系统 `winsqlite3.dll`（单机版打包时随包分发官方 sqlite3.dll 即可）；`:memory:` 供测试，按路径缓存防 dart_frog 热重载泄漏 isolate。依赖锁定 `sqlite3` **2.4.0 双保险**：`server/pubspec.yaml` 精确锁定（勿加 `^`）+ 根 `pubspec.yaml` 的 `dependency_overrides`——后者优先级高于一切约束，实测连 `pub upgrade --major-versions` 都会被挡下（pub 会警告 `dependency_overrides prevents upgrades for: sqlite3`，属预期，无需处理）。原因：3.x 删除了 `open.dart` 的动态库覆盖机制、改为构建期 hook 下载预编译库，与 dart_frog 打包/离线信创环境/随包分发 dll 冲突。将来若要升 3.x，必须先删根 pubspec 的 override。

### 口令与数据库对象

- 口令散列：`sha256(salt + password)` 十六进制，存储格式 `salt:hash`（salt 为 16 字节随机数的十六进制）。演示数据 `tool/seed_demo_data.dart` 直接复用 `PasswordUtil.makeStoredPassword`（`server/lib/utils/password_util.dart`，仅服务端持有的加盐散列生成/校验），算法天然一致，不存在两处维护。口令复杂度按等保三级校验（8-32 位、不得与登录账号相同、大写/小写/数字/特殊字符至少三类），规则与文案统一在 **common 包 `common/lib/utils/password_policy.dart` 的 `PasswordPolicy`**（`complexityError` 用户表单/服务端兜底、`quickError`/`strongError` 修改密码场景）：新增与重置口令时服务端 `UserService._requiredPassword` 兜底、前端 `user_info_form.dart` 与 `change_password_dialog.dart` 即时提示均调同一实现，改规则只改 common 一处；
- 数据库：达梦为 `AICMHCS` 模式，SQLite 为单个数据文件（默认 `data/aicmhcs.db`），PostgreSQL 为独立数据库 `aicmhcs`（对象建在库内 public 模式）。现有表（除 `SYS_LOGIN_LOG`/`SYS_OPERATION_LOG` 外主键统一 CHAR(36) UUID v7，由应用侧 `newUuid()` 生成）：`SYS_USER`（系统用户，v7 改造为 USER_TYPE 用户类别 + PERMISSION_LEVEL 权限级别（0-个人级/1-机构级/2-跨机构级）角色体系，时间列 CREATE_TIME/UPDATE_TIME，PHONE 与 ID_CARD_NO 存密文并配 `*_HMAC` 盲索引列，另有 HIS/MCHIS 用户代码、CERT_ID、AVATAR_IMAGE（v13 用户头像 base64）、SIGNATURE_IMAGE、DEPT_ID、HOSP_ID（与 SYS_CAMPUS.HOSP_ID 同名对齐），见「数据库访问约定」；存量 TEACHER/PARENT 类别原值保留待人工订正）、`SYS_LOGIN_LOG`（登录审计，自增主键）、`SYS_OPERATION_LOG`（操作日志，自增主键，见「操作日志」）、`SYS_SCHEMA_VERSION`（迁移版本历史，INT 主键）、`BASE_ADMIN_DIVISIONS`（行政区划基础表，CODE 主键，v3 seed 导入）、`SYS_HOSPITAL`（医院表，医联体树形 PARENT_ID 自关联，v5）、`SYS_CAMPUS`（院区表，HOSP_ID 关联医院，v6，删除医院/院区前须先删院区/科室——服务层校验）、`SYS_DEPARTMENT`（科室表，HOSP_ID 关联医院 + CAMPUS_ID 可选关联院区 + PARENT_ID 自关联下级科室，v9；顶级科室可直挂医院根或挂院区下（2026-11-10 起取消「已设院区必须挂院区下」限制）、删科室须先删下级）、`SYS_MENU`（菜单表，「模块→菜单→操作」树 PARENT_ID 自关联，v10，ITEM_CODE 全表唯一经服务层校验、删上级须先删下级）、`SYS_ROLE`（角色表，HOSP_ID 关联医院按医院隔离，v11，ROLE_CODE/ROLE_NAME 同医院内唯一经服务层校验，删除时连带清空 SYS_ROLE_PERMISSION 与 SYS_USER_ROLE）、`SYS_ROLE_PERMISSION`（角色权限表，ROLE_ID+MENU_ID 复合主键关联 SYS_MENU，v11，全量覆盖式保存）、`SYS_USER_ROLE`（用户角色表，v12 建（USER_ID+ROLE_ID 复合主键）、v18 扩展为 USER_ID+ROLE_ID+DEPT_ID 三元复合主键——DEPT_ID 记录各角色适用科室，**科室必填**（勾选角色须至少设置一个适用科室，服务端兜底校验），约定哨兵值 '00000000-0000-0000-0000-000000000000' 仅作 v18 迁移对存量关联行的回填占位（升级用户重新编辑保存补选科室，读取侧把哨兵行归一为空列表、协议层不出现哨兵值——达梦按 Oracle 兼容把空串作 NULL 且 CHAR 定长补空格，空串不可作哨兵）；随用户保存全量覆盖、角色须属于用户所在医院、适用科室须属于该医院）、儿童建档四表 `CHILD_INFO`/`CHILD_EXT_INFO`/`CHILD_GUARDIAN_INFO`/`CHILD_PHOTO`（v15/v17/v23：CHECK_TIME 为 DATE 列；CHILD_PHOTO 一行 = PHOTO（竖版 720×900）+ AVATAR（320×320 头像）+ PHOTO_THUMB（v23 补列，PHOTO 等比缩小 180×225 缩略图）三列均存 JPEG base64（服务层单字段限长 1MB），拍照/上传对话框确定时一并生成、随建档保存（add/update 的 photo 负载）或 photoSave 独立保存落库，PHOTO_THUMB 可空、不做存量回填（后端无图像解码能力），客户端列表对 NULL 缩略图回退显示头像；四表均冗余归属列 CREATOR_ID/CREATOR_NAME + DEPT_ID/DEPT_NAME/CAMPUS_ID/CAMPUS_NAME + HOSP_ID/HOSP_NAME，建档时取自创建人会话、修改不更新；敏感字段密文 + HMAC 盲索引见「数据库访问约定」）、儿童高危因素表 `CHILD_HIGH_RISK_FACTOR`（v20：CHILD_ID 建索引；HIGH_RISK_FACTOR_ID 逻辑引用高危因素字典 ID（v24 由 HIGH_RISK_FACTOR 改名，三方言语法差异见 v7/v24 迁移先例），RISK_FACTOR_CODE/NAME/COLOR/LEVEL/SCORE 为保存当时的字典值冗余快照，REMARK 为该儿童录入的高危因素备注（≤100 字，随档案整单保存；v22 对先于「v20 补写 REMARK」应用过 v20 的存量库按方言探测条件补列、幂等——改已应用的迁移对存量库不生效，教训见此）；随档案保存**整表替换**——先全量校验字典行存在且属本院、通过后再删后插，校验失败保留旧集合不落半途状态；儿童建档页【高危因素】TAB 五色卡片树勾选：绿色【无母亲及胎儿、新生儿的高危因素】为纯界面「无高危」标记，与其余四色**互斥（勾选一方自动清除另一方，不灰化禁用）且不落库**——保存时客户端/服务端双层过滤；浏览时库内无记录则界面默认勾选该标记项；另按 `BASE_HIGH_RISK_FACTOR_EXCLUSION` 互斥规则表自动清除同组已勾选项（如早产三个胎龄段三选一，行尾【互斥】标签悬停可见同组项，清除时同步清备注并 SnackBar 告知），服务端保存前同组多选一律 40001 拒绝（校验先于删除，保留旧集合）；**自动筛查**（`client/lib/utils/high_risk_auto_screening.dart`，映射目标名称须与字典 RISK_FACTOR_NAME 原文一致——橙色窒息项字典原文即「室息」）：扩展信息【出生孕周/出生体重/Apgar-5分钟/颅内出血级别/出生缺陷(0-6天与7-28天)/SGA分型/孕产史七项/受孕方式/糖尿病/妊娠期高血压/巨细胞病毒/甲亢甲减/HIV梅毒/产次+生育年龄/吸毒史】等触发字段变更后自动勾选/清除对应高危因素；筛查只做映射**不含互斥逻辑**——同组只能选其一统一由互斥规则表生效（互斥名单唯一来源，勿在筛查代码另设内置互斥名单）；VM 跟踪**筛查自动勾选**的 ID 集合，条件不再满足时仅清除这些项——**手动勾选不受筛查影响、可自由勾选并随档案保存**（需求 2026-11-21 明确，早期「管理全集未命中一律清除」口径已废弃）；命中集合未变化时跳过重算与通知（避免逐键通知整页重建）；【SGA分型】选项为匀称型/非匀称型（存量轻度SGA/重度SGA 经 `childFlagDropdown` 存量值兜底显示 hint，原值保留待人工订正）；黄/橙/红/紫每项末尾【...】菜单可编辑备注，备注显示在名称后括号内并落 REMARK 列）与字典 `BASE_DICT`/`BASE_DICT_ITEM`（v14，DICT_CODE 同医院唯一、ITEM_CODE 同字典唯一经服务层校验）、高危因素字典 `BASE_HIGH_RISK_FACTOR`（v19，按医院隔离，RISK_COLOR 存中文五色（绿色/黄色/橙色/红色/紫色）、RISK_LEVEL 存数据字典 DICT_CODE=99010001 的 ITEM_VALUE、RISK_SCORE 为 TINYINT 分值且 PostgreSQL 方言用 SMALLINT，RISK_FACTOR_CODE 同医院内唯一经服务层校验；儿童建档页快速新增走 `/api/highRiskFactor/quickAdd`：大类固定「其它」、编码按颜色默认映射黄 02990000/橙 03990000/红 04990000/紫 05990000 且**允许重复**）、高危因素互斥规则表 `BASE_HIGH_RISK_FACTOR_EXCLUSION`（v21：按医院隔离、HOSP_ID 建索引；FIRST/SECOND 必填、THIRD 可空，三个 ID 均逻辑引用 BASE_HIGH_RISK_FACTOR.ID 且须同属本院，组合按无序集合判重——A+B 与 B+A 视为同一规则）、国家法定节假日表 `BASE_HOLIDAY`（v27：按医院隔离、HOSP_ID 建索引；一行 = 一个放假区间——START_DATE/END_DATE 为 DATE 列（服务端校验 yyyy-MM-dd 且起始不得晚于截止）+ HOLIDAY_TYPE 节假日类型（1-元旦，2-春节，3-清明节，4-劳动节，5-端午节，6-中秋节，7-国庆节，8-其它，标签单一来源在 common 模型 `BaseHoliday.holidayTypeLabels`）；主键为数据库自增 BIGINT IDENTITY（同 SYS_LOGIN_LOG 例外约定，非 UUID v7；新增不回读主键、客户端整表重拉）；创建人/医院冗余列由服务端从令牌会话推导、修改仅刷新 UPDATE_TIME；列表按 START_DATE DESC 排序）、孤独症初筛两表 `ASD_INITIAL_SCREENING`（v25：经 CHILD_ID 关联儿童、按医院隔离、CHILD_ID 建索引；CHECK_MONTH 检查时段 3/6/8/12/18/24/30/36/48/60/72（48/60/72=4/5/6 岁），同一儿童同一时段至多一条由服务层查重后走 INSERT/UPDATE；HAS_REFERRAL='0' 时 REFERRAL_HOSP_NAME 统一落「无」（NOT NULL 列且达梦空串作 NULL，不可用空串占位）、REFERRAL_HOSP_ID/REFERRAL_DEPT_ID 选中字典项时存 BASE_DICT_ITEM.ID 可空；实足/纠正年龄三段由客户端按检查日期算好随保存下发）与 `SCALE_WSCMBD`（v25：儿童心理行为发育问题预警征象筛查表，自增主键、全局基础数据不按医院隔离、无管理界面，基础条目由运维侧自行录入——界面该月龄条目为空即提示字典未配置；v28 给 ASD_INITIAL_SCREENING 补 GUIDANCE 指导建议（VARCHAR(1000) 可空）与 NEXT_CHECK_DATE 下次检查日期（DATE 可空））、指导建议模板管理两表 `BASE_GUIDANCE_TEMPLATE`/`BASE_GUIDANCE_TEMPLATE_ITEM`（v32 建表、v33 删除旧表 ASD_INITIAL_SCREENING_GUIDANCE：均按医院隔离；模板表一行 = 一个具名模板——TEMPLATE_NAME 同医院唯一经服务层校验、DISPLAY_ORDER 显示顺序可空（列表排序非空在前按值升序、空值按创建时间续后，CASE 排序三方言通用）；项目表一行 = 模板下一条指导建议（GUIDANCE_TYPE 类别可空（填则 50 字节限长）+ GUIDANCE 内容按 UTF-8 字节限长 1000 + IS_PERSONAL 0-公共/1-个人），TEMPLATE_ID 逻辑引用模板并建索引、不可改；创建人与医院/科室/院区冗余列由服务端从令牌会话推导、修改不更新；删除模板连带删除其全部项目（服务层处理）；项目公用查询 `/api/guidanceTemplate/itemQuery` 按模板 ID 查询（初筛页与管理页共用），排序 GUIDANCE_TYPE 升序、空类别排最后（CASE 写法三方言通用）；初筛页指导建议选择改读本表默认模板 01a21bb5-b4df-7000-bb50-bbb3c24a025d（客户端常量 GuidanceTemplateService.defaultTemplateId，模板行由运维侧按医院自行录入——无默认模板行时 itemQuery 报「指导建议模板不存在」）；模板表 UI 无新增/修改/删除入口（2026-11-27 取消），服务端模板 CRUD 路由保留）、儿童转诊表 `CHILD_REFERRAL`（v26 建、v30 列改名 REFL_*——REFL_DATE/REFL_TYPE/REFL_REASON/REFL_HOSP_NAME/REFL_DEPT_NAME/CONSULT_DATE/CONSULT_DESC，并补 DATA_SRC_NAME/DATA_SRC_ID 溯源列（存量行 dataFix 按「儿童+日期+本院」反查初筛回填、查不到落全零哨兵）；初筛转诊由初筛保存时自动联动写入，按「CHILD_ID+REFL_TYPE=1+DATA_SRC_NAME+DATA_SRC_ID+HOSP_ID」查重后 INSERT/UPDATE（改判检查日期更新原行），原因默认「孤独症初筛异常」、无转诊不回溯删除）、儿童预约表 `CHILD_APPOINTMENT` 与检查记录汇总表 `CHILD_CHECK_RECORD`（v31：均按医院隔离 + CHILD_ID 索引 + DATA_SRC 溯源列；初筛保存时下次检查日期非空则 upsert 预约（类型「孤独症初筛」、预约医生=初筛检查医生）、为空则删本来源预约；检查汇总按来源键 upsert（检查类型「孤独症初筛」、检查所见=两项询问结果组合、结果=初筛结果）），系统表前缀 `SYS_`、基础表前缀 `BASE_`、儿童表前缀 `CHILD_`；
- **结构变更走代码迁移**（`server/lib/database/migrator/`：`schema_migrator.dart` 执行器 + `migrations/` 迁移目录——`base/migration.dart` 的 `DbMigration` 定义、`migration_<创建时间戳>.dart` 每个迁移一个文件、`migrations.dart` 注册表 `dbMigrations`；启动/seed 时自动补齐到最新版本）：已发布的迁移**不可修改，只能向后追加**（版本号严格递增，启动时校验）；迁移里**不要写 `DROP TABLE IF EXISTS`**（对升级用户是数据丢失）；演示数据不进迁移（生产不得自动长出演示账号）。DDL 约定：表/列名全大写、主键统一 `CHAR(36)`（UUID v7 应用侧生成；达梦/PostgreSQL 同构、SQLite 为 `TEXT PRIMARY KEY NOT NULL`；仅 SYS_LOGIN_LOG / SYS_OPERATION_LOG / SYS_SCHEMA_VERSION 例外）、约束命名 `PK_<表>` / `UK_<表>_<字段>`、时间列达梦/PostgreSQL `TIMESTAMP(0)` / SQLite `TEXT`；中文注释达梦/PostgreSQL 用 `COMMENT ON`、SQLite 用语句内 `--`。改结构 = 在 `migrations/` 新建 `migration_<时间戳>.dart`（文件名取迁移创建时刻 `YYYYMMDDHHmm`，文件内为顶层 const `dbMigration_<时间戳>`，各库通用语句放 `common`，方言差异放 `dm`/`sqlite`/`postgres`——PostgreSQL 与达梦 DDL 大多同构，差异句主要是列改名 `RENAME COLUMN` 与列改型 `ALTER COLUMN ... TYPE`，勿照抄达梦的 `ALTER COLUMN x RENAME TO y` / `MODIFY`），再在 `migrations.dart` 的 `dbMigrations` 列表按版本顺序追加；语句表达不了的数据订正（如 v2 存量明文加密）附 `dataFix` 回调（写在同一迁移文件内）——必须幂等（中断重跑不重复处理），`FieldCipher` 密钥经 `SchemaMigrator` 构造函数注入，含 dataFix 的迁移未注入密钥时启动即报错（DDL 不落半途状态）；
- `database/` 仅保留 DBA 级初始化脚本（对象创建进不了应用代码）：达梦 `01_init_schema.sql`（表空间 + 应用账号）、PostgreSQL `01_init_postgres.sql`（建库 + 应用角色，可整库重建）。开发期推倒重来：达梦 `./tools/init_db.sh`（DROP USER 重建 + 迁移 + 演示账号），PostgreSQL 重跑 `01_init_postgres.sql` + seed，单机版删数据文件。

### 前端（client）— MVVM

- **导入约定**：统一 `import 'package:material_ui/material_ui.dart';`（全仓库 0 处 `flutter/material.dart`），新页面遵循；
- **全局对象**在 `lib/main.dart`：`token`（登录令牌）、`sessionKey`（会话 API 加密密钥，随登录下发、与 token 同生命周期）、`loginUser`（当前登录用户）——三者均由 `LoginViewModel` 登录成功写入、注销时清空；另有 `getIt`（服务定位器）——Serverpod 的 `client` 已随迁移移除；
- **Service 模式**：登录后的接口调用统一走 `services/base/base_service.dart` 的 `BaseService`（`get`/`post`：自动携带 Bearer token、请求体封信封、响应解信封并逐项校验 `code/message/data`，失败抛带 message 的异常、成功返回 data，上层 VM 再 `X.fromJson` 还原模型）。登录等明文接口留在 `AuthService`（自持 `http.Client` 明文调用后自行校验）——**不要**把 `login` 改走 `BaseService.post`：登录前拿不到 `token`/`sessionKey`，且服务端登录接口在明文白名单内、不收信封。新 Service 经 `getIt<BaseService>()` 调用，并在 `main.dart` 的 `setupServiceLocator()` 中注册。`AdminDivisionsService`（行政区划，含医院表单地址级联）与 `HospitalService`（医院增删改查）均已按该协议接通；`LogService`（操作日志上报，经 `utils/log_helper.dart` 的 `LogHelper` 使用，见「操作日志」）同；
- **ViewModel 模式**（参照 `hospital_management_view_model.dart`）：私有字段 + getter、`_loading`/`_errorMsg` 状态、状态变更后 `notifyListeners()`、异步方法返回 `Future<bool>` 表示成败。新 ViewModel 必须注册到 `main.dart` 的 `MultiProvider`；
- **当前儿童上下文同步（syncChild 模式）**：带「当前儿童」上下文的功能页 VM（初筛记录表、照片管理等）经 `syncChild(MainViewModel.child)` 同步上下文——页面自挂 MainViewModel 监听触发；主界面内容区页面宿主是 `KeyedSubtree(ValueKey(menu.id))`，**切菜单即销毁重建**，重进页 initState 也会再同步。同步按儿童 **ID 幂等去重**（MainViewModel 高频 notify——侧边栏异步装载逐路 notify——不能每次都重拉）。⚠️ **同 ID 档案被修改不得直接早退**：儿童建档页改出生日期等保存后经 `setCurrentChild` 按**同一 ID** 重新下发，只按 ID 去重会留下过期快照，且因页面销毁重建、重进页也不触发重载——工具栏年龄/实足纠正年龄/TAB 红字命中/下次检查日期等派生值全部沿用旧值（右侧侧边栏直读 `MainViewModel.child` 所以正常，问题只在功能页呈现，易误判为别处没刷新）。正确做法（参照 `initial_screening_view_model.dart` 的 `syncChild`/`_reloadExt`）：同 ID 时比对展示相关字段（name/gender/birthDate），**有变则替换快照 + `notifyListeners` + 重载受影响数据**（初筛 VM 另单独重载扩展档案供纠正年龄；初筛记录/医生候选等不受档案字段影响的数据不重拉），字段未变才幂等早退；页内表单态只读派生显示（实足/纠正年龄等控制器文本）再以「展示签名」（出生日期 + 孕周/孕天，见 `initial_screening_page.dart` 的 `_refreshIfChildDisplayChanged`）比对 VM 通知增量刷新，不改三态与半程编辑。回归测试 `client/test/initial_screening_view_model_test.dart`。新页面照此模式抄，**勿回退成「同 ID 一律早退」**；
- **表单回车跳格与校验定位**：信息编辑表单的输入框按回车自动跳到下一个输入框、最后一个输入框回车直接提交。**必须用显式 FocusNode 链**（`initState` 创建、`dispose` 释放、每框 `focusNode:` 绑定 + `onFieldSubmitted` 定向 `nextNode.requestFocus()`，参照 `role_form_dialog.dart` 与 `views/system/user_info_form.dart`）；**禁止 `FocusScope.of(context).nextFocus()`**——它按整页焦点树找下一个可聚焦节点，会把焦点漏到页面其他可聚焦控件（左侧树节点、按钮等）。下拉选择框不参与回车链（回车从其上方输入框直接跳到其下方输入框；Tab 遍历仍可到达）；`textInputAction` 中间输入框用 `next`、最后一个用 `done`。长表单保存校验失败时**滚动定位到首个报错字段**（报错框可能在视野外，用户看不到提示）：参与校验的字段（含下拉框）各挂 `GlobalKey<FormFieldState<String>>` 按表单顺序登记，`validate()` 失败后遍历取首个 `errorText != null` 的字段 `Scrollable.ensureVisible` 滚入视野，输入框再附 `requestFocus`（键盘跟随、可直接修改，实现见 `user_info_form.dart` 的 `_scrollToFirstError`）；
- **新页面接入路由**：菜单项在 `main_view_model.dart` 的 `menus` 列表中定义（带 `route`），页面构造器注册到 `lib/routes/menu_routes.dart`（key 与 `MenuItem.route` 一致）；
- **全局时间服务（业务时间统一口径）**：客户端采集时间一律走 `services/time_service.dart` 的 `TimeService.now()`（getIt 注册，main 启动即 `startAutoSync()`），**不要在业务代码直接 `DateTime.now()`**（技术用途如防抖/唯一 ID 除外）——终端本地时钟不可信，建档时间默认值、实际年龄、相对时间等业务时间须与服务端一致。机制为偏移推算式同步：向 `GET /api/time`（明文白名单、极轻量）采样 3 次取最小 RTT 计算偏移，本地推算零网络开销；登录成功再即时校准一次、此后每 30 分钟周期重校准；同步失败静默回退本地时钟（`isSynced` 可诊断），业务可用性不受阻。
- 后端地址配置在 `assets/config.json` 的 `apiUrl`，`main()` 中分别调用 `AuthService.loadConfig()` 与 `BaseService.loadConfig()` 读取；`http` 包已在 client 依赖中。

### 安全层现状（报文加密）

前后端 API 通信已启用**信封加密**（等保通信保密性/完整性要求），而非此前的明文 JSON：

- 算法与信封格式：AES-256-GCM，`{'payload': '<base64(nonce[12] + 密文 + 认证标签[16])>'}`，解开后是原始 JSON 对象（nonce 每次报文随机）；
- 加解密实现前后端共享：`common/lib/utils/security_util.dart` 的 `SecurePayload`（`seal`/`open`/`generateSessionKey`，依赖 `cryptography` 包），失败抛 `SecurePayloadException`；
- 会话密钥由登录接口随 token 一起下发（base64 的 32 字节随机数），与 token 同生命周期；客户端存全局 `sessionKey`，注销清空；
- 服务端加密中间件（`lib/middlewares/api_secure_middleware.dart` 的 `apiSecureMiddleware`，由各叶子路由段 `_middleware.dart` 挂载，mount 回退陷阱见「中间件」条目）：白名单 `/api/auth/login`、`/api/auth/roles`（登录前拉取可选角色）、`/api`（API 索引自描述）走明文；其余请求先凭 token `verifySession`，非 GET 请求解开请求体信封、明文经 `provider<ApiBody>` 注入管线（**业务路由取参必须用 `context.read<ApiBody>().json`，勿直接 `request.json()`——那是密文**；模型在 `server/lib/models/api_body.dart`），路由响应的 `{code,message,data}` 整体封入信封返回；无有效会话或解密失败时返回**明文错误**（此时客户端没有可用密钥，无法解密错误响应）；`tool/admin_division_api_smoke.dart` 为走真实 HTTP + 信封加密的链路冒烟脚本（后端启动后 `dart run`，演示账号）；
- 客户端 `BaseService` 做对称封装（自动带 token、封/解信封、校验统一响应格式后返回 data）；登录前无密钥的接口（目前仅 login）留在 `AuthService` 明文调用；
- 旧架构的 AES-128-CBC + MD5（`client/utils/security_util.dart`）**已随本次改造删除**，全部接口服务（`LogService`/`AdminDivisionsService`/`HospitalService` 等）均按 `BaseService` 协议接通。

### 字段级存储加密（等保，服务端）

敏感个人信息字段（`SYS_USER.PHONE`、`SYS_USER.ID_CARD_NO`）在数据库中加密存储，DBA 与拖库者均无法还原明文：

- 实现：`server/lib/utils/field_cipher.dart` 的 `FieldCipher`（依赖 `cryptography` 包），**仅服务端持有**——客户端收发的 JSON 中敏感字段仍是明文，由传输信封保护，客户端零改动；算法与传输信封同为 AES-256-GCM 但**密钥独立**；
- 密文格式 `v1:<base64(nonce+密文+标签)>`（`v1` 为密钥版本号，为将来轮换预留，当前仅 v1）；盲索引列 `<字段>_HMAC` 为 HMAC-SHA256 十六进制，供等值查询（查询范式见「数据库访问约定」）；
- 密钥管理：单一主密钥（base64 的 32 字节）经 HKDF-SHA256 按 `field-enc:<purpose>` / `field-mac:<purpose>` 派生加密与 MAC 子钥（每字段独立）。主密钥解析顺序：环境变量 `AICMHCS_FIELD_MASTER_KEY` → 密钥文件（默认 `data/aicmhcs.field.key`，首启自动生成并启动告警，单机版交付依赖此机制）——密钥文件须单独备份，**丢失即无法解密存量数据**；生产/等保环境必须用环境变量注入，密钥与数据库备份分开保存；
- 存量数据经 v2 迁移的 `dataFix` 自动加密回填（幂等）；`SYS_USER.ID_CARD_NO` 为 v7 新增列（purpose `id-card-no`），存量无数据无需回填；`tool/seed_demo_data.dart` 写入演示账号时同样走 `FieldCipher` seal/mac；
- 已知局限：仅支持精确匹配（盲索引），模糊查询/排序/范围查询不可用；主密钥仍在应用服务器上（等保三级可后续演进为加密机/KMS 托管）。

### 操作日志（SYS_OPERATION_LOG）

操作/请求/异常日志统一落 `SYS_OPERATION_LOG`（v4 迁移建表）：LOG_TYPE 存中文「信息/警告/错误」（常量在 `OperationLogService`），USER_ID 一律由**服务端从令牌会话推导**（不信任客户端上报），LOG_NAME/LOG_CONTENT 由服务层统一截断 240/4000 字符（4000 是「中文内联进 SQL 文本」插入链路的工程上限，非 TEXT 列容量限制）。

- **服务端写入**：`server/lib/services/operation_log_service.dart`（`OperationLogService`，main.dart provider 注入）；任意位置（含无 RequestContext 的深处）经静态门面 `server/lib/utils/log_helper.dart` 的 `LogHelper.info/warn/error` 调用——全部 fire-and-forget，写失败仅 stderr、不抛出、不再触发日志（防递归）。全局 `routes/_middleware.dart` 的异常兜底已自动落「错误」日志（server 端未处理异常全覆盖，服务层无需逐处 catch）。落库前对 LOG_NAME/LOG_CONTENT 做**控制字符清洗**（C0 除 	

 与 DEL 替换为空格）：异常消息可能引用出错源串片段而内嵌 NUL 等控制符（如 base64Decode 的 FormatException），若随非 ASCII 参数被达梦网关内联进 SQL 文本会直接破坏语句解析（预处理报「不完整的语法项」）导致日志整体丢失——`dm_param_rewrite` 内联分支同规则兜底；
- **请求留痕**：`apiSecureMiddleware` 在解密成功后对每个业务请求落一条「信息」日志（LOG_NAME=路由路径，LOG_CONTENT=脱敏后入参 JSON，GET 记查询串）。`/api/logs` 自身在跳过清单（防日志放大）；登录与 `/api` 索引走白名单早退天然不留痕（登录审计在 `SYS_LOGIN_LOG`）；
- **脱敏（等保红线）**：入参落库前必须经 `server/lib/utils/log_sanitizer.dart` 的 `redactSensitive`（按字段名递归屏蔽 `password*`/`phone` 等为 `***`）——`SYS_USER.PHONE` 已字段加密，日志表不得记明文；新增敏感字段时同步扩充 `_sensitiveKeys`；
- **客户端上报**：`client/lib/utils/log_helper.dart` 的 `LogHelper`（未登录丢弃、失败静默、防递归）→ `client/lib/services/log_service.dart` → `POST /api/logs`（该接口响应 `data` 固定为 `{}`——`BaseService` 把 data 强转 Map，不能为 null）；`main.dart` 已挂 `FlutterError.onError` + `PlatformDispatcher.instance.onError` 全局兜底，存量 catch 均已补 `LogHelper.error`。LOG_NAME 命名约定：客户端 `client:类名.方法名`、服务端 `server:类名.方法名`、请求留痕为路由路径原样；
- 链路冒烟：`tool/operation_log_smoke.dart`（后端启动后 `dart run`，驱动环境变量须与后端一致，验证留痕/上报/防放大并直查数据库断言）。

## UI 风格设定（client）

整体视觉：**毛玻璃 + 扁平化**，基于 Material 3，所有颜色跟随当前主题（`Theme.of(context).colorScheme`），**禁止硬编码颜色**（`Colors.white`、`Color(0xFF...)` 等）。

### 主题（flex_color_scheme）

- 主题定义在 `utils/theme_data.dart` 的 `AppThemes.themes`，共 7 套浅色主题：Blue / AquaBlue / Green / Gold / **Teal（默认）** / Purple / Red；
- 每套主题使用**完全相同**的 `FlexSubThemesData` 配置（`interactionEffects`、`tintedDisabledControls`、`inputDecoratorIsFilled` + outline 边框、`alignedDropdown`、`comfortablePlatformDensity` 等）——新增主题必须复制同一份 subThemesData，只换 `FlexScheme`；
- 主题切换与持久化由 `providers/theme_provider.dart`（`ThemeProvider`，SharedPreferences key `current_theme`）负责；字体 5 档缩放由 `FontProvider` 负责，`main.dart` 中统一应用到 textTheme 与各类按钮。

### 默认字体设定

字号体系由 `FontProvider` 在 `main.dart` 中统一缩放（bodyLarge 16 / bodyMedium 14 / bodySmall 12 / titleLarge 22 / titleMedium 18 / titleSmall 14…），业务代码**不要手动乘 fontScale、不要凭空 `TextStyle(fontSize: ...)` 新造样式**，一律取 `Theme.of(context).textTheme.<样式>` 并用 `copyWith` 微调字重/颜色。场景对应关系：

| 场景 | 样式 |
| ---- | ---- |
| 正文 / 普通文字（默认选项） | `theme.textTheme.bodyMedium` |
| 卡片类标题、表单分组标题 | `theme.textTheme.bodyLarge`（常加 `fontWeight: FontWeight.bold`） |
| 对话框标题、面板标题 | `theme.textTheme.titleMedium`（常加 `fontWeight: FontWeight.bold`） |
| 注释性 / 辅助描述文字 | `theme.textTheme.bodySmall`（常配 `onSurface` 60% 透明度弱化显示） |
| 顶栏品牌名 / 页面主标题 | `theme.textTheme.titleLarge`（品牌名加 `letterSpacing: 1.5`） |
| 顶栏副标题 | `theme.textTheme.titleSmall` |
| 登录页等展示型大标题 / 副标题 | `theme.textTheme.displayLarge` / `displaySmall` |
| 按钮文字（FilledButton / OutlinedButton / TextButton / ElevatedButton） | **bodyMedium 字号**（`main.dart` 的四类按钮主题统一覆盖 textStyle，字重沿用 labelLarge 的 w500，随 FontProvider 缩放），勿在业务代码单独覆盖按钮字号 |

### 毛玻璃（GlassPanel）

- 通用组件 `widgets/glass_panel.dart`：`BackdropFilter` 模糊（默认 `blur: 20`）+ `colorScheme.surface` 90% 透明底 + `outlineVariant` 30% 透明细描边（`borderWidth: 0.5`）+ 默认圆角 16，全部参数可覆盖；
- **使用场景约定**：工作区面板、侧栏内容、表单容器统一包 `GlassPanel`；弹出对话框统一毛玻璃背景（参照 `change_password_dialog.dart`），且 `Dialog` 自身 `backgroundColor: Colors.transparent` 去掉默认白底；
- 个别页面（登录卡片）直接用 `ClipRRect + BackdropFilter` 手写毛玻璃（blur 15、圆角 24）。

### 扁平化细节

- 输入框：填充式 + outline 边框（`inputDecoratorIsFilled: true`、`inputDecoratorBorderType: outline`），不使用重阴影、浮雕效果；
- 表面装饰靠色彩与透明度区分层级（surface/primaryContainer/outlineVariant），不用 `BoxShadow` 堆叠；
- 下拉菜单 `alignedDropdown: true`，与输入框对齐；
- 功能菜单图标统一使用 **outlined 系列** Material 图标（如 `Icons.home_outlined`、`Icons.local_hospital_outlined`）；
- **统一按钮高度**：全局操作按钮（FilledButton / ElevatedButton / OutlinedButton / TextButton 及各 `.icon` 变体）统一**最小尺寸 64×36**，由 `main.dart` 的 `_unifiedButtonStyle` 在浅色/深色两套四类按钮主题中统一设置（字号随 FontProvider 缩放）——业务代码**勿再逐按钮指定高度**（此前 34/40/48 混用导致同屏按钮高度不一致），新按钮直接使用默认主题即可与全站对齐。**两个关键机制**（改样式前务必理解，否则高度会失控）：
  1. `tapTargetSize: MaterialTapTargetSize.shrinkWrap`——M3 默认 `padded` 会把按钮最小高度抬到 48 触达尺寸，`minimumSize(36)` 会被盖掉，必须在主题里显式 shrinkWrap；
  2. `visualDensity: VisualDensity.standard`——visualDensity 会按密度直接增减按钮最小约束（`compact` 使高度变 28），**业务代码禁止在四类按钮上设置 `visualDensity`**（IconButton / Checkbox / Dropdown 不受此约束，可按需 compact）；按钮要紧凑间距用 `padding` 调整。
  确需例外（紧凑行内文字钮、展示型大按钮、菜单项等）必须显式覆盖 `minimumSize` 并在代码注释说明原因，现状例外：主界面菜单 `MenuItemButton` 44（触达面积）、状态块内「重试」28（文字级行内钮）、关于对话框「关闭」40（展示型大按钮）；新增例外前先确认是否真有必要，保持全站高度一致是默认要求；
- **浏览态字段配色**：前台业务表单浏览态字段一律黑色正文色，细则见下节「前台业务表单浏览态样式（统一规范）」；后台设置类页面（`/system/` 开头）暂不适用。

### 前台业务表单浏览态样式（统一规范）

**适用范围**：前台业务功能页——以儿童/业务单据为中心的「新增-修改-浏览」表单，如儿童建档（`views/child/child_create_page.dart`、`child_basic_info_form.dart`）、孤独症初筛记录表（`views/asd/initial_screening_page.dart`）。**后台设置类功能页（`/system/` 开头，如医院/院区/科室/字典/高危因素/节假日管理）暂不适用本条**，其浏览态配色维持现状；后续如要求统一再另行改造。

**核心要求**：浏览态下**所有文本输入框、下拉选择框、多选仿输入框、只读派生字段的文字一律为黑色正文色（`colorScheme.onSurface`）**，与儿童建档界面保持一致——仅按钮等操作控件按权限/前置条件灰化，**字段值不得显示为灰色**。新增前台业务表单时先抄儿童建档页写法，再按下述要点自查：

1. **文本框只读展示**：`readOnly: true` + `enabled: false` + `style: theme.textTheme.bodyMedium`——值保持正文黑色（字段标签随主题弱化，与儿童建档一致）；
2. **`DropdownButtonFormField`**：浏览态**勿传 `enabled: false`**（会改用 `disabledColor`），只把 `onChanged` 置 `null`（缺省 `enabled: null` 即沿用「onChanged null 即禁用」旧行为）；且**每个 `DropdownMenuItem` 内的 `Text` 必须显式带 `style: theme.textTheme.bodyMedium`**——禁用态会把内部 `DefaultTextStyle` 置为 `disabledColor`，裸 `Text`（如 `const DropdownMenuItem(child: Text('无'))`）会跟着变灰，显式样式才能保持黑色；
3. **`DropdownMenu`（可输入下拉）**：禁用态同样会变灰，浏览态改用只读 `TextFormField` 展示（参照初筛页转诊医院/科室：录入态 `DropdownMenu`、浏览态只读框）；
4. **自绘仿输入框**（`InputDecorator` + `InkWell`，如多选下拉字段）：浏览态正文用 `onSurface`、SuffixIcon 用 `onSurfaceVariant`，**不做透明度弱化**，仅把 `onTap` 置 `null`；
5. **录入态联动灰化不受影响**：新增/修改态中按业务规则应禁用的字段（如【有无转诊】为「无」时灰化转诊医院/科室）仍按需求灰化，本规范只约束浏览态；
6. **自检方法**：切到浏览态逐字段核对——文本、下拉选中值、多选摘要、只读派生值（实足年龄/操作人员等）均应为黑色；发现灰色先按上述 1~4 条排查（最常见原因是显式 `enabled: false` 或菜单项 `Text` 未带主题样式）。

### 背景与插画

- 主框架页面背景：`theme.colorScheme.primaryContainer` 纯色；
- 登录页背景：`primaryContainer → primaryFixed` 对角线性渐变（`Alignment.topLeft → bottomRight`），左侧 `welcome.svg` 用 `ThemeColorMapper(primary: theme.colorScheme.primary)` 按主题着色；
- 图片资源放 `assets/images/`（SVG 用 `flutter_svg` 渲染），新增资源需同步注册 `pubspec.yaml`。

### 页面骨架与响应式

- 功能页继承 `views/base/base_page.dart` 的 `BasePage`（必须接收 `loginUser` + `child` 两个参数），由 `menu_routes.dart` 统一构造；
- 响应式断点（`responsive_framework`，在 `main.dart` 配置）：MOBILE `0–450`、TABLET `451–800`、DESKTOP `801+`，新页面应在这三档下可用。

### 功能页标题栏（统一规范，必须遵循）

带操作的功能页统一采用「**Card 容器 + 60px 标题栏**」骨架，操作按钮移入标题栏——勿再自创「页面顶部 Padding+Wrap 按钮栏」旧式布局。已落地参照：`views/child/photo_management_page.dart`、`views/asd/initial_screening_page.dart`、`views/child/child_create_page.dart`（新功能页先抄其中一份再改）。

- **容器**：`Card(color: colorScheme.surfaceContainer, margin: 8)` 包 `Column[标题栏, Expanded 内容区]`；
- **标题栏**：`Container(height: 60, padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(color: colorScheme.primaryContainer, borderRadius: BorderRadius.vertical(top: Radius.circular(12)))`，内部 `Row` 从左到右：
  1. **功能图标**：outlined 系列，size 20，`onPrimaryContainer` 色；
  2. **页面标题**：`bodyLarge` + `FontWeight.bold`，`onPrimaryContainer` 色；
  3. **中部摘要/状态**（`Expanded`，`bodyMedium`，`onPrimaryContainer` 色，ellipsis 溢出省略）：通常为当前业务对象摘要（如儿童「姓名　性别　出生日期」）或模式提示（新增中/修改中/「未选定儿童——请先…」指引）；窄窗口下优先压缩此处，按钮保持完整；
  4. **右侧操作按钮组**：主操作 `FilledButton.icon`，次操作 `OutlinedButton.icon`，按钮间 `SizedBox(width: 8)`；条件出现的按钮（如录入态的【取消】）随条件整组出现；
- **按钮行为规范**：权限不足或前置条件未满足一律**灰化**（`onPressed` 置 null）而非隐藏，配 `Tooltip` 说明原因；危险操作（删除）图标与文字用 `colorScheme.error`；异步进行中（busy）按钮禁用、主操作图标换 `CircularProgressIndicator(strokeWidth: 2)`；
- **内容区**：`Expanded` 承载主体（装载中转圈 / 空态指引 / 列表表单）；Tab 型内容在内容区顶部放 TabBar + Divider，配 IndexedStack/KeepAlive 常驻子树（见儿童建档页 `_tabChildren` 缓存模式）。

## 新增一个全栈功能的标准流程

1. 在 `server/lib/database/migrator/migrations/` 新建 `migration_<时间戳>.dart` 结构迁移（`DbMigration`，三方言语句 common/dm/sqlite/postgres，沿用 DDL 约定与 UUID 主键约定）并在 `migrations.dart` 的 `dbMigrations` 注册，启动后端或 `dart run tool/seed_demo_data.dart` 即自动应用；
2. 在 `common/lib/models/<模块>/` 写共享模型（`fromJson`/`toJson`，并在 `common/lib/model.dart` 追加 export）；DB 行解析放 `server` 服务层（如 `AuthService._loginUserFromRow`）；
3. 在 `server/lib/services/` 写业务服务（构造注入 `DatabaseGateway`）；需在路由中直接读取的，在 `main.dart` 用 `provider<T>` 注入；
4. 在 `server/routes/api/<模块>/` 写路由（统一响应格式 + `_error` helper + 业务异常转换）；非 GET 请求取参用 `context.read<ApiBody>().json`（加密中间件已解出明文）；
5. `cd server && dart analyze && dart test`；
6. 在 `client/lib/services/` 写 HTTP 服务：经 `getIt<BaseService>()` 的 `get`/`post` 调后端（自动加解密，拿到校验过的 data 后 `fromJson`），注册到 `setupServiceLocator()`；
7. 写 ViewModel 并注册到 `MultiProvider`；写页面（遵循「UI 风格设定」章节），注册菜单与路由；
8. `cd client && flutter analyze && flutter test`。

## 代码风格

- 客户端 `analysis_options.yaml` 设置 `formatter: trailing_commas: preserve`——格式化时保留既有尾随逗号写法，勿手动增删；服务端使用 `dart_frog_lint/recommended.yaml`（启用了 `public_member_api_docs`、`avoid_print`、`prefer_single_quotes` 等较严规则）；
- 服务端存量 lint 未清零（约百条 info，主要是 `public_member_api_docs` 与 `tool/` 脚本的 `print`），新代码至少做到不新增；无 CI 门禁，提交前本地自查；
- 文档注释格式统一：`///中文描述`、`///param x: 说明`、`///returns: 说明`；
- 字符串用单引号；变量声明常用 `var`（局部）。

## 测试

- 后端测试位于 `server/test/`，为纯单元测试（口令散列、令牌逻辑、`SecurePayload` 信封加解密、`FieldCipher` 字段加密与盲索引、UUID v7 主键生成与单调性、v2 存量加密回填、达梦参数改写、SQLite 网关 / 结构迁移 / 登录链路与各业务服务集成），**不需要** DM8 / PostgreSQL 实例或 Docker——SQLite 测试走 `:memory:`，Windows 下原生库自动回退系统 `winsqlite3.dll`，直接 `dart test`；
- 前端测试位于 `client/test/`，用 `flutter test`；现有登录链路 widget 测试（`FakeAuthService` 注入 `LoginViewModel`）：登录失败 SnackBar 提示、登录成功写入全局 `loginUser` 并同步 `MainViewModel` 工作副本——新增涉及登录/主界面的改动时仿照扩展；
- 原 GitHub Actions CI 已随信创迁移移除（仓库无 `.github/` 目录）。

## 当前已知 Mock / 待接线（勿误判为已接通）

- **后端已实现真实接口**：`POST /api/auth/login`、`GET /api/auth/me`、`GET /api/auth/roles`（登录前按用户名查角色）、`GET /api/time`（全局时间服务，明文白名单，供客户端时钟校准）、`GET /health`（数据库探活）——登录链路后端侧已通（达梦经 `init_db.sh` 初始化后可用，单机版 `AICMHCS_DB_DRIVER=sqlite` 首启自动建库）；
- **客户端登录已接通**：`LoginViewModel.login()` 调用真实后端，成功后写入全局 `token`、`sessionKey` 与 `loginUser`（`LoginUser.fromJson` 解析），登录页跳转主界面前经 `MainViewModel.setRoleMenus()` + `syncLoginUser()` 刷新侧边栏菜单与工作副本，注销时三者清空。登录响应 user 已对齐 SYS_USER 新结构下发全量协议字段：`userType`/`permissionLevel`/`phone`/`idCardNo`/`hisUserCode`/`mchisUserCode`/`certId`/`signatureImage`/`avatarImage`/`deptId`/`hospId`（PHONE/ID_CARD_NO 服务端 `FieldCipher.open` 解密后明文下发，传输由信封保护）；`roleId`/`roleName` 与工作区字段（医院/院区/科室）取自**登录时所选的「角色-科室」授权组合**——`AuthService._withGrantContext` 按所选科室关联 SYS_DEPARTMENT → SYS_CAMPUS / SYS_HOSPITAL 覆盖登录用户（`LoginUser.withRoleContext` 整体替换、含置 null，切组合不残留旧科室院区）；存量未指定科室的哨兵组合回落登录 SQL 关联下发的用户自身归属（`hospName` LEFT JOIN SYS_HOSPITAL、`deptName` LEFT JOIN SYS_DEPARTMENT、`campusId`/`campusName` 经所属科室的 CAMPUS_ID 间接关联 SYS_CAMPUS；未设置归属时为 null，`MainViewModel.syncLoginUser()` 工作副本**只存真实值、不再保底本地默认示例**，主界面信息栏按 null 逐项隐藏）；主界面 HeaderUserMenu 的「当前医院/院区/科室/角色」即取这些字段（角色名称优先 `loginUser.roleName`、未下发时回退按 roleId 从组合列表解析）。登录时服务端校验所选「角色-科室」组合确属该用户（SYS_USER_ROLE 精确匹配，未分配返回 40301）、roleId 记入 `LoginSession`，响应 `data.menus` 随登录下发该角色已授权的模块/菜单（`MenuService.listRoleAll`：ITEM_TYPE 限 1-模块/2-菜单、按 ITEM_CODE 排序；**隐藏项目（VISIBLE='0'）有意随登录下发**，VISIBLE 原样携带、由客户端决定展示形态）；主界面侧边栏由 `MainViewModel.setRoleMenus()` 按 parentId 构建两层树（上级模块未授权的散落菜单兜底挂根级），图标经 `menuIconOrFallback` 解析、查不到按项目类型回退——**`MainViewModel.menus` 已为动态数据，不要回退成硬编码菜单列表**。顶栏用户菜单头像优先显示 `AVATAR_IMAGE`（裸 base64，解码失败回退姓名首字）。`LoginUser` 工作区字段已统一新命名 `hospId`/`hospName`/`campusId`/`campusName`（协议 JSON 键与字段同名，不兼容旧 `organId`/`branchId` 键，前后端需同步）。登录页下拉为**「角色-科室」授权组合**：输入用户名回车/失焦后经 `AuthService.fetchUserRoles`（`GET /api/auth/roles?usercode=`，白名单明文接口）拉取该用户名在 SYS_USER × SYS_USER_ROLE × SYS_ROLE（LEFT JOIN SYS_DEPARTMENT）中的全部组合（**不做 DISTINCT**，同一角色按科室细分授权逐行返回），下拉逐行显示「科室 角色」（空格分隔；存量无科室组合仅显示角色名），值为「角色ID|科室ID」复合键（`client/lib/utils/role_display.dart` 的 `roleGrantKey`/`roleGrantLabel`）——同一用户名不重复请求、用户名变更后清空失效选择、登录前兜底补加载，登录请求携带所选角色 ID 与适用科室 ID；主界面「切换角色」对话框同源展示组合并支持按组合切换（`POST /api/auth/switchRole` 带 role+deptId，会话身份上下文与「当前医院/院区/科室/角色」随之刷新；切换成功后与登录同口径经 `openDefaultMenu()` 回落首页）；
- 行政区划与医院管理均已接通真实后端：`AdminDivisionsService` 走 `/api/adminDivision/*`（树形懒加载 + 医院表单地址级联），`HospitalService` 走 `/api/hospital/*`（医院查看/新增/修改/级联删除，右侧表单三态录入，同行政区划交互；列表接口按登录用户 hospId 做数据范围过滤——为空返回全部，非空仅该医院及其嵌套下级，`scopeRootId` 随响应下发、限定范围时前端隐藏「添加顶级医院」入口），`LogService` 走 `/api/logs`（操作日志上报）；
- 院区管理与科室管理均已接通真实后端：`CampusService` 走 `/api/campus/*`（左列表右表单三态，院区归属登录用户所属医院），`DepartmentService` 走 `/api/department/*`（科室管理页左「医院→院区→科室→下级科室」树 + 右三态表单；树根为登录用户所属医院，顶级科室可直挂医院根或挂院区下（2026-11-10 起取消强制挂院区限制，医院根始终提供「新增科室」），删科室须先删下级、删院区/医院须先删科室）；
- 菜单管理与角色管理均已接通真实后端：`MenuService` 走 `/api/menu/*`（左「模块→菜单→操作」项目树按 ITEM_CODE 逐级排序 + 右三态表单，ITEM_CODE 全表唯一、删上级须先删下级，图标经 iconMap 全量可搜索选择（`client/lib/utils/icon_map_helper.dart` 为生成文件：默认图标全量 + outlined 系列变体，与功能页 outlined 图标约定一致，由 `scripts/generate_icon_map.dart` 扫描 Flutter SDK 重新生成——`dart run scripts/generate_icon_map.dart`，代码新增图标后重跑即可对齐选择面板）、路由可选），`RoleService` 走 `/api/role/*`（角色管理页左角色列表增删改——角色归属登录用户所属医院、表单经毛玻璃对话框录入，右选中角色的菜单权限树——显示 MENU_ICON/ITEM_CODE/ITEM_NAME 按 ITEM_CODE 排序，复选框级联勾选 + 全选/取消全选，`/api/role/permissionQuery` 查已授权菜单 ID、`/api/role/permissionSave` 全量覆盖保存，删角色连带清权限与用户角色关联）；
- 用户管理已接通真实后端：`UserService` 走 `/api/user/*`（用户管理页左「科室→下级科室→用户」树——科室按登录用户所属医院加载、用户挂其 DEPT_ID 科室下，未挂科室的收入「未分配科室」虚拟节点，医院未设科室时提示「未添加科室，不能新增用户」；右三态表单——新增经科室节点行尾 + 发起（挂载科室必填且须属本院、登录账号全局唯一、口令按等保三级复杂度校验（8-32 位、至少三类字符，见「口令与数据库对象」）新增必填/编辑留空不改、用户类别/权限级别/状态下拉（类别与级别必填），扩展字段 HIS/MCHIS 用户代码、CA 证书 ID，用户头像与手写签名均经 `ImageHelper` 选图分辨率校验后 base64 存 AVATAR_IMAGE/SIGNATURE_IMAGE），角色 FilterChip 多选——数据复用 `/api/role/query` 按本院读取、随表单整体全量覆盖保存进 SYS_USER_ROLE，每个已选角色附「适用科室」必填选择行（毛玻璃多选对话框、本院科室树序缩进勾选，勾选角色须至少选一个科室才能保存——表单校验拦截并滚动定位到该角色行、对话框确定按钮空选禁用、服务端兜底拒绝，经 roleDeptIds 映射 {角色ID: [科室ID,...]} 全量覆盖保存）；`/api/user/query` 列表携带各自 roleIds 与 roleDeptIds 免二次请求、phone/idCardNo 服务端解密明文下发由信封保护；登录账号与归属医院、挂载科室不可改；不做用户删除，停用走状态字段）；
- 高危因素管理已接通真实后端：`HighRiskFactorService` 走 `/api/highRiskFactor/*`（页面路由 `/system/highRiskFactor`，左列表按 RISK_COLOR 五色分组、组内「大类→小类→名称」树，大类/小类为空时名称逐级上提、名称末尾附编码；右三态表单——高危颜色中文五色下拉、高危等级绑定数据字典 DICT_CODE=99010001（存 ITEM_VALUE）、高危分值 0-127，新增/修改/删除按钮按操作权限 9909000001/9909000002/9909000003 控制；服务端按令牌会话医院隔离，RISK_FACTOR_CODE 同医院内唯一）；
- 高危因素互斥规则管理已接通真实后端：`HighRiskFactorExclusionService` 走 `/api/highRiskFactorExclusion/*`（页面路由 `/system/highRiskFactorExclusion`，左列表逐条展示「A × B（× C）」互斥组合、高危因素胶囊沿用五色色标，右三态表单——三个高危因素下拉（前两项必填、第三项可选，候选取本院高危因素字典，三项不得重复；原规则引用的字典项被删除时提示重新选择）；新增/修改/删除按钮按操作权限 9910000001/9910000002/9910000003 控制；服务端按令牌会话医院隔离，三个 ID 须为本院高危因素，组合按无序集合判重——A+B 与 B+A 视为同一规则；链路冒烟 `tool/high_risk_factor_exclusion_api_smoke.dart`）；
- 法定节假日管理已接通真实后端：`HolidayService` 走 `/api/holiday/*`（页面路由 `/system/holiday`，布局与高危因素/互斥规则管理同构——左右双 Card 各带 60px primaryContainer 面板头；左列表「类型 + 放假区间 + 创建人/时间」按起始日期倒序、【新增】/【刷新】为面板头 IconButton，右三态表单——节假日类型下拉与起止日期选择器（表单区毛玻璃确认删除、录入态经【取消】撤消），修改权限决定编辑态表单可编辑性；新增/修改/删除按钮按操作权限 9911000001/9911000002/9911000003 灰化；服务端按令牌会话医院隔离，未归属医院一律 40001，自增主键新增不回读、客户端整表重拉）；
- 指导建议模板管理已接通真实后端：`GuidanceTemplateService`（client）走 `/api/guidanceTemplate/*`（页面路由 `/system/guidance`，布局与法定节假日管理同构——左右双 Card 各带 60px primaryContainer 面板头；左列表「模板名称 + 显示顺序 + 创建人/时间」**只读**（点击选中，无行级操作——模板增删改已于 2026-11-27 取消、模板由运维侧按医院录入，仅保留面板头【刷新】；服务端模板 CRUD 路由仍保留），右侧为选中模板的项目列表「类别（空则不显示）+ 公共/个人胶囊 + 内容两行预览 + 创建人/时间」行尾编辑/删除 IconButton；项目新增/修改经**公用表单对话框** `GuidanceItemFormDialog`（`views/system/guidance_item_form_dialog.dart`，经 `onSave` 回调解耦落库方——管理页走 ViewModel、初筛页对话框直连服务按传入模板 ID 落库；显式 FocusNode 链；类别可空填则 50 字节/内容 1000 字节限长客户端即时校验+服务端兜底；【是否个人模板】开关与【取消】/【添加】按钮同行且紧挨标签；新增默认值按入口区分——前台初筛入口 `defaultPersonal: true` 默认**个人模板**、后台管理页缺省默认**公共模板**，2026-11-27 需求），项目增删改按操作权限 9912000001/9912000002/9912000003 灰化；路由文件 itemQuery/itemAdd/itemUpdate/itemDelete 与前端路径逐字符一致；服务端按令牌会话医院隔离（未归属医院一律 40001），跨院 ID 按不存在处理，itemQuery 公用查询按 GUIDANCE_TYPE 升序、空类别排最后，删除模板连带删除全部项目由服务层处理；主键 UUID v7 应用侧生成）；
- 孤独症初筛记录表已接通真实后端：`InitialScreeningService` 走 `/api/initialScreening/*`（页面路由 `/asd/initialScreening`，11 个月龄 TAB——3/6/8/12/18/24/30/36 月龄与 4/5/6 岁，TabBar isScrollable 窄屏横向滚动）；已做初筛的 TAB 标签右上红点（query 一次拉该儿童全部时段记录）；按实足年龄命中的 TAB 标签**红字醒目**且打开页面自动切换（窗口口径见 `InitialScreeningViewModel.computeAutoTabMonth`：2月15天/5月15天/7月15天/11月15天→3/6/8/12 月龄，其后整月边界 17/23/29/35/47/59/71 月→18 月龄/24/30/36/4/5/6 岁，早于首窗维持首签；页面每次进入按需应用一次——VM 全局单例，勿用消费标记缓存，二次进页会失效）；未做初筛默认进新增态，浏览/新增/修改三态逐 TAB 独立（TabBarView+KeepAlive，切 TAB 不丢录入），**操作模式与儿童建档一致**——浏览态开放新增/修改，录入态中二者灰化并出现【取消】撤消本次操作；【预警征象筛查结果】按 TAB 月龄懒加载 SCALE_WSCMBD 条目（ITEM_ORDER 升序）+ 首位【未见异常】互斥多选（存条目名称顿号连接）；【语言功能和社会交往能力询问结果】未见异常与两项异常互斥多选；【初筛结果】由前两者自动推导只读（均未见异常→未见异常，否则异常）；【有无转诊】联动灰化转诊医院/科室（DropdownMenu 自由输入+下拉选择，选项数据字典 0201001/0201002 存 ITEM_VALUE）；【检查医生】取登录用户同科室 DOCTOR 候选（登录用户优先缺省；服务端校验医生须为本院同科室启用医生——演示账号均未挂科室，须先经用户管理挂科室才能选医生）；实足年龄走 `AgeUtil.ageParts`、纠正年龄走 `AgeUtil.correctedAgeParts`（早产窗口随扩展档案孕周）；新增/修改/保存/删除/打印权限码 0301000001-0301000005 需在本院菜单库手工自建并授权（缺权即灰化）；【打印】在逐 TAB 操作行、样式与其余按钮一致（FilledButton.tonalIcon + 锚定 showMenu 两项占位）；操作行无月龄标签与模式提示（2026-11-25 需求）；表单按服务规范表 2~4 口径每行 3 组件：检查日期/实足年龄/纠正年龄｜**预警征象筛查（多选下拉，未见异常与条目互斥）**/**语言功能与社会交往能力询问（多选下拉，同互斥）**/**初筛结果（下拉，默认未见异常）**｜指导建议（全宽多行 + 【选择模板】弹 `GuidanceTemplateDialog`（2026-11-27 起数据源为 BASE_GUIDANCE_TEMPLATE_ITEM 默认模板 01a21bb5-bb50（完整 ID 见 GuidanceTemplateService.defaultTemplateId）经公用查询 itemQuery 按 GUIDANCE_TYPE 升序空类别最后；搜索/多选合并换行分隔/双击单条选入；新增/修改共用 GuidanceItemFormDialog 按默认模板 ID 落库、删除带确认，无权限码控制）+【获取DeepSeek AI建议】走服务端 `/api/initialScreening/aiGuidance`，Key 经 `AICMHCS_DEEPSEEK_API_KEY` 注入不外泄；未见异常时默认「请定期带儿童接受心理行为发育评估」）｜有无转诊/转诊医院/转诊科室｜**下次检查日期**/检查医生/操作人员——下次日期按出生日期推下一年龄段（`NextCheckDateUtil`），周末与 BASE_HOLIDAY 节假日顺延工作日，异常清空，手动选择不受限；纠正年龄非早产时留空（不显示「不适用」）；检查医生仅当登录用户本身就是候选医生时默认选中；保存校验 12.1~12.5（结果须与两项询问匹配/异常必转诊/转诊医院非空/医生非空）；**界面级联**（`client/lib/utils/asd_check_flow.dart` 为唯一规则来源）：两项询问均未见异常→初筛结果自动未见异常、任一项有异常项→自动异常；初筛结果未见异常→指导建议自动为默认文本、有无转诊自动「无」（清空转诊医院/科室）、异常→指导建议清空、有无转诊自动「有」；**打印（2026-11-26 需求；2026-11-27 起矢量 HTML 方案）**：已录入时段【新增】灰化（一个时段只能新增一次，须删除后重录）；【打印】锚定菜单两项——①打印初筛记录表：当前时段无记录提示【未录入初筛信息】；按月龄组套用三张国家规范表样式（3/6/8/12→表2婴儿期、18/24/30/36→表3幼儿期、48/60/72→表4学龄前期）；②打印转诊单：无记录提示【未录入初筛信息】、HAS_REFERRAL≠1 提示【当前儿童无需转诊】（附件3 上下两联+中间虚线裁切线）；③打印初筛报告单（2026-11-28/29 需求，A4/A5 同版式异纸型、**网格按纸型分支**）：抬头为无边框 flex 块悬浮于表格上方（LOGO 30×22mm 居中于表体首列宽；医院名/报告单名之下第三行为**初筛年龄段**——`CHECK_MONTH` 经 `_monthBadge` 渲染为全角括号+阿拉伯数字（如「（3月龄）」「（4岁）」，48/60/72 换算岁），字号与报告单名一致（A4 22px/A5 18px））。**A4 网格**：单一 8 列 `[名称 11.4%,值 13.6%]×4`——性别列≡检查医生列、女值列≡医生姓名列、出生日期列≡检查日期列、两日期值列互对齐，「预警征象筛查/语言功能询问」标签横跨第 2~3 列使右缘与「儿童姓名」列右缘同线（此前曾拆三段表格致竖线错位，对齐约束明确后回归单表）；名称列 4 汉字单行 + ≥1.6mm 打印安全余量；**7 行逐行定高** 18.24/33.48/33.48/18.24/79.2/18.24/18.24mm（＝N 行×7.62mm 行距+3mm 边距：编号 2/预警 4/语言 4/初筛结果 2/指导建议 10/转诊 2/检查医院 2 行，12pt、垂直内边距 1.5mm）。**A5 网格**：`[9.09,22.60,8.33,13.85,9.09,11.85,8.33,16.86]`——**「预警征象筛查/语言功能和社会交往能力询问」（13 字）标签独占第 2 列**（与编号值列同列同宽，用户设计稿口径；c2 22.6% 容 7 字/行×2 行与 6 字单行）、名称列两字一行自然换行（儿童姓名/出生日期/检查医院等均 2+2，与设计稿一致；「编号/性别」用无全角空格形态——全角空格展开版在窄列折成「编　/号」）、转诊建议行作用域 9pt+选项间距 2mm（16 字医院名下划线整行单行）；抬头医院名 20px（26px 时 16 字名左缘 ~16mm 与 LOGO 右缘叠压，用户打印稿实测）、报告单名/年龄段行 16px（18px 显大，用户意见缩小，两行同字号）；10pt、行距 1.8、**7 行逐行定高** 15.7/28.4/15.7/15.7/47.45/15.7/15.7mm＝「N 行×6.35mm 行距+3mm 上下边距」（编号 2/预警 4/语言 2/初筛结果 2/指导建议 7/转诊 2/检查医院 2 行）。**两纸型逐行定高为通用口径**（用户 2026-11-29 意见：表格整体定高+按内容比例分摊导致换儿童后行高不一致——改为 `tr:nth-child(1..7)` 显式行高，表格高度=各行之和完全确定、与儿童内容无关；行高为下限，内容超规格时该行仍撑高属数据驱动例外）。**共通硬规则**：屏幕与打印渲染存在亚像素差，标签余量 <0.5mm 时打印侧折行（勿贴线）；「改字号必须复核标签折行口径」——Range getClientRects 数行实测；水印 SYS_HOSPITAL.WATERMARK_IMAGE 纸面 80% 衬底（15% 透明度、z-index 分层置内容之下）——**水印必须为 `<img>` 显式坐标定位**（A4 left 11mm/top 14.9mm、A5 left 6.8mm/top 8.3mm + width/height + object-fit:contain），两个已踩实的历史坑：①勿用 transform 居中——transform 只影响绘制不影响分页，Chromium 按变换前布局框计页，打印必生成空白第二页（headless 打印复现实锤）；②勿用 background-image/伪元素背景承载——Chrome 打印对话框默认不勾「背景图形」，背景图整类不打印（用户实测水印消失），`<img>` 元素不受该开关影响；印章 SEAL_IMAGE（A4 40mm/A5 28mm）浮于「检查医院」名称上（水平居中、底缘锚定行下缘下方 4mm，勿改回格中心定位——医院行高分摊后高度浮动，中心定位最深越页 8mm）、医生签名（A4 13mm/A5 10mm）浮于居中姓名上方偏右、下缘与姓名字形搭接一个汉字高度——三图均 `mix-blend-mode: multiply` 兼容白底图片。**空白第二页双保险**：①水印 img 去 transform 改显式坐标（根因）；②`_wrap` 的 body 高度锁定为页内容区（`contentHeight` 参数，A4 276.5mm/A5 193.5mm，留 0.5mm 再保险）+ `overflow: hidden` 裁剪其余亚像素/图层溢出；所有单据均按单页设计，裁剪无副作用。**实现为矢量 HTML 打印**（替代原 PNG 位图方案——位图文字失真、「另存为 PDF」不可复制）：`AsdPrintHtml`（`utils/asd_print_html.dart`）把打印数据包渲染为完整打印 HTML 文档（A4 @page、宋体/雅黑、CSS 表格黑边框、编号/身份证 17/18 格 span、下划线字段、☑/□ 勾选、签名图 base64 img），`utils/web_print.dart` 条件导入把完整文档装入隐藏 iframe srcdoc，**打印由 srcdoc 内嵌脚本在 iframe 自身上下文 window.print() 触发**（跨帧 Dart 侧 contentWindow 是 _DOMWindowCrossFrame 无法调 print——勿在 Dart 侧跨帧调用；先注册 onLoad 再设 srcdoc 防 load 早于监听致永久挂起；iframe 不移除防中断模态打印）。数据经 `AsdPrinting.loadBundle` 一次装配——儿童整档（HEALTH_NO 17 格编号逐字符分格、解密证件号 18 格/电话）+监护人（ORDER=1 或母亲/父亲优先，电话回退儿童本人）+全部初筛记录+各月龄 SCALE_WSCMBD 条目（序号 ITEM_ORDER）+医生签名图（`/api/initialScreening/doctorSignatures` 批量查 SYS_USER.SIGNATURE_IMAGE，映射 doctorId→base64）+医院品牌图（`/api/initialScreening/hospitalLogo` 一次返回 LOGO_IMAGE/WATERMARK_IMAGE/SEAL_IMAGE 三图 base64，v5 建表即有列、由运维侧按医院录入，未配置为 null 不渲染）；勾选/日期/机构/签名按对应字段渲染；链路冒烟 `tool/initial_screening_api_smoke.dart`（SMOKE_BASE_URL 可覆盖默认 8080）；
- 儿童照片管理已接通真实后端：`PhotoManagementViewModel` 走 `/api/child/photoList|photoDetail|photoSave|photoDelete`（页面路由 `/child/photo`，菜单项与操作权限码 0202000001-拍照/0202000002-上传/0202000003-下载/0202000004-删除需在本院菜单库手工自建并授权角色；列表倒序最新在前、缩略图优先 PHOTO_THUMB 存量空值回退 AVATAR，卡片与预览显示拍摄年龄（`photoTakenAgeLabel`，复用 `AgeUtil.formatAgeYmd` 岁/月/天口径），单击选中（再点同一张取消）、双击经 `loadDetail` 取大图 InteractiveViewer 放大预览；【拍照】复用 `CameraCaptureDialog`、确定后立即 `photoSave` 并刷新列表；【上传】走 `PhotoUploadDialog`——本地照片经 `utils/web_image.dart` 条件导入的 `WebImageCropper` 等比缩放铺满居中裁边归一化 1200×1080（Canvas 离屏绘制，与 `web_camera_html` 同几何口径）、720×900 裁剪框拖动 + 双击裁剪、产出照片/头像/缩略图三元组；【下载】按需 `photoDetail` 取大图、`utils/web_download.dart` 条件导入经 `<a download>` 触发浏览器另存（非 Web 平台为不可用桩）；【删除】按 ID 删单条（区别于 photoRemoveToday 的当天整批移除）；服务端按令牌会话医院隔离、跨院照片 ID 按不存在处理；链路冒烟 `tool/photo_api_smoke.dart`）；
- **首页 Dashboard 为纯客户端演示数据（未接后端）**：`HomePage` 四板块——数量统计（初筛异常/复筛异常/确诊 KPI 区间求和）+ 初筛/复筛/诊断三张月度趋势曲线图（fl_chart 绘制，曲线颜色取 colorScheme primary/secondary/tertiary），各板块起止月独立筛选（毛玻璃月份选择对话框 `client/lib/widgets/month_picker_dialog.dart`，默认近 12 个月）。数字全部来自 `HomeViewModel` 本地生成的**确定性演示序列**（以 TimeService 当月为终点回溯 24 个月，Random 按绝对月份键播种，KPI 即区间内对应曲线求和），接真实统计接口时仅需替换 VM 数据来源；登录成功后经 `MainViewModel.openDefaultMenu()` 默认打开 `/home`（切换角色成功后同口径回落首页，角色未授权首页菜单时维持「请从左侧选择功能菜单」占位）。勿误判为已接通；

改动这些区域时保留 TODO 标注与被注释的调用代码，不要顺手删除。

## 其他注意事项

- **密钥与口令**：`tools/init_db.sh` 内置开发机 SYSDBA 口令默认值；应用账号口令 `Aicmhcs@2026` 同时硬编码在 `init_db.sh`、`database/01_init_schema.sql` 与后端 `app_config.dart` 默认值中——不要在示例或文档中扩散这些值，生产环境必须覆盖；修改应用账号口令需多处（脚本 + SQL + 环境变量）同步；
- `./tools/init_db.sh` 会 `DROP USER AICMHCS CASCADE` 重建应用模式，执行前确认数据可丢弃；
- 必须以仓库根目录（而非子文件夹）打开 VS Code，`.vscode/launch.json` 的 F5 全栈启动才生效：server 走生产模式（preLaunchTask 自动 `dart_frog build` + `tool/fix_build_overrides.dart` 修复产物后，调试 `build/bin/server.dart`）、client 走 Chrome。server 构建任务输出为 silent——若调试报找不到 `build/bin/server.dart`，多为构建任务中途失败留下半成品产物，查 VS Code 任务终端输出，重按 F5（会整链重建）或 `./tools/start_backend.sh` 即可恢复；
- 提交信息：中文短句描述变更（如「接入达梦数据库登录接口」），无 conventional-commit 前缀；
- `dmdpi.dll` 加载失败先确认 DM8 已安装且 `DM_HOME` 指向正确目录（`AICMHCS_DB_DRIVER=sqlite` 时不加载达梦库）；若自行扩展 SQL 拼接，注意绑定参数只支持 ASCII（见「数据库访问约定」）；
- **F5 全链启动的四个已知坑（均已在 `.vscode/launch.json` / `client/web/` / `tools/` 落地修复，勿回退）**：
  1. **CanvasKit 必须本地加载**：Flutter Web 引擎默认运行时从 `www.gstatic.com` 在线下载 canvaskit，无外网/内网环境（信创）下引擎初始化挂死 → 登录页黑屏，且 fetch 错误只在浏览器 Console（F12）可见、VS Code 调试控制台无报错。修复：`client/web/canvaskit/`（随仓库分发的本地产物，约 15MB）+ `client/web/flutter_bootstrap.js`（自定义启动脚本，经 loader config 设 `canvasKitBaseUrl: '/canvaskit/'`——必须走 JS loader config，`--dart-define=FLUTTER_WEB_CANVASKIT_URL` 无效，JS 加载器在 Dart 代码运行前就已锁定 CDN URL）。dev 与 `flutter build web` 产物均生效；升级 Flutter SDK 后 canvaskit 版本变化，需从 `client/build/web/canvaskit/` 重新拷贝更新该目录；
  2. **Noto 回退字体必须本地镜像**：CanvasKit 遇到内置字体（阿里巴巴普惠体，`pubspec.yaml` fonts 全量内置）缺字形时，运行时从 `fonts.gstatic.com` 按需下载 Noto 拆片（Flutter 3.32 引擎为 724 个 woff2 片段，下载完成前显示缺字形框、离线永久卡框，有外网时表现为「叉框一闪而过又恢复」）。修复：`tools/download_noto_fonts.sh` 把全部拆片镜像到 `client/web/noto/` + `client/web/flutter_bootstrap.js` 经 loader config 设 `fontFallbackBaseUrl: '/noto/'`（同一 config 机制）。升级 Flutter SDK 后拆片清单可能变化（`<SDK>/bin/cache/flutter_web_sdk/lib/ui/src/engine/font_fallback_data.dart`），重跑脚本即可增量补齐；
  3. **client 启动禁自动 pub get**：launch.json 的 client 配置带 `--no-pub`——F5 复合启动时 client 自动 `flutter pub get`（workspace 模式）会把 dart_frog build 正在使用的临时 `server/pubspec.lock` 当 stray lockfile 删除（pub 的 workspace 清理机制），撞上时间窗会使 build 崩 `PathNotFoundException`（dart_frog_cli 1.2.14 对 workspace 的已知缺陷，最新版未修）。依赖变更时在**仓库根**手动执行 `flutter pub get` 后再 F5。
  4. **`server/pubspec_overrides.yaml` 残留会使所有 pub 操作失败**：`dart_frog build` 会在 `server/` 根误生成该文件（内容 `resolution: null` + 坏 path `..\..\..\..\D:\...`），其中 `resolution: null` **覆盖成员的 `resolution: workspace`**，此后 `flutter pub get` 报「server\pubspec.yaml … does not have `resolution: workspace`」（文件内容明明正确）、`dart pub get` 另报 `path = 'D:\D:\...'`。正常由 `tool/fix_build_overrides.dart` 删除，但它**在 build 成功后才运行**——build 中途失败（如 `server/build` 被旧后端进程占用，errno 32）就会残留。修复：`rm server/pubspec_overrides.yaml`；`tools/start_backend.sh` 已在构建前预清理，`.gitignore` 已忽略该文件。遇到「缺 resolution: workspace」先查这个文件，不要改 pubspec.yaml。
