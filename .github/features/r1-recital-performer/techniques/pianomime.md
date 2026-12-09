# PianoMime · 真人示范与机器人模仿学习

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已读原作者入口及示例预处理；未运行模型。

## 技术原理

由真人视频重建手部运动，经动作重定向形成参考目标，再学习适配机器人动力学和接触。学习姿态估计、示范跟踪、模仿学习与强化学习。

- [官方项目](https://github.com/sNiper-Qian/pianomime)

## 复现与实际结果

### 版本、输入及实验条件

固定公开示例源 `c4abefac8d2941f5a08ca656b12f5e047cab7155`。Stanford tutorial 的左右 hand_action_list 是 MediaPipe/校准后的控制目标，缺帧可能复用上次。README 自述 MIT，根树及视频/提取动作/权重权利需另核，Linux/JAX 环境也是条件。

### 实际结果、反例与限制

未下载作者动作与权重，未运行 JAX 或真人重定向。无本机演奏成绩。

### 复现入口与原件

查看 [解析脚本及无源帧证据包](../research/2026-12-07/native-performance/elise-scales-public-stream-20261209-evidence.zip) 内 elise-scales-reproduce.md 的 PianoMime 固定树、教程及权利记录，另见 [12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2)。合法样本与可运行权重尚未确认，不写假命令。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

确认可运行许可和最小 CPU 示例后，先检验姿态目标、缺帧处理、坐标与时钟，再对本项目手腕／指尖做重定向。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
