# 记谱专业对照曲谱

仅供测试，不属于 App 曲库。保留原始 MXL 与其中的署名；不包含用户私人曲谱。

| 曲谱 | 版本与来源 | 许可 | MXL SHA-256 |
| --- | --- | --- | --- |
| Bach, Invention No. 8, BWV 779 | [Noctave](https://noctavepiano.com/en/sheet-music/bach-invention-8/)，Noctave, d’après la saisie MuseScore de skantorizh (CC0) / jeu de données PDMX, CC BY 4.0；校对 Bach-Gesellschaft vol. 3, Carl Ferdinand Becker, 1853 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | 02ca9363ae1ab0fe4b8085ed5d27d1ad2c13f08739072735568df63941cdd9b0 |
| Chopin, Nocturne B. 49 | [Noctave](https://noctavepiano.com/en/sheet-music/chopin-nocturne-b49/)，MuseScore 5615774，经其他两份独立转录校对 | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | 9fc00b3a461e4794b0fbe1222bec86ede409da7ebc3521cba9cbfb5c22c6e7a5 |
| Chopin, Fantaisie-Impromptu Op. 66 | [Noctave](https://noctavepiano.com/en/sheet-music/chopin-fantaisie-impromptu-op66/)，Mutopia/Guy D. Lederfein，Herrmann Scholtz/Peters 版 | CC0 1.0 | 473077bcdcbde677247ff80fb9fd29bf4e318920132d3160ef36def870cedb30 |
| Debussy, Arabesque No. 1 | [Noctave](https://noctavepiano.com/en/sheet-music/debussy-arabesque-1/)，Mutopia/Keith OHara，Durand et Fils 1904 版 | CC0 1.0 | 8555ea96ae7cc0ddbbe6dba2eff3e476258d2dbc4b4bbc405b84171c36c6137a |

下载日期 2026-12-10。各文件的 MusicXML 4.0 schema 验证通过；来源和权利字段一致。原文件未修改。

`extreme.musicxml` 是本项目独立构造的三小节语义夹具：88 键边界、多谱表、同编号不同 scope 的发夹、跨系统 continue、niente 与 spread。仅用于语义/几何验证，不代表真实演奏曲目。


另有本项目原创、经冻结 MusicXML 4.0 schema 验证的语义夹具：

- `extended-noteheads.musicxml`：十种扩展标准符头和六种显式命名符头，独立制谱引擎对照。
- `note-semantics.musicxml`：特殊符头、微分音、提示升降号、装饰音、指法替换、延长记号、符杠 fan、连音组比例、倚音斜线、cue 与休止位置、非琶音。
- `direction-semantics.musicxml`：力度、速度括号、八度线、sostenuto 与 damper、踏板线式、双小节线、复合拍号、导航与隐藏延长记号。
- `grace-notation.musicxml`：上下符干、独立／连杠倚音、显式与缺省斜杠、隐藏音符、无符干及反复。
- `cue-notation.musicxml`：提示音静音、显式与缺省书写尺寸、可发声小音符、grace-cue、隐藏提示音、休止及反复。
- `tuplet-notation.musicxml`：图形数字隐藏、显式书写比例和附点时值单位独立于演奏比例，并在反复后保留。
- `nested-tuplet-notation.musicxml`：5:4 外层与独立的 3:2 内层、同侧／异侧／隐藏外层、整段反复；图形层级不随视口或演奏比例变化。
- `non-arpeggiate-notation.musicxml`：同谱表及跨谱表非琶音括号、同编号复用、临时记号、隐藏端点、孤端及反复。
- `fingering-notation.musicxml`：替换与备选指法、上下位置、隐藏及反复身份。
- `feathered-beam-notation.musicxml`：三层符杠的展开、收拢、中途转向、明确平行、恢复平行、次级 fan 声明及反复。原 `note-semantics.musicxml` 的单级符杠不添加虚构次级线。
- `cross-measure-beam-notation.musicxml`：两级显式符杠跨小节、跨谱表，隐藏的组首声明 fan；整段反复及平行／人为断组对照。
- `written-beam-notation.musicxml`：七级连续符杠与两个独立第八级钩、源 ID、冲突颜色及独立透明度。
- `single-tremolo-notation.musicxml`：0–8 道单音震音、无定量及显式 SMuFL 字形、隐藏、无符干、连杠和整段反复。
- `double-tremolo-notation.musicxml`：双音震音书写端点、同谱表/跨谱表、上下符干、整段反复。
- `articulation-notation.musicxml`：22 种奏法/呼吸/切断声明、显式上下位置、强重音方向、隐藏与整段反复。
- `extended-point-ornament-notation.musicxml`：长波音、历史装饰音、显式 SMuFL 名称（含未知名称）、上下位置及整段反复。
- `compound-ornament-notation.musicxml`：36 种波音修饰组合、8 种回旋音形状与延迟组合、辅助临时记号、整段反复。
- `note-line-notation.musicxml`：滑奏、滑音与延伸波形线，编号复用、跨谱表、线型、颜色、文字和整段反复。
- `ornament-accidental-notation.musicxml`：装饰音上下辅助临时记号、同一音符的不同装饰音归属、独立临时记号、尺寸和括号、隐藏及反复。

萨蒂原版与演奏版分别冻结为 `satie-gymnopedie-1.original.musicxml` 和 `satie-gymnopedie-1.performance.musicxml`，逐字复制同源 `Resources/Music/satie-gymnopedie-1/` 文件以供独立记谱测试；沿用[来源与 CC0 声明](../../../../../../../../Resources/Music/satie-gymnopedie-1/README.md)，保留两种版本的身份。原版 SHA-256 为 `d589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60`，演奏版为 `9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085`。它们不加入产品曲库，也不替代产品的演奏源文件。

完整 `NOTATION_REFERENCE_PROBE=1` 还需要四份原有私有冻结输入；通过 `NOTATION_FROZEN_SCORE_DIRECTORY` 指向实际数据目录，以原 SHA-256 查找。私有输入不复制到仓库夹具，缺少数据时按原断言失败，不当作跳过或通过。`NOTATION_SEMANTIC_RED=1` 中的两版萨蒂发夹比较仅用上述公共冻结夹具，可独立执行。原 source/control 参数、断言及研究产图开关保持；这些夹具不覆盖或放宽旧 golden。
