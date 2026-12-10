# midi-to-PianoMotion · CPU 离线演奏生成

所属：[T12](../plan-p1.md#p1-t12) · [技术研究](README.md)

**研究结论（2026-12-10）：** 已运行原几何指法与时序函数；原骨架出口拒绝当前 R1 资源，未生成连续动作。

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

### RigHandModel · 原入口与短谱对照

`RigHandModel` 仍返回腕部横向搜索结果，只是增加由骨架求解器测得的两指配对表；完整动作由后续 `performer.pipeline` 生成。固定版本只发行 AGPL-3.0 代码，不发行作者的授权角色、钢琴、场景和逐指校准。Blender 5.1.1 实读 R1 的 61 骨、15 个蒙皮网格；作者原导出处退出 29，未找到硬编码的 MMD 两侧腕骨，未产出骨架。直接读 R1 的骨架 JSON 也在左右手字段拒绝。仅改名不够：R1 同名校准是腕截面与尺度，作者还需与角色绑定的逐指关节轴、角度与真实指腹顶点。

用两份四音 MIDI 运行作者原 `NoteMotion.depth`、`strokes`、`key_depths`（固定物理松键、不重规划），以及 [RoboPianist](robopianist.md) 1.0.10 的原键状态投影。两份只把首次 C4 松键从 570 ms 延为 678 ms；重击起音仍为 730 ms，CC64 在两份均于 1,020 ms 回落。短持时第二次碰键前已归零；长持时碰键仍下沉 7.77 mm，到下次起音之间合并深度最低约 3.45 mm，0.25 ms 采样未见归零。10 ms 键状态投影两份均在 730 ms 再激活；50 ms 投影却分别在 700/750 ms 再激活。证明键状态间隙和手指抬起时刻都不能代替独立的琴键回程验证；不是完整上游管线或真实触键结果。

本机忽略归档 `research/2026-12-07/native-performance/pianomotion-righand-20261210-evidence.zip` 留原出口回执、短谱生成与复算脚本，不含第三方源码、资产或权重。时序对照两次输出逐字相同。

## 下一步复现与采用判据

只有合法、知晓骨轴和指腹标定的角色能完整经原出口导出，才建立配对表及腕手轨。与 R1 比较时必须冻结按键事件及 CC64，每次重击按 R1 验证回程归零；不能把二值键状态、配对表或离散指法胜负当作连续演奏通过。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
