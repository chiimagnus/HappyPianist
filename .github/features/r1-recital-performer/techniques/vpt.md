# VPT · 音频到连续琴键深度

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原模型整曲 CPU 推理；时序差异显著，无真实键深真值。

## 技术原理

将音频特征映射为琴键下压及回弹时间序列；声音并不唯一决定机械运动。学习时频特征、连续回归、时间对齐和匹配评价。

- [官方项目](https://github.com/tangjjbetsy/VPT)

## 复现与实际结果

### 版本、输入及实验条件

官方 `229c37201aa12cecf0c067a26f1f104b2d20db54`、[Zenodo 19682859](https://zenodo.org/records/19682859)，99,918,644 B checkpoint，SHA-256 `692541c8feb3fae45d9a23f03fba0d068887672a3f56fd8f1fe23694c0794002`。正式记录 CC BY4、包内 MIT，保留两声明，训练数据不公开。原 weights_only 加显式 NumPy 类型加载。

### 实际结果、反例与限制

203.659 秒原 WAV 预测 487 音，CPU 41.24 s；原 455 音同音高最大匹配 ±50/100/200 ms 分别 6/185/393；200 ms 余 62 漏配、94 多配，匹配中位提前 102.56 ms。另对机械 attackStart 的 ±50 ms 匹配 118。全静音原后处理 IndexError。不能把发声时间和机械开始的差异完全归因模型。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 的 vpt_control.py、vpt_timing_audit.py、vpt-full-result.json、vpt-timing-audit.json 和静音/首次加载失败。原命令：

```sh
.build/r1-external-candidates-20261209/round2/vpt-venv/bin/python .build/r1-external-candidates-20261209/round2/vpt_control.py --full
.build/r1-external-candidates-20261209/round2/vpt-venv/bin/python .build/r1-external-candidates-20261209/round2/vpt_timing_audit.py
```
原输入、模型、依赖身份见 manifest，原脚本做 48→16 kHz 单声道预处理。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

只在固定统一时钟下测试视觉键深先验，与实测键位深度对照；不更改谱面、物理事件或声音。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
