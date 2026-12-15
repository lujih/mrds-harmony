# 重构设计 04：文档单一真源、测试与发布门禁

> 范围：`README.md`、`DESIGN.md`、`ROADMAP.md`、`CHANGELOG.md`、`docs/**`、`package.json`、`tests/**`、`scripts/**`、`build-profile*.json5`、`entry/build-profile.json5`、版本与发布元数据。
> 目标基线：HarmonyOS 7 / API 26.0.0。本文是设计文档，不改动现有文档/脚本/配置。
> 关联发现：主报告 R-01、R-10、R-11、R-17。

## 1. 为什么文档与质量门禁本身需要“重构”

当前不是“文档有点旧”，而是**事实基线失真，导致测试、结论和发布元数据都不可信**：

1. **同一版本号对应多个不同 HAP。**
   - 只读读取当前 `dist/mrds-1.6.11.hap!/module.json`：`debug=true`、`buildMode="debug"`、`compileSdkVersion="26.0.1.120"`、`apiReleaseType="Beta1"`、`minAPIVersion=targetAPIVersion=260000026`、权限三项含 VIBRATE。`v1.6.11` tag（annotated `4bef3d4f…`）peeled 后是 HEAD `746be1f…`，而 `ROADMAP.md:9` 还写 `b4693e3 + v1.6.11`；`dist/download.html:25-26,38-40` 仍宣传“2026-12-12 · 59.64 MB、AVPlayer 内联与全屏、点击 HAP 直接安装”，与当前 2.06MB/debug/需侧载工具/源码模块事实不符。当前 dist 是**调试交付物**而非正式 release，不能作为通用安装发布。
   - `git show 746be1f -- version.json` 显示在 `versionName=1.6.11, versionCode=1000022` 不变的情况下，`sha256` 从 `1228f439…` 改为 `6384f824…`，`sizeMb` 从 `2.04 MB` 改为 `2.06 MB`。更早的播放器切换（`d5d8671`、`a9c6a61`、`f895b0c`、`746be1f`）都在同版本号上继续改包体/行为。
   - 本机 `devecocli build clean` 后全量构建成功（36s，44 executed），新签名 HAP 为 2,156,614 字节、sha256 `3085576d…`，与 `version.json`/`dist` 的 `6384f824…` 不同。签名/时间戳可造成不可复现，但这恰恰说明当前 `dist` 的哈希校验不能证明“当前源码构建出的包”就是发布包。
   - `tests/version_consistency.test.mjs:14-22` 只读 `dist/mrds-<versionName>.hap` 并和 `version.json` 比，不比对当天构建产物；所以改 HAP 不升版本也能“测试通过”。若用户已安装旧 `1.6.11 (1000022)`，新包同版本号不能作为正常升级被系统覆盖/被更新检查识别（本应用更新比较 `versionCode`，`UpdateService.ets:101-102`）。**发布阻断。**
