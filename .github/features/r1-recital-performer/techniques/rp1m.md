# RP1M · 机器人钢琴演奏轨迹数据

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 只核数据入口与相关 OT 奖励；未获取完整数据或训练。

## 技术原理

数据集是示范轨迹，不是求解器。学习机器人自由度、状态动作空间、控制频率、曲谱来源及训练／测试划分。

- [官方项目](https://rp1m.github.io/)

## 复现与实际结果

### 版本、输入及实验条件

官方项目 [RP1M](https://rp1m.github.io/)；数据入口访问失败。当前 RoboPianist 原源码 OT 奖励函数按每帧指尖/目标匹配，非完整控制器。

### 实际结果、反例与限制

原 wheel 无 OT 方法（保留 AttributeError）；在同一真实 wheel task 状态调用固定作者源码，10/50 ms 对照非空目标奖励约 .00013–.154。无 RP1M 轨迹样本、数据许可确认或策略训练，不把奖励输出当复现数据集。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 的 robo_reference_projection.py、robo-reference-result.json、robo-reference-wheel-failure.log，复现执行见 [RoboPianist](robopianist.md)。[12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2) 保留数据入口失败。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

核实数据许可、文件和版本后用小样本检查轨迹字段、逐音与踏板时间、控制频率；再测人体可映射性，区分固定数据和生成策略。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
