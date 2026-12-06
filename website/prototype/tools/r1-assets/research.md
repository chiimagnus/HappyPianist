# R1 钢琴动作资源调查

核对日期：2026-12-05。读者：决定 HappyPianist 下一阶段动作来源的开发者。

12 月 5 日的初始调查只阅读作者官网、原作者仓库、论文及正式数据记录，未下载动作数据或模型权重。
12 月 6 日增加了公开 Lumikey 指法权重的本地推理实验，见下文；未下载受限训练数据。
下文的计算耗时是作者报告，不是本机实测；采集帧率、控制频率和推理延迟分开记录。

## 当前判断

R1 继续使用同一份演奏计划驱动声音、物理松键、琴键和人物接触。
这些研究资源能帮助改善指法或自然动作，但没有一个已经证明能够直接替代现有完整链路。

下一轮最值得单独验证的是 **Pianoid 的离线身体动作**：
代码许可较清楚，有正式检查点发布，训练来源 MOSA 标示 CC BY 4.0。
它不提供手指动作，仍须保留逐音接触约束，并先确认检查点及全部运行依赖的许可。
PianoMotion10M、FürElise、PIG/ThumbSet、MMIP、SKY-Piano 的现成数据，
目前都不能直接作为可商用、可再分发的产品资产纳入仓库。

这是本项目的采用判断；没有把“数据有限制”一概解释为“所有训练权重当然继承同样许可”。
代码、权重、训练数据、人物网格和输出分别核对，缺少明确授权时不替作者补充许可。

## 资源对照

| 资源 | 能提供什么 | 代码 | 权重或可执行模型 | 数据与采用边界 |
| --- | --- | --- | --- | --- |
| [PianoMotion10M][pm-repo] | 钢琴音频到双手动作；网络视频重建数据 | Apache-2.0 | 作者已发布检查点；HF 模型卡无独立许可声明 | 项目页 CC BY-NC 4.0，Zenodo v1 却为 CC BY-NC-ND 4.0；存在冲突，见下文。MANO 另有许可 |
| [RoboPianist][robo-repo] | MuJoCo 中双机器人手的接触控制与评测 | 主仓库和[作者 RL 仓库][robo-rl] Apache-2.0；第三方模型、音源分别授权 | 官方公开训练代码；本轮未核实一个可泛化到任意曲目的独立人体模型权重包 | [官方明确不能再分发 PIG][robo-dataset]。机器人骨架、控制器不能直接当人体动画 |
| [PIG][pig] / [APF][apf] | PIG 是逐音指法；APF 是 ArLSTM/ArGNN 指法推断 | APF 仓库 MIT | APF 的 models 目录提供预训练模型；README 未单列权重授权 | PIG 仅非营利学术用途；APF 的另一训练来源 ThumbSet 同样限制。代码可参考，现成训练产物采用前须厘清条款 |
| [FürElise][elise-page] | 双手三维运动、同步 MIDI；扩散、检索与物理策略组合 | 官方仍标“Code (To be released)”；数据中的可视化脚本不等于完整训练/推理代码 | 本轮未找到作者已正式发布的完整模型权重入口 | [HF 数据卡][elise-data]为 CC BY-NC 4.0；MANO 参数另须核对其来源许可 |
| [MMIP][mmip-page] | 身体、手指、脸部动作及同步音频/MIDI；含钢琴、吉他、鼓 | 作者链接了 UE MIDI 和网页 FBX 播放器；本轮未确认通用代码许可 | 数据集与播放工具，不是 MIDI 到新动作的生成模型 | 数据官网 CC BY-NC-SA 4.0，商业用途需另行联系；不能把示例人物资产视作随数据自由授权 |
| [SKY-Piano][sky-repo] | 实测手部/身体、MusicXML、MIDI、带不确定性标记的指法；数据处理工具 | MIT，LICENSE 明确只覆盖代码 | Tier C 指法填补模型使用 SKY 与 PIG；Tipiano 微调基线尚未发布 | 数据 CC BY-NC-ND 4.0，另有研究用途补充许可；允许商业机构做合规研究，不等于允许商业产品再分发 |
| [Pianoid][pianoid-repo] | MIDI 到 26 关节身体运动，包含手腕、躯干、肘和下肢 | MIT；vendor 内第三方代码保留各自许可 | v1.0.0 发布检查点；README 称压缩包约 188 MB，未单列权重许可 | MOSA 正式记录为 CC BY 4.0，但文件访问受限；不含手指运动，也没有证明足部会跟随 CC64 |

## PianoMotion10M：许可差异必须保留

