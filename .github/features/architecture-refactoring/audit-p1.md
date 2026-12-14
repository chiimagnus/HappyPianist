# P1｜阶段审查

审查对象：[P1 实施计划](plan-p1.md)。
实时任务状态以 `todo.toml` 为准。

## 结论

- **结果**：**Go（P1终审）**。现有行为、暂停现场、真实源码／环境、完整执行结果及恢复边界已可追溯；职责、编译依赖、真实消费者和最小迁移顺序满足本阶段验收。P1具备进入P2的条件，后续仍须在首次触及对应领域前履行下列硬门。P1交付是可复验基线与职责盘点，实际包、平台与会话迁移由后续阶段实施。
- **终审核销**：普通UI原11项批次、预览新2项、双向切曲与生命周期、5秒输出、资源和原日志已核销；Roamer谱面与相机交还分别有有效1项通过。原spatial和临时native Slider的实际Red、未到达操作、取景缺口及替代证据分别保留。22方法覆盖、117条命令索引、现场清理、临时源恢复和最终文档／任务身份均已读回；没有为阶段结论重复大套件或把原Red改称Green。
- **已核销**：F-03／F-04 文档、F-05 琶音、F-06 调号和 F-09 静态预览测试前提为 Resolved。F-01 首轮纸面 RGB、F-02 旧 Golden、F-07 旧需求路径清单保持 Deferred 和原 Red；源身份、实测范围及公平对照方法已可定位，不据此强制重开 R1／记谱第 83 批研发。
- **限定后续门禁**：F-08真实用户导入／删除UI未执行，在P2-T4或宿主Library入口首次迁移前补齐。F-10真实空间seek与必要语义取景尚缺，在P3-T1/T3或更早首次实际改变空间呈现、定位入口／时钟绑定前补原版基线。F-11失效Roamer选择器交P5清理。它们均不计为已通过，也不阻塞不触及这些路径的纯音乐模型拆分；任何提前触及都提前触发对应门禁。
- **P1-T2 独立判断**：职责、实际编译边、真实消费者、最小切割和顺序已达到任务验收；F-03／F-04 已实际修正并独立读回。最终TOML解析值为completed，绑定`fc30597a9207aad3e998feb65cf3795f53bf7053`；T1也为completed，绑定`29df13b776f03f968d4316bf715a5b2126246a2f`。两个任务的验收依据为本审计中的原件核验，任务计数与phase-complete只作状态校验。
- **判据**：P1 可保留范围明确、可复验的既有失败；定向 Green 不抵销完整 Red，缺少真机也不能虚构成功。当前原始基线、源码、环境、回执和后续比较入口须共同可追溯。
- **审查身份**：原始基线 `a23fd613724652cf91055ead58d23a7f5fc1bcd5`；本次实际构建／原批次基于 `1a83f5c10e9fb5f956358a88a8b66d990bd10d9a`；整合者随后交接 UI 原子提交 `aaa164a34e68bc356284852c5da89d5cb7aae190`，其源码与独立复核的 `d003e135…` 相同。`ad56e946` 补 Debug filelists，`43ddefd8` 调整依赖顺序，`bf2969e6`／`1c8f4f7`／`1a83f5c` 修正三个测试前提，`fc30597a` 同步文档；本轮没有生产 Swift 算法修改。UI 原2单项与11项批次源为 `509287cb703019401bf7795f59bd275a0199a6033090d49e655860ce67d97eb8`；预览修正及实际两项新 Green 源为 `d003e1353284cead37e7ee9ad7222c73da01e0eeaf6e9dbbb78f218b3d3e3254`，新 UI binary `2c66531b…`。Roamer三次使用冻结d003，notation／viewpoints归档HEAD为aaa164且相关diff为空；spatial开始时HEAD为1a83，只有已核验UI夹具差异。临时Slider源为`ed684d0110a15fa6ebbef2cbb0f72ba996fd5786a519e71873fdb791ecb627ad`，新test binary为`31fa136b…`，只新增50行探针，移除此块后原22方法及其它字节精确恢复d003；实际工作树已逐字恢复d003，原22方法与owner单次sync已核对。未在恢复后重建，所以现存p1-native测试binary仍是ed684诊断版本；不能把该binary标作d003正式测试产物。最终文档提交为`29df13b776f03f968d4316bf715a5b2126246a2f`，随后仅Todo状态提交为`1ac5d6ce3c0b6e8be2fcb6d598ca561cb0097a87`（终审HEAD）。源码恢复、最终文件SHA和TOML由本审计独立读回；提交范围与干净工作树由整合者及根代理实际Git读回交接。
- **独立性与权限**：按 plan-task-auditor 先核规则、需求、计划、TOML 和 CodeGraph 调用链，再独立统计原始日志／xcresult、核对新回执与真实像素／几何。没有运行构建、产品测试、GUI、设备操作、候选或暂停研究。仅写本审计及审计回执；前次为 `research/p1-audit/`，本次为 `research/p1-phase-audit/`，未改产品、测试、其它 Todo 或提交 Git。

## 任务与改动

### P1-T1：已核销的冻结部分

独立回执见 [independent-evidence-check.json](research/p1-audit/independent-evidence-check.json)，复核方法见同目录脚本；没有把作者的汇总计数当作实际文件存在的证明。