2. **README / DESIGN / CHANGELOG / docs 索引互相矛盾。**
   - README 顶部声称版本 1.6.11、target 26.0.0、“兼容 6.1.0(23)”（`README.md:7-8`），但实际本地 `build-profile.json5:22-23` 的 `targetSdkVersion` 与 `compatibleSdkVersion` 都是 `26.0.0`；如果本机配置即发布配置，它只能面向 HarmonyOS 7（API 26），不能声称支持 API 23。
   - README §1 把详情描述为“AVPlayer 播放器（官方示例实现）”（`README.md:21`），§2 又列 UIVideo（`README.md:30`），§6 的“已知限制”仍写详情内联播放、无画中画/播控/断点续传 reset 不重建等已废弃方案（`README.md:132-135`），文末 14.9–14.16 又堆叠多轮历史结论（`README.md:161-270`）。它同时是入口文档和历史日志，读者无法判断哪段是当前事实。
   - DESIGN §3.4 仍详细描述 `VideoPlayer` + `AvController`、自动隐藏、手势层（`DESIGN.md:93-105`）；§5 映射表仍写 `IjkVideo`（`DESIGN.md:136`）；§6 同页又写“当前实现：官方 UIVideo”，紧接着“选型说明”却把 AVPlayer 列为“采用（唯一实现）”、把 Video 组件列为“不采用”（`DESIGN.md:148-180`）；文末 2026-12-12 增补还描述纯 AVPlayer 示例重构（`DESIGN.md:226-233`）。这四套口径互相冲突。
   - ROADMAP 头部写“播放内核定为官方 UIVideo”（`ROADMAP.md:7`）但 §0 现状表仍写旧技术口径（`ROADMAP.md:20-24`，且自认是立项快照）；正文“暂不建议做”与现状相反（如“全面迁移 router→Navigation”已完成、`账号/评论`已有提交），未标注归档边界。
   - `docs/README.md:3` 写“最后维护 2026-12-12”，却把 `architecture-audit.md`、`avplayer-checklist.md`、`player-audit.md` 等列为“与代码一致”的现行文档；实际这些文件在播放器四次切换后只被部分追加覆盖。`docs/avplayer-checklist.md` 名为 AVPlayer 但索引说“官方 UIVideo 播放组件集成对照（唯一权威）”。历史 `docs/review*`、`docs/audit` 已明确为快照（可保留），但现行区必须重写。
   - `CHANGELOG.md:3-13` 的单个 `[Unreleased]` 区同时包含 UIVideo、三次 ijk/AVPlayer 切换、自绘手势/光感、旧详情布局/短视频满屏裁切等大量互相覆盖的条目（下面还有数十条同周期日志）。变更日志可以保留历史，但应每个版本一个不可变区，撤回/替换的条目标日期并链接替代记录，不能把同一 Unreleased 当成当前状态说明。
3. **质量门禁给出的绿色是假安全感。**
   - `npm test` 的 `tests/parse.test.mjs:11-108` 在测试文件里**复制**解码、strip、pick、parseList、parseDetail、parseRoute；注释写“与 SiteService.parseList 等价”，但从不导入或执行 ArkTS 实现。应用解析逻辑改了/坏了、测试仍是旧逻辑时照样绿。它测试的 route `parseRoute` 甚至不是当前 `DomainResolver` 的路由逻辑（目前用 `ParserConfig.routes` + 探针）。
   - `scripts/ci.sh:6-18` 只跑 3 个 Node 测试（parse/release/parser_rules），不跑 comments_contract/version_consistency，更不跑 `lint:ui` 或 `devecocli check lint`；`devecocli` 不存在时直接跳过 HarmonyOS 检查并成功退出。它不能代表 README 宣称的质量门。
   - `package.json:8-9` 的 `npm run check` 先执行 `tools/lint_ui.mjs`：本机实际 **退出码 1，FAIL**。错误计数：R1 字号硬编码 106、R2 字距 38、R3 圆角 23、R5 未引用资源 1（`npm run lint:ui` 输出）。README 把 `npm run check` 当门禁（`README.md:114-119`），但门禁现状是红色，文档没有任何说明它允许失败。
   - `devecocli check arkts` 返回 0：73 个文件 **0 error / 153 warning**（工具输出；warning 分类：111 条“Function may throw exceptions”、34 条 deprecated、8 条权限提示）。`devecocli check lint` 返回 0：0 error / 26 warning / 4 suggestion（仅 19 个文件被其规则覆盖）。这不等于“零问题”；尤其 34 条 deprecated 包含 `vp2px/px2vp/getContext/px2fp/matchMediaSync/onScroll/promptAction.showToast`。README 的“0 Error 为准”没有说明 warning 债务和分层策略。
   - `npm test` 虽全部 PASS，但它是上述复制逻辑 + 读取现有 `dist` 元数据的 PASS；不能推出页面、网络、缓存、播放器或当前源码安全。
