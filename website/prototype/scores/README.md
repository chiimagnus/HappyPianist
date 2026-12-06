# R1 演奏曲谱

当前曲目是 Erik Satie 的《第一号吉姆诺佩蒂》完整反复演奏版本。
本目录的声明式演奏版正在通过原生核心重新生成和验收；
默认演奏 JSON 与旧轨迹尚未替换，不能沿用其验收结论。

## 来源与许可

[Noctave 曲谱页](https://noctavepiano.com/en/sheet-music/satie-gymnopedie-1/)
明确将 PDF 和 MusicXML 文件以 CC0 1.0 发布。
其来源是 [Mutopia / Evin Robertson](https://www.mutopiaproject.org/ftp/SatieE/gymnopedie_1/)，
据 Dover 版本排版；作曲本身属于公版。

- `satie-gymnopedie-1.original.mxl`：下载的原始压缩文件。
- `satie-gymnopedie-1.original.musicxml`：从原文件原样解包的 MusicXML。
- `satie-gymnopedie-1.performance.musicxml`：可复现的 HappyPianist 演奏解释。
- `satie-gymnopedie-1.wrist-transfers.json`：历史腕部约束，保留测量源与资产哈希；不能用于本次新演奏版。
- `../public/assets/score/satie-gymnopedie-1/`：同一 Noctave 版本的原 PDF 与两张静态谱页。

谱页保持原始排版，当前小节框来自同一 PDF 的真实矢量小节线；不绘制逐音游标，也不推断音符横坐标。
演奏解释的新增踏板、速度、力度目标和滚奏不冒充原谱标记。
这些编辑同样以 CC0 1.0 提供。

## PDF、扫描谱与 OMR

正式谱面事实仍来自原生 MusicXML / MXL 准备链。
MIDI 记录表演事件，不能替代原谱声部、写谱节奏、连音线和排版；原 PDF 可以直接作为谱页展示。
完整输入边界由[数据流](../../../docs/data-flow.md#曲谱与参考演奏)维护。

2026-12-06 使用 [Audiveris 5.11.0](https://github.com/Audiveris/audiveris/releases)
对本目录来源的两页 CC0 PDF 进行了真实本地批处理。引擎成功导出 MXL，但不能直接演出：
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

`tools/prepare_score.py` 保持每个音高、写谱时值、声部、休止符、和弦关系、连音线及反复结构；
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

当前 `r1-piano-physical-ownership-v5` 保留长 F♯ 连音的完整逻辑时长，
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

当前默认 JSON 仍是历史 469 事件版本，使用 0.75 秒准备段和 2 秒尾响空间；
它与新的源谱身份不同，不能作为新导出的输入或合格基线。
新候选须从当前 MusicXML 重新生成；源候选命令的准备段为 1 秒，
具体偏移始终由文件的 `leadInSeconds` 明确保存。
`nativeTime` / `nativeRelease` 保留未加准备段的原生秒；
琴键、动作、声音、踏板和小节时间使用同一计划与同一偏移。

当前演奏数据使用 `performanceSchemaVersion: 2`：
`logicalNotes` 保留完整原生记谱与演奏事实，`notes` 保存唯一物理击键及完整分段所有者。
其中物理表为 schema 2；同键同刻的多声部起音由完整 `attackEventIDs` 归入一次物理击键，
采用组内最大来源力度，但不改各声部的原解析力度、记谱身份或独立持有结束。
显式手别、指法冲突及无法解释的持有重叠仍会拒绝；这不等于复杂复调的指法与连续动作已通过。
每次物理击键要求 `release == physicalRelease == nativeRelease + leadInSeconds`；
持键所有权持续到逻辑所有者结束，允许的同键重新起动间隙须有明确来源与完整 CC64 覆盖。
较早抬键应由演奏版或启用的解释配置产生，不能在导出器另改 off。
`soundOff` 来自实际原生释放与 CC64；踏板延音不等于手指继续压键。
这里的数据 schema 2 与腕部证据的 schema 4 是不同契约，不能互相替代。
历史工具的另行释放预算仅用于旧数据诊断，见
[原生导出说明](../tools/PerformanceExport/README.md#historical-v2-diagnostics)。
新人物、源谱或钢琴版本都须重新测量，并按同一演出字节完成双手全曲与真实画面验收。

## 原谱小节定位

原始 MusicXML 没有分页、分系统或音符排版坐标。
`tools/prepare_score_layout.py` 从已经固定哈希的原 PDF 提取贯穿高低音谱表的小节线，
再用 PDF 印刷的小节号与原始 MusicXML 身份核对。
6 个系统依次从 1、9、18、27、36、45 小节开始；
第一页含 1–44 小节，第二页含 45–47 小节。
生成的 `src/data/satie-gymnopedie-1.layout.json` 保存 47 个原谱区域、页图与来源哈希及实际小节线证据。

布局文件没有另一套起止时间。
`scoreMeasureAt(piece, clock.time)` 直接选取原生演奏计划中的当前小节 occurrence，
再把其源小节号映射到原谱区域。
反复时从第 39 小节返回第 1 小节，第二遍从第 31 小节跳至第 40 小节，使用同一张原谱上的真实位置。
准备段隐藏定位框；seek、暂停和变速都只服从共享时钟。
这是小节定位，不是对原排版推断出来的逐音跟谱。

重新提取或核对布局：

```sh
python3 tools/prepare_score_layout.py
python3 tools/prepare_score_layout.py --check
node --test src/scene/scoreLayout.test.ts
```

可加 `--review /tmp/happypianist-score-layout-review` 生成叠在原谱上的两张边界核对 SVG。
输入 PDF / MusicXML、系统标签或小节线数量变化时，生成器会拒绝静默沿用旧映射。

## 声音与呈现时刻

调度使用 `AudioContext.currentTime`；
琴键、人物、踏板和播放位置从同一个 `PerformanceTimeline` 取声音输出时刻对应的演出时间。
输出位置优先由
[Web Audio 的 `getOutputTimestamp` 契约](https://www.w3.org/TR/webaudio-1.0/#dom-audiocontext-getoutputtimestamp)
映射到本帧的 `performance.now()`，没有另行累加的动画时钟。
有效输出时间戳已经包含设备路径，不再重复减去 `baseLatency` 或 `outputLatency`。
缺失、过期或异常时间戳才使用浏览器报告的这两个延迟值估计。

声音链还包含压缩器；
[规范定义的 6 ms 预延迟](https://www.w3.org/TR/webaudio-1.0/#DynamicsCompressorNode)
在呈现采样时一并扣除，这是规范估计，不是扬声器实测。
速率变化只影响此后的演奏秒与音频秒映射：
输出缓冲尚未走到新速率时，仍按对应旧锚点呈现，正在响的采样不改变音高、游标或包络年龄。
已走过的锚点随输出进度移除，设备估计抖动不会使同一段演奏倒退。

用户暂停立即停止新调度，按钮立刻变为暂停；
已有输出缓冲对应的少量呈现继续到暂停锚点后冻结。
隐藏页面、声音上下文中断、WebGL 故障及卸载则立即冻结并清理，不等待排空，也不自动恢复。
seek、重播和换曲明确重置呈现区间，立刻定位到新位置，等待该位置的声音到达输出设备后继续。
这些逻辑回归和浏览器输出时间戳测量不能替代外部录音或回环设备对声学输出与屏幕画面的同步测量。

## 原生导出与复现

在 `website/prototype/` 生成源谱演奏解释与谱页：

```sh
python3 tools/prepare_score.py
python3 tools/prepare_score_pages.py
python3 tools/prepare_score_layout.py
npm test
```

正式演奏 JSON 的命令与完整顺序统一维护在
[原生导出工具说明](../tools/PerformanceExport/README.md#regenerate-the-performance-and-check-its-fixed-point)。
入口必须显式提供已选演奏输入、手分配策略及对应的完整腕部证据。
`native-source/v1` 按原生来源与显式分配重算；
`wide-chord-highest-note/v1` 额外应用文档所述的宽和弦最高音分配规则。
对照命令与正式导出复用同一实现；实际演奏手不会在最终指法规划时被谱表默认值覆盖。

需要更新几何约束时，先对同一演奏输入量测双手全部独立机械事件，
再把报告、明确的演奏文件和实际端点文件交给 `prepare_transfers.py`。
脚本逐一核对内容哈希、当前资产、测量稳定性和完整 occurrence 身份；
原绝对路径只作出处，复制到新目录后仍可用相同字节重建。
当前要求 schema 4 / `wrist-quintic/v3`；旧腕部文件不能自动升级或沿用。

正式导出核对唯一原生释放、完整机械占用和指法，再检查所有起音和释放边界。
旧腕证据、错谱、错资产或未解决的接触约束都会在写文件前失败，保留已有输出。
输出记录腕部实际测量输入的身份；它不把该报告冒充新输出的完整运动验收。
导出后须针对新 notes 哈希重建 clip、复核真实皮肤、连续动作和全身表现，再决定是否提升生产版本。

导出器是 Apple Silicon Mac 的开发工具，需 Xcode / Swift 6.2 及 macOS 15 或更新版本。
它直接依赖仓库的原生模块，不修改原生 App 或共享 package 的 visionOS 平台声明。
原生功能测试仍使用 `docs/testing.md` 的 visionOS Simulator package scheme，
不能用导出器的 Mac 构建代替。

导出链路为
`PracticePreparationService → ScorePerformancePlan → AutoplayPerformanceTimeline → AutoplayTimelineTimeSchedule`，
再由 `PianoKeyContactTimeline` 和 `PianoFingeringPlanner` 生成接触与指法。
浏览器不另写 MusicXML 解析器，也不按固定 BPM 重造小节。

JSON 保存源文件 SHA-256、原生 plan ID、source / occurrence 身份、写谱与演奏 ticks、
tempo、pedal、velocity 解析结果及原生近似项。
已合法合并的连音线不会在中途重复敲击；
原生保留的 `slur-release-deferred-to-tie` 表示释放遵循连音线，而不是强行应用短断奏。

## 边界

这个演奏版本是产品原型的明确编辑解释，尚未经钢琴家盲评。
指法规划和自动接触检查不等于专业演奏质量认证。
采样说明与完整授权见
`../public/assets/audio/salamander/ATTRIBUTION.md`。