| 对象 | 独立核验结果与限度 |
| --- | --- |
| R1 暂停候选／实际 Red | 13 个候选文件、1679 个 Red 归档文件逐 SHA-256 与字节数吻合。当前生产 `PianoHandSurfaceConstraints` 和原正式 pair 测试仍是 `c07c6f67…`／`b0a64120…`；未合入 Green。原 Red 为 exit 65、9 定义／12 实例、7 通过／5 行为失败；Green 从未执行。 |
| 原 1157 项运行身份 | 对原 `actualEffectiveFiles` 独立核对，恢复映射的 1151 项内容全部吻合；已恢复映射与 6 个缺项无交集，合集精确等于原清单。1121 项为可读 Git blob，另外 7 个归档、2 个已保存可变输入、21 个现有资源可定位。未恢复任何文件到生产目录。 |
| 6 个历史缺项 | xiaocheng USDZ 与 AI 模型的 5 个文件缺原字节；当前消费者和实际编译图不含这些退役资源。它们限制旧完整 App 的字节复现，不阻塞现有 pair 候选的路径迁移或 P2 纯引擎拆分。原外盘路径已失效，P5 接续必须按新 target／设备映射，不原样执行旧脚本。 |
| 记谱第 82／83 批 | 82 批 13 候选与当前源码逐 SHA 相同；83 批 4 归档逐 SHA 相同，正式目录仍无该失败测试。两条 Feature 的 Todo SHA 与冻结时一致。82 批历史 Host 是 5/6 加同源 1/1 定向补验；83 批实际 Red 是 exit 65、2 定义／8 参数实例／700 issues，不能与前一次编译失败混为一谈。 |
| FullModel 夹具 | 独立核对 164 份 Core 生产源均未变。旧 unknown 具有 triangle 0，源码会只冻结其影响块；新增 missingNativeVertices 的 review 则无原面身份，按现行规则全局拒绝。三组原 trace 只正规化模式名和新增身份诊断字段后，结构、类型和 Double 位模式均无差；未放宽 solver 预算或门限。 |
| 离线五曲与归档 | 136 份归档证据哈希独立吻合；5 plan、5 manifest 与原始字节相同，萨蒂 performance 也相同，另外4 performance 每份只差 `$.source.handAllocation.plannerSourceSHA256`。未把它们写成全部字节相等。该字段已对应8个具体源文件的聚合，唯一历史变化是删除未调用的 planOffMain 包装；完整音乐字段与当前生成值不变。 |
| 当前记谱40指纹 | 历史 P0 文件仍为 `b87e8e83…`，本轮文件为 `1c21178b…`；均40行、稳定键无增删。10语义记录只改变 notation 字段，30视觉记录改变 sha256／sampledInk；没有拿 P0 值冒充当前值，也没有覆写历史 golden。 |

暂停证据与恢复边界详见 [冻结报告](research/p1-freeze/verification.md)、[恢复映射](research/p1-freeze/recovery-map.json)；夹具推理及实际回归见 [FullModel 证据](research/p1-fullmodel-fixture/README.md)；离线音乐与编码结果见 [离线报告](research/p1-offline/verification.md)。

### P1-T2：职责与编译边界

[编译图](research/p1-boundaries/compile-graph.json) 的实际值为 **10 packages／30 targets**，独立核对其中所有已列本仓 Swift 源路径均存在；AVP 37＝宿主15＋Shared22，Mac25＝宿主3＋同一Shared22，Host77份Swift。C target 的 Swift 源数为0不代表空target：现行 manifest 明确保留 Guard.c、Compiled、Vendor 头文件及许可。既有依赖门禁与29项正反例已保存完整退出0回执，未另建生产检查体系。

源码独立抽查的真实链为：

- `LiveAppGraph.make` → 同一准备 actor／曲库事务及 resolver → `RecitalArchiveLoader.load` → 同版 plan 校验、schedule、contacts、序列与谱纸 → `RecitalSession.select` → 样本播放器与共享舞台。
- Library 的导入仅执行 MusicXML 文件入口校验；`SongLibraryEntryResolver` 只因准备错误及安全摘要导入 Practice，实际 manifest 因此传递链接 QP。该依赖是 P2 必须拆掉的真实耦合，不是 Library 在执行规划。
- `prepareExportSource` 直接调用同一准备 actor；准备当前仍混合书写事实、唯一演奏计划、steps／guides 和可选规划。静态谱面不得继续因旧练习投影链接引擎。
- `RecitalSession.select` → `clearProgram` 清旧演奏状态；`bind` 复用已导入实体，`stop` 才最终释放。两个 App 共享实现，各次演出仍有自己的实际时钟。

[P2 计划](plan-p2.md) 已将格式原值／Core 通用规则、ScorePerformance 归档事实／PianoPerformance 求解、ScorePreparation 适配及实际装配分别落到真实消费者；RecitalAssets 必须在 P2-T4 退役 Practice 前迁出。[P3](plan-p3.md) 保留当前双端 Shared 成果，分离钢琴及研究源码的真实编译归属；[P4](plan-p4.md) 收敛音频所有权和宿主目录。没有为每类建包，也没有声称目录可提供编译隔离。

当前 MusicXML→MusicCore 仍是明确过渡边，NativeResearch 仍编入 AVP，PianoStage 也未形成独立编译边界；这些是后续实施任务，P1 的图和盘点不构成它们已经交付的证据。

## 发现项

## 发现 F-11

- 任务：`P1-T1`
- 严重级别：`Low`
- 状态：`Deferred`
- 位置：`Tools/Testing/test-roamer.sh:notation模式`
- 摘要：`notation脚本要求两个方法，但LibraryOffers位于普通UI条件分支，Roamer实际只编入并执行谱面方法`
- 风险：`只按请求选择器数量汇总会把1次有效执行误报为2次；当前普通UI已有LibraryOffers实际通过，产品入口没有因此漏掉全部证据`
- 预期修复：`当前按有效xcresult记1次；P5-T1清理失效选择器并明确两种目标的编译归属，P5-T2核对非零实际执行`
- 验证：`对照冻结d003条件编译与实际test-roamer.sh、notation有效xcresult1pass及普通UIPreviewFixed的LibraryOffers独立通过`
- 解决证据：`尚未改脚本，不是已修。脚本notation模式要求谱面和LibraryOffers两选择器；后者实际在ROAMER_AUTOMATION的else分支，Roamer目标不编入。有效notation xcresult只有testScoreFollowsPlaybackAndCanBeClosedDuringPlayback一项通过；LibraryOffers已由普通UIPreviewFixed实际独立通过。当前计数据实为1，不存在用两个请求冒充两个通过；P5-T1清理入口，P5-T2核实际非零执行。见research/p1-phase-audit/roamer-independent.json。`