4. **发布/构建策略松散。**
   - `scripts/release.ps1:10-16` 不传 `SIGNING_CONFIG` 时直接使用默认 debug 签名构建，然后 `gen_dist.mjs` 发布；脚本自己提示“仅已注册调试设备可安装”，但线上产物仍可被这样生成。README 声称 debug 签名 HAP 是默认产物，未见硬性 release gate。
   - `docs/distribution.md:23,48` 指定的发版辅助脚本是 ignored 的 `tmp/update_dist_1611.py`（带特定版本名、未入库），与受控 `scripts/release.ps1`/`gen_dist.mjs` 不是同一流程；`gen_dist.mjs` 不生成 `docs/distribution.md:7-14` 所列的 `release-notes.txt`，也没有从实际 HAP manifest 读取权限/签名事实。
   - `entry/build-profile.json5` 的 release `obfuscation.ruleOptions.enable=false`，尽管 `obfuscation-rules.txt` 写了四条保护规则；这与“release 已开启混淆保护”的直觉相反（若产品决定不混淆也应在文档说明并评估风险）。`hvigor-config.json5` 的 execution 全注释，构建性能/类型检查策略依赖默认；无 CI 构建缓存/锁定策略文档。
   - `build-profile.json5` 本地含本机签名材料绝对路径和口令密文（该文件已被 `.gitignore` 忽略，git 未跟踪，风险较可接受）；但 `build-profile.example.json5` 只有 `signingConfigs: []`，没有 target/compatible、产品、模块模板，团队复现配置成本高；迁移到 CI 时需用密钥管理注入，绝不进库。
   - `AppScope/app.json5`、`version.json`、`SiteConfig.APP_VERSION` 三处手改（tests 仅正则比字符串）；版本名/号没有随播放器架构级变更递增，导致更新检查/缓存/回滚判断不可靠。

## 2. 文档单一真源（目标结构）

原则：**每个问题只有一个当前答案；历史只能被归档，不能被标成现行；文档中的命令/数字必须可复现。**

```
README.md                    入口：产品定位、当前功能事实表、支持版本/设备、构建/运行最少步骤、文档地图（≤150 行）
docs/
  CURRENT-ARCHITECTURE.md    当前模块/数据流/状态所有者（唯一架构真源，随重构更新）
  CURRENT-DESIGN.md          当前设计系统（token、组件、交互、播放器宿主边界）；从 DESIGN.md 重写
  THIRD-PARTY.md             依赖/vendor 来源、版本、SHA、许可证、本地 patch 清单
  TESTING.md                 分层测试矩阵、命令、当前已知红灯/告警基线
  RELEASE.md                 版本策略、签名/混淆、产物生成、校验、回滚、分发步骤
  adr/                       Architecture Decision Records（例如播放器四次切换的决策与撤回原因，新决策只写新 ADR）
  notes/                     现行专题（仅当与 CURRENT 文档不重叠；每篇头部写适用范围+已验证日期+版本/commit）
  archive/                   历史审查/打磨/调研（原 review*/audit/旧 notes 移入或在索引标 archived；不再维护）
CHANGELOG.md                 按版本倒序的不可变历史；只有下一次发布一个 [Unreleased]，禁止追加互相覆盖的实现宣言
```

具体规则：

- **README** 只讲“现在是什么、怎么跑”。功能表用可勾选事实（有 UI 入口且已验证才写“已提供”）；播放器行只写当前实现与真实能力（不要写当前代码中不存在的倍速）。支持矩阵：`targetSdkVersion=26.0.0`、`compatibleSdkVersion=26.0.0`（以 `build-profile.json5` 为准），设备 phone/tablet；如果产品要兼容 API 23，先改配置并通过相应 API 可用性检查再改 README，不能先宣称。
- **DESIGN** 重写为一份当前规范：
  - 令牌表只引用 `common/Theme.ets` 的现行字段；删除旧 v4 名称或标 deprecated。
  - 页面结构、播放器入口、真实交互清单以当前代码为准；把历史设计稿“未实现/已撤回”的地方明确列为“不在当前实现”，不要与“当前”混排。
  - 设计/代码不一致时用“决策记录”列出（产品决策 vs 实现债），不复制 3–5 段互相否定的大段文字。
