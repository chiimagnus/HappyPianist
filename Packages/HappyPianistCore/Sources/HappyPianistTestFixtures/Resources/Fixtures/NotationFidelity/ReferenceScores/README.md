# 记谱专业对照曲谱

仅供测试，不属于 App 曲库。保留原始 MXL 与其中的署名；不包含用户私人曲谱。

| 曲谱 | 版本与来源 | 许可 | MXL SHA-256 |
| --- | --- | --- | --- |
| Bach, Invention No. 8, BWV 779 | [Noctave](https://noctavepiano.com/en/sheet-music/bach-invention-8/)，Noctave, d’après la saisie MuseScore de skantorizh (CC0) / jeu de données PDMX, CC BY 4.0；校对 Bach-Gesellschaft vol. 3, Carl Ferdinand Becker, 1853 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | 02ca9363ae1ab0fe4b8085ed5d27d1ad2c13f08739072735568df63941cdd9b0 |
| Chopin, Nocturne B. 49 | [Noctave](https://noctavepiano.com/en/sheet-music/chopin-nocturne-b49/)，MuseScore 5615774，经其他两份独立转录校对 | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) | 9fc00b3a461e4794b0fbe1222bec86ede409da7ebc3521cba9cbfb5c22c6e7a5 |
| Chopin, Fantaisie-Impromptu Op. 66 | [Noctave](https://noctavepiano.com/en/sheet-music/chopin-fantaisie-impromptu-op66/)，Mutopia/Guy D. Lederfein，Herrmann Scholtz/Peters 版 | CC0 1.0 | 473077bcdcbde677247ff80fb9fd29bf4e318920132d3160ef36def870cedb30 |
| Debussy, Arabesque No. 1 | [Noctave](https://noctavepiano.com/en/sheet-music/debussy-arabesque-1/)，Mutopia/Keith OHara，Durand et Fils 1904 版 | CC0 1.0 | 8555ea96ae7cc0ddbbe6dba2eff3e476258d2dbc4b4bbc405b84171c36c6137a |

下载日期 2026-12-10。各文件的 MusicXML 4.0 schema 验证通过；来源和权利字段一致。原文件未修改。

同目录的 `.musicxml` 是本项目构造的语义夹具，不是演奏曲目。文件名按测试主题区分；例如 `extreme.musicxml` 覆盖 88 键边界和跨系统发夹，`printout-notation.musicxml` 区分附点／加线的显示与书写时值，`omitted-type-notation.musicxml` 对照未标类型的整小节休止与显式书写节奏。其余记谱案例与断言见[原生集成测试](../../../../../../Tests/NotationIntegrationTests/)。

完整 `NOTATION_REFERENCE_PROBE=1` 另需四份私有冻结原谱。用 `NOTATION_FROZEN_SCORE_DIRECTORY` 指向原件，探针按 SHA-256 匹配；缺失会失败，不把文件加入仓库。
