# Lumikey · 小型 Transformer 指法先验

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论：只保留离线候选实验，不依赖模型生成正式演奏轨道。** Lumikey 根据固定手别、音符及前后文给五个手指打分，不决定手别，也不保证持键、触键或腕部运动。物理约束和最终指法仍由项目验证。

## 实测与限制

- **约束解码。** npm 0.3.0，ORT 1.32.0 CPU。冻结萨蒂 455 个物理音与 157 个踏板事件，原贪心 12 条离散问题，约束重算每条自回归历史后为 0；巴赫片段为 6→0。整曲改 172 音反而增加骨点中位误差；加入原指法先验只改 22 音时，两个原本不到 0.09 mm 的起音仍恶化到约 45 mm。这两条全曲候选只有骨点对照，没有实际连续触键验收。
- **同候选排序。** 六个事前编写的压力片段、307 个同手别和时序候选全部通过现有 Swift 机械审计及联合规划。按每窗最多三个，确定性排序命中预先拟定指法 Top1/Top3 为 3/6、4/6；纯 Lumikey 为 2/6、3/6。同一确定性先验加学习分的探索性对照为 3/6、5/6。参考指法并非专家标注，六段未做动作验收，不能据此选型。
- **实际皮肤。** 萨蒂首个右手和弦（C7 见证）不用模型即可枚举 10 种离散合法组合。固定同一个原生关节范围，两个方法提名共四个姿势，依原指腹、有限键帽、法向、蒙皮和 88 键检查均失败（0/4）；确定性和学习 Top3 均 0/3。保留原计划不代表原动作通过。 [G2 同一时刻的原面正负对照](../research/2026-12-06/neural-fingering-lumikey-0.3.0/r1-ml-g2-gate-counterexample.zip) 进一步表明：相同指腹接触不能预测周边材料的避碰结果。

## 复现

[自回归与物理对照](../research/2026-12-06/neural-fingering-lumikey-0.3.0/r1-ml-comparison-evidence.zip) · [节制改指法负例](../research/2026-12-06/neural-fingering-lumikey-0.3.0/r1-ml-anchored-evidence.zip) · [同候选排序](../research/2026-12-06/neural-fingering-lumikey-0.3.0/r1-ml-matched-ranking-evidence.zip)。包中不分发第三方权重。早期原作者输出与冻结 logits 的对照仍在本机 `research/` 历史归档；复验所需身份与路径见证据包。

## 评估与使用边界

[作者 0.3.0 对应训练脚本](https://raw.githubusercontent.com/lumikey/piano-fingering-model/2c1a7806f723f12de35c7f232e452c159e4b4783/python/train.py) 在本地有 PIG 时合并，按音符行随机切分，并非按作品留出。[PIG 目录](https://beam.kisarazu.ac.jp/~saito/research/PianoFingeringDataset/List.pdf#page=6)含萨蒂同作品片段（143），不能证明它进入发布权重；萨蒂和未核对重叠的巴赫仅作集成回归。实际 npm 包标示 MIT，[PIG 数据](https://beam.kisarazu.ac.jp/saito/research/PianoFingeringDataset/)另有限制，不能据 npm 声明认定训练数据和权重已通过产品许可清查。

下一步先用现有几何门筛便宜的确定性候选；获取按作品隔离、多个演奏者标注且有真实指腹通过/拒绝的窗口后，再按同候选和预算评估排序是否省时间。采用判据见 [T16](../plan-p1.md#p1-t16)，状态在 [Todo](../todo.toml)。
