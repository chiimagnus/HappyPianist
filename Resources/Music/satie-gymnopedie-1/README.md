# 萨蒂：第一号吉姆诺佩蒂

当前曲目是 Erik Satie 的《第一号吉姆诺佩蒂》完整反复演奏版本。
本目录的声明式演奏版正在通过原生核心重新生成和验收；
新候选由 Swift 原生导出器生成，不能沿用旧网页轨迹的验收结论。

## 来源与许可

[Noctave 曲谱页](https://noctavepiano.com/en/sheet-music/satie-gymnopedie-1/)
明确将 PDF 和 MusicXML 文件以 CC0 1.0 发布。
其来源是 [Mutopia / Evin Robertson](https://www.mutopiaproject.org/ftp/SatieE/gymnopedie_1/)，
据 Dover 版本排版；作曲本身属于公版。

- [原始谱面](../../../Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/ReferenceScores/satie-gymnopedie-1.original.musicxml)：用于公共记谱对照及重建演奏版，不打包进 App。
- `satie-gymnopedie-1.performance.musicxml`：可复现的 HappyPianist 演奏解释。

原始 MXL 与原谱 XML 逐字节一致，不重复保存。App 从本目录的演奏版 MusicXML 生成谱架纹理。历史来源回执可从 Git 追溯。
演奏解释的新增踏板、速度、力度目标和滚奏不冒充原谱标记。
这些编辑同样以 CC0 1.0 提供。

## PDF、扫描谱与 OMR

正式谱面事实仍来自原生 MusicXML / MXL 准备链。
MIDI 记录表演事件，不能替代原谱声部、写谱节奏、连音线和排版；历史 PDF 仅作为 OMR 研究来源，不再参与原生谱架生成。
完整输入边界由[数据流](../../../docs/architecture.md#曲谱与参考演奏)维护。

2026-12-06 使用 [Audiveris 5.11.0](https://github.com/Audiveris/audiveris/releases)
对同一来源的两页 CC0 PDF 进行了真实本地批处理。引擎成功导出 MXL，但不能直接演出：
289 个有声音符被拆成 Piano 267 个及两个 Voice part 共 22 个；
第 9–12 小节 F♯ 连音链、全部 12 个 slur 元素和起始速度 72 丢失。
合并全部 part 后有 285 个音高 / 起音 / 时长 / tie 元组匹配，
这个计数忽略了声部归属，不能当作整体识别准确率。

原封 OMR XML / MXL 已实际经过现有原生解析与候选校验，均因第 9 小节 transport / plan 释放不一致被拒绝；
原始参考 XML 在同一 generic 配置也失败，因此该诊断不是 OMR 错误检测能力的证明。
固定输入、引擎、逐项差异及命令保留在开发实验
`.build/R1Review/2026-12-06/omr/`，当前演奏版继续独立验收。

当前方案是外部本地预处理 → 人工校正 OMR 工程 → 带新来源身份的 MusicXML / MXL → 原生计划与完整演出验收。
[Audiveris 官方范围](https://github.com/Audiveris/audiveris)是印刷常规西方记谱；
本例没有证明拍照、低清扫描、手写或复杂多声部谱面的可靠性。
没有新增自动 PDF 导入产品入口，也没有把 Java OMR 引擎引入 visionOS。

## 演奏解释

[演奏版生成器](../../../Tools/PerformanceExport/prepare_score.py) 保持每个音高、写谱时值、声部、休止符、和弦关系、连音线及反复结构；
脚本逐项检查前后写谱事实相等。
时值分辨率从每拍 1 单位提升至 480，仅为了表达精细演奏偏移，不改变写谱节奏。

| 项目 | 处理 |
| --- | --- |
| 踏板 | 每小节低音落下后约 0.04 拍换踏板，0.12 拍重新踩下；终曲在最后小节结束松开。 |
| 低音抬键 | 存在第二拍和弦时，左手低音按住 0.75 拍后抬键，由踏板延音，以便手移向和弦。 |
| 左手和弦 | 非连音、长和弦在写谱结束前 0.125 拍松键，踏板维持声音。 |
| 第 37、45 小节 | 两组十度和弦由低声部先弹，按住 0.07 拍；0.45 拍后弹上方和弦，避免把手强行拉到十度。 |
| 第 38、46 小节 | 句尾右手 C4、E4、C5 共六个源音在写谱结束前 0.25 拍松键，由既有踏板承接声音，为下一和弦准备手指；共同音 A4 保留原生重奏解释。 |
| 速度 | 保留起始四分音符 72；句尾轻微放缓，并在下一句恢复。具体 13 处编辑见脚本的 `TEMPOS`。 |
| 力度 | 保留原谱的 pp/p/f；为没有终点力度的渐强、渐弱添加安静的 p/pp 编辑目标，使原生解析器能落实音量变化。 |
| 指法 | 原生 `PianoFingeringPlanner` 规划，并检查同拍同手指序单调、指号不重复；不把规划结果称为作曲家指法。 |

渐强、渐弱若在结束符号前已遇到同作用域的明确力度，演奏在该标记处到达目标，
之后采用谱面标记，不让延伸中的发夹线覆盖它。书写谱面的符号位置不变。
例如第 13–15 小节上声部从 pp 渐强至 p；左手与踏板仍使用各自的源事件。

### 当前演奏版与待验收状态

修复跨小节连音线合并后，原生展开得到 78 个演奏小节、455 次独立音符事件及 157 次踏板事件。
反复顺序仍是原谱 1–39、1–31、40–47。
第 38、46 小节的六个抬键偏移是本演奏版的明确选择；
生成器先核对目标音高、完整写谱时值，以及不存在显式 attack、release 或 tie 冲突，
再把 `release="-120"` 写入每拍 480 单位的 MusicXML，由原生解释层产生演奏 off。

此前同一冻结的 `r1-piano-rearticulation-v3` 原生链对这六个偏移的单变量对照确认：
六个 off 各提前 960 原生 ticks，当前速度下分别约 0.227 秒、0.234 秒；
全曲起音、写谱 ticks、音高、声部、力度及 455 个 `soundOff` 不变，
157 个 CC64 事件及源谱踏板节点的字节事实也不变。
扣除当前偏好的 45 ms 松键和 35 ms 下压后，这三个手指分别约有 0.147 秒、0.154 秒准备下一触键。
A4 仍有接触，不能把这段余量当成整手离键飞行。

历史 `r1-piano-physical-ownership-v5` 保留长 F♯ 连音的完整逻辑时长，
用唯一物理击键表记录另一声部重击后的持键所有者及八处踏板承接的同键重新起动。
声音、接触、范围恢复与导出消费同一张表，不能通过导出器截尾或改手别化解冲突。
常规键盘几何重规划的候选保留 455 个逻辑音、455 次物理击键和 157 个 CC64 事件；
1820 个机械事件与终末空状态均已核对，左手峰值 4 指、右手峰值 5 指。
这次几何重规划只改变五处指法，没有改变逻辑音、物理时序及所有者。

0.25 拍句尾释放，以及 35/45 ms 初始抬落窗口，都只是待验收的演奏与动作规划偏好。
当前连续动作仍存在接触和换位失败；规划无占用冲突不表示真实蒙皮运动可行。
调整偏好须重新生成并复核整条链，不能把数学下界当作已经可行的时长，
也不能把原生占用可解或声音结束事实相等当作实际手形、连续松键与听感通过。

### 默认数据与时间偏移

历史 469 事件 JSON 仅保留为导出器的负向回归夹具；
它与新的源谱身份不同，不能作为新导出的输入或合格基线。
新候选须从当前 MusicXML 重新生成；源候选命令的准备段为 1 秒，
具体偏移始终由文件的 `leadInSeconds` 明确保存。
`nativeTime` / `nativeRelease` 保留未加准备段的原生秒；
琴键、动作、声音、踏板和小节时间使用同一计划与同一偏移。

当前演奏数据使用 `performanceSchemaVersion: 2`：
`logicalNotes` 保留完整原生记谱与演奏事实，`notes` 保存唯一物理击键及完整分段所有者。
其中物理表为 schema 3；同键同刻的多声部起音由完整 `attackEventIDs` 归入一次物理击键，
采用组内最大来源力度，但不改各声部的原解析力度、记谱身份或独立持有结束。
显式手别、指法冲突及无法解释的持有重叠仍会拒绝；这不等于复杂复调的指法与连续动作已通过。
每次物理击键要求 `release == physicalRelease == nativeRelease + leadInSeconds`；
持键所有权持续到逻辑所有者结束，允许的同键重新起动间隙须有明确来源与完整 CC64 覆盖。
较早抬键应由演奏版或启用的解释配置产生，不能在导出器另改 off。
`soundOff` 来自实际原生释放与 CC64；踏板延音不等于手指继续压键。
旧网页腕部约束仅可在历史 Git 版本追溯，不用于新原生演奏。
新人物、源谱或钢琴版本都须重新测量，并按同一演出字节完成双手全曲与真实画面验收。

## 声音与呈现时刻

原生欣赏音频与曲谱的契约见[配置](../../../docs/configuration.md#r1-欣赏资源)；
既有网页音频测量只作历史证据。

## 原生导出与复现

在仓库根目录执行：

```sh
python3 Tools/PerformanceExport/prepare_score.py
```

正式演奏 JSON 由 [PerformanceExport](../../../Tools/PerformanceExport/README.md) 生成；使用同一原始演奏版、键盘几何和原生计划，不在脚本中重造音乐事实。
原生演奏动作仍须独立验证真实皮肤接触、连续运动和全身表现；离散导出不代表动作验收。

导出器是 Apple Silicon Mac 的开发工具，需 Xcode / Swift 6.2 及 macOS 15 或更新版本。
它直接依赖仓库的原生模块，不修改原生 App 或共享 package 的 visionOS 平台声明。
原生功能测试仍使用 `docs/testing.md` 的 visionOS Simulator package scheme，
不能用导出器的 Mac 构建代替。

导出链路为
`PracticePreparationService → ScorePerformancePlan → AutoplayPerformanceTimeline → AutoplayTimelineTimeSchedule`，
再由 `PianoKeyContactTimeline` 和 `PianoFingeringPlanner` 生成接触与指法。
离线检查复用这份导出，不另写 MusicXML 解析器或按固定 BPM 重造小节。

JSON 保存源文件 SHA-256、原生 plan ID、source / occurrence 身份、写谱与演奏 ticks、
tempo、pedal、velocity 解析结果及原生近似项。
已合法合并的连音线不会在中途重复敲击；
原生保留的 `slur-release-deferred-to-tie` 表示释放遵循连音线，而不是强行应用短断奏。

## 边界

这个演奏版本是明确的编辑解释，尚未经钢琴家盲评。
指法规划和自动接触检查不等于专业演奏质量认证。
统一原生音源的来源与使用见[音频配置](../../../docs/configuration.md#钢琴音源)。
