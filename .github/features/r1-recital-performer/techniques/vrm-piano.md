# vrm-piano · 程序化钢琴动画

所属：[T12](../plan-p1.md#p1-t12) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行作者测试、示例与共同曲谱；未通过人体连续触键。

## 技术原理

MIDI→指法搜索→手腕和十指 IK→骨骼动画。学习 Viterbi／束搜索、两连杆 IK、每指弯曲求根。

- [官方项目](https://github.com/kaazu/vrm-piano)

## 复现与实际结果

### 版本、输入及实验条件

固定作者 commit `0ab712162f336f5d8e85218beddf01918736676e`、Node 25.9.0、原 VRM 示例、Helium；代码 MIT，VRM 示例有独立许可。真实链路是 Viterbi beam 300 → 手指占位及前瞻 → 腕目标 → 两连杆手臂 → 逐指求根。

### 实际结果、反例与限制

原 16 项测试通过；两例 235／222 音完整指法生成，原 miss 16／45、float 121／79，均 reach 0。当前 candidate7 保留 455 音原手别与指法、双结束时刻，原评估 5,959 帧：miss 58、float 244、reach 0；松键 626 个 note×frame 中 114 次槽位身份替换或空槽。仅保存少量骨姿态，不是全曲轨迹或皮肤结果。原 float 忽略下穿，零 reach 不代表无碰撞。

### 复现入口与原件

先恢复固定作者源码及原许可模型，在原目录执行 `node fingering/test.js`、`node expression/test.js`；原两曲 CLI 和 Helium evaluateFit 操作见 [作者测试与共同曲谱原报告](../research/2026-12-07/native-performance/vrm-piano-20261208.md)，原适配脚本和证据见 [VRM 同谱脚本和原始回执](../research/2026-12-07/native-performance/vrm-piano-candidate7-20261208-evidence.zip)。同谱固定 performance SHA-256 `8d7ca1ac5e5502566ffde6e848332d234892e7f21a1803a578b296c636cc93e3`；原物理释放与发声结束分别映射 fingerEnd/end，不补造踏板。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

把腕位、手指及原计时方法适配本项目实际骨架和有限键帽，输出全曲而不是三个时点，独立检查触点、持键、释放、明显穿越；之后复验皮肤。不直接采用原动画。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
