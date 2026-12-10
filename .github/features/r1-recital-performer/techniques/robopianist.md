# RoboPianist · 强化学习双手钢琴基准

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-10）：** 已运行作者测试和固定控制，另在 5 ms 物理步读回运动键面、致动后速度及仿真接触力。键已不激活，不代表手已离键。未训练任意曲目策略或验收人体接触。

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

原始回执保持当时版本与条件。下文复跑的是同一作者场景内一个新的接触观测窗口。

## F4 回程：键深、接触力和实际关节速度

用[作者《小星星》固定控制](https://github.com/google-research/robopianist/blob/0d9736c64eba5faafdf214ed7d38d648ffbd5c7f/tutorial.ipynb)与原双手、钢琴。取 39–59 控制步共 210 个 5 ms 子步，F4 在第 41 步起按、第 56 步从目标移除。两分支开始时完整积分状态相同，负控只关闭 F4 碰撞盒；原控制的激活输出逐步与已有归档一致。

- **运动键面：** 130 个稳定持键子步都有指定左拇指的顶面接触。把同一接触见证误投到静止琴键，法向坐标最多偏 **9.190 mm**。实际键坐标中，相对切向／法向速度峰值为 **36.80／6.88 mm/s**；8 处相对速度经独立有限差分复算，最大误差约 1.45 × 10⁻⁷ m/s。
- **实际速度：** 原版致动后的左手铰链速度，在 5 ms 末端采样峰值 **8.30 rad/s**，只读同一轨的 50 ms 末端只能看到 **4.35 rad/s**。这不是致动请求值、连续峰值或产品限值。
- **接触与松键：** 持键法向仿真力 **1.27–9.40 N**；错半音 F♯4 无力，关闭 F4 碰撞盒时目标键 210 个子步均无匹配力、控制帧无键深。原版目标松开后的 40 个子步有 **17 个**仍有力，其中原力已断后，在 +115 至 +135 ms 重现。第 57 步末激活已经关闭，键深仍有 31.1%，且之后仍再接触。这三种观测不能互相替代。

[MuJoCo 力接口](https://mujoco.readthedocs.io/en/3.3.7/APIreference/APIfunctions.html#mj-contactforce)读取的是重算于同一仿真状态的接触力；不把原步后的速度和未刷新求解缓存混成同一个时间。两轮逐字一致。本机忽略归档 `robopianist-moving-key-force-20261210-evidence.zip`（SHA-256 `fd90446bd739718452c361787b12281e9c6a0f1a20ede53f13133fe43c5c78c5`）含复算脚本和摘要，不含原控制或模型。仅是一只机器人手在一键上的仿真观测，无实琴传感器或原生演出通过结论。

## 下一步复现与采用判据

确认合法预训练策略或训练样例；检验未知乐谱的键帧、时序和实际动作，然后人体骨架重定向。不把固定机器人动作复制到人物。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
