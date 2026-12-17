# P2｜专业制谱排版与原生视觉品质

在 P1 已完整保留书写语义的基础上，形成具有专业级可读性、稳定间距、清晰层级和跨视口连续性的钢琴大谱表。保持一个正式 SwiftUI 记谱实现，不为视觉修复改写演奏计划。

## 方案

以 P0 迁移后的 PianoNotation package 为唯一正式记谱实现；下列旧符号/路径作为基线锚点。字形度量提供统一物理单位，布局从共同书写事实及约束计算几何，渲染只消费几何，SwiftUI 呈现负责可见区域和交互；播放时钟、乐谱定位请求及选择状态由产品所有者提供。独立排版与静态渲染不得依赖格式解析、记谱推断、曲库、设备或实际演奏计划；不为布局类型或输出格式机械增加 target。

现有 `GrandStaffEngravingMetrics` 维护手写字形边界和 staff-space 度量，`GrandStaffChordLayoutService` 处理局部和弦、附点、升降号及加线碰撞，`GrandStaffHorizontalSpacingService` 分配节奏间距，`GrandStaffNotationLayoutService` 生成几何与记号，`GrandStaffNotationRenderer` 用 Canvas 绘制。`drawGlyph` 按 SwiftUI 文字 advance/baseline 定位，须与布局实际字形边界统一；`drawCurves` 给 tie/slur 固定高度（0.65/1.4 staff-space），`drawCurve` 使用单一二次曲线及恒定线宽；现有局部避让未覆盖沿途障碍、长记号和跨声部组合。

