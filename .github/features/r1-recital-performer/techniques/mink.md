# mink · 微分逆运动学与 QP

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原 CPU 测试和原骨架已知可达 IK；未证明实际键面连续运动。

## 技术原理

Jacobian 将关节速度映射到指尖速度；QP 在任务误差、正则项和约束之间选择局部增量。学习 FK、位置任务、关节限位及阻尼。

- [官方项目](https://github.com/kevinzakka/mink)

## 复现与实际结果

### 版本、输入及实验条件

MuJoCo 4.1.0、mink 1.4.0、DAQP；同源 61 骨／68 参数刚体投影五态；四组已知可达姿态，36 frame task，同时使用关节域。

### 实际结果、反例与限制

先前原 14 方法／15 DAQP 调用通过；本轮四组 IK 3–5 次迭代，最大位置误差 4.383e-8 m、角度 2.338e-7 rad、约 1.69–4.37 ms；无真实琴键、皮肤、速度或连续时序。输入本来可达不等于所有乐谱目标可达。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 中 `mink_same_rig.py`、`mink-same-rig-result.json` 和依赖版本。原命令（项目根目录）：`.build/r1-external-candidates-20261209/venv/bin/python .build/r1-external-candidates-20261209/round2/mink_same_rig.py`。归档 manifest 固定 q66 模型及原几何 SHA；恢复后使用独立输出位置。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

### 固定接触时钟：GMR、相对帧软目标和硬等式

[HOI-Retarget 固定源码](https://github.com/leggedrobotics/hoi-retarget/tree/b341dadde3fc745ef5ea606eaacbde9a0cbb916f) 保留输入的物体位姿、接触标记和锚点，但接触距离只是代价；
实际硬约束是窗口衔接、关节域和速度。本机缺 `pinocchio.casadi`，未运行该作者窗口优化，未取原数据。

改跑 [GMR 原 CPU 数值入口](https://github.com/YanjieZe/GMR/tree/25f56db79ac411258b377b6d4ccba0c8ff3372ac)（MIT）和 mink 1.4.0／DAQP 的独立对照。
同一 22 帧、20 ms/帧的合成移动物体夹具，8 帧应接触；共享姿态参考与物体位姿，mink 两版另共用速度限幅，独立按真标签验收：

- GMR 只看姿态，改松键标记不影响输出，8 个应接触帧的最大空隙 4.463 mm。mink 的相对帧软目标最坏 0.154 mm，正确同钟的硬等式 8/8 帧数值对齐。
- 提前松 60 ms 漏 3 帧；晚松 60 ms 多持 3 帧，即使所有正确持键帧都零误差。整段错后 60 ms 则漏 3 帧、多 3 帧。
- 当物体单帧额外移 40 mm、速度限幅只允许 7 mm，硬等式明确在第 8 帧失败；软目标继续输出全部帧，偏差达到 35.000 mm。

这只测一个运动学标记，不是指腹、实际力、穿键或原生验收。R1 的按、持、松身份应来自原谱时钟，连同禁触区间独立核查；不能从零拟合误差或成功退出反推时钟及真实接触。
本机忽略归档 `research/2026-12-07/native-performance/object-fixed-contact-clock-20261210-evidence.zip`
（SHA-256 `2129d3abf602e1c01546ba999d240c1c4c691f92874bf3812f8c370d1cc3866c`）含源码指纹、复算脚本和两次逐字一致的结果，不含第三方代码、人体或机器人资产。

## 下一步复现与采用判据

用固定局部指尖与有限键帽目标跑双手自由腕、和弦、持键换位及整曲；加入明显碰撞代理，和同输入 DLS/整窗方法独立比较。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
