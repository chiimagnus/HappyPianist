# P4｜曲库直接导入 MIDI 与完整原生验收

交付用户可实际操作的 MIDI 导入、乐谱审查、播放、曲谱导出与现有流程接入；完成全部适用钢琴记谱规则和专业视觉验收，保留原有 MusicXML 用户数据及 R1 归档约束。

## 方案

当前 `SongLibraryViewModel.importMusicXML` → `SongLibraryImportTransactionService.stageImports` → `stageOne` / `validateImportSource` → 事务提交和索引；该 service 只允许 xml/musicxml/mxl，`validateImportSource` 调用 `validateMusicXMLImportCandidate`。
`SongLibraryEntry.musicXMLFileName`、事务 payload/journal、`SongFileStore` 与 `SongLibraryEntryResolver.resolve` 使用同一谱面身份；`ScorePreparationService.readScore` 从源 URL 调用 MusicXML SDK，`preparePerformanceSource` 消费类型化结果并准备演奏输入。
因此只增加 fileImporter 的类型会留下不一致的文件、曲谱版本和恢复语义。

采用 P3 已验证的来源模型和准备出口，扩展现有事务与曲库；文件编解码、记谱推断和视觉导出由 P0/P2/P3 对应模块提供，产品只组合实际能力与用户事务，不另建 MIDI 曲库、播放器或制谱 UI。原始 MIDI 保存在当前曲库的授权 sandbox 副本；必要的用户确认及记谱修订按来源身份与版本保存，可再现而不改写原文件。原生欣赏 `RecitalArchiveLoader` 继续校验源、演奏计划、音频与空间归档；任意曲谱导入不等于正式整曲演出。

## 并行依赖