- **ROADMAP** 是“未来待办”而非历史状态机；已完成项移入 CHANGELOG/归档，保留的立项背景放附录并标日期。
- **CHANGELOG**：每个版本块写日期、versionName/versionCode、HAP SHA（注明构建环境/签名类型）、破坏性变化/迁移/回滚。历史中同一版本多次改摘要应在该版本内部以“修订记录”记录并指向最终产物；不再把 `Unreleased` 当长期草稿。已有长历史可保留正文但移动到 `docs/archive/CHANGELOG-legacy.md` 或折叠；顶部重写清晰摘要。
- **ADR**：播放器四次选型（AVPlayer 示例 → ijk → 官方 UIVideo 等）应各有一条决策记录：背景、备选、数据/真机证据、采用的 vendor 版本/许可证、放弃原因、可回滚方案；当前 UIVideo 的 provenance（原始 zip SHA、上游链接）和唯一补丁 diff 放进 `THIRD-PARTY.md`/`adr/`，不再靠提交日志口述“逐字节一致”。
- **文档验收**：文档中的每个功能声明/API 约束链接到源码或 devecocli documentId；每次发布前跑文档检查：命令存在、版本号/兼容性与配置一致、现行文档不再含已删除类名（如 `IjkVideo`, `AvPlayerController`, `PlayerEngine` 只在归档/CHANGELOG 历史里出现）。

## 3. 测试重构：让测试真的执行生产逻辑

### 3.1 分层

| 层 | 运行环境 | 被测对象 | 工具/要求 |
| --- | --- | --- | --- |
| 纯逻辑单测 | Node（抽出无 ArkTS/系统依赖的纯 TS/JS 模块）或 Hypium | ParserRules 校验、URL 归一、Fmt 日期/时长、缓存 key、状态机/Reducer | 与 App 共用同一份源码包；不复制实现到测试；CI 必跑 |
| 控制器单测 | ArkTS 单测（Hypium）+ 可注入 fake Transport/Store/Clock | `FeedController`、`SettingsController`、`PlaybackSession` 状态机（mock AVPlayer）、`OfflineStateMachine` | 覆盖重入、超时、取消、过期响应、失败恢复；时间/随机可注入 |
| 集成/真机冒烟 | DevEco / devecocli 设备/模拟器 | 启动、首屏、列表、详情、播放/退出、搜索、收藏/历史、设置、离线、线路切换 | 至少一个 API 26 真机/模拟器矩阵；脚本化 smoke + 截图/日志；关键用例真机手测表 |
| 静态门禁 | CI | ArkTS 编译检查、lint、自定 UI token lint | `devecocli check arkts`、`devecocli check lint --format json`；阈值 ratchet；不自动修复源码 |

### 3.2 立即可落地的测试改造

