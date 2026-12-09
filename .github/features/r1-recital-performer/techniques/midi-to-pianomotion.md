# midi-to-PianoMotion · CPU 离线演奏生成

所属：[T12](../plan-p1.md#p1-t12) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原几何指法阶段；完整动作未复现。

## 技术原理

区分离散指法、手型与腕位搜索、连续动作与导出；学习和弦跨度、占位约束及手尺寸校准。

- [官方项目](https://github.com/document97/midi-to-PianoMotion)

## 复现与实际结果

### 版本、输入及实验条件

固定 `3a74ae9a6515be9e894b0bcea4be54fde25a2927`，AGPL-3.0；隔离 CPython 3.11.15、NumPy 2.4.6、Mido 1.3.3。公共领域 Mutopia BWV 269，52.499979 秒、222 音／80 起音组。

### 实际结果、反例与限制

作者原入口及不补踏板控制均覆盖 222 音、原校验零问题；同指双占负控有效。默认额外补 188 条 CC64，149 音物理提前松键；禁补后仍 80 音提前结束、损失 9.28 音秒。整曲 34.09／29.89 秒。此为 GeometricHandModel，不是 RigHandModel 动画。

### 复现入口与原件

[公开几何指法实验回执](../research/2026-12-07/native-performance/pianomotion-public-planner-20261209-receipt.json) 记录输入 SHA 和原件哈希。解包 [复现脚本及原始输出](../research/2026-12-07/native-performance/pianomotion-public-planner-20261209-evidence.zip)，严格按其中 `reproduce.md` 恢复 24 个原文件、环境与 MIDI，分别运行 `run_open_planner.py`、`run_no_inferred_pedal_control.py` 的整曲及 6 秒控制；核对 full-score.json 和 no-added-pedal-full.json。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

恢复合法完整角色与校准，验证真实腕手关键帧和连续输出；固定音符和 CC64，不能把作者零违规当作原时序保持。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
