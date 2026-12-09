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

## 下一步复现与采用判据

作者扩散入口依赖 CUDA、数据归一化统计和权重；未下载权重。README 声称 MIT，但根许可文件与演示／权重的独立授权尚未确认。
明确权利并取得可运行候选后，仍须按 [T16](../plan-p1.md#p1-t16) 以同谱、同 R1 人手和琴键验收连续触键、持键、松键与避碰。