- 用 `devecocli docs`/SDK 26 的 ArkTS 单测/Hypium 框架建测试模块，或先把纯解析规则/算法迁到一个 Node 与 ArkTS 都能调用的无系统依赖包（通过生成/编译），保证测试导入生产模块；**删除复制实现**。没有可运行生产代码的“契约测试”不算回归测试。
- 解析测试补齐：多页重复 id（跨页）、无 next/尾页含 next 子串、相对/绝对 next + `&amp;`、懒加载 `data-src`/真实 `src` 混排、`data-alt`/`alt`、十六进制实体、超长正文（>40K）与截断边界、嵌套 div 广告、损坏 HTML、空响应、网关 HTML、3xx/304、慢响应。
- 网络/缓存/存储：用 fake transport/注入存储时钟测试 `HttpClient` 重定向策略、预算取消、条件头/304、header 字符串/对象两种表示、single-flight、原子写并发、持久化队列顺序、初始化窗口期间写操作合并；真机做代理开关/系统代理行为、TLS/明文、断网/超时对照。
- 播放器：单测 `PlaybackSession` 状态机全部转移（创建中取消、释放、error、completed、seek、拖拽、音频中断）；真机用例必须覆盖：竖/横屏进入退出、系统返回/手势返回、旋转、后台/前台、来电/其他媒体抢焦点、弱网/断流、连续切换条目、快速返回重入、完播/尾部退出/拖动退出/清楚断点。每个用例记录设备/构建号/结果/日志（脱敏）。
- UI：为 `NetImage` 的 `src` 切换/复用写组件测试或最小演示页；MineTab 计数、隐私章节高亮、评论失败保留草稿走自动化或明确手测清单；截图基线随发布版本存档，不能拿已被 gitignore 的旧截图当唯一证据。

### 3.3 静态检查策略

- 先记录基线（本报告时点：ArkTS 0 error/153 warning；`devecocli check lint` 0 error/26 warning/4 suggestion；npm run lint:ui FAIL）。CI 以“error=0 且新增 warning=0”为第一阶段目标；另设排期逐类清理 deprecated/异常处理。把 `devecocli check lint` 的 JSON 纳入报告制品，不能只看 exit code。
- `tools/lint_ui.mjs` 目前有 145 行、168 处命中：需要和产品/设计确认规则是否仍符合 v5+光感：如果“硬编码字号/字距/圆角”是硬约束，就修代码/加语义 token；如果是历史常量例外，就列白名单并修规则，不允许 README 宣称它是门禁却一直 FAIL。移除未引用 `ic_share.svg`。最终 `npm run check` 必须真实返回 0 才可被文档称作通过。
- 对 `devecocli check arkts` 的权限类 warning 核对模块已声明权限（`module.json5` 有 INTERNET/GET_NETWORK_INFO/VIBRATE）与工具告警口径；不要把 warning 当“已授权”或“编译错误”。新代码禁止新增 deprecated 用法；对 vendor 现存 warning 做清单（随 vendor 治理处理）。

## 4. 版本与发布门禁

### 4.1 单一版本源与不可变产物

- `AppScope/app.json5` 的 versionName/versionCode 由发布脚本参数/单一 manifest 生成到其余文件（`version.json`、`SiteConfig` 之类可由构建生成或测试校验），不要手改三处。策略：每次发布/重打 HAP → versionCode 严格递增（整数），versionName 遵循 SemVer；同一 versionCode 的产物摘要不可变。开发/夜间包可用调试后缀但仍不能与已发布版本同码。
- `version.json` 应包含 `versionCode/versionName/commit/buildTime/signingType/sizeMb/sha256`（可选渠道、最低系统版本），由 `scripts/gen_dist.mjs` 从**刚刚由同一 CI commit 构建出的产物**生成；上传后校验制品摘要；旧 dist 不参与当前测试判定（或测试同时断言“新构建产物”与版本元数据）。
- `scripts/release.ps1`：
  - 无 release 签名配置/未显式确认时拒绝发布（或只产出不可发布的本地 debug 包，不更新 `dist`/`version.json`）；
  - 使用 `--build-mode release`、明确 product；`obfuscation` 明确开/关并写原因；记录签名证书/指纹（不含口令）与构建环境；
  - 发布前强制：clean build → ArkTS check(error/warning 阈值) → lint（按策略）→ 测试 → 真机 smoke → 产物 SHA → 生成 dist；任何一步非零退出即阻断。
- 如果当前仍处开发期/未正式分发，README 必须删掉“兼容 23/已完成功能”的发布口吻，标明“开发快照/未发布”；但一旦有 `version.json`/`dist` 对外，版本规则必须执行。

### 4.2 修正立即阻断