按 2026-12-16 用户授权和[共用并行执行约定](plan-p1.md#parallel-execution)，不依赖未定产品契约的独立 SDK 可提前实施与验证。正式产品集成及 P4 验收仍须 P3 Gate Go。产品事务／原生交互和独立文件输出可分别分派，不为并行增加新产品入口。

- T1 首先落实曲库来源身份与事务契约；T2 的呈现和修订、T3 的归档一致性可独立准备测试及不冲突的实现，正式接入依赖 T1 实际契约；T3 同时核对 T2 的真实选择／修订版本。共享产品状态及导入入口仅由指定责任者写入。
- T5 的 MusicXML/MXL writer、T6 的 MIDI 编码与 T7 的 PDF/SVG/PNG 输出，按各自所需的格式、演奏、分页契约独立并行实现与验证。T5 指定责任者维护共同导出交互、来源／范围与错误边界；T6/T7 消费该接口串行接入同一用户入口，不复制 fileExporter 或曲库状态。格式／几何不可表示的结果各自记录，不在另一模块隐式补造。
- T4 在 T1/T2/T3/T5/T6/T7 实际接入后统一验收混合来源、全部输出及完整原生链路；独立代理按格式、事务、真实 UI、专业视觉及性能交叉验收，最后由未参与本阶段实施者给出 Gate。R1 动作研发继续独立，不因并行计划重新启动。

## 任务

<a id="p4-t1"></a>
### P4-T1 扩展曲库导入事务与来源身份

- **位置**：`HappyPianistAVP/Library/LibraryWindowView.swift`、`HappyPianistAVP/Library/SongLibraryView.swift`、`HappyPianistAVP/Library/SongLibraryViewModel.swift` 的 `didTapImportMusicXML` / `importMusicXML`；共享 Library 的 `SongLibraryImportTransactionService`、`SongLibraryImportTransactionModels.swift`、`SongLibraryModels.swift`、`SongLibraryIndexStore`、`SongFileStore`、`SongLibraryEntryResolver`、`SongLibraryBootstrapLoader`；`Info.plist` 仅在系统类型确有缺口时调整。
- 使用一个原生曲谱导入入口，支持系统 MIDI UTType 及经 P3 证实的扩展名/真实文件格式；不只按扩展名信任内容。现有同卷暂存、冲突确认、原子提交、恢复及取消机制同时适用于 MusicXML/MXL/MIDI。格式、原始 fingerprint、谱面/演奏版本和经确认的推断配置归同一曲目；P1-T4 接入的原谱音乐图示资源须沿同一授权副本与事务保留身份，缺失或损坏资源不得被当作完整谱面导入；若必须更改索引和 journal schema，采用明确的一次性可恢复迁移，不能丢失待恢复事务、原曲目 ID、旧曲谱版本或内置资源。
- **验证**：扩展现有 `SongLibraryImportQueueTests`、`SongLibraryImportTransactionTests`、`SongLibraryTransactionRecoveryIntegrationTests`、`SongLibraryIndexStoreTests`、`SongLibraryEntryResolverTests`。混合批量、同名不同格式/内容、重复文件、取消、权限拒绝、目录/符号链接/超限/损坏、并发选曲、替换/删除、孤儿、丢失文件、每个 journal 阶段中断和恢复、旧索引迁移全部核对最终磁盘与索引；失败不安装半成品、不覆盖用户数据。

<a id="p4-t2"></a>
### P4-T2 接通推断乐谱的审查、修订与现有播放

- **位置**：`SongLibraryView`、`SongLibraryViewModel`、架构重构后的 ScorePreparation、`RecitalScorePlaybackView`、`GrandStaffNotationView` 与共享欣赏音频播放入口。复用当前曲目选择和乐谱呈现；先查证实际入口和状态所有权，再决定最小的原生审查呈现。
- 对 MIDI 推断成功的曲目提供清晰谱面和已支持的播放路径，明确区分原文件、推断谱面和用户确认。只对真实不确定且影响结果的项提供必要修订（例如来源轨道/通道、拍号/弱起、量化粒度、调性及谱表/手别选择）；复用同一引擎即时重算。不得要求用户先在外部 DAW 转换，也不为简单文件强制逐项确认或引入通用编辑器。欣赏的声音与谱面使用 P3 的实际演奏计划，不在 UI 中另造播放时钟；不恢复已删的独立音频导入、DAW 或冗余控件。
- 只有完整的书写小节与可靠演奏事实成立时才接入相应欣赏能力；不确定的记谱与手别指法标为待确认，修订结果绑定新谱面版本。
- **验证**：文件选择器→导入→选曲→生成并显示乐谱→实际原 MIDI 演奏与高亮同步→可修订推断结果→退出/重开，核对实际输出与磁盘状态；测试取消、失败重试、切曲、重算代次、谱面修订版本、暂停/seek、权限及设备条件。通过独立 package 与共享集成测试核对事实和磁盘结果，在隔离目录测试真实导入事务、文件权限、失败恢复及用户状态；必要时用现有 macOS App 核对其已具备的选曲、看谱与播放入口。`MacRecitalView` 当前只消费欣赏 catalog，不具有 AVP 曲库导入/修订界面；不为验收扩建 Mac 产品功能。AVP 专属系统文件选择、修订、导航的实际操作由 R1 P1-T6 验收，不启动 Simulator，不宣称真实 AVP 用户操作已通过。

<a id="p4-t3"></a>
### P4-T3 保证原生欣赏归档与三维演出不失真

- **位置**：`Shared/Recital/RecitalArchive.swift` 的 `RecitalArchiveLoader`、`HappyPianistAVP/App/LiveAppGraph.swift` 的 `requestLibrarySong` / `loadLibrarySong`、共享 `RecitalSession.prepareSelection` / `loadSource`、`RecitalWindowView`、`RecitalAudioPlayer`、`RecitalSpatialRuntime`；`Tools/PerformanceExport/` 仅修改确需支持新源的现有离线准备/验证入口。
- 使新来源身份、书写版本、完整实际演奏计划和归档的匹配明确可验证；沿用现有音频、琴键、动作、乐谱同源与实际样本时钟，继续拒绝不匹配资源。若导入曲目尚无 R1 同版音频/动作归档，仍按现行静态预览及明确状态处理，不以 MIDI 导入替代 R1 演出准备；乐谱审查与已支持的实际播放不受完整动作研究阻塞。
- **验证**：使用现有 Satie 同版归档验证完全不退化；使用原创或获准的 MIDI fixture 生成相应候选并检查原始事件/计划/谱面及可用归档的身份一致，不能伪造人物动作。不同版本、缺失/损坏资源、同名替换、取消、迟到写回、切曲和 seek 时不得出现旧声谱/人物。复跑现有可在 macOS 执行的归档、共享会话及准备契约测试；若断言仅在 AVP Host 中且不依赖宿主，按职责迁入共享测试层，保留原断言。`RecitalSpaceOwnershipTests` 等 AVP 专属空间操作留原目标并交 R1 补验，不作为引擎门禁。
- 是否能在任意 MIDI 上完成真实人物连续运动仍由 [R1 Feature](../r1-recital-performer/idea.md) 验收，不在本阶段复制动作生成或放宽其质量门。

<a id="p4-t5"></a>
### P4-T5 完成 MusicXML/MXL 写入及曲谱交换导出

- **位置**：P0 独立 MusicXML package、MusicCore 的共同书写事实、P1 已完成的语义覆盖、P3 的书写谱面及来源映射；产品 `SongLibraryView` / `SongLibraryViewModel` 和实际原生 fileExporter。
- MusicXML/MXL writer 负责格式序列化、文件结构及合法性，只接收 MusicXML 自有的类型化文档与可用源事实；上层先将 MusicCore 中立书写事实映射为该文档，writer 的公开接口与实现不依赖 MusicCore、渲染、实际演奏设备或曲库事务。保留完整适用语义、同 Part 多 Staff、原谱谱表数量与恢复、来源/修订、必要属性及署名；适用 image 资源与文档保持同一来源和交换身份；不把 MIDI 推断结果冒称原始谱面，不虚构不可逆信息。原件分享按原始 bytes 输出，不以重新序列化冒称无损原件。
- 曲库层负责选择当前来源与谱面版本、用户导出范围及系统文件交互；使用系统文件导出与现有曲库边界，明确选区与反复书写范围，不修改原文件、曲库或播放状态。处理目标权限、取消、覆盖、失败及资源释放，不将私有谱面写入测试仓库或日志。
- **验证**：独立 MusicXML 调用者仅用 SDK 自有类型化模型生成 XML/MXL，实际重新解析并与独立软件对照；上层另验 MusicCore→MusicXML 映射，两层都保留原来源与不可表示信息；核对适用语义、身份映射、原件哈希、书写小节范围、容器、编码、署名及明确的不可表示项。覆盖普通/复杂曲谱、MIDI 推断谱、非法输入、Unicode、同名冲突、取消、失败、超长曲及反复导出。真实文件写入、重读、失败与取消由独立测试核验，AVP 专属 fileExporter 的实际交互交 R1；不依赖 MusicCore、PianoNotation、MIDIIO 或产品准备模块完成文件编码。

<a id="p4-t6"></a>
### P4-T6 完成标准 MIDI 演奏文件导出

[MIDIFile](../../../Packages/MIDIFile/README.md) 已实现独立 SMF 0/1/2 编码，接收有序的绝对整数 tick 和消息，支持 PPQN／SMPTE、速度变化及轨内同刻顺序。原件分享直接使用来源字节。现有回放适配器复用该编码器，逐个取整绝对时刻，避免小数间隔的误差累积。
独立解析、字节对照和无效元事件回归已覆盖 SDK 编码。四份正式归档和一份研究计划按各自的一秒预备时长生成回放，通道事件误差均不超过半个 tick。见[编码复验](research/p4-smf-writer-20261216/post-review/README.md)与[第二次独立审查](research/p4-smf-writer-20261216/independent-review-02/report.md)。
选曲时根据计划动态生成 MIDI 并渲染本次会话音频。已用一段短音验证采样输出，全曲采样时钟与音画同步仍须由 P4-T3 和 R1 核对。面向用户的演奏版本、选区、反复与文件导出事务仍待 P3 和 T5 接入，T6 尚未完成。

- **位置**：P0 的 MIDIFile package、P3 的原始事件与实际演奏映射、`Shared/Audio/RecitalMIDISequenceBuilder.swift` 的现有 schedule→MIDIFile 编码链及曲库导出消费者。
- MIDIFile 负责唯一 SMF 编码；产品从明确演奏版本提供目标时间基、实际 tempo、meter/key、轨道/通道、note-on/off、velocity、controller 和所需元数据，保留可追踪的来源与事件精度。不让 writer 推断记谱或决定播放策略；复用独立 MIDIFile 编码与曲库文件导出边界，保留原件分享。现有固定 60 BPM 的回放序列不是保留音乐节拍与轨道语义的交换文件，不得混用。无法表示或不可逆信息明确记录，不静默量化/变更原演奏。
- 复用 P4-T5 的用户文件导出与取消/错误边界；明确所选演奏范围、反复展开、起始状态及末尾释放，不改变当前播放、源文件或归档。不另建播放器或曲库。
- **验证**：独立解析实际 SMF 并逐事件比对真实音高、时间、轨道/通道、速度、力度、controller、元数据及事件顺序；必要时以另一音乐软件打开/播放验证。覆盖 PPQN/SMPTE 的已支持边界、tempo 变化、同 tick、重叠/重复音、踏板、不同格式来源、选区、非法/极端输入与原件分享，核对文件结果及失败恢复。

<a id="p4-t7"></a>
### P4-T7 完成 PDF、SVG 与 PNG 专业谱面导出

- **位置**：PianoNotation 的 P2-T6 分页/布局几何、字形度量与原生 renderer；实际曲库导出入口及 P4-T5 已接入的文件交互边界。
- 复用同一书写事实及记谱几何生成完整曲谱或所选小节的 PDF（矢量优先）、SVG（矢量）与 PNG（明确尺寸/分辨率）；输出适配只负责表示、编码及必要字体资源，不重复计算乐谱语义、排版规则或维护第二套渲染引擎。多页及范围输出契约必须明确，不隐式截断；无播放 overlay 也可独立生成标准谱面。Apple SDK 能力及是否需要最小适配实现以实测为准。
- 产品仅负责选择曲目/版本/范围、可用导出参数及系统文件交互；不把文件权限、曲库、演奏时钟或 App 状态移入 PianoNotation。仅提供标准谱面输出，不建设完整出版编辑器。
- **验证**：独立记谱调用者生成真实文件并分别打开或重新渲染，对照 P2 分页几何及专业基准，检查矢量/光栅内容、全部页、范围、字体、页边距、极端符号及无裁切。覆盖页面尺寸、不同分辨率、复杂曲目、超长曲/大图、反复导出、取消、失败与资源释放，核对实际文件和原生操作；不以截图或文件存在代替完整导出验收。

<a id="p4-t4"></a>
### P4-T4 完成钢琴记谱质量与全链路交付验收

- **位置**：P0-P3 与本阶段各项导出的全部实际消费者及现有测试入口、`docs/roadmap.md`、`docs/architecture.md`、`docs/configuration.md`、`docs/testing.md`、`AGENTS.md`。每个长期事实按实际 owner 更新，取消已失效的 MusicXML-only 限制须与正式入口的真实交付同步，不能先改规则冒充实现。
- 将 P0 独立性与行为等价、P1 的逐项核销、P2 几何/专业视觉对照、P3 原始演奏事件守恒及 P4-T5/T6/T7 的三类导出合并为最终验收证据；运行 [P1-T5 的自动化依赖边界检查](plan-p1.md#p1-t5)，按[现行模块职责](../../../docs/architecture.md#target-package-boundaries)和[独立能力验收](../../../docs/testing.md#independent-capability-acceptance)复核依赖与功能保全，不只复用旧 P0 的允许边界。五首本地曲目及新增公开许可曲目逐小节复核；加入实际用户 AI/DAW MIDI（获授权时）及配对参考谱，覆盖全曲、复杂段落与极端输入。若专业对照暴露新缺陷，返回对应层根因修复并复验，不以新增 fallback 规避。
- **完成判据**：明确列出适用钢琴记谱规则的实现、真实视觉和验证覆盖；源语义、几何及实际演奏证据互相一致；外部专业视觉基准与专业识谱复核无未解释的严重缺陷。报告前后同环境性能与资源结果、全部失败/未覆盖项、复验和实际退出状态；未获得专业意见或必要外部对照时标记对应引擎验收未完成，不能宣布专业级品质达标；visionOS 真机及空间集成证据单列交 R1，不假称已通过且不阻塞独立引擎交付。替代完成随所属任务删除旧双轨、冗余路径及临时产物，保留用户数据和可复现证据。

## 阶段验收

- 复用 P1-P3 的全部适用条件，增加混合来源曲库、持久化/迁移、确认/修订、权限与系统文件选择、真实播放和用户导航的状态组合。必须测试所有已识别的适用单项、边界及最大可行组合，不仅是 happy path。
- 按[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)先执行定向回归，再运行所有受影响独立 package、HappyPianistCore 的完整 macOS SwiftPM 测试；生成实际文件、重新解析/打开及离屏渲染验收。仅共享测试无法覆盖且现有 macOS App 已提供的看谱、导航、实际播放等使用该 App，且隔离测试数据；AVP 独有系统文件选择、修订、导出与导航的实际 GUI 验收归 R1 P1-T6，不为测试新增 Mac 曲库或重复产品入口；不启动 Vision Pro Simulator 或真机，不争用 R1 研究资源。AVP 专属集成及实际空间演出归 R1，保持其质量门不变。
- 一切验收以最终画面、真实事件/时钟、用户可观察操作和实际磁盘结果为准；命令退出状态、版本与证据对应。独立审计须核销每项无法执行的适用条件、原因、影响、替代证据、补验方式及是否阻塞交付；不提前生成 audit、不自称 Go。
