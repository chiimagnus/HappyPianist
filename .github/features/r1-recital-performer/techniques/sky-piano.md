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

## 采用条件

以已测的腕肘或标出缺测的公开样本做动作参考；若要核足部与踏板，再选有 CC64、足部轨迹可校核的片段。关联的 [Tipiano](https://tipiano.io/) 页面已核：公开 Benchmark 是预录多视角视频，不是传 MIDI 得轨迹的接口；代码/权重及 SKY 微调流水线仍未发布，不计生成复现。未执行训练、新推理或 R1 原生验收。
