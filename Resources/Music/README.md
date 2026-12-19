# 内置乐曲

macOS 和 visionOS 使用同一份内置曲目。四首都可播放整曲音乐、琴键和乐谱，但包内没有人物动作。
App 的个人资源库默认空白；自己的 MusicXML／MXL、同版演奏归档和匹配动作由[资源库](../../docs/configuration.md#曲谱资源库)独立导入。

| 曲目 | 演奏数据时长 |
| --- | ---: |
| [萨蒂 · 第一号吉姆诺佩蒂](satie-gymnopedie-1/README.md)，演奏版、默认曲目 | 199.617 秒 |
| [巴赫 · C 大调前奏曲 BWV 846](bach-prelude-bwv846/bach-prelude-bwv846.musicxml) | 131.136 秒 |
| [布格缪勒 · 阿拉贝斯克 Op. 100 No. 2](burgmuller-op100-2/burgmuller-op100-2.musicxml) | 61.509 秒 |
| [莫扎特 · F 大调小步舞曲 K. 2](mozart-menuet-k2/README.md) | 54.545 秒 |

时长包含准备段和原生计划尾段。各版来源和许可见[署名](ATTRIBUTION.md)。
每曲仅保留一份用于播放的 MusicXML，以及同版 `recital/manifest.json`、`plan.json`、`performance.json`。
钢琴几何由 [Piano](../Piano/) 共用；声音与谱架预览由 App 从实际资料生成，不打包 MIDI、PDF、录音或实验动作。

## 测试与研究

- 萨蒂原谱与演奏版的记谱对照在[公共记谱夹具](../../Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/ReferenceScores/README.md)。原谱也是演奏版重建输入。
- [Petzold 原谱](../../Tools/Testing/Fixtures/petzold-menuet-bwv-anh114/petzold-menuet-bwv-anh114.musicxml)只用于曲谱预览测试；[布格缪勒 No. 1](../../.github/features/r1-recital-performer/research/2026-12-12/holdout/burgmuller-op100-1/README.md)是独立留出曲，未制作演奏。
- 已有本机 MIDI、对照用谱／PDF 与历史动作留在仓库内 Git 忽略的 `.github/features/r1-recital-performer/research/local/music/`。
  这些材料不自动装配或导入。实验动作须有同版人物、钢琴、曲谱及演奏计划，片段不等于整曲。

## 更新内置资源

按 [PerformanceExport](../../Tools/PerformanceExport/README.md#rebuild-the-reviewed-music-corpus) 重建并审核确实要发布的演奏资料。
新增、删除或移动正式曲目后，从仓库根目录刷新两端共用的 Xcode 清单：

```sh
python3 Tools/Build/install-recital-music.py --source-root "$PWD" --write-xcode-inputs
```
