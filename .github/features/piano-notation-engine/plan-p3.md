# P3｜从 MIDI 演奏事件生成可审查的钢琴乐谱

基于 P0 独立 MusicCore、MusicXML、MIDIFile 与 PianoNotation 的职责边界，交付可离线使用的 MIDI 文件解析、音乐记谱推断和统一演奏准备能力。正式曲库的目录直读和用户流程由 [P4](plan-p4.md) 接入；P3 不改变现有用户数据。

## 方案

当前 `ScorePreparationService.readScore` 调用独立 MusicXML SDK 解析 XML/MXL；`preparePerformanceSource` 保留源身份并组合类型化选择、筛选与结构结果。`ScorePreparationInput.preparePerformance` 生成中立演奏计划，`ScorePerformancePreparation.project` 形成书写/演奏投影及 measure spans，专业手别与物理规划归 PianoPerformance。独立 MIDIIO 不参与欣赏或文件导入；`Shared/Audio/RecitalMIDISequenceBuilder.swift` 消费 ScorePerformance 的事件并调用 MIDIFile 编码 SMF，该编码出口仍不承担原始文件解析或记谱推断。独立 [MIDIFile](../../../Packages/MIDIFile/README.md) 已实现原始文件读取，尚未接入产品。

MIDI 是演奏事件，不能唯一反推出原始谱面。正确模型是：

- 原始事实：文件 bytes、事件身份及顺序、track/channel、音高、note-on/off、力度、tempo、meter/key 等实际 meta events、控制器。保留事件时基与精度。
- 推断书写事实：小节、音符时值、音高拼写、休止、声部、谱表、必要连线与连音组；注明来源、算法版本、配置及可疑处，可独立修订。
- 唯一运行事实：由原始演奏及书写映射构造现有 `ScorePerformancePlan`，同一音符可对应多个书写片段。Notation 消费书写与发生映射；声音、琴键、手部消费实际演奏时序，不能用推断后 MusicXML 的默认演奏解释替换原 MIDI。

