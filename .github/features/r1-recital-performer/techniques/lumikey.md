# Lumikey · 小型 Transformer 指法预测

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原模型与约束解码；仅离散指法审计通过。

## 技术原理

将指法视为五类概率预测；学习 token、前视、logits、ONNX 推理与约束解码。模型偏好不等于同指占位、跨度和持键合法性。

- [官方项目](https://github.com/lumikey/piano-fingering-model)

## 复现与实际结果

### 版本、输入及实验条件

npm 0.3.0，作者 commit `2c1a7806f723f12de35c7f232e452c159e4b4783`；左右 ONNX 小型 Transformer，ORT 1.32.0 CPU。冻结 candidate7 455 音、157 踏板、原手别、物理释放及唯一 id；原每音五 logits。npm MIT 不覆盖训练数据。

### 实际结果、反例与限制

原音阶 1-2-3-1-2-3-4-5 通过。直接 argmax 改 178 音，12 条机械审计问题（8 活动指、1 同起音交叉、3 机械换指）。455×5 变量的 MILP，374 排斥对、165 顺序对、2490 约束，最大 logit 解仅改原预测 3 音，三个优化策略 Swift 审计均零问题，约 37–40 ms；锁原 G2 L4 的策略亦零问题。冻结自回归历史未重新推理，不能称指法准确率或实际触键提升。

### 复现入口与原件

[原 argmax 与 Swift 审计报告](../research/2026-12-06/neural-fingering-lumikey-0.3.0/current455-20261208.md)、[原始预测和审计包](../research/2026-12-06/neural-fingering-lumikey-0.3.0/current455-20261208-evidence.zip) 保留原权重身份、输入 sidecar、原 Swift audit、构建失败与直接链接恢复。第二轮 [第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 保存 lumikey_constrained.py、lumikey-constrained-result.json、四次完整审计；原命令：`.build/r1-external-candidates-20261209/venv/bin/python .build/r1-external-candidates-20261209/round2/lumikey_constrained.py`，先核对 manifest 的冻结 auditor 及音乐 SHA。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

改变已选指法后重新计算历史概率，比较合法率和多曲泛化；实际用同版自由腕与指尖模型验证可达性和连续性。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