| 正式来源 | 本次实际看到的文字或字段 | 能确定什么 |
| --- | --- | --- |
| [项目页 Copyright][pm-page] | “published under the CC BY-NC 4.0 International License” | 作者网页将数据集和 benchmark 标作 NC |
| [Zenodo 正式记录][pm-data] | “Creative Commons Attribution Non Commercial No Derivatives 4.0 International” | DOI `10.5281/zenodo.13297386`、版本 `v1`、公布日期 2024-06-01，正式下载记录多了 ND |
| [代码 LICENSE][pm-license] | Apache License, Version 2.0 | 代码仓库的许可；不能拿来覆盖独立数据记录 |
| [仓库 README][pm-repo] | “Checkpoints of our experiment are released here!” | 2025-03-20 的发布信息指向下面的 **模型** 仓库；数据仍链接 Drive、Hyper.ai、Zenodo |
| [HF 模型卡][pm-model] | “YAML Metadata Warning:empty or missing yaml metadata in repo card” | 官方链接是 `agnJason/PianoMotion_models`，不是 HF dataset card；raw README 无许可 front matter，公开 API 的 `cardData` 为 null |

HF 模型仓库本次核对的 revision：
`de146178457a4f4d262f4f4492597d5fdf76dd23`。
没有从作者 README 找到另一份官方 HF 数据卡，因此不把模型卡冒充数据许可。
项目页页脚的网站模板许可同样不覆盖数据集。

**采用结论：** NC 与 NC-ND 都不支持直接纳入可商用再分发资产；
ND 差异影响派生数据的使用方式，必须在具体采用前由作者澄清，不能自行选宽松版本。
本轮未下载数据，也未尝试绕过任何访问限制。

[安装文档][pm-install]还要求单独取得 MANO_RIGHT.pkl，并使用 PyTorch/CUDA 及 HuBERT 或 Wav2Vec2。
[MANO 正式许可][mano]限制其默认授权下的商业使用和再分发。
这层限制不会因外层 Python 代码是 Apache-2.0 自动消失。

## 运行条件：哪些数字有证据

| 资源 | 作者报告或公开实现 | 对 HappyPianist 的含义 |
| --- | --- | --- |
| PianoMotion10M | 官方 README 报告实验使用单张 RTX 3090 Ti；训练/推理文档是 Python/PyTorch 批处理；本轮未找到 Apple 设备或浏览器逐帧延迟 | 不能从演示视频或 GPU 型号推导实时能力。可在许可解决后评估离线动作候选 |
| RoboPianist | 公开任务默认物理步长 5 ms、动作控制间隔 50 ms；论文附录报告单任务单种子的训练和评估平均约 5 小时，所在机器同时最多跑 8 个任务 | 20 Hz 是控制配置，不是性能测试。作者有 [MuJoCo WASM + Three.js 演示][robo-demo]，但它不证明任意新曲目、人体重定向和最终设备延迟 |
| PIG/APF | APF 提供 PyTorch 模型与 beam search；README 未报告目标设备的延迟/内存 | 指法标签仍需转成物理接触、完整手运动，并验证和弦可达性；不会直接生成可用人物动作 |
| FürElise | 论文 v1：扩散模型在两张 A5000 上约训练 1 天；每个测试曲段的 RL 策略在单张 A5000 上训练约 1–3 天；测试片段 14.4–28.94 秒 | 这是训练成本，不能当推理延迟。数据以 59.94 fps 保存也不代表实时生成；当前不适合当 R1 即插即用依赖 |
| MMIP | 发布的是已有演奏记录和同步 FBX/音频播放器；无该数据集自身的生成模型推理指标 | 可以研究重定向方法，但播放已有 FBX 与为任意乐谱生成动作是不同能力 |
| SKY-Piano | 120 Hz 是动捕采集频率；网页浏览器以降采样流展示数据；SAITS 填补和 Tier C 训练需要 GPU | 数据管线依赖特定采集协议与未公开原始记录，作者明确其不是通用框架；没有目标设备端到端生成延迟证据 |
| Pianoid | README：约 15 分钟预处理，完整基准推理约 10–20 分钟/单 GPU，已在 A6000 复现；Stage 2 使用 DDIM-45；从头训练约 3–5 天 | 是整套基准的耗时，不能除以片段数冒充实时延迟。优先离线导出身体轨道，再做确定性播放，仍需独立测冷启动/显存/单曲耗时 |

运行信息来源：
[PianoMotion10M 训练与推理说明][pm-run]、
[RoboPianist 任务配置][robo-timestep]与[论文附录 D][robo-paper]、
[FürElise 论文 §5.1][elise-paper]、
[SKY 仓库 README][sky-repo]、
[Pianoid 仓库 README][pianoid-repo]。
本轮没有把其他论文的训练时间移植到这些项目上。

## 值得借鉴的部分与尚未解决的边界

