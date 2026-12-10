# Automatic Piano Fingering (APF) · 学习型自动指法

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论（2026-12-09）：** 已核对公开 ArLSTM／ArGNN 的模型输入；未下载或运行权重。两者不适合作为持键、松键或物理动作候选。

## 公开实现的输入

[官方仓库](https://github.com/PRamoneda/Automatic-Piano-Fingering) 固定 `d0d2f433c926be5e89540cbafe38bf43820ad2d2`。
[模型选择](https://github.com/PRamoneda/Automatic-Piano-Fingering/blob/d0d2f433c926be5e89540cbafe38bf43820ad2d2/choice_model.py#L83-L95) 为 ArLSTM 使用 `only_pitch`，为 ArGNN 使用 `emb_pitch` 和图编码器。
[两种嵌入](https://github.com/PRamoneda/Automatic-Piano-Fingering/blob/d0d2f433c926be5e89540cbafe38bf43820ad2d2/nns/common.py#L8-L25) 不使用时值；[图边](https://github.com/PRamoneda/Automatic-Piano-Fingering/blob/d0d2f433c926be5e89540cbafe38bf43820ad2d2/loader.py#L270-L299) 只依据同起音或下一起音，不使用松键。
因此保持音高、起音、手别和顺序不变，只让一次松键跨过下一音，两个分支实际使用的输入相同。这是源码结论，不是运行结果；不推广到源码内其他实验架构。

## 权利与采用边界

仓库代码为 MIT；发布权重的产品使用条款未单独确认。
[PIG](https://beam.kisarazu.ac.jp/saito/research/PianoFingeringDataset/) 和 [ThumbSet](https://zenodo.org/record/6433702) 的数据使用权限须另核。
[ThumbSet 的 Zenodo 条款](https://zenodo.org/records/6433702)实际限制登录申请和非营利学术用途，本轮不取用。比较 APF 权重前先核权重和样本许可，再按 [T16](../plan-p1.md#p1-t16) 比较。

## 真人编辑指法可否用作候选先验（2026-12-10）

不运行 APF。手读 Bach BWV 779 第 1–3 小节的[约 1840 年 Czerny 本](https://imslp.org/wiki/Inventions_BWV_772-786_(Bach,_Johann_Sebastian)#IMSLP63611)与 [Rochester 馆藏 Peters 本](https://hdl.handle.net/1802/39007)，只取印刷中落位明确的标记。两版共 14 个不同音符标记（11／9，重合 6 个均相同），不是两位独立演奏者，也不把没标的指法补成真值。按小节、谱表、拍位、音高对齐项目原谱；38 个书写音合成 37 次物理攻击，第三小节双谱表同拍 F4 只算一键。

| 同一 R1 事件、分手与时钟 | 命中标记 | Swift 离散审计 |
| --- | ---: | --- |
| 原确定性计划 | 5/14 | 通过 |
| 按任一版全量覆盖标记，其他指法不变 | 11/14、11/14 | 不通过（6、3 条报告） |
| 合并两版后一律覆盖 | 14/14 | 不通过（9 条报告，源于 3 组同指窗口） |
| 同一候选池、预算 3，优先满足标记 | 11/14、10/14、10/14 | 3/3 通过 |

筛选只在 9 个不一致的标记处取原指法或标记值，512 种留 64 种；同预算优先保持原计划为 5/14、6/14、6/14，亦 3/3 通过。典型硬套失败是右手 F4 后的 A4 都落到拇指，两键机械窗口仍重叠 80 ms。**可借编辑标记给候选排序，不应逐音硬覆盖原计划。** 这是同一批标记的拟合，不是盲测；没有重规划未标音、验证手腕或真实触键，不能据此判断哪版更好或不可演奏。

本机证据在 `research/2026-12-07/native-performance/editor-fingering-bwv779-20261210-evidence.zip`（不随 Git 分发，SHA-256 `ee61bbeb0aa87d81743b16cca9d8168d3615b4e219256a4a190c952323f62fe6`）。包内有参考页码、固定输入及二进制指纹、复算脚本和两轮逐字相同的审计摘要，不含谱本或权重。

## 轻量外部对照：AutoFingering 与 Kanma（2026-12-10）

[Jeong AutoFingering](https://github.com/thegreatkwanghyeon/autofingering/tree/b9b7f1081550ac29e6dd677802569cc7d65f979a) 是另一套 HMM。MIT 作者仓库的完整文件树和 [Releases](https://github.com/thegreatkwanghyeon/autofingering/releases) 没有发布参数；CLI 的 `--in-params` 要自备参数，另一入口需用 PIG 训练，本轮均未运行。[输入](https://github.com/thegreatkwanghyeon/autofingering/blob/b9b7f1081550ac29e6dd677802569cc7d65f979a/autofingering/sheetreader.py#L18-L50)按谱表展开同起音，按[音高和起音差](https://github.com/thegreatkwanghyeon/autofingering/blob/b9b7f1081550ac29e6dd677802569cc7d65f979a/autofingering/hand.py#L37-L72)分手解码；不读物理松键或双手互让。

实际运行 [Kanma 1.0.0](https://github.com/Kanma/piano_fingering/tree/88963cad52bb3c16438d69f600830a6d43d923ce) 原版的逐手动态图搜索，不是机器学习。Mac Python 标准库，作者测试 17/17。预测不读上节的编辑标记，依旧只替换 BWV 779 同一窗的 37 个指码，后续和时钟不变：

| 送入作者算法的范围 | 修改目标窗 | 后验匹配标记 | Swift 离散审计 |
| --- | ---: | ---: | --- |
| 项目基线（未调用） | 0 | 5/14 | 通过 |
| 只看第 1–3 小节 | 21/37 | 6/14 | 不通过 |
| 看完整乐谱，只回填前 3 小节 | 18/37 | 6/14 | 通过 |

短窗末 G3 与下小节 F3 抢同一左小指，机械窗口重叠 80 ms；整谱上下文改变目标窗 8 个输出，但没有增加编辑标记命中。另一同音、同起音的 R1 对照让 C4 物理松键相差 108 ms，E4 起音落在不同持键状态，作者输出仍完全相同。因此不采用为默认指法或持键规划；这也不是全谱或真实触键验收。Python 移植标 MIT，但署名的 [Performer 上游](https://github.com/blakewest/performer/blob/master/package.json)许可字段为 `Private`，正式复用前仍需澄清。

本机 `research/2026-12-07/native-performance/kanma-fingering-bwv779-20261210-evidence.zip`（不随 Git 分发，SHA-256 `c57fd41c4449f8f530f95ab85be29dbae8c29f6e6a1819ac9d07bf35c444aa84`）含源版本、盲输出、两轮都一致的审计和复算脚本，不含第三方源、原谱或权重。

## PianoPlayer：时值不是占指锁（2026-12-10）

实跑 [Marco Musy 的 PianoPlayer 3.0.1](https://github.com/marcomusy/pianoplayer/releases/tag/3.0.1)（MIT，固定 `3fa076a7`）的原 `Hand.generate`，不是 ML，也未跑完整 CLI。和完全不输入时值的 Kanma 不同，PianoPlayer [确实读取时值](https://github.com/marcomusy/pianoplayer/blob/3fa076a7c3afefd736e6ffb6b60f3b7a793a1ba7/pianoplayer/hand.py#L228-L246)，但用于相邻音的固定阈值；它没有把此前仍按住的键与手指绑定到松键。

新一小节四音，用原 Swift 导出固定双手、力度、谱面和秒钟，只延后右手 C5 松键 320→780 ms。左手原样；右手 C5/G5/D5 实测指序：

| 来源 | 短持键 | 长持键 |
| --- | --- | --- |
| R1 原规划 | 1/2/1，通过 | 1/4/3，通过 |
| PianoPlayer 原 MIDI 键位 | 1/5/1，通过 | 1/5/1，拇指机械窗冲突 210 ms |
| PianoPlayer 原谱面键位 | 1/5/2，通过 | 1/5/2，通过 |

默认与显式深度 5 结果一致；同一种键位中，改变松键不改作者指序及代价。谱面映射这次恰好避开冲突，不是它正确跟踪了占指。不能替代 R1 的持键规划；代价如用来提候选，也须先保留完整机械门。

本机 `research/2026-12-07/native-performance/pianoplayer-held-key-20261210-evidence.zip`（不随 Git 分发，SHA-256 `9c45b9f1df04ba43679c0a8e7d5fd8a6bc5cb5800fba264b3926a85330459899`）保留生成器、版本和复验命令。两轮各 10 份离散审计逐字一致，不是实际触键或全曲通过。
