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

### R1 对照：踏板续声与琴键回程分开验证

用已有 Swift `PerformanceExport` 对上述四音夹具实际导出，起音、松键、力度和两条 CC64 与 MIDI 逐项相同。短持版在 615–695 ms 归零；长持版不改 678 ms 松键或 730 ms 重击，把回程／再压分成 29.25/22.75 ms，于 707.25 ms 共用归零边界。去掉 CC64 的控制只让首次 C4 的模型声尾从 1,020 ms 退到 678 ms，按键时间表和指法不变；旧的未压缩参数则会造成 28 ms 的机械窗口重叠。

离线依现有键深曲线和真实 C4 铰链复算：精确时刻为零，而 60 Hz 固定采样最低仍下沉 0.91 mm，早先作者时序的碰键点套在 R1 上仍下沉 8.48 mm。不能用固定帧网格、二值目标或外部时间戳替代准确的回程边界。实际第二击还需在同一指腹和键面验证连续跟随、正确落键、相邻键无误触；没有跑真机或动画。本机忽略归档 `pianomotion-r1-rearm-20261210-evidence.zip` 与上例同目录，含对照、命令和指纹。五次导出换新输出名复跑后逐字一致。

### 下一轮源码恢复与手部自由度（2026-12-11）

已从作者仓库恢复固定版本完整源码，ZIP SHA-256 `7fb2aa7e0fde74d19569c2a1281e43f0853e07d16689075f620c74b6dd2deb83` 与此前归档一致，从上述固定提交可重新获取；发布内容不含人物、场景、逐指标定或 MIDI 资产。

`performer/kinematics.py` 的 `Finger` 对每指使用 `swing_lateral`、`swing_lift`、`mcp_delta`、`ip_delta` 四个参数；`root_matrix` 包含动态横向摆动，`WEB_FREE`/`WEB_HARD` 约束相邻指间开合，`fast_settle.pack` 明确不支持独立 finger twist。作者 demo 的指间开合不足是用户视觉观察，并非源码缺少横向自由度的证据。当时的 R1 `RecitalContactPlanner.solve` 对每指首节三轴及后两节各一屈伸轴求解，共五个旋转参数；已读回旧 CC0 rig 十指的真实三骨链、左右手对应源网格与指腹顶点身份。该人物与专属求解器已于 `c00e32d8`、`5a1c82a3` 退役，此处仅保留历史对照，不代表当前 Rain 的实现。尚未将这些映射为上游 `all-digit-calibration`；上游 `rig_export.character` 依赖 MMD 腕骨命名且选择单一最大蒙皮网格，R1 多网格的骨架及材料点映射须真实验证，不能仅重命名。两种自由度数量不代表连续自然度、触键或整体质量孰优。原始上游运动生成在本项目人物上仍未执行成功。

### K.2 Trinity 整曲对照（2026-12-20）

用本机桥接生成 54.545 秒的外部对照，Mac 原生冷载可播放；这不是原作者人物或正式 R1 动作。
App 保持原谱 176 次起音及冻结的音乐计划，不采用上游踏板。上游另选指法；
按其 `key_release` 统计有 110 音相对原音长提前超 1 毫秒，按 `physical_release` 统计则为 38 音，两者不能混用。
两次 C5→F4 恰好与 Trinity 同指同音长，腕移较小，但真蒙皮复查仍有非职责键相交，不能照搬动作或把声音延续当作手指仍在按键。
源身份、命令和回执在本机 `research/local/music/mozart-menuet-k2/evidence/midi-to-pianomotion-trinity-20261220.zip`。

## 采用条件

按 [T12 参考范围决定](../plan-p1.md#p1-t12)保留技术依据，不再追求原作者全流程或其他角色接入。
[当前指法与踏板工作](../plan-p1.md#p1-t25)可借鉴占键与续声分开记账，不使用上游选指或早松代替本项目的整曲验收，不恢复动作研究。
将来获准做动作对照时，固定同谱、同指、机械事件及踏板钟，验实际键回程及连续触键，不能以配对表或二值键状态代替。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
