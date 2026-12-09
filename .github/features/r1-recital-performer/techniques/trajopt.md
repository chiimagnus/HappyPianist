# TrajOpt · 顺序凸优化与轨迹避碰

所属：[T13](../plan-p1.md#p1-t13) · [技术研究](README.md)

**研究结论（截至 2026-12-09）：** 已运行原 167 行线性化对照；尚未运行真实整段轨迹。

## 技术原理

在当前轨迹附近建立凸子问题并反复更新。学习顺序凸优化、信赖域、障碍距离与平滑代价；节点通过不代表中间路径通过。

- [官方项目](https://github.com/tesseract-robotics/trajopt)

## 复现与实际结果

### 版本、输入及实验条件

ARM64 `tesseract-robotics-nanobind==0.36.0.0rc1`、trajopt_ifopt、OSQPEigenSolver、TrustRegionSQPSolver；四初值 × 两配置，原 163 几何＋4 角域约束。旧 SWIG 0.35.0 有 Python.framework 动态链接缺口，未修改系统。

### 实际结果、反例与限制

8/8 收敛，最大差 8.89e-16 mrad，2.09–5.20 ms；省 F2 负控仍收敛却违反原清距 33.6454 µm。不是完整非线性人体轨迹，不能将局部耗时除以 IPOPT 整链时间。

### 复现入口与原件

[第二轮原始证据包](../research/2026-12-07/native-performance/external-candidates-round2-20261209-evidence.zip) 中 `trajopt_control.py`、`trajopt-result.json`、`deps-trajopt-venv.txt` 与安装失败日志。原命令：`.build/r1-external-candidates-20261209/round2/trajopt-venv/bin/python .build/r1-external-candidates-20261209/round2/trajopt_control.py`。

原始回执记录当时版本与条件。本次迁移整理没有重新运行该实验；对于未执行的候选，以下为待验证方案，不是已完成结果。

## 下一步复现与采用判据

在真实多时刻、同等相关自由度和质量门下测试重新线性化、约束恢复及换位中间路径；独立比较完整耗时。

共同条件见 [T16](../plan-p1.md#p1-t16)，正式需求见 [idea.md](../idea.md)；任务状态由 [Todo](../todo.toml) 维护。后续本技术的原理、复现、失败和采用判断直接更新本页，不另起平行报告。
