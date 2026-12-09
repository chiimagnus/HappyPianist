# R1 技术研究与复现

[T12–T14](../plan-p1.md#p1-t12) 的统一研究目录。每项技术只维护一个 Markdown：原理、官方来源、版本与输入、实际复现方法、结果、失败、尚缺证据及采用判据。未运行的技术明确记录真实阻塞及下一实验，不将文献阅读当作复现。

先以同版萨蒂整曲的双手、自由腕位及骨骼绑定指尖为研究初版，再根据误差迭代腕臂、身体、踏板与精细皮肤；初版不等于正式质量门。共同研究条件见 [T16](../plan-p1.md#p1-t16)，需求和进度分别由 [idea.md](../idea.md) 与 [todo.toml](../todo.toml) 维护。

既有历史报告、日志、脚本及原始回执仍保留在 [research](../research/README.md) 供审计及重跑；不在本目录另建资料、任务副本、日期分卷或符号链接。新的技术结论和复现步骤直接更新相应专题，只将确有必要的原始证据归档至 research。原始实验归档继续遵循仓库现有本地忽略策略；仅有 Git 检出时，复现所需历史原件须从本地归档恢复，不将缺少原件视为已完成复现。

## [T12 · 程序化钢琴演奏](../plan-p1.md#p1-t12)

| 技术 | 研究方向 |
| --- | --- |
| [vrm-piano](vrm-piano.md) | 完整程序化演奏 |
| [midi-to-PianoMotion](midi-to-pianomotion.md) | CPU 离线演奏 |

## [T13 · 运动学、接触与灵巧控制](../plan-p1.md#p1-t13)

| 技术 | 研究方向 |
| --- | --- |
| [MuJoCo](mujoco.md) | 物理仿真 |
| [mink](mink.md) | 微分 IK |
| [RoboPianist](robopianist.md) | 双手机器人控制 |
| [RP1M](rp1m.md) | 机器人轨迹数据 |
| [cuRobo](curobo.md) | GPU 并行规划 |
| [Isaac Lab](isaac-lab.md) | 机器人仿真与学习 |
| [SPIDER](spider.md) | 动作重定向与 MPC |
| [Dex Retargeting](dex-retargeting.md) | 双手骨点重定向 |
| [Pinocchio](pinocchio.md) | 刚体运动学 |
| [CasADi](casadi.md) | 自动微分与建模 |
| [IPOPT](ipopt.md) | 非线性优化求解 |
| [TrajOpt](trajopt.md) | 连续轨迹与避碰 |
| [IPC Toolkit](ipc-toolkit.md) | 网格连续碰撞 |

## [T14 · 学习型动作与专业演奏先验](../plan-p1.md#p1-t14)

| 技术 | 研究方向 |
| --- | --- |
| [PianoMime](pianomime.md) | 真人示范与模仿 |
| [MUSIC](music.md) | 逐曲学习的双手控制 |
| [PianoMotion10M](pianomotion10m.md) | 音频到手部动作 |
| [FürElise](furelise.md) | 真人手部动作与物理合成 |
| [Pianoid](pianoid.md) | 身体动作 |
| [Lumikey](lumikey.md) | 小型指法模型 |
| [APF](apf.md) | 学习型指法 |
| [PIG](pig.md) | 人工指法数据 |
| [PianoHands.jl](pianohands.md) | 左右手分配 |
| [SKY-Piano](sky-piano.md) | 真人动捕数据 |
| [MMIP](mmip.md) | 多乐器动捕数据 |
| [PianoFlow](pianoflow.md) | 双手连续生成 |
| [BACH](bach.md) | 关键姿态与重定向 |
| [VPT](vpt.md) | 连续琴键深度 |
| [自训练小型模型](self-training.md) | 沿用已有训练数据与方案 |

## 共同对照

[T16 · 系统级同条件实证](../plan-p1.md#p1-t16) 统一输入、指标、资源与采用边界；不另建研究状态表。每个专题维护真实复现过程、结果、失败、下一步和采用边界；原始证据可直接从专题链接核对。
