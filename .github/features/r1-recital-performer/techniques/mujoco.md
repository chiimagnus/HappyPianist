# MuJoCo · 刚体动力学与接触模拟

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行 CPU 批量仿真、同源刚体适配和独立整曲骨点研究初版；未完成正式动作。

## 技术原理

状态由位置、速度和控制输入组成；仿真器积分动力学并求解接触。先学习 MJCF、joint、site、geom、actuator，区分直接运动学和施力控制。

- [官方项目](https://github.com/google-deepmind/mujoco)

## 复现与实际结果

### 版本、输入及实验条件

MuJoCo core 4.1.0；先合成单键 hinge，后在 [mink](mink.md) 中按原 61 骨、68 参数重建刚体树。整曲研究初版另用 MuJoCo 刚体运动学与有界 DLS、自由腕与后续肩肘几何协调；同源琴体、当前人物与原 455 音。

### 实际结果、反例与限制

批量 32 世界 × 50 步，1/4 线程与串行 qpos/qvel 逐位一致。另已完成同版萨蒂 199.6167 s、6818 时间点（30 Hz 加机械边界）、455/455 击键候选，约 53.96 s。击键误差中位 2.215 mm、P95 39.425 mm、最大 90.417 mm；226/455 ≤2 mm，260/455 ≤5 mm，180/455 所有有效接触样本 ≤5 mm。最大接触误差 164.903 mm。13636 腕位父链 FK 独立复核 <.001 mm，只是几何连接。无完整真实皮肤、碰撞、踏板脚部和原生验收；不将覆盖率当成功率。

### 复现入口与原件

批量正负对照见 [第一轮几何实验证据包](../research/2026-12-07/native-performance/geometry-external-candidates-20261209-evidence.zip)；同源 IK 见 [第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip)（与 mink 共用）。整曲初版见 [整曲骨点初版证据包](../research/2026-12-07/native-performance/bone-firstpass-20261209-evidence.zip) 内 generate.py、receipt.json、note-errors.json 和 verification.json。原入口从项目根目录：`.build/r1-external-candidates-20261209/venv/bin/python .build/r1-bone-firstpass-20261209/generate.py`。先核对归档输入和当前版本，活动目录可能由其他开发任务使用，不覆盖。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

以逐音最大误差定位腕位、手型、前瞻、连续时序的失败；对照 mink、整窗优化及现有 Swift，不从合成 batch 推导原生倍率。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
