# Mozart · F 大调小步舞曲 K. 2

App 使用 [Noctave / Mutopia 原谱](mozart-menuet-k2.musicxml)（CC0 1.0）及同目录的演奏计划，提供 176 次击键与 54.545 秒节目，不内置人物动作。
下列动作和指法参考是历史本机对照，保存在 Git 忽略的 `.github/features/r1-recital-performer/research/local/music/mozart-menuet-k2/`。

## 指法参考

| 版本 | 保留内容 |
| --- | --- |
| [Sophie Sauveterre 教学版](https://www.sophiesauveterre.com/minuet-in-f-w-a-mozart-fully-fingered-easy-piano/) | [作者提供的单页 PDF](https://www.sophiesauveterre.com/wp-content/uploads/Minuet-in-F-Major-Piano-Beginner-Mozart-Full-Score.pdf)原样保存在 `scores/sophie-sauveterre-2023.pdf`，供本机参照。作者允许免费传阅，要求署名，使用条款见[谱库](https://www.sophiesauveterre.com/sheet-music/)与[权利说明](https://www.sophiesauveterre.com/about/)；不将其纳入本项目的公开分发。 |
| [Trinity Grade 1《Musical Knowledge》第 3 页](https://www.creativeguitarstudio.co.uk/uploads/3/0/4/2/30422380/musical_knowledge_for_website.pdf#page=3) | 从公开可下载的 Trinity College London 样题 PDF 提取该页，原样保存在 `scores/trinity-grade-1-k2-page-3.pdf`，供本机参照。 |

按写定小节编号，第 14 小节左手三版均是 F3 自然音：Trinity 明印还原号（♮），Sophie 和 App 原谱未标临时记号。不要与第 9 小节的 F♯ 混淆。两份 PDF 仅供人工对照，不改变 App 的指法、谱面或播放。

## 本机动作对照

`index.json` 记录三条轨、原数据校验值、绑定的谱／演奏／舞台及取样证据：

| 已保存动作 | 时间范围 | 验收边界 |
| --- | --- | --- |
| HappyPianist Swift 完整数值轨 | 0–53.545 秒 | 覆盖最后一次琴键回程，保留未通过的样点；不补最后 1 秒节目尾。 |
| MIDI-to-PianoMotion 对照轨 | 0–54.533 秒 | 转到 Rain 的研究输出；上游省略了 3 个音的手部动作，并非逐音验收的整曲。 |
| R1 几何审查片段 | 0–2.432 秒 | 只覆盖所列短窗，不代表全曲或全过程无碰撞。 |

旧 Study 包不再作为使用入口。动作不能靠改身份变成当前舞台的可用素材；只有真实同版、通过当前导入检查的动作才能播放。本机对照资料不纳入 Git。上游代码为 [AGPL-3.0](https://github.com/document97/midi-to-PianoMotion/tree/3a74ae9a6515be9e894b0bcea4be54fde25a2927)，保留的只是本机转接结果，不含上游执行代码、模型或场景，不据代码许可证推定动作可以再分发。