不预先规定重写引擎；依据 P1-T1 同源对照决定复用、替换或完善局部算法。以 [SMuFL 1.4 engraving defaults](https://www.w3.org/2021/03/smufl14/specification/engravingdefaults.html)、当前 Bravura 1.392 的正式 glyph metadata（[P1 冻结来源](research/p1-metronome-20261214/canonical-symbols/upstream/sources.json)）、专业制谱对照为度量依据。规范不提供唯一最优排版，须结合客观几何约束与独立识谱评审。

## 并行依赖

按 2026-12-16 的并行授权，可提前实施不依赖 P1 未决语义的独立工作包，本轮先做 T1 的琶音拼接。
P2 整体集成仍待 P1 Gate Go，沿用[共用并行执行约定](plan-p1.md#parallel-execution)。
T1 先建立真实字体与共同度量契约；完成独立度量、字形对照或夹具即可交接，其他代理可同时准备 T2–T4 的真实失败样本，不在契约稳定前各自重写度量。

- T1 的度量接口稳定后，T2 的和弦／符杠／节奏间距与 T3 的点记号／长记号障碍分派独立实现。T3 依赖 T2 的实际障碍几何；共享 `GrandStaffNotationLayoutService`、renderer 和 viewport 由同一集成者接入。T4 的曲线研究、独立几何测试可提前并行，正式接入使用 T2/T3 稳定的障碍契约。
- T6 的换行、分页算法及夹具可并行准备；正式实现以 T1–T4 验收后的共同几何为输入，不复制排版。T5 在 T6 及其他几何任务接入后核验离屏实际画面、专业视觉和同机性能，负责阶段集成回归，不用自己的局部优化结果替代全谱证据。
- 独立参考渲染、全曲视觉审查、性能样本准备及回归检查贯穿上述工作包；只有同版实际覆盖可复用。最终阶段审计独立于所有几何实施者。

## 任务

<a id="p2-t1"></a>
### P2-T1 统一音乐字体度量、锚点和绘制几何

- **位置**：`GrandStaffEngravingMetrics.swift`、`GrandStaffGlyphToken.swift`、`GrandStaffNotationRenderer.drawGlyph`、`GrandStaffChordLayoutService`；`Packages/PianoNotation/Sources/PianoNotation/Resources/Bravura.otf`、`GrandStaffGlyphCatalogTests.swift`。
- 核实实际字体版本、许可证、SMuFL glyph metadata、bbox、stem/flag/accidental/augmentation 锚点、advance 与 baseline；用相同度量驱动布局和渲染，避免多处手写不一致值。优先使用同版元数据及原生字体度量；仅在确认缺口时补最少的规则。统一线宽、字形缩放、符号位置、前景对比及 staff-space 坐标。
- **琶音独立工作包**。第 43 批 `8ee6a45b` 记录了跨度同时放大横宽与箭头的缺陷，`c76945d2` 修正横向字号。
  旧几何校正见 [P1 工作包](plan-p1.md#remaining-semantics)，[四张原生图及来源](research/p1-notehead-text/ArpeggioIdentity-native-preview/provenance.txt)和历史 SMuFL 1.3 回执保留原样。
  当前按 SMuFL 1.4 [琶音实现说明](https://www.w3.org/2021/03/smufl14/tables/plucked-techniques.html#implementation-notes)使用[可拼接线段](https://www.w3.org/2021/03/smufl14/tables/multi-segment-lines.html)。
  `GrandStaffArpeggioInk` 按同版 Bravura 的 advance、墨迹边界和 Core Text 轮廓固定波纹与箭头大小。
  绘制从可见端恢复波纹相位，布局、避让和裁切共用端点与实际横宽。源字号取乐谱 music-font、所属谱表的记谱比例及校订尺寸。
  [琶音回执](research/p2-arpeggio-20261216/README.md)只覆盖该独立工作包，其他长记号及全目录度量、专业审图仍按本阶段判据核销。
- **验证**：全量支持 glyph 在真实字体中存在，源码映射与字形一致；像素边界和布局 bbox 对照，核对五线、符头、符干/符尾连接、加线、谱号、数字、附点、grace/cue、特殊记号；不同尺寸、显示比例及主题无错位、断裂或裁切。不得因 glyph fallback 或缩放而把缺失符号误判为支持。琶音专项先复现失败，再对无箭头、向上/向下箭头、单谱表长短和弦、跨谱表不同间距及显式端点组合，在相同 staff-space 下量测波浪线宽、振幅、周期和箭头尺寸；跨度只改变线段数量与必要端部衔接，不整体缩放字形。核对端点、颜色、显隐、编号、反复身份、避让及视口裁切不退化；保留同源修复前后实际渲染图，并与支持相同语义的成熟制谱引擎或专业谱例对照。仅方向正确、像素不同或 bbox 一致不足以通过该项。

<a id="p2-t2"></a>
### P2-T2 完善和弦、符杠、复调及节奏间距

- **位置**：`GrandStaffChordLayoutService.makeLayout` / `stemGeometry` / `accidentalOffsets` / `dotLayouts` / `ledgerLines` / `noteheadOffsets`、`GrandStaffHorizontalSpacingService`、`GrandStaffNotationLayoutService`、`GrandStaffNotationRenderer`。
- 依据真实声部、符干方向、谱表、时间与 glyph 轮廓处理同度、二度、稠密和弦、临时记号组、不同声部附点/休止、跨谱表符杠与符干、符杠倾斜及最短符干。为小节线、属性变化、短时值、连音组、宽和弦及跨谱表共享列分配足够空间；保留同一时点垂直对齐及可感知节奏，滚动裁切不改变全谱间距。
- **验证**：对 P1 曲目逐小节及定向密集夹具检查相邻墨迹、同声部和跨声部合法接触、升降号避让、符杠方向/层数/连接、音符顺序与节奏比例。合法共享符头、符干或连线接触单独判定，不能以零 bbox 交集作为唯一标准。既有 chord/horizontal spacing/viewport 回归测试不退化。

<a id="p2-t3"></a>
### P2-T3 完成跨声部和长记号的几何避让

- **位置**：`GrandStaffNotationLayoutService.notationMarks`、`GrandStaffNotationLayoutService.Prepared`、`GrandStaffNotationViewportLayoutService`、`GrandStaffNotationRenderer.drawMarks` / `drawTuplets` / `drawEndings`，及 P1 新增的区间符号。
- 将现有按 tick/staff/placement 的记号层级改为实际范围与形状驱动的布局；建立符头、符杠、休止符、加线、文字、力度、指法、装饰音、发夹、踏板、八度线、连音组、反复及跨段落标记之间的必要障碍关系。采用可解释且稳定的布局规则，先考虑专业记谱惯例、显式放置、最小间距和对齐，再选择最小位移；按真实高度扩张谱表间距及画布，拒绝通过重叠、隐藏或压扁符号“解决”。
- **验证**：跨小节长文本、重叠发夹与踏板线、连续多个方向记号、谱表间极端密度、上下交叉记号及视口边界；全谱实际路径/字形的非允许碰撞为零，规范允许的接触和例外须具名解释。固定输入重复布局、不同排序和裁切得到稳定结果；异常输入可诊断、不会无限迭代或卡死。
- **实谱复现入口**：肖邦《幻想即兴曲》第 137–138 小节同屏，[现行原生图](research/p1-text-font-cascade-20261216/chopin-measure-138-current.png)可见第 137 小节的 `ppp` 与和弦墨迹相叠。
  冻结 MusicXML 将力度挂在谱表 1，`placement=below`，无显式坐标。
  验证时须保留这条力度和原归属，按同一视口核对真实间距；波纹形状变更不能替代避碰。

<a id="p2-t4"></a>
### P2-T4 完善延音线、圆滑线及跨界曲线

- **位置**：`GrandStaffNotationLayoutService.pairedSpannerSegments` / `clippedSpannerSegments` / `makeTie` / `makeSlur`，`GrandStaffNotationRenderer.drawCurves` / `drawCurve` / `curveEndpoint`，接入 P2-T3 的布局障碍。
- 保留 tie/slur 的不同语义、编号、嵌套、方向、显式形状与原始端点。按专业雕版惯例计算端点、弧度、粗细变化及沿途避让；对多声部、跨谱表、多层连线、长短跨度、续接段和反复映射使用一致全谱几何，不在可见窗口重新猜曲线。采用能满足需求的最简单曲线与约束算法，先证实固定高度导致的失败再修。
- **验证**：对照原谱和成熟引擎，逐一核对端点、合法接触、曲线方向、嵌套次序、非允许穿越、延续段平滑及视口裁切；同时检查与符头/干/杠/记号/其他线的密集组合。不改变原音符时值、tie 播放行为或演奏 occurrence。

<a id="p2-t6"></a>
### P2-T6 共用几何实现连续滚动、换行及分页布局

- **位置**：PianoNotation 的 `GrandStaffNotationLayoutService`、`GrandStaffHorizontalSpacingService`、`GrandStaffNotationViewportLayoutService`、`GrandStaffNotationRenderer`、`GrandStaffNotationView` 和 `GrandStaffScorePaperRenderer.openingPages`。现有谱架已能从书写谱面生成开篇一至两页内存位图（`25eceda6`），但仅为有限开篇展示，不是完整分页引擎。运行证据及未验项见 [R1 原生谱纸回执](../r1-recital-performer/research/2026-12-11/native-score-paper/receipt.json)。
- 在已验收的共同几何和记谱规则上实现按小节和可读性决定系统换行、系统/页面布局、首尾及续接记号、谱号/调拍号、页边距与曲目信息。连续滚动、自动换行及分页使用同一书写事实、字形度量与避让；不同布局允许合理几何差异，不建立独立导出排版器。分页可供 P4 视觉导出，页面几何不负责写文件；原生交互保持现有音符身份和播放映射；不新增通用出版编辑器。
- 完整分页须输出全曲有序的页面几何、书写小节/音符身份与页面的定位关系，按需绘制任意页面或双页展开，而不是仅返回开头两张位图。书写反复不展开成重复印刷页；使用现有 source/occurrence 映射定位实际演奏位置。以同一正式分页实现替代 `openingPages` 的临时换行、试探宽度及开篇限制，随接入删除重复布局逻辑。页面几何不依赖播放状态，像素输出不要求持久化文件。供 [R1 P1-T6 谱架跟随翻页](../r1-recital-performer/plan-p1.md#p1-t6) 与 [P4-T7 谱面导出](plan-p4.md#p4-t7) 复用；实际翻页时机由欣赏会话负责。未来 MIDI 推断谱面使用相同书写事实和分页出口，不新增 MIDI 专用排版器。
- **验证**：同一完整曲谱及选定小节范围在宽窄窗口、横竖页面、不同可读字号、复杂声部、跨行/页发夹、圆滑线、踏板、反复与长休止情况下，无丢失、重复、重叠、错误续接或裁切；确保页码、标题、谱表、小节编号和活动 occurrence 对应。逐一核对单页、双页、三页以上及最后不足双页的曲目，所有书写小节覆盖、各页边界定位和反复返回原书写页均正确。用成熟制谱输出对照、真实画面和几何测试验收，测极长曲分页及按需渲染、取消/重算性能。

<a id="p2-t5"></a>
### P2-T5 验收实际原生五线谱的视觉与实时性能

- **位置**：`GrandStaffNotationView`、`GrandStaffNotationPresentationViewModel.prepareOffMain` / `makePresentation`、`GrandStaffNotationPreparation`、`GrandStaffNotationViewportLayoutService`、`RecitalScorePlaybackView`、`RecitalWindowView`、`GrandStaffNotationVisualTests.swift` 和 `PianoNotationTests`、`NotationIntegrationTests`。
- 全谱固定几何在非主 Actor 准备、按可见区域绘制；以 P2-T6 完成的连续滚动、自动换行及分页为本任务的实际输入；播放高亮、范围和固定表头继续消费同一演奏快照，不重新计算全部谱面。检查实际尺寸变化、极窄窗口、纵向范围、高低音区、固定谱号/调号/拍号、颜色对比、无障碍阅读和使用实际播放时钟。优化只基于 P1 基线和新测量，不凭代码复杂度推断性能。
- **验证**：用 P1 全部真实曲谱对相同尺度、范围与参考排版逐小节检查，包含完整分页原生位图的实际墨迹、跨页连续性及专业可读性；收集离屏实际渲染图、墨迹/碰撞数据及专业识谱意见；更新 golden 仅在新结果已独立审查后进行，不以匹配自身旧快照代替质量。在 macOS 测首谱时间、布局与绘制耗时分布、主线程阻塞、连续视口更新成本、峰值/稳态内存、长曲滚动和切曲资源释放；不将离屏计时冒充 App 帧率，基于同设备基线定义可解释的预算；不得有未说明的回归。保持取消/代次、视图退出和来源变化测试。

## 阶段验收

- P1 已列出的全部钢琴适用语义，在所有实际支持的显示条件下正确且清晰，排版完整性与视觉对照分别验收；复杂组合、特殊记号、超密集和弦、极端音区、极长乐段、节奏变化、弱起、反复及跨界曲线全部进入核销。
- 在 macOS 独立记谱与共享集成测试中覆盖主题、显示比例、视口尺寸、初始加载、滚动坐标、暂停/seek 对应的 overlay、切曲、取消及重建；有限组合尽量遍历，过大组合执行每个取值与边界再做系统交叉覆盖。真实系统无障碍和用户交互仅在确需时使用现有 macOS App；Vision Pro 的空间呈现、帧率和操作交 R1 验收。
- 先定向回归，再按[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)运行受影响 package 的完整 macOS 测试和离屏渲染，不启动 Simulator 或为了看谱启动 App。视觉基准、外部参考和专业审查缺一时分别说明限制，不能用性能/截图测试代替专业美观度。
- 独立 PianoNotation 的纯布局/几何及实际渲染测试不需导入 MusicXML 或 Practice；真实文件与播放映射在产品集成测试覆盖。以 `docs/architecture.md` 为长期记谱契约 owner，`docs/testing.md` 保留可复现验证入口；替代完成随任务删除旧几何、重复度量及无消费者分支。未通过或未实测的条件不得被写成专业品质通过。