1. 为当前源码选择一个**新的** versionCode/versionName（例如下一个语义版本），重新 clean build + release（或明确标为未发布开发构建），更新 `version.json`/dist 摘要；禁止继续用 `1.6.11/1000022` 覆盖。
2. 更新 README/DESIGN/ROADMAP/CHANGELOG/docs/README 的当前事实（第 2 节结构），或先在最顶部放“已过期，以 CURRENT 为准”指针并建立 CURRENT 文档；不要只再追加一段“以本节为准”。
3. 修 CI：删掉“缺 devecocli 就跳过并绿”的路径；至少把现有失败暴露为红灯，再把 `lint:ui`/ArkTS warnings 按决策清零或豁免。README 的“检查通过”声明在实测通过前删除。
4. 将 `npm run check` 失败和 `npm test` 的复制实现问题记录为阻断项，直到有真正跑生产逻辑的测试。

## 5. 迁移路线

| 步骤 | 内容 | 完成标准 |
| --- | --- | --- |
| D0 冻结与止血 | 建 ADR 模板/第三方便利清单；版本号规则文档；在当前 repo 新增本审查索引；决定 UIVideo 选项 A/B（见 REFACTOR-player） | 团队对当前实现只有一个口径；下一次产物必有新 versionCode 与 commit/SHA |
| D1 文档重写 | README ≤150 行、CURRENT-ARCHITECTURE、CURRENT-DESIGN、TESTING、RELEASE；旧文档移 archive 并修正索引 | 全仓 grep 当前文档不再出现已删除类名作为现行；版本/兼容矩阵与 build-profile 一致 |
| D2 质量门禁 | 拆纯逻辑共享包或建 ArkTS 测试；CI 脚本按 4.1；lint 报告入 CI artifact；warning ratchet | `npm run check` 绿；devecocli check arkts/lint error=0 且新增 warning=0；clean build 与设备 smoke 通过 |
| D3 发布演练 | 用脚本从干净 checkout 生成新版本发布包与 `version.json`；核对 SHA/commit；测更新检查 | 旧版本 → 新版本可正常识别/覆盖安装（按分发渠道）；同版本重打被阻断 |
| D4 持续 | 每个 PR 改代码同时改 CURRENT 文档/ADR；每两周站点 fixture 巡检；每次改动 vendor 记 patch/来源 | 文档不落后于代码；历史只在 archive/CHANGELOG 中 |

## 6. 复现本次基线（审查时点）

```powershell
# 在仓库根目录
git rev-parse HEAD                      # 746be1f44d1082d3beb9cb7ecea0c228e04749da
git status --short                      # 审查开始时为空
npm test                                # 全部 PASS（但为复制逻辑/现有 dist）
npm run lint:ui                         # FAIL（结果：FAIL，退出码 1）
npm run check                           # 在 lint:ui 处失败，退出码 1
# 在 .\MrdsApp 下（使用 devecocli 1.3.14-alpha；DevEco Studio 26 SDK）
devecocli check arkts                   # No errors found in 73 file(s)；stderr warnings 合计 153（含 34 deprecated）
devecocli check lint --format json --output-path ..\tmp\audit-2026-12-14\lint.json --limit 20
                                        # 0 error, 26 warning, 4 suggestion（摘要 Files checked: 19）
devecocli build clean                   # CLEAN_EXIT=0
devecocli build                         # BUILD_EXIT=0；BUILD SUCCESSFUL in 36s；44 executed
# 新 HAP：entry/build/default/outputs/default/entry-default-signed.hap
# 2,156,614 bytes；sha256 3085576de714c1507e3728aeadf179edd74d8128473d79d0e511cfa24e31eb6d
```

> 日志在 `tmp/audit-2026-12-14/`（被 `.gitignore` 忽略，仅本机证据）。复跑时哈希可能因签名/时间戳变化，这本身是需要在发布流程中固定构建输入/签名并记录摘要的原因。
