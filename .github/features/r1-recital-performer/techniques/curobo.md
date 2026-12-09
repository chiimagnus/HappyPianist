# cuRobo · GPU 并行运动规划

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 完成固定版本源码核查；原库及 CPU 数学子模块均未执行。

## 技术原理

批量求解多初值 IK、碰撞代价和轨迹；学习 seed、碰撞距离、轨迹插值及时间参数化，区分算法与 CUDA 实现。

- [官方项目](https://github.com/NVlabs/curobo)

## 复现与实际结果

### 版本、输入及实验条件

固定 `8cc4de4641ec3d670a3a2035780f9af75f0cb233`。原 CPU 单点 cubic 样条 sample 存在，但构造和插值编译单元依赖 CUDA，原测试无设备返回 77；Python interpolate 要求 CUDA。

### 实际结果、反例与限制

源码推出均匀 cubic 内部 C2 不等于首尾静止 hold 连续：端点速度和加速度须匹配；TimeOpt 固定迭代及输入校验也需另核。原碰撞路径以球代理评估，非本项目全皮肤证书。无本机数值或性能结果。

### 复现入口与原件

[固定版本源码核查原件](../research/2026-12-07/native-performance/nvidia-source-review-20261208-evidence.zip)（含 nvidia-source-review.md、原源码 commit、Git blob/SHA-256 及失败/依赖记录；不重复复制可下载的作者源码）；原具体路径及 commit 见其中报告及 [12 月 9 日原始对照报告](../research/2026-12-07/native-performance/README.md#external-candidates-round2)。尚无已运行的复现命令。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

不建 CUDA 兼容层。独立复现固定控制点、时间律、端点 q/v/a 与非法输入的数学对照，标明非作者原测试；若环境支持再运行原套件。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
