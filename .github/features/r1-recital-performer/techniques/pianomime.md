# PianoMime · 真人示范与机器人模仿学习

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（2026-12-09）：** 已在 Mac CPU 复现作者示范的机器人琴键闭环；未运行学习模型，也未通过 R1 原生验收。适合作为离线参考，不采用为演奏轨道。

## 技术原理

[作者教程](https://github.com/sNiper-Qian/pianomime/blob/c4abefac8d2941f5a08ca656b12f5e047cab7155/tutorial/data_preprocessing.ipynb)将视频中的手腕和指尖投到钢琴坐标，借同源键／指分配修正目标，再由逆运动学和机器人控制追踪。
学习策略另外生成动作或补充控制残差；教程里的预处理目标不是模型输出。

## 复现与实际结果

固定作者源码 `c4abefac8d2941f5a08ca656b12f5e047cab7155`，使用教程的 `Stan_1` 标注和左右手数组，20 Hz、537 帧、26.85 秒。
同样的标注、原版两只 ShadowHand 与琴键，测试“示范目标 + 零残差”和“无示范、零控制”。
宿主为 MuJoCo 3.3.7、RoboPianist 1.0.10、qpsolvers 4.0.1、quadprog 0.1.13；与原教程的 MuJoCo 3.0.0 不同。

| 比较层 | 命中 | 误报／误触 | 漏掉 | micro F1 |
| --- | ---: | ---: | ---: | ---: |
| 示范目标对同源键／指标签 | 798 | 2 | 0 | .999 |
| 机器人琴键激活：有示范 | 447 | 168 | 351 | .633 |
| 机器人琴键激活：无示范 | 0 | 0 | 798 | 0 |

目标分数有同源修正，不是独立的物理成绩。
本机机器人闭环墙时约 3.09 秒；无示范约 2.14 秒。最坏帧漏掉应按键且按错四键。
对照 R1 钢琴时，仅用 A0/C8 对齐横向坐标，800/800 个目标在本键宽度内，但错配相邻半音仍有 614/800 通过。
这不是键帽深度、指腹或过渡验收。作者教程关闭双手之间的碰撞；帧中没有可用的手部旋转或指根轨迹，不可直接接入原生演出。

### 复核入口

本机摘要和复核脚本保存在本 Feature 的 `research/2026-12-07/native-performance/pianomime-pianomotion10m-20261209-evidence.zip`，不跟踪进 Git。
`summary.json` 含原始结果及资产指纹；闭环原报告 SHA-256 为 `154e99854693a60a58556dc9d7169bceb98ae579d5d75ab4d0a59bf624b47af7`。
从作者固定版本按权利另行取得输入和原版源码后，解包到 `$S`，将源码和 `tutorial/Stan_1*` 放进 `$S/pinned`，用脚本中的 SHA 和 `hand-substrate.json` 核对。
在已有上述 Python 依赖的环境运行；横向核对从仓库根目录运行：

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 python -B "$S/demo_headless.py" 537 "$S/replay.json"
python -B "$S/instrument_port.py" HappyPianistAVP/Resources/R1Recitals.bundle/SeedScores/R1Reference/piano-geometry.json "$S/projection.json"
```

### PANDORA：同类机器人残差策略的发布数据

[PANDORA 论文](https://arxiv.org/html/2503.14545v1)以 MIDI 派生的前瞻琴键状态和机器人状态控制双手。[作者发布](https://github.com/taco-group/PANDORA/tree/271be25d3f02c820d4d9cc528d375ca0fc8d1e40)根许可证为 MIT，不能由此推定歌曲、视频或权重可商用。固定归档 2.46 MB，包含 5 组同长双手数组（共 6,996 对齐行，每手每行为 `(3, 6)`），但 5 个 `*_trajectory.npy` 都是空数组；没有配套 MIDI、秒时钟、键状态、人体骨骼或执行代码。

暂按 PianoMime 的相似坐标约定把五列解释为指槽，读到的高度只有 0／45 mm。套用 R1 横向键带，12,733 个低位点均落入至少一条横带，但 2,564 个同时落入两键；连续保持低位的 10,174 对相邻样本中，54 对前后没有共同键。例：Coldplay_1 的左手同一指槽从第 564 到 565 行（零起算）保持低位，候选却从 MIDI 44/45 变为 49/50。低位和横向宽度不能恢复独立的按下、持键或松键事件，也不证明指腹进了实际三维键帽。

不采用该发布作为演奏轨。未下载 LFS 模型（两枚主要检查点约 265／304 MB），未做作者推理。若能取得同钟目标、实际键位与骨架输出，再以 R1 独立复核，而不是以论文 F1 当本项目结果。本机忽略归档 `pandora-sky-adjacent-20261210-evidence.zip` 与上例同目录，包含 NumPy 复算脚本、命令和指纹，不含原数组；两次输出逐字相同。

## 下一步复现与采用判据

作者扩散入口依赖 CUDA、数据归一化统计和权重；未下载权重。README 声称 MIT，但根许可文件与演示／权重的独立授权尚未确认。
明确权利并取得可运行候选后，仍须按 [T16](../plan-p1.md#p1-t16) 以同谱、同 R1 人手和琴键验收连续触键、持键、松键与避碰。
