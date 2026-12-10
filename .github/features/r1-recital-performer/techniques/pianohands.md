# PianoHands.jl · 钢琴左右手分配

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论：** 已在 Mac CPU 重放官方分手权重，不是原 Julia CLI。分手不等于指法或可演奏性；此版丢弃后续 MIDI 音轨、对松键不敏感，不能直接作为 R1 的默认分手器。

## 原理与边界

[官方预处理](https://raw.githubusercontent.com/JuliaMusic/PianoHands.jl/main/src/data_processing.jl) 从第一条有音符的音轨取得音符高和起音间隔，送入双向 GRU，输出左右手概率。模型不输入松键时间。官方 [仓库](https://github.com/JuliaMusic/PianoHands.jl) 标注 GPL-3.0；项目未采用代码或分发权重，也未导入训练数据。

## 本机对照 · 2026-12-10

读取 CLI 当前指定的 `model-0.92091.jld2` 全部 1,541 个参数，在 PyTorch 2.15 与独立 NumPy GRU 方程上执行同批合成 MIDI，概率最大差 1.79 × 10⁻⁷。未声称与 Lux 快速函数或 Julia MIDI 解析逐位相同。

| 最小夹具 | 官方权重重放 | 仅按 MIDI < 60 分手 |
| --- | ---: | ---: |
| 单轨、双手音域不重叠 | 与编写手别 10/12；一手同时获分 36 个半音跨度 | 12/12 |
| 同 12 个音拆为双轨 | 只读取首轨 6 音，读入部分 5/6 | 只在相同 6 音中比较为 6/6 |
| 双手交叉 10 音 | 3/10；仅提早松键，输入及全部概率完全不变 | 6/10 |

手别是夹具编写约定，不是唯一正确指法。36 半音是分配之后同时活动音符的区间，不是原生几何测试。

## 复核与采用条件

本机 `research/2026-12-07/native-performance/pianohands-20261210-evidence.zip` 内含脚本与读回，不随 Git 分发。用 [官方权重](https://raw.githubusercontent.com/JuliaMusic/PianoHands.jl/main/model/model-0.92091.jld2)（SHA-256 `d77db5c0ad9743284b5e06f35339c3b8f16e301fe16e463fa0b9b75ad804d5e2`），解压后运行 `python audit_pianohands.py model-0.92091.jld2 new-report.json`（需要 NumPy、PyTorch、h5py、mido）。

若后续将分手概率当建议，先保留所有音轨/松键，再用同谱机械可达性检查候选。没有手指、腕、全身轨迹或原生验收。
