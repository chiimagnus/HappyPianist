# R1 演奏曲谱

当前曲目是 Erik Satie 的《第一号吉姆诺佩蒂》完整反复演奏版本。
声音、琴键、手部接触、小节位置和踏板使用同一份原生核心导出的演奏数据。

## 来源与许可

[Noctave 曲谱页](https://noctavepiano.com/en/sheet-music/satie-gymnopedie-1/)
明确将 PDF 和 MusicXML 文件以 CC0 1.0 发布。
其来源是 [Mutopia / Evin Robertson](https://www.mutopiaproject.org/ftp/SatieE/gymnopedie_1/)，
据 Dover 版本排版；作曲本身属于公版。

- `satie-gymnopedie-1.original.mxl`：下载的原始压缩文件。
- `satie-gymnopedie-1.original.musicxml`：从原文件原样解包的 MusicXML。
- `satie-gymnopedie-1.performance.musicxml`：可复现的 HappyPianist 演奏解释。
- `satie-gymnopedie-1.wrist-transfers.json`：同一完整演奏、已检查人物资产的腕部位置约束，保留测量源与资产哈希。
- `../public/assets/score/satie-gymnopedie-1/`：同一 Noctave 版本的原 PDF 与两张静态谱页。

谱页保持原始排版，当前小节框来自同一 PDF 的真实矢量小节线；不绘制逐音游标，也不推断音符横坐标。
演奏解释的新增踏板、速度、力度目标和滚奏不冒充原谱标记。
这些编辑同样以 CC0 1.0 提供。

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
| 速度 | 保留起始四分音符 72；句尾轻微放缓，并在下一句恢复。具体 13 处编辑见脚本的 `TEMPOS`。 |
| 力度 | 保留原谱的 pp/p/f；为没有终点力度的渐强、渐弱添加安静的 p/pp 编辑目标，使原生解析器能落实音量变化。 |
| 指法 | 原生 `PianoFingeringPlanner` 规划，并检查同拍同手指序单调、指号不重复；不把规划结果称为作曲家指法。 |

原生展开得到 78 个演奏小节、469 次音符事件及 157 次踏板事件。
反复顺序是原谱 1–39、1–31、40–47。
演出时间轴在原生曲谱前加入 0.75 秒准备段，让首个琴键也能完整下压后发声。
正常速度约 3 分 20.32 秒，含这段准备和 2 秒尾响空间。
记谱、按键释放和踏板延音分别保存，不能用踏板持续时间让手指一直压住键。

原生 transport 的起音与释放另存为 `nativeTime` / `nativeRelease`，始终保留未加准备段的原生秒。
`leadInSeconds = 0.75` 明确给出两者与演出时间轴之间的偏移；写谱及演奏 ticks 均不改变。
派生的起音、物理松键、声音结束、踏板、速度和小节时间统一平移，只有一套可播放计划。
播放与重播从准备段开始；seek 使用演出时间，直接定位音符仍对应其精确起音。
导出器在踏板确实持续的区间内，为后续同手触键或共用琴键交接预留机械准备：
45 ms 松键、至少 45 ms 空中移动、35 ms 下压，另按 `max(键距, 实测腕距) / 1.2 m/s` 预留横移时间，不设置任意时间封顶。
1.2 m/s 是平均位移速度；五次缓动曲线的峰值可达平均值的 1.875 倍，不能把它称为峰值上限。
每次实际触键至少保留 35 ms；不能满足时记录问题，不缩短声音或强行指定指法。
37、45 小节的滚奏延迟据此由 0.36 拍改为 0.45 拍；原来的约 300 ms 间隔不足以完成实测横移和最小触键。
几何约束来自明确的基线演奏与人物资产，不冒充原谱事实。
资产改变必须重新测量，最终呈现仍需用同一导出哈希重新验收。
最终 `release` 与 `physicalRelease` 相等，代表开始松键的音乐时刻；
`releaseSource`、目标 occurrence IDs、实测腕距、采用距离和准备时长记录这项演奏解释。
音响 `soundOff` 仍来自原生释放与真实 CC64 时序，再统一加入准备段偏移。
最后将这些物理 contacts 再交原生指法 planner 规划，渲染器直接消费最终事实。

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
[原生导出工具说明](../tools/PerformanceExport/README.md#regenerate-the-performance)。
入口必须显式提供已选演奏输入、手分配策略及对应的完整腕部证据。
`native-source/v1` 按原生来源与显式分配重算；
`wide-chord-highest-note/v1` 额外应用文档所述的宽和弦最高音分配规则。
对照命令与正式导出复用同一实现；实际演奏手不会在最终指法规划时被谱表默认值覆盖。

需要更新几何约束时，针对同一演奏输入准备并测量完整 clip，
再将报告、显式演奏文件和 clip 文件交给 `prepare_transfers.py`。
脚本逐一核对内容哈希、当前资产、测量稳定性和完整 occurrence 身份；
原绝对路径只作出处，复制到新目录后仍可用相同字节重建。
旧 schema 1 腕部文件需要重新测量生成 schema 2，不能假设旧文件适用于新分配。

正式导出重算释放与原生指法，再检查所有起音和释放边界。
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
