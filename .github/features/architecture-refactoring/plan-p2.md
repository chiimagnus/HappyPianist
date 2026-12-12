# P2 · 分离音乐基础、演奏事实与专业演奏引擎

阶段结果：静态记谱、曲谱读写、实际演奏事实、指法及物理求解能够分别使用；欣赏和离线生成直接消费专业能力，不再依赖旧 Practice 模块。

## 方案与依据

按 [长期目标](../../../docs/architecture.md#target-package-boundaries) 实现四个独立音乐基础包。保留 MusicXML 的原始格式模型、MusicCore 的格式中立事实、PianoNotation 的几何与绘制，不复制全套语义模型。
新增独立 `Packages/PianoPerformance`，在同一 SwiftPM 包内先采用两个单向 target：`ScorePerformance` 持有唯一计划、已选规划事实、机械时序及格式无关的演奏事件调度；`PianoPerformance` 消费这些值及实际几何，持有离散与连续规划、运动学和接触约束。`CPianoContactQP` 随唯一求解消费者迁入该包，不被纯事实 target 或产品直接导入。两 target 可独立被消费者导入；不为概念层级额外创建多个 SPM。
在 HappyPianistCore 内设置 `ScorePreparation` target，调用独立格式包读取类型化事实，进行模型映射、钢琴选谱、书写投影及必要的中立演奏准备。Library 直接使用最小格式校验入口，只在真实业务需要时消费 ScorePreparation；Shared/Recital 与 PerformanceExport 在实际装配点直接消费准备结果、演奏事实与独立引擎，不能通过 Practice 取共用能力。ScorePreparation 的静态/共同准备不得依赖 PianoPerformance 或 CPianoContactQP；需要求解的消费者按需组合，不能通过运行时不调用来掩盖传递链接。实际文件名与必要访问级别按 P1 的调用者核查，不公开内部实现、不保留转发模块或 @_exported。

<a id="p2-t1"></a>
### P2-T1 · 彻底解除 MusicXML 与 MusicCore 的格式耦合

P1 冻结版本的 `Packages/MusicXML/Package.swift` 的正式与测试 target 依赖 MusicCore；`MusicXMLModels.swift`、`MusicXMLParserDelegate*`、`MusicXMLWritten*`、`MusicXMLStructureExpander` 等公共模型、解析器及结构操作直接使用共同类型。以实际源码、格式规范、既有独立能力和真实消费者重新确定切割边界；历史审计仅作追溯资料，本任务是唯一实施 owner。

按[长期职责契约](../../../docs/architecture.md#target-package-boundaries)先区分格式解析、格式语义、中立规则与产品策略；解除依赖不能以职责迁出为代价。对 P1 冻结的公共 API、已支持语义及测试断言逐项确认新的所有者，再实施切割：

- MusicXML：XML/MXL 容器、源树与身份、类型化文档及分谱/小节/音符/休止/属性/方向/记号模型；按 MusicXML 规范解释元素与属性、缺省值、声明作用域、editorial、书写节奏、反复/导航声明及必要格式结构处理和验证。保留既有可访问的原始值、精度、未知 token 与必要文档顺序，不借本轮重构扩展全规范或构建完整通用 DOM。外部使用者无需自己遍历 XML 元素或重建这些已有格式语义。原始树、索引和事件流可以保真或作为内部实现，但不能替代类型化接口。仅依赖 MusicXML 格式规范即可确定的事实、规则和错误均归此包；合法非钢琴文档不受 HappyPianist 产品限制。
- MusicCore：`ScoreWrittenPitch`、`ScoreWrittenRhythm`、`ScoreTimebase`、通用记号、音乐身份及与文件格式无关的音乐规则。将真正共享的配对、时间换算等规则按语义归属复用，不把 XML 标签分派、格式 token 解析或专有错误移入此包。
- ScorePreparation（P2-T4 前可沿用既有适配位置）：消费已解析的类型化 MusicXML 模型，映射到中立书写/演奏事实并应用产品选谱和演奏策略；不得通过逐标签事件、字符串属性解析或原样迁入 ParserDelegate 重新实现格式解析。区分规范本身的重复/跳转与具体演奏选择，原谱声明、实际 occurrence 和应用策略不得混为一份事实。

逐项审查 `MusicXMLModels`、`MusicXMLParserDelegate*`、`MusicXMLWritten*`、editorial、属性遍历、谱表时间线、结构展开和相关测试：按字段、函数与规则划界，优先直接改造现有解析器及必要类型，不另建完整 DOM、事件回放器、第二语义解析器或全量镜像模型。确有保真需要的原始信息留在格式模型；中立模型只映射消费者所需的音乐事实。`MusicCore/ScoreWrittenOrnament.swift`、`ScoreArticulationAppearance`、`ScoreFermataAppearance`、`ScoreNoteLinePairing`、`ScoreEndingPairing` 等也须逐项分辨格式 token 解释和中立语义；格式专属判断在格式边界完成，共用记谱规则、SMuFL 与来源证据不机械迁移或删减。

- 消除两次读取/解析：`PracticePreparationService.prepare` 先直接 `Data(contentsOf:)` 再经 `MusicXMLParser.parse(fileURL:)` 读取 MXL；普通 XML 的 Data 入口又绕开文件 URL 的大小校验。统一经 MusicXML 的合法输入读取、容器解包与类型化解析入口，以同一次受限读取的原始文件字节计算 revision/SHA（MXL 是原容器字节，不是解包后 XML），所有后续语义消费同一输入身份；不为 SHA 另读源文件。独立 Data 入口也须满足适用的实际输入限制。
- `Tools/PerformanceExport/SourceCandidate.validateSourceTimingSupport` 中的 `UnsupportedTieGuard`/XMLParser 是另一条格式解析路径；把 tie/tied 的 time-only 等必要源属性保留在 MusicXML 类型化事实，导出机械资格仍由实际演奏策略判断，并删除工具内二次 XML 解析。保留现有不支持时的准确失败，不能为消除重复而默默接受错误输入。`PracticePreparationService.validateWrittenRhythm` 与 `MusicXMLParserDelegate+Notes` 的重复条件按事实所有者收敛：格式合法性在解析端判定一次，产品无法解释的独立语义约束留实际消费者。导入前检查和真正读取/解包时的检查不是同一信任边界，保留文件、压缩、路径和用户数据保护，不重复校验已验证且未改变的同一值。
- 旧 `HappyPianistAVPTests/Support/KnownDeviationManifestTests.swift` 与 `PianoPerformanceKnownDeviations.json` 仅维护历史 planned/路径存在性，54 条记录中有 40 次失效路径引用（30 个不同路径）。本任务立即移除这一失效专用清单和测试入口，保留原始历史以及所有仍适用的真实行为测试；不重新搭建覆盖状态表，不删除 `PianoPerformanceFixtureManifest` 等仍有实际消费者的夹具。

在本任务内完成消费者、独立测试、旧 API、失效 import 和 manifest 边的替换与删除，不保留兼容转发。
P1 已实现的源属性、演奏行为、书写墨迹与身份保留，不能以完成全 MusicXML 规范或新增记谱语义作为本任务前提；不要覆盖尚未实现的第 83 批。若本任务首先改变真实曲库文件校验或导入事务所依赖的契约，须在改变前补齐 [P1 用户导入/删除基线](plan-p1.md#p1-t1)，而非机械等待 T4。原已冻结输入和测试期望不因新的 API 形状重新定义；保真修正有独立证据并保持实际产品语义。

验收：以 P1 冻结版本的 MusicXML 独立功能为下限，而不是以重构后的 API 重新定义能力。MusicXML 在隔离目录不携带 HappyPianistCore、宿主或其他音乐包独立构建/测试，最小外部 Swift 消费者仅 `import MusicXML` 即可读 XML/MXL 并访问既有类型化音符、休止、谱表、音高/节奏、调号/拍号/谱号、方向、连音组、装饰音、editorial、反复等格式事实及验证结果，无需解析标签、原始属性或借助产品代码。不存在公开 MusicCore 类型。逐项对照旧独立测试及已支持语义断言：格式能力测试留在 MusicXML，只有中立规则及真正映射/产品策略测试迁到所属包；同一原测试覆盖多个职责则拆分断言，不得迁走全部测试、删掉断言或用读取原始 token 替代。逐项复验原始精度、Unicode、异常/损坏/大压缩输入、partwise/timewise、合法非钢琴结构、反复、谱表与全部已支持规则；格式错误与产品不适用错误分别验收。五曲冻结语义/物理事件/记谱与现有视觉证据不退化。MusicCore、MIDIFile、MIDIIO、PianoNotation 独立性保持。用现行依赖脚本删除 MusicXML → MusicCore 例外并增加真正会失败的负例；同时审查源码和外部消费者的功能边界，单纯依赖门禁通过不得核销职责迁移。

<a id="p2-t2"></a>
### P2-T2 · 建立唯一中立演奏计划与调度

`ScorePerformancePlan.swift` 的 order 当前是 MusicXMLOrderSelection，`ScorePhysicalKeyPlan.swift` 依赖解释 profile ID 与规划记录，`PianoPerformancePlanPreparation.swift` 把 Gate、FingeringPlanner 嵌套参数与结果直接存入 plan；`AutoplayPerformanceTimeline` 混合音频事件与 advanceStep/advanceGuide，`PianoKeyContactTimeline` 接收 PracticeStep/Guide。仅移动这些文件会造成反向依赖。

将格式中立的 `ScorePerformancePlan`、物理 stroke/owner、音乐解释结果、机械事件/gate、规划配置/结果中需要随归档保存的值与时间换算、事件排序/区间状态及序列构造归 ScorePerformance；已有通用事实继续归 MusicCore。拆出实际可持久化参数和值的唯一类型所有者，让引擎消费它们而不是让计划依赖求解器嵌套类型。格式特有 order/profile 的语义在现有上层适配入口映射到中立值（T4 再迁入 ScorePreparation）；ScorePerformance 的计划、输入和结果类型只表达中立事实及已确定的调度决策，不能因保存规划结果而拥有求解算法、格式专有解释、产品策略或活跃播放时钟；归档确需的来源与 profile 身份用中立标识表达，不丢失可追溯性；已选结果必须有明确单位、身份及失败语义，不以空值或假结果消除求解依赖。保持现行编码字段、ID、SHA、数值与失败口径，不复制同义模型或另起时基。
把 `MusicXMLTempoMap` 的通用演奏时间算法、`AutoplayTimelineTimeSchedule`、`PerformanceRangeStateResolver`、`PerformanceTransportReducer`、`PerformanceRange`、`PracticeSequencerSequenceBuilder` 的实际共用部分收敛为唯一事实调度；MIDI 文件编码留实际输出适配入口，消费 ScorePerformance 和 MIDIFile，不让中立事实依赖具体文件格式。`PianoKeyContactTimeline` 中可独立表达的已调度接触事实与练习 guide/step 映射分开；保留演奏、谱面或求解确有需要的时间范围及手别，高亮为呈现投影，删除仅服务旧业务的 steps/guides。按现有调用链把通用调度与当前实际消费者的错误反馈/必要测量分开，不恢复已退役的诊断模块。保留既有排序、重复同音 rearm、踏板恢复、pause/fermata、tempo ramp、range start、取消以及 source ID。这里的调度是计划时间到确定事件的纯转换，不持有播放器、系统时钟或当前播放进度；P3/P4 负责实际运行时钟与设备生命周期。若本任务首次实际修改定位入口或时钟绑定，先满足 [P1 对真实非零 seek 的迁移前门禁](plan-p1.md#p1-t1)。不要将不同用户会话的独立实际时钟强行合并。

`AutoplayPerformanceTimeline.EventKind.advanceStep/advanceGuide`、`PianoKeyContactTimeline` 的 guideID/stepIndex 以及 `LoadedRecital.notationTick` 对 `schedule.scheduledCursorEvents` 的 `.guide` 筛选是实际耦合点。由同一已调度时间线直接导出实际演奏游标和 score tick，谱面呈现消费该游标，保留 pause/tempo/range 边界及高亮，不构造假 step/guide、不另建时钟或重算演奏。删除练习专用 step 索引、推进状态及只为退役行为存在的计数；真正可独立使用的手别、范围、复奏与通用重触键规则保留。规范物理演奏计划不经旧 transport 逻辑二次改写，泛用音乐事件的既有必要规则仍需测试。`Tools/PerformanceExport` 的规划来源校验/文件路径在本任务发生迁移时同步更新，不等待 T3/T4。

验收：现有 MusicXML → 准备 → plan → MIDI/音频事件、谱面高亮、物理键门及离线归档字节或规范化逐字段等价（不可避免的可重建差异明确解释并重建同版资产，不改 SHA 冒充旧结果）；全部适用手别、范围、速度、循环、复奏、延音、跨声部、异常时基与播放边界。中立调度可直接从真实计划生成音乐与机械事件而无需 Practice step/guide；Shared/Recital 与 PerformanceExport 的完整准备入口在 T4 同步收敛。无硬件的最小 ScorePerformance 消费者独立使用，不链接接触 QP、RealityKit 或宿主。

<a id="p2-t3"></a>
### P2-T3 · 将指法、人体运动与接触求解收敛为专业引擎

迁移 `PianoFingeringPlanner`、`PianoJointFingeringPlanner`、`PianoFingeringKeyboardLayout`（及真实几何适配）、`PianoMechanicalContactTimeline` 的机械规划、`PianoPerformancePlanPreparation` 的规划行为、`PianoHandKinematics`、`PianoHandContactSolver`、`PianoCMCCorrectiveField`、`PianoContactGeometry`、`PianoSurfaceContactReview`、`PianoSkinSurfaceReview`、`PianoHandSurfaceConstraints`、`PianoWristTrajectory` 及 `PianoContactQP`/C target。用已经确定的 ScorePerformance 值输入输出解开 guide/step 与格式依赖，显式传真实键面、手型参数、已选时序和必要取消预算；引擎拥有通用几何、运动学、机械约束及规划规则，实际模型/骨骼/键面提取与 SDK 对象绑定留原生适配层，不能以移除 RealityKit import 为由把规划算法移入产品或研究工具。不以角色名或曲名选择算法。
移动相关独立测试、C 依赖、头文件和许可、实际工具与研究调用方；逐项检查 `PracticeTests` 和 Native Host 的 @testable 接入，独立引擎不依赖库、UI、ARKit/RealityKit、模型服务或 Practice；Accelerate/simd 等数值能力保留。既有逻辑和容差不变，不在本任务修 T22 的碰撞缺陷或追求新轨迹。将原位无用实现及桥接在实际替代后删除。

当前五份现行曲目归档的 `performanceSchemaVersion` 都为 2、profile 为 `r1-piano-physical-ownership-v6`，`RecitalArchive` 只接受完整物理演奏合同；不再维护旧归档生成路径。`Tools/PerformanceExport/HandAllocationProbe.swift` 的 widePolicy (`wide-chord-highest-note/v1`)、`initializeReleases`、`preparePhysicalReleases`、旧可选 schema/机械 gate 重写以及 `FingeringProbe` 的 `--initialize-release` 是第二套可改写演奏事实的遗留入口，且当前默认 widePolicy 与规范物理计划不兼容。核对实际调用脚本和暂停候选的真实接续需要后，在 T3 删除无当前需求的旧生成、CLI 选项、默认策略、专用测试和文档；保留历史归档作证据与必要拒绝用例，确有研究用途的指法比较仅做只读诊断，不能修改或替代正式计划。不把独立通用音乐解释能力误作向后兼容。机械 gate 与 release 由唯一引擎输出，`SourceCandidate.initializeMechanicalGates` 不再成为独立改写路径。T2/T3 每次移动都同步 `HandAllocationProbe`/`FingeringProbe` 中硬编码的旧 Practice 源文件路径及来源验证，保持原候选身份可追溯，不修改历史 SHA 冒充新结果。C 的 `Compiled/*.c` 为现有 Vendor 源的编译包装而非第二份算法，按真实编译/许可关系迁移，不重复实现或无故拆包。

验收：独立引擎构建及全部规划/接触/运动学/连续路径测试通过原基线；冻结相同真实谱、键盘、候选/约束、成功和失败状态及数值（对有浮点容差的测试沿用原阈值），相同 QP 条件、取消/预算/不可达不伪造成功。欣赏归档、原生研究调用和 PerformanceExport 实际消费新入口；纯引擎最小外部消费者不启动 App、不加载角色资产。更新同一依赖门禁并以反例验证旧依赖不能重新进入。

<a id="p2-t4"></a>
### P2-T4 · 收敛曲谱准备并退役旧 Practice 模块

真实路径是 `PracticePreparationService.prepare` 读源、解析、钢琴逻辑乐器选择/结构展开、路由、速度/力度/踏板/装饰解释、`ScorePerformancePlanBuilder` 与书写/guide/step 投影。欣赏 `RecitalArchiveLoader` 的 `LoadedRecital.prepared: PreparedPractice`、`prepareExportSource` 与 Library 均消费不同子集。
以该入口拆出唯一 ScorePreparation 业务适配。逐项审查 `ImportedMusicXMLFile`、`MusicXMLLogicalInstrument`、分类/选谱、HandRouter、MusicXML*解释器、`ScoreTimingScheduleBuilder`、`ScorePerformancePlanBuilder`、`ScoreNotationProjection`、`Written*Projection`：格式解析按 T1 留 MusicXML、通用音乐规则留 MusicCore、中立调度归 ScorePerformance、手别/指法/接触算法归 PianoPerformance、产品选择及模型映射归 ScorePreparation；不能将整个旧 Practice 或 MusicXML* 文件群搬进新 target。Imported 文件身份、路径及事务归实际文件/曲库所有者，不以旧准备错误耦合业务。`SongLibraryEntryResolver` 对 Practice 的实际依赖主要是 `PracticePreparationError` 和 `PracticePreparationErrorDetails.safeErrorSummary`；直接归位文件解析/读取错误和现有 `SongFileStoreError`，无需引入全局错误层。`RecitalArchiveLoader` 与 `prepareExportSource` 为准备参数伪造的 `ImportedMusicXMLFile.importedAt` 等曲库元数据不属于音乐准备身份，以真实源 revision、分谱与准备参数完成复用，保留 Library 的实际文件事务。`LiveAppGraph`/`MacApp` 中只供旧业务使用的 stepBuilder 及默认练习配置同步删除；已有归档测试所需的注入入口按实际使用保留，不新增工厂、注册中心或通用 DI。
分别提供真实消费者所需的文件校验、静态书写准备、中立演奏准备及由实际消费者组合的完整演奏规划。曲库文件校验不要求谱面投影成功，产品支持范围内的合法静态乐谱不因无可演奏步骤或物理规划失败而被拒绝；保留现行曲库导入策略、格式验证和事务语义，不因格式 SDK 支持合法非钢琴文档而扩大产品导入范围；不提前构造 guide/step。`ScoreNotationProjection` 当前适配入口要求演奏 plan，而 `PreparedPracticeWrittenNotation` 先消费 plan 再重建一次书写投影；复用 MusicCore 已有的无 performedOccurrences 书写初始化语义，先建立唯一书写事实，再按需关联真实演奏 occurrence，保留全部源诊断和纸面谱。无需假 plan、二次书写投影或新静态看谱 UI。现有无归档曲目的静态舞台预览仍保持原行为。`MusicXMLRealisticPlaybackDefaults` 的旧练习默认与仅对固定产品路径恒定的开关随调用方收敛，不删除独立使用者真正需要的解释选项。以职责清晰的实际入口替代 `PracticePreparationService` 和 `PreparedPractice`，保留 R1 需要的演奏事实、小节、来源身份与必要领域错误，同时保持独立包的非 R1 既有能力。
删除 Practice 前，先将其中仅依赖 Foundation 的 `RecitalStageConfiguration` 及现有配置校验测试迁至 HappyPianistCore 的独立 `RecitalAssets` target；同步迁移 Shared、`Tools/PerformanceExport/StageSelection.swift`、Host 配置测试等实际消费者的 import、manifest 和 Xcode product 依赖。该 target 只承载现有不可变资产合同与校验，保持编码字段、文件身份、路径边界和 Debug/Release 研究资产规则，不引入渲染、准备或求解依赖。P3-T1 在此基础上接续原生钢琴、人物和舞台装配，不再承担阻塞旧模块退役的配置抽离。
T2/T3 已替换的旧 step/guide、旧算法、CLI 和仅供它们存在的测试必须在各自任务内删除；T4 只清除剩余 `PracticePreparationService`/`PreparedPractice`、练习专用类型与整个旧 Practice target、过时测试 target 和项目链接，不留下空 target、兼容转发或 @_exported。
P2-T2/T3 已先分离共同事实与求解能力；本任务迁移格式适配和准备入口，使产品组合依赖方向成立。每个交付单元均可编译，不用临时循环或长期 re-export。Library 的导入事务只调用文件格式及产品导入所需的检查，不因复用错误、路径解析或聚合准备结果而链接专业求解器；静态记谱/共同准备 target 亦无 PianoPerformance/CPianoContactQP 传递依赖。若现有单个 target 无法满足该边界，优先把规划装配移到已有欣赏/离线入口，而非新增任意层。Shared/Recital 和离线工具显式组合已准备的中立事实与所需专业求解，不重复解析或另建计划，不以空或假练习会话绕开要求。

验收：真实曲库导入/静态看谱/欣赏匹配与离线工具按各自输入接入；相同书写、演奏及来源事实与冻结 baseline 等价，保留原有失败语义、取消、事务及必要领域错误与测量。独立静态记谱不初始化播放器、设备或数值求解；实际 manifest/target 传递闭包及最小 Library/静态看谱消费者的构建与链接确认不含 PianoPerformance、CPianoContactQP 或无关运行时，不以条件调用或懒加载冒充编译隔离。真实准备不生成第二套演奏事实。RecitalAssets 仅依赖 Foundation，独立构建及迁入的配置测试通过；Shared、离线导出与 Host 的现有配置消费者直接接入，原资产编码和校验结果不变。删除 Practice 后双端与实际工具仍可编译，manifest、源码 import 和测试成员中无空壳或转发依赖。

## 阶段验收

逐任务更新 `Tools/Build/check-spm-dependencies.py` 实际 target 传递闭包规则（不仅 package allowlist），在对应边界落地时验证 MusicXML 独立、ScorePerformance 不依赖 PianoPerformance、Library/ScorePreparation 不传递链接求解器，且生产不导入测试资源；沿用既有检查与最小反例，不另写通用检查框架。逐任务运行受影响独立包及现有 `NotationIntegrationTests`、`PracticeTests`、`LibraryTests`、真实 Host、归档与离线生成测试；核对旧 Practice 模块与无消费者接口彻底退出；全量运行所有现有包（含新两 target）及 dependency check。保留 P1 冻结事实、已存在的缺陷和实际验证条件。五曲书写/演奏/机械时序、源身份、音频序列、规划、动作采样等价；新增包没有隐式导出、双份事实、循环、仅测试能使用的生产接口或未迁移消费者。按 P1 基线与通用验收指南核销适用条件与缺口，阶段审计 Go 后进入 P3。