## 发现 F-10

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Deferred`
- 位置：`HappyPianistAVPUITests/RecitalUITests.swift:原346及Viewpoint；临时probe244`
- 摘要：`当前空间拖动定位前提失效，命名视角未覆盖目标部位；原生Slider补证也停在事件合成`
- 风险：`迁移空间呈现或定位时钟前若没有原版真实输入与目标部位证据，将无法区分新回归和旧自动化缺口；当前不证明真实用户seek失败`
- 预期修复：`P1保留原raw失败、损坏xcresult和逐图边界；P3-T1/T3或更早首次实际改变空间呈现、定位入口或时钟绑定前补真实seek及状态恢复、必要语义取景和scene输入证据`
- 验证：`核对原spatial候选0且未到drag/scene/SDK Press、后续独立harness失败；Viewpoints有效1pass但逐图目标部位不全；native probe有效1fail与端点0原附件，不放宽像素阈值或删除断言`
- 解决证据：`未修旧空间夹具。原spatial raw XCTest为1失败/46.274秒，candidate0停在输入前，随后Peer disconnected/BUILD INTERRUPTED使xcresult缺Info.plist；两类事实分开保留。Viewpoints有效1通过/66.239秒，但hands无手、pedals无脚踏、overhead仅局部手；fullStage主要对象可辨且底缘裁切。原三helper与ac857逐字相同，之后c779将控件560改624；session只绑定当前PID，不在入口校准原生视点，不能以100%推断旧像素前提。新临时Slider实际1失败/48.204秒；before为0:00/value0/100%/暂停/isHittable=true；代码1次API调用，XCTest内部3次合成均因max/min端点(0,0)失败，after与恢复链未到，失败AX仍位置0/暂停。可冻结此自动化验证缺口，不能当真实用户seek失败或通过。整合者接受在P3-T1/T3或更早触及相关呈现/定位时钟前补原版真实输入与恢复、必要部位取景及scene/SDK断言；Host/Corpus与Mac seek仅为分层替代，不抵销原Red。见research/p1-phase-audit/roamer-independent.json、spatial-context-independent.json及native-slider-independent.json。`


## 发现 F-09

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Resolved`
- 位置：`HappyPianistAVPUITests/RecitalUITests.swift:原574行`
- 摘要：`完整11项UI批次唯一Red为静态舞台旧期望已加载，与已存在的人物标题后缀不一致`
- 风险：`旧前提阻断曲库静态/无音频/选曲与关闭后恢复的原验收，不能将其计为通过或归因新架构`
- 预期修复：`只校正该测试加载前缀及非空人物标题，捕获完整value并保留跨切曲相等和全部原后续断言；其它21方法和Picker行为保持`
- 验证：`核对原11项10通过1失败0跳过、产品第97行与旧AX真实值、新旧源码精确范围、新构建的preview及普通LibraryOffers实际非零执行与最终结果`
- 解决证据：`独立CodeGraph核对产品LibraryStagePreview第97行及原AX PID45386真实值已加载 · Rain；新版仅一方法与一句注释，其他21方法逐字相同。新源码d003e135…已实际SwiftCompile，UI binary 2c66531b…；ui-preview-fixed最终exit0，原日志与xcresult均为2通过0失败0跳过，LibraryOffers9.822s与LibrarySelection33.613s，logSHA6bd39accc9a27832e2610561d2800f3d84d9b81585cfb3dce7261cd9df13b8f9。原11项10pass1fail保持，独立回执见research/p1-phase-audit/ui-preview-static-independent.json与ui-preview-runtime-independent.json。`


## 发现 F-08

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Deferred`
- 位置：`HappyPianistAVPUITests/RecitalUITests.swift:533-555`
- 摘要：`真实用户曲谱导入和删除取消 UI 基线未建立，旧用例逐首遍历会触及暂停曲目`
- 风险：`服务层事务通过不能证明系统 Picker、删除弹窗、取消后舞台和选择恢复；未建立基线前迁移 Library 入口会丢失前后对照`
- 预期修复：`在 P2-T4 或宿主 Library 入口首次迁移前，通过真实安全导入取得已知用户条目，直接按身份选中并补弹窗/取消/数据与舞台恢复；不遍历 La candeur、不注入持久层、不删除原断言`
- 验证：`记录真实 Picker 可访问夹具条件及源码身份、确认时舞台隐藏、取消后条目/文件/选择/舞台恢复；以可丢弃导入项验证实际删除和重启后一致性。Core Library37、Host Library相关32与 Archive26/3/Handoff1 仅分层引用`
- 解决证据：`尚未执行，不是已修复。CodeGraph 确认原用例 while next.isEnabled 会逐首遍历，且内置曲目不能删除；当前未建立真实安全导入条目的 UI 前提，未尝试 Picker、未预置文件提供方、未制造 index 或触发删除，故不能声称已证明不可测。plan-p1.md 与 docs/testing.md 已把真实链路锁在 P2-T4／宿主 Library 入口首次迁移前。独立核对原串行日志 37 个 Library 定义和原 Host xcresult 的 32 个相关服务层定义，以及 ArchiveIntegration26／Archive3／Handoff1；各自全部 Passed，均不等于该 UI 链。见 research/p1-phase-audit/library-ui-reviewed-receipts.json。`


## 发现 F-07

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Deferred`
- 位置：`HappyPianistAVPTests/Support/KnownDeviationManifestTests.swift:39`
- 摘要：`旧 KnownDeviationManifest 有 40 次已失效测试路径引用，完整 Host 留下 40 issues`
- 风险：`将旧 planned 清单当作已覆盖或恢复退役业务都会歪曲当前验收；现行测试套件仍含此已知 Red`
- 预期修复：`P1 保留原 manifest/test 和完整失败；P5-T1 按当前消费者清理退役归属并重绑适用证据，P5-T2 复验，不宣称 planned 已覆盖`
- 验证：`独立枚举当前实际不存在路径，按引用多重集核对 40 次/30 路径/27 需求及 32 退役、2 直接迁移、4 非等价替代、2 测量缺口`
- 解决证据：`未改 manifest 或路径断言。独立计算的 40 次缺失引用与归属表逐多重集相等；30 个独特路径、27 项旧需求；32 次退役专用、2 次真实迁移、4 次相关但非等价替代、2 次实际测量缺口。原清单 54 项中 49 为 characterizationPlanned、5 为 missingEvidence，没有 covered。现有 service 测试不证明物理路由或延迟分位数。计划明确由 P5-T1 清理／重绑当前职责、P5-T2 复验，原完整 Host 40 issues 保留。见 research/p1-source-fixture/README.md 与 research/p1-phase-audit/incremental-reviewed-receipts.json:legacyManifest。`


