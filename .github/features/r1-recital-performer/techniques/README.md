# R1 技术研究与复现

当前技术决策以 [Feature Plan](../plan-p1.md#algorithm-decision) 为准：Swift V2 联合规划、现有原生运动链及接触求解；[midi-to-PianoMotion](midi-to-pianomotion.md) 是唯一跨环节参考，[CasADi](casadi.md) + [IPOPT](ipopt.md) 是一组有界连续优化备选，不开启其它并行路线或自训练。

每项技术只维护一个专题，保留原理、来源、实际复现、关键结果、失败与采用条件。以下目录是历史参考，不是研发队列；专题中的下一步仅表示适用条件，不是当前指令。

## [T12 · 程序化演奏](../plan-p1.md#p1-t12)

- [vrm-piano](vrm-piano.md)
- [midi-to-PianoMotion](midi-to-pianomotion.md)
- [Hand-thesia / 3D Piano Animator](hand-thesia.md)（用户指定的离线诊断对照，未采用）

## [T13 · 运动学、接触与控制](../plan-p1.md#p1-t13)

- 运动学：[mink](mink.md)、[Pinocchio](pinocchio.md)、[Dex Retargeting](dex-retargeting.md)
- 优化与碰撞：[CasADi](casadi.md)、[IPOPT](ipopt.md)、[TrajOpt](trajopt.md)、[IPC Toolkit](ipc-toolkit.md)、[cuRobo](curobo.md)
- 仿真与控制：[MuJoCo](mujoco.md)、[RoboPianist](robopianist.md)、[RP1M](rp1m.md)、[Isaac Lab](isaac-lab.md)、[SPIDER](spider.md)

## [T14 · 学习型动作与演奏先验](../plan-p1.md#p1-t14)

- 手别与指法：[PianoHands.jl](pianohands.md)、[APF](apf.md)、[Lumikey](lumikey.md)、[PIG](pig.md)、[自训练研究（暂停）](self-training.md)
- 演奏与动作：[PianoMime](pianomime.md)、[MUSIC](music.md)、[PianoMotion10M](pianomotion10m.md)、[FürElise](furelise.md)、[Pianoid](pianoid.md)、[SKY-Piano](sky-piano.md)、[MMIP](mmip.md)、[PianoFlow](pianoflow.md)、[BACH](bach.md)、[VPT](vpt.md)

## 证据及维护

源码查阅、作者发布输出、原版实跑和 Rain 原生验收是不同证据层；未运行的方案不算复现。所有历史实测仅适用于记录的版本、输入与条件。现有路线出现明确瓶颈且同源验证条件齐备时，才按计划择一备选。

新技术结论直接更新所属专题，只将必要实测结果、失败反例、复现输入、来源许可和回执存入 [research](../research/README.md)。已被替代的资产、完整构建与测试包、重复快照、过时媒体和可重建中间产物不长期保留。归档后删除逐字节相同的工作副本；当前实验依赖与不可替代证据除外。历史路径与 SHA 仅标识当时的原件，不保证仍可恢复；缺件须重新验证，不得借历史结果宣称 Rain 演出通过。