沿用 P0 已收敛的共同音乐事实与演奏计划边界，优先做薄 MIDI 文件 adapter 与共有准备出口；不在实时设备模块内重新建立文件记谱路径；不预建第二套领域框架，不要求通过生成临时 MusicXML 文件才可播放。MusicXML 源声明、作用域、源关联与反复结构继续由独立 SDK 提供，产品演奏策略保持既有结果；中立模型从类型化结果构造，不把 MIDI 原始演奏经过 MusicXML 重解释。依据 [MIDI Association 规范入口](https://midi.org/specifications) 中实际适用的 Standard MIDI Files 规范及 [MusicXML 4.0](https://www.w3.org/2021/06/musicxml40/) 建立输入边界；格式支持与 Apple SDK 可用性以实际测试为准。

## 并行依赖

2026-12-16 用户授权各阶段独立工作并行，按[共用并行执行约定](plan-p1.md#parallel-execution)提前实施不依赖排版的 T1 路线核实、T2 独立 MIDIFile SDK 及 T6 钢琴音轨选择和共同时间线。正式组合接入及 P3 阶段验收仍以前置契约稳定、P2 独立审计 Go 为条件。T1 的文件解析候选实测、记谱推断参考研究、配对曲谱及极端夹具可分别派发，统一决定公共输入输出与损失边界后接入正式代码。

- [T1 读取路线与 T2 独立验证](research/p3-smf-reader/verification.md) 记录 Apple API 的顺序与精度损失、独立参考逐事件差分及容量和取消实测。
- [T1 路线核销](research/p3-t1-route-review-20261216/verification.md)补齐五份固定设置的 Verovio 配对导出、人工录制、AI 和 [DAW 实际导出](research/p3-t1-route-review-20261216/daw/verification.md)。
  结果支持独立 Swift 原始读取与可修订书写分离，不替代正式演奏、真实手别或其他 DAW 的验收。
- T2 负责 MIDIFile reader 及独立格式测试；T6 的轨道归并研究与测试可同时准备，实际集成依赖 T2 已验证的事件、时基及身份契约。T2 不承担钢琴归并，T6 不修改 reader 的原始事件。
- [T1 配对与 T6 时间线验证](research/p3-track-timeline/verification.md) 记录原始时间、配对谱面和参考算法之间的实际差异。
  独立 [MusicTranscription](../../../Packages/MusicTranscription/README.md) 已接入钢琴选择、共同时间线及可修订的节奏、声部和谱表读取。
  正式投影与产品接入仍待完成。
  [首次复核](research/p3-track-timeline/independent-review.md)的四组反例已通过[第二次复核](research/p3-track-timeline/review-02.md)。
  第二次发现的通道声明覆盖、同刻重按与松键、跨轨 bank 写入三组问题已通过[实现方复验](research/p3-track-timeline/revision-02/verification.md)和[第三次独立复核](research/p3-track-timeline/review-03.md)。结论仅适用于 T6 的独立包，不涵盖 T1 配对差异、产品导入或 P3 阶段验收。
- [T1 配对残差与 T3 独立节奏实测](research/p3-rhythm-20261216/verification.md) 记录相同来源与 music21 对照、歧义、错误分布、取消及容量边界。原始 MIDI 事实与推断书写坐标分离，不能用物理松键替代名义时值。
- [T1 实际 AI 演奏实测](research/p3-ai-transformer-20261216/verification.md)核对五份 Magenta 官方生成 MIDI。
  两个构建配置与 Mido 对照的 9,035 条通道与速度／拍号记录一致。
  确认钢琴流后可生成可审查的读法，松键和时值仍有未决项；样本没有作者参考谱，不替代实际 DAW 导出对照。
- T6 稳定共同时间线后，T3 节奏／小节推断与 T4 的声部、谱表、等音研究及独立夹具并行；T4 正式接入须消费 T3 的真实书写节奏输出，两者不分别建立候选事实模型。共同模型与 module manifest 由指定集成者维护。
- T5 在 T2/T6/T3/T4 的实际接口和结果满足判据后集成唯一演奏与记谱出口；独立测试代理并行核对原始事件守恒、真实曲目、MusicXML 回归及精度，不提前接入 P4 产品曲库。全阶段实际验收和独立 Gate 不因局部任务提前完成而跳过。

## 任务

<a id="p3-t1"></a>
### P3-T1 选择准确、可维护的 MIDI 解析与推断路线

- **位置**：`Packages/MIDIFile/Sources/MIDIFile/`、`Packages/HappyPianistCore/Sources/ScorePreparation/ScorePreparationService.swift`、`ScorePerformancePlan.swift`、`ScoreNotationProjection.swift`、`Packages/MusicXML/Sources/MusicXML/` 和实际 `Package.swift` 依赖图。
- 核对 Apple Docs 与 visionOS 27.2 SDK，使用可控 SMF 样本验证 AudioToolbox MusicSequence、AVFoundation 等候选 API 是否完整保留原始时基、事件顺序、meta、tempo/meter/key、track/channel、重复音及控制器；不能因能播文件就认定能用于无损解析。与成熟 SMF 解析器及 MIDI-to-score 算法对照，核对许可、编译、错误边界、时间精度、离线性能和原生集成成本。
- 明确记谱推断消费 MIDIFile 原始事件与 MusicCore 共同事实，输出可审查的书写谱面；不依赖 PianoNotation 的绘制、不在 reader 内置钢琴推断。将记谱推断作为单一职责模块 MusicTranscription，独立测试与调用；依赖限于必要的 MIDIFile 原始事件和 MusicCore 共同音乐事实，不调用产品会话、物理手部规划、MusicXML writer 或渲染器。按真实实现与独立复用价值决定独立 package 或明确 target，P0 不拆空包。
- 冻结已知 MusicXML→MIDI 的配对集（明确导出工具和设置，不以现有固定 60 BPM 播放序列导出作为全部标准样本）、人工钢琴录制、AI/DAW MIDI、公开许可样本与原创边界夹具。对比从 MIDI 推断的记谱与配对原谱，记录等价写法与不可逆信息，不将原谱无法辨识的属性列为算法失败。
- **完成判据**：以相同样本实测确认解析/推断路径及损失边界，给出可复现证据与后续 P3-T2、T6、T3～T5 的必要修改；若原生能力无法保留关键事实，采用可验证的成熟原生可移植实现或最小必要解析，不能默认引入大依赖。实验只回答路线决定所需问题，后续正式集成在对应任务完成。

<a id="p3-t2"></a>
### P3-T2 完整读取标准 MIDI 文件及时间基

- **位置**：P0 独立 MIDIFile package（新增必要 SMF 读取能力，不放进实时设备 I/O），MusicCore / ScorePerformance 的既有时间、tempo/controller 领域模型；`MIDIFileTests`、`ScorePerformanceTests`、`ScorePreparationTests`。
- 解析真实 SMF header/chunks、format、division、VLQ、running status、meta events、note-on velocity 0、note-off、音量与 pedal CC64/66/67、tempo map、meter、key、track/channel/instrument、同 tick 原始事件顺序等。明确 format 0/1、format 2 独立序列及 SMPTE timebase 的格式支持边界。MIDIFile 按文件结构解析已支持的合法格式，包括非钢琴、多乐器、多轨、多通道；钢琴适用性、轨道选择、独立序列选择与冲突解释由 P3-T6 的上层负责，不能在通用 reader 内按产品策略过滤音符。
- 保持原始字节与事件身份；用整数/有理时基或等价精确映射，避免反复换算和累积误差。保留原始 note-on/off、CC、同 tick 顺序及通道/轨道身份；按键释放、踏板余音、重复击键及歧义 note pair 的解释由实际音乐消费者确定，不在格式 reader 隐式改变事件。异常输入使用有界文件大小、轨道/事件数和时间范围验证，解析取消有实际响应，不静默截断。
- **验证**：独立参考解析事件全量一致，正反例覆盖 format 0/1/2、PPQN/SMPTE、tempo/meter/key 有无与变化、同 tick 顺序、running status、重叠与无配对事件、EOT、未知 meta、SysEx、非钢琴、截断/VLQ/长度/溢出、超限/长曲、Unicode 路径及取消。支持范围明确，未支持输入给具体错误，不进入后续伪造曲谱。

<a id="p3-t6"></a>
### P3-T6 归并同一钢琴音轨与共同音乐时间线

- **位置**：P3-T2 的 MIDIFile 输出、P0 的 MusicCore 共同身份/时间模型、ScorePreparation 的 `MusicXMLPianoInstrumentClassifier` / `MusicXMLScorePartSelector` / `MusicXMLLogicalInstrument`及 P3-T1 确认的记谱推断模块。
- 在原始事件保持不变的前提下识别同一逻辑钢琴，按真实乐器、轨道/通道标识、元数据与可核实的结构选择参与记谱的事件集合。单轨、双轨、多轨钢琴使用一个逻辑 Part 与共同时间坐标；尊重已有分工，不直接将轨道/通道定义为 Staff 或 Hand。同名独立钢琴、多乐器、独立 sequence 及歧义选择明确返回候选/原因，必要时由产品要求用户确认，不在 reader 内删轨或猜测。
- 合并该逻辑钢琴的可核实 tempo/meter/key 等时间线，处理 format 1 公共元数据、各轨重复或冲突、元数据缺失及不同起止位置；保留原始事件身份与顺序。该任务输出逻辑乐器分组与共同时间线，不做节奏量化、声部分离、谱表或指法推断。
- **验证**：以 [P1 的本机研究数据](plan-p1.md) 中 Bohemian Rhapsody 的配对文件（SMF 1、两个 Piano 音轨、同 Channel 1、480 PPQN；MusicXML 一个 Part、两个 Staff、132 小节）验证真实双轨归并、共同时间坐标、原始轨道与事件守恒。覆盖单轨双手、同/不同通道多轨、重叠音区、单轨多声部、混合乐器、同名独立钢琴、format 2、同 tick 元数据冲突、无 meta、起始休止及异常输入；对比 MusicXML 分谱钢琴已有归并语义，避免为了不同文件格式重复实现相同领域规则。后续 T3/T4 才核对恢复小节、节奏与 Staff 分配。

<a id="p3-t3"></a>
### P3-T3 推断小节、节奏和书写音符而保留原演奏

- **位置**：先在 [MusicTranscription](../../../Packages/MusicTranscription/README.md) 通过 `MIDIPianoRhythm.infer` 消费 T6 的 `MIDIPianoTimeline`，复用 `ScoreMeasureSpan`、`ScoreMeter`、`ScoreWrittenRhythm` 与 `ScoreTuplet`。T4 补声部后，T5 在 `ScorePreparationService`、`ScoreAttributeTimeline`、`ScoreTimingSchedule` 与 `ScoreNotationProjection` 接入正式投影，显式处理书写单位换算与来源关联。
- 使用 P3-T6 已选的逻辑钢琴与共同时间线，优先利用实际 meta、可靠节拍网格和明确的用户输入；缺失拍号/调号/速度时按可解释规则推断或明确采用用户确认的假设，不能将默认 4/4、C 大调当作来源事实。支持弱起、拍号变化、复合节拍、休止、附点、切分、跨小节延音、三连音/复杂连音、自由速度与提前/滞后触键。对不可可靠恢复的自由拍子、装饰音、重复结构或演奏指示保留不确定性而非捏造。
- 在独立记谱推断模块中，用同一个 MIDI event identity 映射一个或多个 written occurrence；对展示量化与实际 onset/off 分开处理，分开判定音符名义持续、物理 note-off 与 sustain。节奏推断可反复修改，但不改变实际音高、力度、tempo/CC 及事件排序。用有限候选比较可读性与原事件吻合度，停止条件由实际样本与预算确定。
- **验证**：与配对参考谱对比小节/时值/休止/连线/连音组和可读性，度量非等价节奏错误、推断覆盖、歧义与时间偏差；原 MIDI 事件级、时钟级核对无损（若目标时基存在精度上限，量化误差必须实测、有界、可声明，不能改变原数据）。对强 rubato、人工和弦微错位、超短重复、同音 tie/reattack、尾休止及非常规节拍逐项验证；每个推断结果可复现，失败输入不伪造合法小节。
- 独立节奏推断已通过[第二次独立复核](research/p3-rhythm-20261216/independent-review-02/review.md)。
  首次复核发现的跨轨同刻松键丢失与误补休止已[修复并验证](research/p3-rhythm-20261216/revision-03/verification.md)。
  推断仍可能偏离作者谱，未决起音靠近小节线时可能保守留空。
  声部与谱表由 T4 独立验证，正式投影与产品接入仍待完成。

<a id="p3-t4"></a>
### P3-T4 推断声部、谱表与音高拼写

- **位置**：P3-T1 确定的记谱推断模块、MusicCore 的书写谱表/声部/音高模型、P0 迁移后的 `ScoreNotationProjection` 输入边界及 P3-T6/T3 输出；ScorePreparation 的 `MusicXMLPianoInstrumentClassifier` 的已有分谱规则仅作可复用语义依据。
- 使用 P3-T6 的一个逻辑 Part、共同时间线及 P3-T3 的书写节奏，分配上下 Staff 和独立声部；已有可靠轨道分工优先，不无谓重新分离。综合可用 track/channel 标记、音域、旋律连续性、和弦/声部独立性及调性上下文；固定音高中线只作有界初始启发式，不作为最终规则。推断等音拼写、跨谱表和复调，保留来源与建议/确认状态；不把 MIDI 通道或高低音谱表等同于演奏手。
- 实际手别/指法规划由产品的 P3-T5 在书写事实与真实演奏时序上组合已有能力，不由记谱算法或绘制引擎决定；无须为视觉分谱改变实际琴键、力度或触键时间。多义样本提供有限可解释选择并允许在 P4 修订关键输入。
- **验证**：配对谱面与已知手别的实际样本，检查左手高音、右手低音、交叉手、单通道双手、多通道单手、跨谱和弦、持音与重叠声部、等音和转调；核对音高守恒、声部完整、谱表映射与原始事件关联；无法恢复的原指法/奏法明确未知，禁止将 Staff 推断冒称实际手别或原作者指法。用 Bohemian Rhapsody 本地配对 MIDI（SMF 1，2 个 Piano 音轨、同 Channel 1、480 PPQN）与 MusicXML（一个 Part、两个 Staff、132 小节）验证归并；比较共同小节、节拍及谱表映射，区分 tie 展开等不可直接按音符数量判定的差异。混合乐器、同名但独立乐器、元数据冲突须明确选择或拒绝，禁止仅按轨道数/通道或音高中线盲目合并。

独立 SDK 已由 `fb12ad1c` 交付。它沿用 T3 书写节奏，允许按起音修订谱表、声部与等音拼写，不改原演奏。
[验证回执](research/p3-voices-20261216/resume/verification.md)记录两种构建配置、四首本地配对、Vienna 辅助读取、极端容量与取消。
Bohemian Rhapsody 的全部 2,519 个配对起音与原谱谱表一致；小节内声部一致性较高，跨小节全局分组仍有显著偏差。
Vienna 的 Staff 不是实际演奏手；独立手别真值与正式投影仍待核实，不据此宣布 P3 通过。

<a id="p3-t5"></a>
### P3-T5 接入唯一演奏计划与记谱出口

- **位置**：ScorePreparation 的 `ScorePreparationInput.preparePerformance` / `ScorePerformancePreparation.project` / `PreparedScorePerformance` / `ScorePerformancePlanBuilder`，ScorePerformance 的 `ScorePerformancePlan` / schedule，MusicCore 的 `ScoreNotationProjection` / `ScoreHandAssignment`，PianoPerformance 的 `PianoHandRouter` / `PianoFingeringPlanner` / `PianoPerformancePlanPreparation`，共享欣赏的琴键/踏板时间线与 `Shared/Audio/RecitalMIDISequenceBuilder.swift`。
- 仅为格式差异抽出已有准备出口；MusicXML 保持书写→解释的链，MIDI 从实际 note-on/off、速度与控制器构造同一演奏计划，明确 `writtenOnTick/OffTick` 与 `performedOnTick/OffTick` 的映射及精度，不重复套用 MusicXML 默认动态/奏法/释奏/反复。单一来源身份包含原始 bytes、确定性的推断/修订版本及配置；已有 XML 身份与可恢复归档不因纯记谱修复随意变化。
- 产品侧复用既有手别与联合指法规划及来源证据，在真实物理键和演奏时序上给出实际手别/指法建议，显式来源优先，不将 Staff 当作 Hand；建议未经动作验证不得宣称可执行。保证一个 plan 提供同一 notation、schedule、tempo/controller、音频与琴键事实；若 R1 物理规划不能满足 MIDI 原时序则记录冲突并拒绝该演出候选，不从原始 MIDI 删除音或改时序。需要改变演奏时必须产生明确的新演奏版本。对推断不可靠的曲目，仅开放经验证的产品能力，不将推断小节或指法冒称原作者的书写事实。
- **验证**：同一 MIDI 输入与不同显示量化设置对照，实际 note-on/off、力度、controller、tempo、播放时刻、音符身份一致；written segments 与 performed events 关联完整，琴键/踏板时间线与 notation 活动 occurrence 同步，暂停/seek/范围恢复与踏板状态正确。按已确认手别、未知手别、交叉手、跨谱表、显式指法、手别冲突与物理不可行输入验证产品侧建议、来源和拒绝条件；对 MusicXML 既有 plan/physical ownership/recital archive 精确回归；相关 consumer 全部复用共同出口，不保留平行正式播放或记谱路径。

## 阶段验收

- P3-T1 建立的真实、配对和极端样本全部运行；支持格式、参数、边界、缺失元数据、歧义及无效输入全部执行，组合按 P1 原则扩展。语义正确性、推断质量、演奏无损与性能分别报告，记录实际数值、误差分布、失败原因和算法/配置版本。
- 先分别执行 MIDIFile、MusicTranscription、MusicCore 的独立 macOS 测试（不引入渲染或产品运行时），再执行受影响 MusicXML/PianoNotation 与演奏准备的共享集成测试；按[记谱引擎验收](../../../docs/testing.md#notation-engine-acceptance)核对时间、事件、来源及可离线验证的音频/琴键/踏板调度，不把 MIDI 可播放当作记谱通过。实际宿主播放交互由 P4 必要的 macOS App 验收，visionOS 专属输出归 R1，不运行 Simulator。
- 不变更持久化、曲库 UI 或正式欣赏归档入口，直到 P4 事务接入；同步 `docs/architecture.md` 的实现事实，不提前宣称产品已支持 MIDI。保留适用缺口、替代证据与解阻条件；涉及演奏身份的契约变更在 P4 与存储、归档一并验证。
