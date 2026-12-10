# R1 技术研究与复现

[T12–T14](../plan-p1.md#p1-t12) 的统一研究目录。每项技术只维护一个 Markdown：原理、官方来源、版本与输入、实际复现方法、结果、失败、尚缺证据及采用判据。未运行的技术明确记录真实阻塞及下一实验，不将文献阅读当作复现。

先以同版萨蒂整曲的双手、自由腕位及骨骼绑定指尖为研究初版，再根据误差迭代腕臂、身体、踏板与精细皮肤；初版不等于正式质量门。共同研究条件见 [T16](../plan-p1.md#p1-t16)，需求和进度分别由 [idea.md](../idea.md) 与 [todo.toml](../todo.toml) 维护。

既有历史报告、日志、脚本及原始回执仍保留在 [research](../research/README.md) 供审计及重跑；不在本目录另建资料、任务副本、日期分卷或符号链接。新的技术结论和复现步骤直接更新相应专题，只将确有必要的原始证据归档至 research。原始实验归档继续遵循仓库现有本地忽略策略；仅有 Git 检出时，复现所需历史原件须从本地归档恢复，不将缺少原件视为已完成复现。

## [T12 · 程序化钢琴演奏](../plan-p1.md#p1-t12)

| 技术 | 研究方向 | 已有证据／主要缺口 |
| --- | --- | --- |
| [vrm-piano](vrm-piano.md) | 完整程序化演奏 | 原版实跑；同谱未越过接触门 |
| [midi-to-PianoMotion](midi-to-pianomotion.md) | CPU 离线演奏 | 原版几何实跑；Rig 骨链未接通 |

## [T13 · 运动学、接触与灵巧控制](../plan-p1.md#p1-t13)

| 技术 | 研究方向 | 已有证据／主要缺口 |
| --- | --- | --- |
| [MuJoCo](mujoco.md) | 物理仿真 | 原版 CPU 仿真、整曲刚体初版 |
| [mink](mink.md) | 微分 IK | 原版 CPU、同骨架 IK |
| [RoboPianist](robopianist.md) | 双手机器人控制 | 原版测试、固定控制与奖励 |
| [RP1M](rp1m.md) | 机器人轨迹数据 | 作者原始轨迹；同钟复算 |
| [cuRobo](curobo.md) | GPU 并行规划 | 源码；CUDA 阻塞原版运行 |
| [Isaac Lab](isaac-lab.md) | 机器人仿真与学习 | 源码；仿真依赖阻塞 |
| [SPIDER](spider.md) | 动作重定向与 MPC | 源码；未运行作者 MPC，许可待核 |
| [Dex Retargeting](dex-retargeting.md) | 双手骨点重定向 | 原版三种优化；离线骨架未通过 |
| [Pinocchio](pinocchio.md) | 刚体运动学 | 原版刚体 FK 与 Jacobian |
| [CasADi](casadi.md) | 自动微分与建模 | 原版数值实跑；局部几何 |
| [IPOPT](ipopt.md) | 非线性优化求解 | 原版求解；与 CasADi 同一次试验 |
| [TrajOpt](trajopt.md) | 连续轨迹与避碰 | 原版局部实跑；未测整段 |
| [IPC Toolkit](ipc-toolkit.md) | 网格连续碰撞 | 原版线性 CCD 正负控 |

## [T14 · 学习型动作与专业演奏先验](../plan-p1.md#p1-t14)

| 技术 | 研究方向 | 已有证据／主要缺口 |
| --- | --- | --- |
| [PianoMime](pianomime.md) | 真人示范与模仿 | 作者示范物理回放；未跑生成 |
| [MUSIC](music.md) | 逐曲学习的双手控制 | 原权重实跑；同曲对照，不泛化 |
| [PianoMotion10M](pianomotion10m.md) | 音频到手部动作 | 作者手形／MIDI；推理受体量和许可限制 |
| [FürElise](furelise.md) | 真人手部动作与物理合成 | 作者动作；未跑生成 |
| [Pianoid](pianoid.md) | 身体动作 | 作者动捕及生成片段；原下肢阶段实跑 |
| [Lumikey](lumikey.md) | 小型指法模型 | 原权重实跑；未证物理筛选收益 |
| [APF](apf.md) | 学习型指法 | 源码；APF 权重未核，其他方法另测 |
| [PIG](pig.md) | 人工指法数据 | 来源与许可；未读取受限数据 |
| [PianoHands.jl](pianohands.md) | 左右手分配 | 原权重 CPU 重放；非 Julia CLI |
| [SKY-Piano](sky-piano.md) | 真人动捕数据 | 作者同钟数据；无独立触键真值 |
| [MMIP](mmip.md) | 多乐器动捕数据 | 源码；无可读 FBX／MIDI 对 |
| [PianoFlow](pianoflow.md) | 双手连续生成 | 论文；无作者可执行发布 |
| [BACH](bach.md) | 关键姿态与重定向 | 论文；原动作与权重不公开 |
| [VPT](vpt.md) | 连续琴键深度 | 原权重实跑；不是手部动作 |
| [自训练小型模型](self-training.md) | 沿用已有训练数据与方案 | 暂停；不计入外部技术 |

## 共同对照

[T16 · 系统级同条件实证](../plan-p1.md#p1-t16) 统一输入、指标、资源与采用边界；表中只标已取得的证据和主要缺口，不替代 [Todo](../todo.toml)。**源码**不是运行，**作者产物**不是复跑生成，**原版实跑**只涵盖专题列出的阶段（包括单独标明的原权重重放）。这些外部技术均未以正式演出通过原生实机验收。
