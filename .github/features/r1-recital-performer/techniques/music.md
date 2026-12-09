# MUSIC · 物理双手钢琴控制

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论（2026-12-09）：** 作者发布的逐曲关节策略，在其原钢琴正确完成配套曲目首 3 秒；只换成新写谱即明显失效。
它可作源物理的正控，不能直接作为任意曲谱播放器或 R1 动作轨。

## 原理与来源

[论文](https://arxiv.org/abs/2604.23886)以曲谱事件为目标，通过分层控制生成双手游走与触键。
本次仅运行其 [MuJoCo CPU 源码](https://github.com/xupei0610/music/tree/db7e7c575eaef350c2387f10f5c402bc91d76830)
及 [固定发布快照](https://huggingface.co/datasets/xupei0610/MUSIC/tree/10c7ad662e38b99c3ce7af86af7588a9d8cb9dd7) 的
`pretrained/joint_fingering/017-1_fingering.ckpt`（36,146,671 B）。
这份策略逐曲训练，使用明确给出的 PIG 指法，直接驱动关节；不是论文完整的肌肉层策略，未重新训练。
源码与发布权重均标 MIT；PIG 乐谱与 FürElise 数据各自保留许可。本机研究未分发任何原件，不作产品许可判断。

## 实测

同一个 CPU Actor、原资产与时钟；每次前 180 控制帧（60 Hz，物理 480 Hz），以作者的 90% 键深阈值判定键激活。
新谱仅换输入，含双手交替、持键同时另一手触键、黑白键和同音松后重击；不以时间平移补偿。
控制为相同物理的零动作，原仿真设置关闭重力及求解器热启动。

| 原仿真；前 3 秒 | 正确键×帧 | 多按键×帧 | 漏按键×帧 | F1 | 推理与仿真墙时 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 配套曲谱 | 329 | 0 | 0 | 1.000 | 0.702 秒 |
| 配套曲谱，零动作 | 0 | 0 | 329 | 0 | 0.199 秒 |
| 新写双手小谱 | 7 | 241 | 286 | 0.026 | 0.822 秒 |
| 新写双手小谱，零动作 | 0 | 0 | 293 | 0 | 0.209 秒 |

新谱输出与原谱同帧也只重合 19 个键×帧，不能说它完整照弹旧谱。
Mac 单线程，PyTorch 2.15.0（作者固定 2.14.1）、MuJoCo 3.14.0；进程峰值 RSS 约 731–762 MiB。
未验整曲、听感或其它权重；这个反例只适用于此权重和替换片段。

## R1 几何接入边界

使用配套曲谱的实测输出，只按 A0/C8 与原白键深度注册坐标，保留原帧时钟、键号、指定指与实际压深；
不逐键调位置或调时间。指定指的尖端连杆原点在 R1 有限键帽外包络内 329/329，
但距键帽法向 ≤0.4 mm 为 0/329；保持阶段偏高 2.06–10.36 mm。
改为相邻错半音后，仍在范围内仅 1/329，法向近点为零。
连杆原点不是指腹；这里既没有验证原生皮肤、全键避碰和连续路径，也不能因此否定原仿真的物理触键。

只有取得同一骨架可重定向的输出后，才值得以原时钟和项目几何复验实际指腹和全键碰撞，采用门见 [T16](../plan-p1.md#p1-t16)。
不把这份逐曲权重接入正式曲库。

## 复核入口

本机 Feature 内 `research/2026-12-07/native-performance/music-20261209-evidence.zip`（忽略，不随 Git 检出），
SHA-256 `6a2c1df5bffcb43378c12ae77dea846c0a861ad9c01cb320e140c7bba6adf1ca`。
仅含复算脚本、数字摘要与自写谱；原发布曲谱、模型、场景和帧级原件不在包内。摘要保留各原始输出与重新取材的 SHA-256。

将压缩包解至自己的 `$S`，另从上述固定快照恢复 `$S/pinned/`（源码、原资源及 `notes/017-1_fingering.txt`）、
`$S/017-1_fingering.ckpt` 和 `$S/whl_runtime/`（只解包已核 SHA 的 MuJoCo wheel）。
`$V` 为已有 Python 3.12/CPU Torch 环境的解释器，`$LIBS` 为同版现成依赖的 site-packages；
两者须能加载 NumPy、SciPy、PyYAML、joblib 及 wheel 所需依赖。不需要 GPU、训练、音频、渲染或 App。

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 "$V" -B "$S/music_live_probe.py" "$LIBS" 180 "$S/paired.json"
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 "$V" -B "$S/music_live_probe.py" "$LIBS" 180 "$S/authored.json" "$S/authored-two-hands.txt"
R1=HappyPianistAVP/Resources/R1Recitals.bundle/SeedScores/R1Reference
"$V" -B "$S/music_r1_screen.py" "$S/paired.json" "$R1/piano-geometry.json" "$S/r1-screen.json"
```

从仓库根目录运行。最后一步按冻结的轨迹数值和键盘 SHA 做精确回读，与耗时或 RSS 无关；不同版本的轨迹偏差必须另记，不将其自动当作原证据。