### 指法与接触

PIG 有 150 首/片段和 309 份指法，说明同一乐谱可以有多个合理解；
APF 在 ThumbSet 训练后使用 PIG 微调，不能把一个预测标签当唯一正确答案。
[ThumbSet 正式记录][thumbset]明确是非营利学术使用，并提醒来源标注噪声和编辑者差异。

FürElise 论文也明确指出：扩散生成的手可能浮在琴键上或触错键，
所以还引入检索和物理控制来修正接触。
其演示的视觉自然度不能代替逐音接触验证。[来源][elise-paper]

**工程判断：** 将来引入模型，也应只产生动作候选。
先通过同一份音符 occurrence、物理 release、踏板与键盘坐标验证，再驱动人物。
模型不得反向改写谱面或制造演奏事实。

### 小型指法模型实测（2026-12-06）

[Lumikey 指法模型](https://github.com/lumikey/piano-fingering-model) 的 npm 0.3.0 包标示 MIT，
内含左右手各约 489 KiB 的 ONNX Transformer。模型参数约 10 万/手；需要外部手别输入，不解决左右手分配。
另可对照 [PianoHands.jl](https://github.com/JuliaMusic/PianoHands.jl) 的双向 GRU 分手实现和 APF 指法预测，
但本轮只实际运行 Lumikey，不声称其他模型已经验收。

隔离实验沿用原包 `predictFingerings` 的编码、历史状态、前视和解码实现，
借助本机缓存的 ONNX Runtime 1.32.0 CPUExecutionProvider 执行原始权重；未接入 App 或修改正式指法。
首次 npm 原生运行时安装及 Python 1.23.2 下载超时，改用已缓存版本成功。
保持原手别、音高、音符时间与释放时间，比较同一手指在不同键上的机械占位重叠对数。
耗时为一次推理（含本地进程通信，不含模型启动），不是设备端 benchmark。

| 输入 | 物理音 | 改变指法 | 原规划冲突对 | Lumikey 冲突对 | 推理耗时 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 萨蒂 P0 / v4 | 455 | 147 | 0 | 3 | 148 ms |
| 萨蒂联合规划 v5 | 455 | 141 | 0 | 3 | 215 ms |
| The Awesome Piano（28 小节） | 291 | 161 | 0 | 2 | 111 ms |
| Goldberg 第一小节 | 17 | 5 | 0 | 0 | 5 ms |

C 大调右手上行音阶（首音固定拇指）预测 1–2–3–1–2–3–4–5。
曲目无显式指法标签；指法差异不是准确率，零占位冲突也不证明自然或可达。
结果支持把神经网络作为指法候选或排序依据，而不是直接替换机械约束。
后续用同一通用分手/指法规划器检验候选，在完整真实多曲目上比较可行率、自然度和计算时间；
不因单曲成功而宣称泛化，确认权重和训练来源许可后才考虑商业采用。

实际报告、模型及输入 SHA-256、逐音结果、冲突对、推理脚本原先生成于
`.build/R1Review/2026-12-06/neural-fingering-lumikey-0.3.0/`；
本机已归档到 `.github/features/r1-recital-performer/research/2026-12-06/neural-fingering-lumikey-0.3.0/`，
包含 `receipt.json`、`compare.mjs` 和 `bridge.py`，不依赖 Build 保留。权重未进入 Git。

**自训练可行性。** 2026-12-06 核对 Lumikey 仓库六个公开 NPZ（约 82.04 MB）、PyTorch 检查点与训练脚本。
仓库根目录未提供独立数据许可；PIG 原始许可限制非营利学术用途，基础和音阶数据的权利需核对。
[训练源码](https://github.com/lumikey/piano-fingering-model/blob/main/python/train.py)按样本随机划分，存在同曲样本跨集合风险。
可调查 [PDMX](https://zenodo.org/records/15571083)（CC BY 4.0）的授权无冲突子集，筛选真实指法标注，
结合自主生成和获授权的标注训练；详细数据与按曲目分组评估方案位于上述本机 Feature 的 `research/training-data.md`。
尚未下载训练数据或开始训练，不把公开文件等同商业授权。

### SKY-Piano 的数据来源不能隐藏

[作者 LICENSE][sky-license]明确 MIT 仅用于代码。
数据的研究用途补充许可需以完整数据协议为准；
本次[公开项目页][sky-page]和仓库可读，但 [HF 数据卡][sky-data]对应的原始 README 请求返回 401，
因此没有假装已完整读取 gated 数据协议。

仓库记录 Tier C 使用 SKY 的几何标签与 **PIG** 混合训练；
也明确 Tipiano 微调基线尚未随仓库发布。
不能把这一路权重当作不依赖受限数据的新替代品。

### Pianoid 适合身体表达，不是手指替代

[v1.0.0 发布页][pianoid-release]确实列出公开代码和训练检查点，
发布对应短提交为 `8c79b45`。
README 与 [LICENSE][pianoid-license]明确了代码 MIT，第三方 vendor 保留各自许可；
本轮未下载权重压缩包，也没有看到单独的权重授权说明，
所以还不能作“所有权重均可随产品分发”的结论。

模型由手腕、身体主干、肘、下肢四阶段组成。
MOSA 的该输入表示从音符标注重建 MIDI，缺少逐音 velocity。
即使身体动画通过审美验收，也仍需单独保留力度、手指触键和踏板脚部事实。
[MOSA 正式记录][mosa]是 CC BY 4.0，但下载需申请；本轮未申请。

### MMIP 示例代码与人物不是同一资产

[UE 播放器 README][mmip-midi]只清楚列出了钢琴、鼓等第三方模型的 CC BY attribution。
[网页播放器 README][mmip-viewer]提供 FBX 与音频同步播放说明。
两者本次在 `main/LICENSE` 都返回 404，
这只能支持“尚未确认代码许可”，不能据此断言作者绝对没有其他授权渠道。

MMIP 数据官网明确[商业授权联系方式][mmip-license]。
示例中使用的 Rokoko 人物也应查其自身授权，不因动作记录公开而自动可再分发。

## 后续采用顺序

1. **完成当前 R1 真实验证。** 先通过采样音频、完整乐曲、全部触键和松键、踏板、暂停/变速/seek 的统一时序验收。
2. **单独验证 Pianoid 离线身体轨道。** 先确认检查点和依赖的授权范围；只使用获准输入，测实际单曲耗时与重定向质量。
3. **需要真实动捕时再谈数据授权。** 优先可明确取得商用权限的自录、委托录制或单独授权；不把 NC/ND 数据悄悄放进 public 目录。
4. **模型采用必须有结果对照。** 对同一曲目比较错键、漏触、接触误差、穿模、运动速度和关节角度，审美评价另做；所有未知标签保留原因。

## 官方来源

[pm-repo]: https://github.com/agnJason/PianoMotion10M
[pm-page]: https://agnjason.github.io/PianoMotion-page/
[pm-data]: https://zenodo.org/records/13297386
[pm-license]: https://github.com/agnJason/PianoMotion10M/blob/master/LICENSE
[pm-model]: https://huggingface.co/agnJason/PianoMotion_models
[pm-install]: https://github.com/agnJason/PianoMotion10M/blob/master/docs/install.md
[pm-run]: https://github.com/agnJason/PianoMotion10M/blob/master/docs/train_eval.md
[mano]: https://mano.is.tue.mpg.de/license.html
[robo-repo]: https://github.com/google-research/robopianist
[robo-rl]: https://github.com/kevinzakka/robopianist-rl
[robo-dataset]: https://github.com/google-research/robopianist/blob/main/docs/dataset.md
[robo-timestep]: https://github.com/google-research/robopianist/blob/main/robopianist/suite/tasks/base.py
[robo-paper]: https://xbpeng.github.io/projects/RoboPianist/RoboPianist_2023.pdf
[robo-demo]: https://kevinzakka.github.io/robopianist-demo/
[pig]: https://beam.kisarazu.ac.jp/saito/research/PianoFingeringDataset/
[apf]: https://github.com/PRamoneda/Automatic-Piano-Fingering
[thumbset]: https://zenodo.org/records/6433702
[elise-page]: https://for-elise.github.io/
[elise-data]: https://huggingface.co/datasets/rcwang/for_elise
[elise-paper]: https://arxiv.org/html/2410.05791v1
[mmip-page]: https://www.theodoroskyriakou.com/projects/mmip/index.html
[mmip-license]: https://mmip.cs.ucy.ac.cy/License.html
[mmip-midi]: https://github.com/tkyria06/UE_MIDI_Player
[mmip-viewer]: https://github.com/tkyria06/Web-Mocap-Visualizer
[sky-repo]: https://github.com/joonhyungbae/skypiano
[sky-page]: https://joonhyungbae.github.io/skypiano/
[sky-license]: https://github.com/joonhyungbae/skypiano/blob/main/LICENSE
[sky-data]: https://huggingface.co/datasets/SKY-Piano/SKY-Piano
[pianoid-repo]: https://github.com/joonhyungbae/pianoid
[pianoid-release]: https://github.com/joonhyungbae/pianoid/releases/tag/v1.0.0
[pianoid-license]: https://github.com/joonhyungbae/pianoid/blob/main/LICENSE
[mosa]: https://zenodo.org/records/11393449
