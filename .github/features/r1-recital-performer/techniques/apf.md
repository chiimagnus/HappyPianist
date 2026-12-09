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
如果以后要比较离散指法，先确认权重与样例许可，再按 [T16](../plan-p1.md#p1-t16) 用多参考标签和机械占位作对照；只比较指法，不能把标签分数当演奏或模型已验收。
