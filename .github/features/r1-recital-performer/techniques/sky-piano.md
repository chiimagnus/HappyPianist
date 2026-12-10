# SKY-Piano · 真人钢琴多模态动捕数据

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论：** 已复算一段公开双手和全身录制。适合研究骨架和演奏时序；关节存在缺测或补全，不能直接给 R1 当接触或足部基准。完整发行为受限数据，未访问。

## 原理与权利

[官方采集与处理仓库](https://github.com/joonhyungbae/skypiano) 将 120 Hz 动捕、Disklavier MIDI 和其他流映射到同一时钟和键盘坐标。手指标签有几何候选、起音深度规则和 BiLSTM 补全，不等同独立人工真值。MIT 仅代码；完整数据另用 CC BY-NC-ND 4.0 与研究附加许可。只取[公开演示](https://joonhyungbae.github.io/skypiano/explorer/)非视频样本，不将原数据或派生轨迹打进 Git/App。

## 公开 C 大调音阶 · 2026-12-10

固定 [公开样本版本](https://github.com/joonhyungbae/skypiano/tree/c68c25672b0c4bb0386d80d2e5c377e7f7c03038/explorer/samples/240828_C0_N4_T1_Scale_CMajor)，按演示播放器的 30 Hz 解释同起点的 709 行（首末 23.6 秒），核对 raw、imputed、身体线段及 MIDI：

- **时钟：** 272 个 MIDI 音符与 272 行标签都能按音高和时间配对；起止误差均小于 0.05 ms（检验标签取整，不是动捕精度）。231 行有指名。仅用 raw 仍可配对的相同事件，起音前 100 ms 下落中位 12.98 mm（128 个），松键后 100 ms 上抬 15.46 mm（122 个）；将动作早/晚取 250 ms 均转负。原作者指名可能由同一轨得到，不能拿这个对照当独立接触验收。
- **缺测：** raw 的右拇指指尖 709/709 帧全空，却有 46 个音符标为右拇指；补全后显示为完整。双腕和双肘 raw 则都为 709/709 帧、与 imputed 一致。即使两列均有值，左小指最大差仍达 151.77 mm。映射时不能默认补全只改空白，或拿补全指尖当触键真值。
- **全身：** 前臂到手、大腿到小腿、小腿到足的配对端点完整共享；但这份演示右足端点均距 509.17 mm，左足仅 41.20 mm，不能直接当 R1 足骨。MIDI 无 CC64，不支持验证踩踏。

本机忽略归档 `research/2026-12-07/native-performance/sky-public-20261210-evidence.zip` 保存脚本、输入 SHA 与数值，不含第三方数据。按固定版本取 `midi.mid`、`fingering_events.csv`、`motion_hand_raw_flagged.csv`、`motion_hand_imputed.csv`、`body_segments.csv` 和 `body_segment_centers.csv` 到同一目录后，运行 `python audit_sky_public.py <目录> 30 <新报告.json>`（需要 mido）。

## 公开踏板对照 · Mozart K.545

[同版演示](https://github.com/joonhyungbae/skypiano/tree/c68c25672b0c4bb0386d80d2e5c377e7f7c03038/explorer/samples/240828_C0_N8_T2_Mozart_K545) 有 1,805 帧和 1,332 条 CC64；在 65 个对照时间窗齐全、前后 100 ms 内 CC64 净变化至少 30 的踏板事件中，右中趾下踏/抬起分别 28/29、35/36 个方向正确，垂向中位 6.20/6.29 mm；移位 ±250 ms 后信号显著减弱或反向。右踝对应变化都不超过 0.03 mm（中位），不能用踝点判断踏板；演示缺左足线段。此结果仅适合做脚尖时序参考，不提供踏板碰撞或踏深标定。

本机忽略归档 `sky-pedal-20261210-evidence.zip` 与上例同目录。取本样本的 `midi.mid`、`body_segments.csv`、`motion_body_raw_flagged.csv`，运行 `python audit_sky_pedal.py <目录> <新报告.json>`。

## R1 对照：同一踏板时钟驱动 Warm 右脚

萨蒂参考谱的 157 条 CC64 与产品归档逐条同身份、同时间（含 1 秒引入）。复用已有两段腿／滚动鞋跟解，在当前 Warm 原生绑定的冻结坐姿和 USD 踏板真实三角面上离线重放；左腿、臀位及骨长保持，不把 SKY 动作幅度复制到项目。2,988 个采样中全程落点行程约 24 mm，78 次下踩与 78 次抬起都与原时钟同向；仅对脚移相 ±250 ms 或令 CC64 常为零，均为 0/156。45 帧作者鞋面抽检底面约高出地板 1 mm、踏板三角点最深入鞋 0.188 mm；不是全曲原生碰撞验收。

接入时应让同一 `pedalDepth` 推动踏板与右侧 `thigh_r → shin_r → foot_r`，并在首次呈现前就摆到未压踏板的坐姿。原预览与这份初态的脚尖相差 36.77 mm，等第一声踩踏才启用会出现跳变。首 0.8–8.8 秒按 60/120/240 Hz 加密，脚尖最大帧步长为 8.74/4.64/2.35 mm；这是数值连续性对照，不是原生帧率、脚感或真机观感。

本机忽略归档 `warm-pedal-canonical-20261210-evidence.zip` 与上例同目录，含只读脚本和三关节见证。用现版资产和同 SHA 的首轮原生预览 `.build/r1-bone-firstpass-20261209/R1ResearchMotion.json`。在独占临时目录内用 `usdcat --flatten --mask /root/piano/pedal_sustain` 从当前 `R1StageAssets.bundle/piano.usdz` 导出 `piano-pedal-test.usda`；运行 `node audit-warm-pedal.mjs <仓库> <hp-r1-ml.* 下的 warm-pedal.* 临时目录> float-control`。使用现有网页工具链做几何计算，不启动网页、App 或模拟器，不改正式动画。

## 采用条件

以已测的腕肘或有原始标记的片段做动作参考；用原始脚趾和 CC64 验证踏板的相对时序，不以演示线段代替 R1 骨骼、键盘或踏板。关联的 [Tipiano](https://tipiano.io/) 页面已核：公开 Benchmark 是预录多视角视频，不是传 MIDI 得轨迹的接口；代码/权重及 SKY 微调流水线仍未发布，不计生成复现。未执行训练、新推理或 R1 原生验收。
