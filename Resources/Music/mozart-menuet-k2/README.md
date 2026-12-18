# Mozart · F 大调小步舞曲 K. 2

App 仍使用 [Noctave / Mutopia 原谱](mozart-menuet-k2.musicxml)（CC0 1.0）及同目录的演奏计划。三条对照动作共用这份谱、Rain、钢琴及原生播放时钟（176 次击键，节目 54.545 秒）；不另存音轨或模型。

## 指法参考

| 版本 | 保留内容 |
| --- | --- |
| [Sophie Sauveterre 教学版](https://www.sophiesauveterre.com/minuet-in-f-w-a-mozart-fully-fingered-easy-piano/) | [作者提供的单页 PDF](https://www.sophiesauveterre.com/wp-content/uploads/Minuet-in-F-Major-Piano-Beginner-Mozart-Full-Score.pdf)原样保存在 `research-local/scores/sophie-sauveterre-2023.pdf`，供本机参照。作者允许免费传阅，要求署名，使用条款见[谱库](https://www.sophiesauveterre.com/sheet-music/)与[权利说明](https://www.sophiesauveterre.com/about/)；不将其纳入本项目的公开分发。 |
| [Trinity Grade 1《Musical Knowledge》第 3 页](https://www.creativeguitarstudio.co.uk/uploads/3/0/4/2/30422380/musical_knowledge_for_website.pdf#page=3) | 已辨识为 Trinity College London 样题中的钢琴谱；只找到第三方托管，未确认同版官方 PDF 或再分发许可，故仅留出处。 |

按写定小节编号，第 14 小节左手三版均是 F3 自然音：Trinity 明印还原号（♮），Sophie 和 App 原谱未标临时记号。不要与第 9 小节的 F♯ 混淆。两份 PDF 仅供人工对照，不改变 App 的指法、谱面或播放。

## 本机动作对照

`research-local/index.json` 记录三条轨、原数据校验值、绑定的谱／演奏／舞台及取样证据：

| 已保存动作 | 时间范围 | 验收边界 |
| --- | --- | --- |
| HappyPianist Swift 完整数值轨 | 0–53.545 秒 | 覆盖最后一次琴键回程，保留未通过的样点；不补最后 1 秒节目尾。 |
| MIDI-to-PianoMotion 对照轨 | 0–54.533 秒 | 转到 Rain 的研究输出；上游省略了 3 个音的手部动作，并非逐音验收的整曲。 |
| R1 几何审查片段 | 0–2.432 秒 | 只覆盖所列短窗，不代表全曲或全过程无碰撞。 |

从仓库根目录运行 `open ".build/happypianist-k2-native-comparison/Happy Pianist - K2 Comparison.app"`，在「实验动作」→「演奏动作版本」切换。若清理过该 App，可用本目录动作恢复：在独立临时源目录下放入 `Resources/Music/mozart-menuet-k2/`，把原 MusicXML 和 `research-local/motions/` 的副本置于曲目目录，再用 `Tools/Build/install-recital-stage.py` 以该临时目录为 `--source-root`、仓库为 `--asset-root`、`Tools/Build/stage-rain-research.json` 为舞台配置，装配到单独复制的 Mac Debug App 后重新签名。不要将动作注册到默认构建。

本机目录不会进入 Git、正常构建或发布包。上游代码为 [AGPL-3.0](https://github.com/document97/midi-to-PianoMotion/tree/3a74ae9a6515be9e894b0bcea4be54fde25a2927)，保留的只是本机转接结果，不含上游执行代码、模型或场景，不据代码许可证推定动作可以再分发。