## 发现 F-06

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Resolved`
- 位置：`HappyPianistAVPTests/MusicXML/MusicXMLAttributeTimelineTests.swift:160/165`
- 摘要：`完整 Host 的两项 KeySignature 完整等值失败来自旧期望遗漏 XML 已有 number 属性`
- 风险：`只比较 fifths/mode 或丢弃原始属性会掩盖真实解析与投影合同；旧前提会制造假 Red`
- 预期修复：`仅为两项完整 expected signature 补 attributes number=1，保留完整等值断言，不改 parser/projection`
- 验证：`独立核对输入 XML、完整源属性保留调用链、精确两行 diff、新构建与实际 xcresult 1 定义 0 issue 0 skip`
- 解决证据：`1a83f5c 精确补两处 attributes [number:1]，反向替换后与归档旧文件完整相同。源码 XML 原本已有 number=1，parser 与投影保留完整源属性。新编译 binary de2053d9… 精确用例实际 xcresult Passed 1/1、0 issue、0 skip，exit0；独立校验输入 SHA 和日志身份见 research/p1-phase-audit/incremental-reviewed-receipts.json。原完整 Host 两条 Red 保留，不声称整套重跑为 Green。`


## 发现 F-05

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Resolved`
- 位置：`HappyPianistAVPTests/Notation/GrandStaffNotationVisualTests.swift:1960`
- 摘要：`完整Host中琶音组用例出现144条translation.x大于零断言失败，尚未归因`
- 风险：`不能以历史Golden陈旧概括独立的几何前提失败，也不能据中间墨迹数据宣称当前谱面基线已闭合`
- 预期修复：`保留全部原Red，核对真实header与contentTranslation职责及该夹具前提；先区分测试假设与生产行为，不直接删除断言或启动暂停记谱语义研发`
- 验证：`最终Host失败清单、同源具体参数和几何／像素证据；确定可冻结的现有失败范围与后续迁移比较方式`
- 解决证据：`1c8f4f7 将过期 translation.x > 0 前提替换为真实 1/4 谱首与 contentMinX/xPosition 断言，全部 216 图和 144 可见分支原像素/颜色/方向/端点断言保留。原 binary 冷跑 1 定义 144 issues，重建后冷跑 1 定义 0 issue；24 行 216 图指纹逐字节相同，SHA 2d832bd6be5d7d7494f1186d5737e2023c60e1f42f98a3646788cb5ac0c570da。独立复核见 research/p1-phase-audit/incremental-reviewed-receipts.json，原 Red 不覆写。`


## 发现 F-04

- 任务：`P1-T2`
- 严重级别：`Low`
- 状态：`Resolved`
- 位置：`docs/testing.md:RecitalStageHandoffTests后的真实切曲判据`
- 摘要：`测试文档仍要求切曲移除旧模型再出现新模型，与保留同舞台实体的实现和架构说明冲突`
- 风险：`后续可能把重新加载模型当验收条件，掩盖应检查的演奏绑定代次与旧回调隔离`
- 预期修复：`同步为清理旧演奏绑定和呈现、在同舞台实体绑定新曲、最终退出释放；不改变产品或测试行为`
- 验证：`对照RecitalSession.select、RecitalSpatialRuntime.clearProgram/bind/stop及docs/architecture.md核对`
- 解决证据：`fc30597a 已改为 clearProgram 清旧演奏状态、同舞台实体绑定新曲、最终退出释放；独立核对 RecitalSession.select 与 RecitalSpatialRuntime.clearProgram/bind/stop，读回 docs/testing.md 和 docs/architecture.md 一致。research/p1-phase-audit/incremental-reviewed-receipts.json:docFixes。`


## 发现 F-03

- 任务：`P1-T2`
- 严重级别：`Low`
- 状态：`Resolved`
- 位置：`research/p1-boundaries/README.md:P2切割表 RecitalAssets（P3）`
- 摘要：`边界盘点仍将资产合同列为P3，与已提交的P2-T4前置迁移顺序冲突`
- 风险：`后续执行者可能在删除Practice后才迁移仍被真实消费者引用的配置合同`
- 预期修复：`由唯一整合者同步为P2-T4先迁RecitalAssets，P3接续原生装配；保留43ddefd8的顺序依据`
- 验证：`对照plan-p2.md、plan-p3.md与RecitalStageConfiguration真实消费者逐条核对同一顺序`
- 解决证据：`fc30597a 已同步 docs 与边界说明；独立读回 research/p1-boundaries/README.md 的 RecitalAssets（P2-T4）及 43ddefd8 顺序依据，对照 plan-p2/plan-p3 和真实消费者无冲突。research/p1-phase-audit/incremental-reviewed-receipts.json:docFixes 三项为 true。`


