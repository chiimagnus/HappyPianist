# RoboPianist · 强化学习双手钢琴基准

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行作者测试、固定动作、同谱目标与奖励；未训练任意曲目策略。

## 技术原理

策略根据状态和未来目标输出控制量，仿真产生键状态，奖励鼓励正确演奏。学习 observation、action、reward、policy；区分单曲训练和泛化。

- [官方项目](https://github.com/google-research/robopianist)

## 复现与实际结果

### 版本、输入及实验条件

原 repo commit `0d9736c64eba5faafdf214ed7d38d648ffbd5c7f`，wheel 1.0.10、MuJoCo 3.3.7；固定教程 158×45 动作，50 ms 控制步；代码 Apache-2.0，声音/模型/数据另核。

### 实际结果、反例与限制

作者测试 24 通过、1 原定跳过；固定动作回放 158 步、0.519 s，逐帧 TP259/FP28/FN36，F1 .8900，零动作 TP0/FN295。对原 455 音/157 踏板同谱，dt 10/50 ms 的目标投影 F1 .99650/.98309，额外键帧 444/437，踏板错帧各 156；首 5 s 零控制无正确键，目标投影不是演奏。旧 wheel 缺 OT 方法，调用固定当前原源码完成对照。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 的原测试日志、robo_policy_control.py、robo_reference_projection.py、robo-policy-result.json、robo-reference-result.json、deps-robo-venv.txt。原运行命令：

```sh
.build/r1-external-candidates-20261209/round2/robo-venv/bin/python .build/r1-external-candidates-20261209/round2/robo_policy_control.py
.build/r1-external-candidates-20261209/round2/robo-venv/bin/python .build/r1-external-candidates-20261209/round2/robo_reference_projection.py
.build/r1-external-candidates-20261209/round2/robo-venv/bin/python -m unittest -v robopianist.suite.tasks.piano_with_shadow_hands_test
```

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

确认合法预训练策略或训练样例；检验未知乐谱的键帧、时序和实际动作，然后人体骨架重定向。不把固定机器人动作复制到人物。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
