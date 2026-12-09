# PianoMotion10M · 音频驱动双手动作数据与生成

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已调查代码、模型、数据及人体网格；未完成推理。

## 技术原理

视频姿态估计建立音频与动作的配对，模型从音频特征预测连续手形。学习 MANO、时序生成、采样率和动作数据误差。

- [官方项目](https://github.com/agnJason/PianoMotion10M)

## 复现与实际结果

### 版本、输入及实验条件

代码 Apache-2.0；[HF 检查点](https://huggingface.co/agnJason/PianoMotion_models) 固定 revision `de146178457a4f4d262f4f4492597d5fdf76dd23`，模型卡无独立许可。项目页数据标 NC、[Zenodo v1](https://zenodo.org/records/13297386) 为 NC-ND；[MANO](https://mano.is.tue.mpg.de/license.html) 单独许可。作者 Python/PyTorch、CUDA、HuBERT/Wav2Vec2。

### 实际结果、反例与限制

原作者报告单 RTX3090Ti，不是 Mac 结果。未下载受限数据、未执行 checkpoint；无本机生成、接触或延迟测量。

### 复现入口与原件

[12 月 5–6 日资源与许可调查](../research/2026-12-06/resource-research.md) 保留正式许可字段、模型 revision 与作者训练/推理入口，[12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2) 保留未复现边界。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

先明确检查点、MANO 与输入许可，运行作者最小合法样例，核对帧率、手形、音符时序和腕位；再用同谱固定触点验收。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