## 发现 F-02

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Deferred`
- 位置：`HappyPianistAVPTests/Notation/GrandStaffNotationVisualTests.swift:20`
- 摘要：`当前标准图与 2026-10-02 历史 Golden 不等，原二进制精确单项已复现相同当前值`
- 风险：`原 Golden 断言仍为 Red；当前值可作迁移前比较身份，但不证明所有历史视觉差异均正确或已获专业验收`
- 预期修复：`本阶段保留历史 Golden 和当前 Red，不未经定位更新 Golden；后续迁移按当前同源冻结值比较，源或环境变化须保留前后同条件证据`
- 验证：`完整 Host 终态与精确叶签名的非零执行数；原 binary 与源身份、当前标准图以及全部 40 指纹，排除零测试假 Green`
- 解决证据：`完整 Host 与同一旧 binary 的独立精确 1 定义均得到 6dfb422082b06763d3eefe7b374683feac63efddef345b7c094af754736fe15b／sampledInk1020；历史为 e4773857…／1000。完整有效紧凑 RGBA，不是 padding。未带括号的早先选择器实际 0 tests，只保留为无覆盖回执。当前源在架构基线前已含多轮记谱功能，P0 与当前 40 稳定键完整另存；没有断言某一提交解释全部差异。P1 计划明确冻结该稳定既有 Red；见 research/p1-baseline/baseline.md 与 research/p1-phase-audit/incremental-reviewed-receipts.json。`


## 发现 F-01

- 任务：`P1-T1`
- 严重级别：`Medium`
- 状态：`Deferred`
- 位置：`Packages/HappyPianistCore/Tests/NotationIntegrationTests/GrandStaffTypographyIntegrationTests.swift:177`
- 摘要：`完整 Core 串行保留 4 个纸面 Red；words 最小案已定位为相同已计算几何的首轮有效 RGB 差异`
- 风险：`原像素等值断言仍失败；只取热态 Green 或相同 issue 数会掩盖真实像素变化。不能将 words 的几何归因扩展到其它三个角色或猜测框架内部实现`
- 预期修复：`P1 不修改原断言、生产绘制或容差；保存原 Red、实际 buffer／输入／几何及冷热身份，后续按 docs/testing.md 公平对照协议比较`
- 验证：`原默认完整与显式串行完整 Red 分开；同 binary 三新进程固定三轮，保留全部九次 paper hash；绘制后观察既有 geometry 的隔离副本不能改变原输出`
- 解决证据：`114 图均为 2200×3000、32bpp、row8800，无行填充；四角色差异为实际 RGB、最大每分量1。审查独立解压 words 首轮两个 26,400,000 字节 buffer，复算 157 像素／471 RGB 字节不同、第四字节无差。三新进程每次九个 paper hash 序列完全相同：首轮 Red，后两轮 Green；同 XML 六组跨轮 geometry snapshot 逐值和浮点位模式 0 diff，inherited／explicit 仅六处原声明差异，有效 geometry／Path 一致。观察在原 rasterize 之后，观察版与未观察版九次输出相同。仅证实已计算几何之后的原生栅格差异，不声称私有框架根因；其它 glissando／tuplet／noteheadText 只冻结原 RGB 失配。原 Core 4 Red 保留，未预热、延迟、重试取绿或调整容差。见 research/p1-raster-diagnosis/README.md 和 research/p1-phase-audit/incremental-reviewed-receipts.json。`


## 验证与未覆盖

### 已有执行证据及原 Red

本表引用实际执行端回执。前次独立核对40份已结束回执的日志 SHA；本次增量核对14份终态回执并从原 xcresult 递归统计定义、参数实例、失败与跳过，所有所核日志身份一致；两组存在重叠，不相加当作执行数。运行中 receipt 与零测试退出0均不算覆盖。环境为 macOS27.3、Xcode27.2、Swift6.4.2、visionOS27.2专用 Simulator，不扩展到旧 runtime。

增量原始核验见 [Core／Host／光栅回执](research/p1-phase-audit/incremental-reviewed-receipts.json)、[Library 与初始 UI 回执](research/p1-phase-audit/library-ui-reviewed-receipts.json)、[实际产品清单比较](research/p1-phase-audit/resource-inventory-reviewed.json)。新增 [11项原 UI 批次](research/p1-phase-audit/ui-lifecycle-independent.json)、[预览静态范围](research/p1-phase-audit/ui-preview-static-independent.json)及[新编译两项 Green](research/p1-phase-audit/ui-preview-runtime-independent.json)分别保留；[WAV独立复算](research/p1-phase-audit/native-audio-independent.json)与[采集／AX／资源来源](research/p1-phase-audit/native-output-provenance-independent.json)不扩大到未测音质。新增[Roamer原件与图像](research/p1-phase-audit/roamer-independent.json)、[空间前提与临时源](research/p1-phase-audit/spatial-context-independent.json)、[原生Slider实际Red](research/p1-phase-audit/native-slider-independent.json)及[原日志／关键资源](research/p1-phase-audit/native-log-resource-independent.json)，分别保留各层观察。[覆盖、恢复和终态独立回执](research/p1-phase-audit/coverage-terminal-independent.json)逐项对齐22方法、原xcresult叶、空间raw终态及117条小回执身份，不重复旧大规模哈希。当前原 Host binary `82be16a5…` 和夹具修正 binary `de2053d9…` 的运行时身份、日志和 xcresult 已留存；后续正常 UI scheme 构建清理了同 DerivedData 内 Host 插件，不能声称它们现在仍存在或重新哈希成功。可复验入口是已冻结的源、锁、环境和命令，不复制整套构建缓存。

| 层次 | 已有结果 | 独立审查判断 |
| --- | --- | --- |
| 独立包与门禁 | MusicCore57、MusicXML71、MIDIFile5、MIDIIO23、PianoNotation127定义；依赖10包30targets、29正反例；stage installer10、Hand-thesia合同7、真实钢琴资产3，均退出0 | 原始日志可追溯；不是原生演出验收 |
| Debug music installer／产品 | 原11项有1失败；`ad56e946`仅补4行输入／输出列表，之后11/11 Green。实际产品清单为 Mac Debug46、AVP Debug99、双端 Release各32关键文件 | 独立比较前后清单：既有文件零变，仅 AVP Debug 新增 La 原 raw seed，SHA `5f3d0da2…`。Mac 行为用起始包，Host 用修复后包；没有把文件存在写成该曲语义通过 |
| Core默认完整运行 | exit1；600定义＝Practice389＋Notation174＋Library37；11 issues分属FullModel、纸面比较及取消／视图生命周期 | 完整 Red 原件保留，不用定向回归覆盖 |
| 旧binary定向诊断 | contact仍2 issues；preparation 1定义／6实例通过；typography 1定义／38实例通过 | 仅为诊断，不能宣告完整Core绿色 |
| FullModel校正回归 | 重建后2定义／5实例通过；完整Practice389定义／731实例通过；exit0 | 夹具前提修正范围成立；不计作T22功能完成 |
| 完整Core显式串行 | `--skip-build --no-parallel` exit1、321.713秒；Practice389与Library37通过，Notation174仍4 issues | words／glissando／tuplet／noteheadText 的 timewise=false 与原并发失配集合不同；F-01 已冻结真实 RGB 及调用身份，仍保持完整 Red，未复跑无变化的大套件 |
| 双端构建 | Mac Debug／Release、AVP Debug build-for-testing／Release均退出0 | 构建证明编译／装配入口，不证明Host、UI或音频质量 |
| 离线工具 | 独立从detail记录计得93次addSuccess、1118个subtest、1229次CLI；538个预期拒绝exit1归属于通过的边界测试 | 5曲完整归档与音乐事实已冻结。未重复计算继承的36方法作为新增覆盖 |
| SMF | 4059个事件；5曲重复编码字节相同、消息和顺序吻合 | 已知累计delta取整偏差保留：最大约0.600／26.089／2.381／10.268／0.052ms；没有取得无损时序或听评验收，不在本轮顺手修改编码行为 |
| Mac实际UI | 五曲实际播放／暂停／12.5秒seek／重播、三个视角与谱面；`mac-finish` exit0，播放第18小节，关谱面后144.959→157.172秒仍推进，触点0→1→0；既有研究／静态选择、关窗、重开与精确退出均有最终读回 | 失败脚本原件保留；关闭后目标消失引发的工具 indeterminate 由 fresh readback 区分，不说成产品崩溃。重开位置0、不自动播放、触点／光柱0。未生成动作，不证明动态质量或主观听评 |
| Host完整主跑 | exit2，1433.572秒 wall／1210.043秒 test；459定义＝449通过＋4失败＋6跳过；689实例＝679通过＋4失败＋6跳过 | 187 issues 精确为 Golden1、琶音144、旧路径40、调号2。原完整 Red 不覆写；6跳过是4个显式记谱 probe与2个暂停原生动作入口，不是本轮新增失败 |
| 独立 native Corpus | 原 Host binary 另进程，1定义／5实例、exit0，87.425秒 test；五曲完整48kHz立体声 PCM有限、峰值<1、首尾有效音频及真实播放器 pause／seek／end／replay／close 通过 | 与主跑合计460不同定义／694实例，不能称一次全绿。volume=0 是真实输出图／样本时钟验证，不能当主观听评；完整 CAF 包含自然尾响，时长与逻辑曲终不同 |
| Host标准 Golden | 完整主跑及独立精确1定义均为同一 Red：800×320，历史 `e4773857…`／1000墨迹，当前 `6dfb4220…`／1020 | F-02 Deferred；带括号叶签名确实执行1定义，先前零测试退出0不算通过。有效紧凑 RGBA、当前40指纹与历史值分别留存，不假定所有历史差异的专业正确性 |
| Host琶音旧／新 | 原冷跑1定义144 issues；修正前提后新编译冷跑1定义0 issue，exit0 | 216图／24行指纹逐字节相同；真实谱首／正文坐标前提替代已过期的正平移假设，全部原几何／颜色／端点断言保留。F-05 Resolved，不代表完整 Host 被重跑成绿 |
| Host调号旧／新 | 原完整主跑2 issues；只补两项 expected 源属性后新编译精确1定义0 issue、0 skip、exit0 | 输入 XML 原有 number=1；完整 signature 比较保留，parser／projection 未改。F-06 Resolved |
| Library相关底层 | Core Library37定义的原串行日志逐项通过；原 Host 的相关服务层32定义、ArchiveIntegration26定义／84实例、Archive3／10、Handoff1／1均通过 | 独立核对原 xcresult。32仅为相关顶层子集，不是 Library全部统计；导入队列／事务服务／归档／请求隔离各有边界，不等于系统 Picker或用户删除。F-08有专门后续门禁 |
| 原生UI旧／新选曲夹具 | 原无归档入口1失败、exit2；旧 helper 把有归档的 Bach 当成无归档。新直接 Picker helper 的 reference及missingArchive分别实际1通过、0失败、0跳过、exit0 | 两用例覆盖 Petzold→Satie与Satie→Petzold；原静态、200…229秒时长、控件、无播放／进度／谱面、禁用提示和关闭断言保留 |
| 普通UI完整指定批次 | 11项、10通过／1失败／0跳过；850.625秒test／930.004秒wall，make exit2。双向切曲107.392秒、自然结束后重播251.012秒，其余通过含提前关闭、播放中关闭归零重开、重启、暂停冻结、进度与重播、光柱／提示独立和比例恢复 | 原 log 与 xcresult 名称、结果逐项相同；唯一失败是 preview 的旧 exact 已加载 前提。耗时包含渲染准备、原生转场及自动化检查，不能作音频启动延迟或帧率指标 |
| 预览夹具新编译 | 仅指定预览方法与注释变化，其它21方法逐字不变；源码 `d003e135…`、UI binary `2c66531b…`。新两项 2通过／0失败／0跳过，106.304秒wall、exit0 | 预览33.613秒和普通LibraryOffers9.822秒均真正执行；完整已加载值跨选曲保持，原曲库／无音频／进入与关闭断言保留。F-09 Resolved，不覆写原11项批次 |
| 自然结束等待中的实际输出 | 单次5秒、240000帧、48kHz双声道；采集流描述Float32，实际保存WAV为PCM16，原分析解码为Float64。独立按原Int16复算：非零样本239375／239271，峰值0.253326／0.272705，RMS0.0168496／0.0176512；两声道在整数端点-32768或+32767的计数均0 | 480000保存样本可解码且有限，只证明该5秒片段，不能反推所有上游Float32状态、主观音质、全曲或无模拟削顶。独立Host五曲CAF浮点检查是另一层证据 |
| 采集来源／资源与释放 | 专用Simulator capture-start集合13项，包括系统服务、runner、mobilecal与App71958；不是App独轨。两次同PID AX位置8.117233→27.306570秒、暂停按钮／播放状态可见，前后输出路由BuiltInSpeakerDevice相同；RSS704528→704592KiB，CPU32.7%→32.0%；最终原PID查询exit1且无结果 | 不含其它MacApp或麦克风采集；AX与PNG非原子，不据此量音画时延。两瞬资源观察不证明无泄漏、持续负载或FPS。原采集只一次；首分析因证据同名保护exit1，另存分析exit0，失败保留 |
| Roamer谱面 | 完整exit0，83.709秒wall／59.291秒test，有效xcresult实际1通过0失败0跳过；原图显示小节1→3、青色当前音，关谱面后仍播放，最后关闭回曲库 | 右部谱面超FoV，不称整页排版或专业记谱通过；脚本另一个LibraryOffers选择器不编入该目标，只计普通UI已有独立结果。F-11保留 |
| Roamer相机／交还 | 完整exit0，87.434秒wall／66.239秒test，有效xcresult1通过；6幅原图和交还后scale100、position0、标题、play→advance→pause→close断言均可追溯 | 证明相机scope和后续原生状态；四名称并不等于四语义取景通过，逐图边界见下表 |
| Roamer原空间 | wrapper exit1、168.896秒wall；完整raw XCTest只执行1项，46.274秒失败在candidate0；后续独立Peer disconnected／BUILD INTERRUPTED，xcresult缺Info.plist，读取exit64 | 未到drag、后续pose、scene capture或SDK Press；不生成假xcresult树。原始错误不是合法seek之后的产品失败；旧12/09成功不替代当前。F-10 Deferred |
| 临时native Slider | ed684实际新编译，test binary31fa136b…；make exit2、90.875秒wall／48.204秒test；有效xcresult1失败0跳过。before为0:00、value0、100%、暂停、duration200、isHittable=true | 测试代码只有1次adjust(0.6)，框架内部3次synthesis均端点(0,0)失败；无after附件，后播放链未执行。失败AX仍位置0／暂停。首次launcher总时限误设只终止dependency检查、未到xcodebuild或test，另存sidecar，不算第二次seek或测试失败 |
| 新构建资源／原日志 | 普通UI与Roamer两个Debug产品各44个关键文件，39资源无差，42项相同，仅两主可执行映像hash不同；原Mac限定PID20分钟日志378条，Sim同名App40分钟日志17216条、19PID | 独立复算所有类别／严重级别／示例原行，与原报告相同；Sim含音频空间配置、AX和渲染框架错误，不以类别判无害。查询范围不是所有时段或全系统；资源只比较已捕获清单，不宣称整个App字节相同 |

### 原22方法覆盖、未运行范围与终态

独立按冻结d003条件编译计算：普通目标19方法、Roamer目标4方法，共有1个共同方法。原方法累计19次执行＝16通过＋3失败，17个唯一方法（普通14、Roamer3），每个方法最新结果为16通过／1失败／5未运行；临时Slider另计1次诊断失败，不入原22方法分母。这里没有一次完整全绿UI套件，Viewpoints方法通过也不核销其语义取景缺口。

| 未运行原方法 | 已有实际证据与尚缺范围 | 阶段判断 |
| --- | --- | --- |
| testOpenCloseAndReopenSelectedScore | 立即关闭／重开、播放中关闭／重开归零及真实多次进出已通过；未执行此方法原三次循环及每条附带断言 | 不机械重复已有生命周期基线，不将本方法记通过；宿主导航／生命周期迁移时核对原断言 |
| testLibraryHasNoDiagnosticsMenu | 当前曲库AX／图像和真实入口／选曲已观察；未执行这个精确方法 | 不将观察扩成该方法通过；当前冻结不触及退役菜单，相关入口迁移时保留其不变量 |
| testSelectedSongChangesRecitalTitle | Satie／Petzold双向Picker、真实标题和切换通过，选曲静态预览的next操作也有实际断言；未执行原next→Bach→open序列 | 部分覆盖不冒充逐条等价；Library入口迁移时仍须核对应选择路径和标题归属 |
| testDeleteConfirmationHidesStageAndCancels | 未建立真实用户导入条目；服务／事务层和内置曲目不能替代 | F-08为P2-T4／宿主Library首次迁移前硬门 |
| testRecitalRecording | 未执行四视点连续视频和同区间对齐；Xcode默认失败录屏、单次5秒输出与截图都不替代 | 本阶段未修改录制／同步路径，也未做专业演出验收；后续确有连续音画验收需求时，先建立有效取景再执行该专门入口 |

117条命令索引包含116条完整退出和1条被launcher timeout打断的原running回执，后者有完整终态侧车且未到测试；退出0可能只是构建、查询或零测试，不能当测试数量。各条小回执SHA／字段及所指日志存在均独立匹配。新收尾观察分别报告0个App进程和设备Shutdown，不能包装为额外曲库页面成功；真实关闭结果依原有效测试断言，退出依精确PID读回。

专用设备终态为Shutdown，最后App17891、runner17813、xcodebuild17308均精确查询不存在；普通探针没有创建新的相机scope。UI源码恢复d003与原件逐字相同，临时ed684完整源、批准块、移除diff及Red附件仍存。恢复后未重建，现存probe binary继续只代表临时诊断源。

### 原生空间：P1冻结结果与后续补验

| 原图／路径 | 独立观察 | 判定 |
| --- | --- | --- |
| fullStage | 整体琴、人物、手脚和主要控件可辨；底缘仍裁切部分琴腿／座椅／控件面板 | 可用作当前静态场景证据，不称完整无裁切舞台 |
| hands | 实际为琴盖、琴腔和谱架，双手不在画面 | 命名语义未成立 |
| overhead | 可见局部手部，另一手及接触区域不完整 | 不证明完整双手／触键关系 |
| pedals | 实际为上身、手臂及琴键，脚和踏板未入镜 | 命名语义未成立 |
| Native before／after | 相机交还前后回到同类原生侧视；100%控制栏贴近底缘，slider下部被裁 | 交还通过不代表旧像素ROI已重新校准 |
| 旧空间与native Slider | 旧ROI四图离线复算均无候选；native API当前实际无有效scrubber端点 | 两条自动化路径分别保留失败，不推断所有真实用户输入均不可用 |

本阶段生产呈现与定位实现未变；P1要求冻结可比较的现状，不要求完成P3空间拆分或重新开启R1完整动作研究。现有Host／五曲Corpus的实际seek状态、Mac真实12.5秒定位，以及AVP播放、暂停、重播、结束、切曲和关闭恢复，各有独立证据，但都不能替代当前AVP真实Slider／gesture输入。

进一步获得当前AVP seek必须先建立有效的原生端点或真实空间输入校准，而不能扩大旧ROI、降低阈值、修改状态或用旧成功顶替。该工作明确锁定在**P3-T1/T3，或更早首次实际改变空间呈现、定位控件／入口或时钟绑定前**：保留原版，以安全已知Satie执行真实定位，观察实际位置／暂停状态，再验证继续推进、暂停和关闭恢复；同时按将迁移的领域补齐必要部位取景及原scene／SDK操作断言。此门禁不因本次替代路径有Green而消失；如果提前触及这些消费者，必须提前补验。

### 终审核销与已明确的迁移门禁

| 领域 | 当前证据与剩余要求 | 对阶段／后续任务的影响 |
| --- | --- | --- |
| 纸面、Golden及完整Host | 原完整Red、全部失败／跳过、准确叶选择器、当前源身份、旧／新夹具定向结果已独立核销；F-01／F-02保留比较协议，F-07保留旧清单归属 | 不再以未归因全局阻塞P1；不得称原完整Core／Host全绿，也不得因相同失败计数放过新增差异 |
| 独立Corpus | 原 binary 的五曲实际PCM、完整音乐事实和播放器状态终态已通过 | P1所需该层基线成立；不冒充听评、完整动作或物理路由测试 |
| visionOS原生UI／Roamer | 普通UI、谱面与相机交还、原spatial和临时Slider终态、22方法矩阵、现场释放与源恢复d003均已独立核销 | P1可测现状与缺口已冻结。F-10保留为明确后续门禁，不以方法名／请求数代替执行，也不要求P1先修四机位／旧空间全套 |
| 当前可行音频／资源观察 | 自然结束等待窗口的实际单次输出、13项专用Sim来源、前后路由／同PID AX／两瞬资源和最终PID消失已独立核对；原Host与自然结束／关闭UI另证状态终态 | P1当前可测基线已建立，不再要求反复录制。无第二物理路由与头显的缺口保留；主观听评、真机音画时延与持续性能仍不冒称通过 |
| Mac与打包 | Mac五曲、视角、跟谱、触点、既有研究选择、关闭重开／最终退出；四产品关键资源清单差异均已核对 | 不重复昂贵验证；最终汇总须保持分脚本失败和真实生命周期事实，不改成一份全绿脚本 |
| 用户导入／删除UI（F-08） | 未建立安全真实导入项；未运行原全库遍历，无Picker或删除实际回执。须使用真实文件提供方的可丢弃合法MusicXML，原产品UI导入后直接选中，验证确认／取消、舞台与选择恢复、删除及重启后一致性 | **P2-T4或宿主Library入口首次迁移前的硬门**。P1按计划保留缺口；Core／Host底层覆盖不替代该UI链，也不写成平台已证明不可测 |
| 空间与定位（F-10） | 当前seek真实输入未成功；四命名取景语义不全。已有Host／Corpus和Mac seek仅提供分层替代，原raw Red、有效probe Red、图像与源条件均保留 | **P3-T1/T3或更早首次改变相关呈现／定位时钟前硬门**。当前P1可冻结缺口，不能写成UI seek或四语义视角已通过 |
| 旧需求清单／选择器（F-07／F-11） | 40次引用归属、状态和真实测量缺口已固定；Roamer notation另一个选择器被条件编译排除，按实际只计1 | P5-T1清理退役清单／失效入口并重绑仍适用消费者，P5-T2复验；不恢复退役产品、不把planned或请求数当covered |
| 文档与最终身份 | F-03／F-04已修；纸面公平协议、删除门禁、空间／Slider边界和失败分类已完整分段读回。最终plan SHA为b5b8d34e…，testing为da1dbbeb…，Todo为44d1f6e8…；UI仍d003 | 29df13b文档提交与1ac5d6ce状态提交范围符合交接；P1两任务completed，其余12任务pending，current_task_id为空。todo validate和phase-complete均实际exit0，但阶段Go由本审计独立判定。见[最终身份与审计校验](research/p1-phase-audit/final-closeout-independent.json) |

### 明确限制及后续归属

- **真机缺失**：当前连接清单无Vision Pro。Simulator与Host提供同版原生契约和交互证据，不能替代现实表面吸附、空间舒适度、真机帧时间／音画时延。补验需获授权的27.2头显；不阻塞P2纯代码提取的基线建立，也不核销P4/P5或R1所需真机条件。
- **第二物理输出缺失**：当前只有MacBook Pro speakers、48kHz立体声。通知注入可核对状态机，不能证明物理路由切换恢复；不得修改用户全局音频配置制造场景。P4按获得的真实设备补验，原生配置变更／media reset的剩余影响须由执行端明确，不以正常播放宣称通过。
- **已暂停专业工作**：T22原5实例行为失败、未执行Green与连续接触／整曲动作；记谱83源声明已存但省略的标记；历史失败曲目与SMF累计漂移均保留原归属。未取得同版完整动作时只可称音乐／琴键静态人物回放。
- **held-out曲目**：La candeur No.1 只允许核文件身份。实际 provider 已枚举文件 metadata，Corpus 的全 seed 归档匹配循环也读取过 raw bytes 计算 SHA；不能写成从未读过 XML 文件。只有固定五个 catalog 项进入 loader／prepare，La 未定向选择、未进入 MusicXML 语义解析、准备、规划、动作或 UI 夹具；不因其它测试成功推断它通过。
- **历史恢复**：旧外盘缺失的6个退役资源仍未找回，不接受“1157全部复原”或“旧完整App可逐字节复现”。P5迁移暂停现场时保留原diff及源身份，只记录新路径／target／运行入口，不应用未验算法。

终审发现项为5项Resolved、6项Deferred，无Open项；Deferred的原失败、限制与补验门没有因阶段Go被核销。后续阶段复用同源、同环境且条件仍适用的证据，变化部分按实际影响补验；两条暂停Feature保持原状态。

