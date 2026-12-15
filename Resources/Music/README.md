# 乐曲资源

每首曲目一个目录，保留 MusicXML、实际存在的原 MIDI、必要说明、已验收的演奏计划与离线动作。萨蒂原版与演奏版内容不同，均在对应目录。

```text
Music/<曲目>/
  *.musicxml
  *.mid                         # 如有原 MIDI
  recital/                      # 已获准发布的完整演出
    manifest.json               # 选用的谱面、显示名称及安装位置
    plan.json
    performance.json
    <版本>-motion.json          # 如有本地可播放研究动作
  motions/<版本>/motion.json     # 如有研究动作
```

仅本地研究的完整演出使用 `research-recital/`。不需要中央曲目清单；构建时扫描曲目目录，从实际数据生成 App 内的目录及版本身份。原谱、音频、琴键和谱面共同使用原生 `ScorePerformancePlan`。

## 首批完整演出归档

以下计数来自完整原谱和重新构建的原生计划。写定小节与反复展开后的小节分别列出；含音高 XML 节点含连音的后续节点，因此不等于合并连音、展开反复后的逻辑音。物理音指实际触键事件。时长含一秒准备及原生计划尾段。

| 曲目 | 写定 / 展开小节 | 含音高 XML 节点 | 逻辑音 / 物理音 | CC64 事件 | 时长 | 发布范围 |
|---|---:|---:|---:|---:|---:|---|
| [Satie · Gymnopédie n° 1](satie-gymnopedie-1/README.md) | 47 / 78 | 289 | 455 / 455 | 157 | 199.617 s | Release / Debug |
| [Bach · Prelude BWV 846](bach-prelude-bwv846/bach-prelude-bwv846.musicxml) | 35 / 35 | 617 | 549 / 549 | 0 | 131.136 s | Release / Debug |
| [Burgmüller · Arabesque Op. 100 No. 2](burgmuller-op100-2/burgmuller-op100-2.musicxml) | 33 / 55 | 285 | 480 / 480 | 0 | 61.509 s | Release / Debug |
| [Mozart · Minuet K. 2](mozart-menuet-k2/mozart-menuet-k2.musicxml) | 24 / 32 | 130 | 176 / 176 | 0 | 54.545 s | Release / Debug |
| The Awesome Piano (Acoustic Version) · 用户提供谱 | 28 / 28 | 309 | 291 / 291 | 0 | 69.200 s | 仅 Debug |

Awesome 完整覆盖所提供的 28 小节文件；未据此认定它覆盖商业编曲的所有版本。该文件没有文档级作曲者元数据，原生归档保留空值。萨蒂继续使用已经验证的 candidate 7 和完整探索配置，performance / plan SHA 保持不变。其 157 个 CC64 事件来自已说明的演奏编辑，不能称为原出版谱上的踏板标记。其余四份演出源均没有踏板指令，不自动补踏板。

四份原 MXL 解压所得 XML 与现有 MusicXML 逐字节一致，已去除压缩副本。各曲来源和许可见下列署名；原谱内版权文字完整保留。

- Gymnopédie n° 1：Noctave / Mutopia（Evin Robertson），CC0 1.0；详见[演奏版说明](satie-gymnopedie-1/README.md)。
- Prélude en do majeur, BWV 846：Noctave edition, CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/). Composition: Johann Sebastian Bach (1685–1750), public domain. Source: Mutopia Project (Tobias Erbsland) https://www.mutopiaproject.org/ftp/BachJS/BWV846/wtk1-prelude1/. Made into this edition by Noctave (details: https://noctavepiano.com/partitions/bach-prelude-bwv846/).
- L’arabesque, op. 100 n° 2：Noctave edition, CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/). Composition: Friedrich Burgmüller (1806–1874), public domain. Source: Mutopia Project (Bas Wassink), d'après Collection Litolff (XIXe siècle) https://www.mutopiaproject.org/ftp/BurgmullerJFF/O100/25EF-02/. Made into this edition by Noctave (details: https://noctavepiano.com/partitions/burgmuller-op100-2/).
- Menuet en fa majeur, K. 2：Noctave edition, CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/). Composition: Wolfgang Amadeus Mozart (1756–1791), public domain. Source: Mutopia Project (Nicolas Morant), d'après Breitkopf & Härtel, Alte Mozart-Ausgabe (1877–1910) https://www.mutopiaproject.org/ftp/MozartWA/KV2/menuet_k2/. Made into this edition by Noctave (details: https://noctavepiano.com/partitions/mozart-menuet-k2/).
- Menuet en sol majeur, BWV Anh. 114：Noctave edition, CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/). Composition: Christian Petzold (1677–1733), public domain. Source: Mutopia Project (Allen Garvin), d'après la Bach-Gesellschaft https://www.mutopiaproject.org/ftp/BachJS/BWVAnh114/anna-magdalena-04/. Made into this edition by Noctave (details: https://noctavepiano.com/partitions/petzold-menuet-bwv-anh114/).

## 独立保留曲

[Burgmüller · La candeur, Op. 100 No. 1](burgmuller-op100-1/README.md) 仅保存原样 MusicXML 和来源／许可，作为 R1 T23 的独立保留曲。
共享算法尚未冻结，未运行本曲的原生解析、指法、演奏规划或动作生成；不计入已验演出，按 T23 冻结同一算法后验证。

## 共同比较窗口

离线导出在实验输出的曲目目录中生成 `benchmark.json`，记录原生事件 ID、小节 occurrence、秒区间及测量值；分析报告不打包进 App。以下是可直接定位的代表窗口；它们是后续动作研究输入，不表示已经解决人物动作。

| 曲目与材料差异 | 可定位窗口（演出秒） | 实际数据 |
|---|---|---|
| Satie：慢速旋律、和弦与踏板编辑 | 61.331–65.497 持音期间再触键；64.664–66.306 和弦；96.705–99.688 八度 | 同手持音重叠 1.5625 s；左手四音、跨度 14 半音 |
| Bach：巴洛克分解和弦与持续声部 | 120.738–121.727 音区转移；124.601–130.136 终止持续和弦 | 转移 17 半音；同手持音重叠 5.440 s；终止琶音相邻起音 14.205 ms |
| Burgmüller：练习曲、快速级进与和弦 | 8.465–9.001 左手和弦；20.385–20.733 快速相邻起音；57.215–57.965 音区转移 | 三音和弦；133.929 ms 起音间隔；35 半音转移；保留原谱 26 处指法 |
| Mozart：小步舞曲、双手声部与反复 | 23.644–24.081 相邻起音；39.001–41.224 左手音区转移 | 178.571 ms 起音间隔；16 半音转移；24 小节完整展开为 32 |
| Awesome：当代钢琴编曲材料 | 34.940–35.170 相邻起音；36.290–37.045 持音期间再触键 | 75 ms 起音间隔；同手持音重叠 300 ms |

难度不能从曲名或单个最短间隔推断。[Noctave 的 Bach 页面](https://noctavepiano.com/en/sheet-music/bach-prelude-bwv846/)、[Burgmüller 页面](https://noctavepiano.com/en/sheet-music/burgmuller-op100-2/)与[Mozart 页面](https://noctavepiano.com/en/sheet-music/mozart-menuet-k2/)分别标为 4/10、5/10、3/10；这些是来源方的教学分级。实际比较应同时看密度、持音、和弦、音区变化和谱上约束。Bach 的 14.205 ms 来自终止琶音展开，不代表整曲连续弹奏速度。窗口中的 `finger-order-reversal-candidate` 只表示离散指序变化，不能当作已验证的拇指穿越或手部轨迹。

## 保留的完整源与未通过原因

原有四首用户资料及 Petzold 原谱按原相对路径进入 Debug 曲库，维持稳定曲库身份；只有完整原生规划通过的 Awesome 进入演出 catalog。其余曲目保留原字节及诊断，不通过改变谱面规避问题：

- Bohemian Rhapsody：132 小节；部分同键持续 owner 与重击回弹窗口无法同时满足完整覆盖。
- Despacito：81 小节；同键 owner 覆盖与回弹间隔验证失败。
- Under Pressure：两个 part、合计 220 个 part-measure 节点；150.965–151.045 s 在当前 200 mm 离散跨度模型下需要三个手分组。该工程模型结果不证明人类无法弹奏；源文件标题/作者仍为 Music21 Fragment / Music21。
- [Petzold · Minuet BWV Anh. 114](petzold-menuet-bwv-anh114/petzold-menuet-bwv-anh114.musicxml)：完整 32 小节 CC0 原谱已保留；反复连接约 72.965–73.045 s 的当前离散占用模型未找到两手解，不打包为可播放演出。

这些问题归入后续算法研究。完整原始日志与重建回执保存在 Feature 的 `research/2026-12-11/music-foundation/` 中；不得把未通过原谱或单独的 catalog 条目计入可播放曲目数。

## 研究动作版本

本地可播放动作可直接放在曲目的 `recital/<版本>-motion.json`，与演奏计划同行。已有独立版本目录继续按原入口使用，例如：

```text
satie-gymnopedie-1/
  satie-gymnopedie-1.performance.musicxml
  motions/
    candidate-a/
      motion.json
    candidate-b/
      motion.json
```

可用当前人物、钢琴与音乐归档生成 `research-local-trs/v1` 动作，并将结果保存为 `motion.json`。从仓库根目录注册：

```sh
python3 Tools/PerformanceExport/register_research_motion.py \
  Resources/Music/satie-gymnopedie-1/motions/candidate-a/motion.json
```

版本名使用小写字母、数字与连字符，同一曲目内唯一。直接放在 recital 中的文件同样通过此命令注册；不把原始算法输入或误差报告加入 App。动作文件自身保存显示名称和音乐／物理版本。注册工具核对所属曲谱并刷新 Xcode 资源清单，不再生成独立 manifest。删除候选目录后，无参数运行同一命令刷新清单。不需要修改 Swift 或舞台配置。

使用 `Tools/Build/stage-rain-research.json` 重新构建 Debug App，进入对应曲目的欣赏界面，从「演奏动作版本」菜单选择。仅匹配当前音乐归档及真实人物、钢琴、标定的版本可用；切换暂停播放，在新范围内保持原播放位置，超出范围回到起点，复用原有音频。也可选择「仅音乐与琴键」恢复完整音乐播放。

可选的[离线指腹测量](../../docs/testing.md#离线指腹测量)与动作文件同目录，文件名将末尾 `motion.json` 换成 `touches.json`。增删后重新注册。动作哈希或曲谱、演奏与舞台身份不一致时，构建跳过旧测量。

选择带离线测量的研究动作后，可用手指按钮开关「指腹触点」（默认关闭，单独记忆）。青色为谱内接触，紫色为谱外接触（不表示错音），橙色为穿模，灰色为无法确认；数字按键计。「未触」仅列有测量的持音未接触键，无数据区间不判断漏触。

本地生成的研究动作、触点与本机清单默认不进入 Git，Release 不打包这些数据。研究结果的原始证据另按 Feature 归档；只保存真实生成的候选，不能用旧物理身份的动作替代当前结果。

## 重建、打包与验证

[PerformanceExport 说明](../../Tools/PerformanceExport/README.md)提供统一重建命令；默认舞台选择为 `Tools/Build/stage-rain-v4.json`。构建使用本目录的 MusicXML 和 `Resources/Piano` 的唯一几何文件，不保存重复源谱或独立 SHA 清单。

新增、删除或移动曲目后，从仓库根目录刷新 Xcode 资源清单：

```sh
python3 Tools/Build/install-recital-music.py --source-root "$PWD" --write-xcode-inputs
```

Debug 自动发现曲目，并装配四个公开演出、一个研究演出；Release 只装配获准发布的完整演出。切换配置不残留私谱或研究归档。萨蒂保持首位，每个可播放归档只有一个实际曲库来源。Xcode 资源脚本沙盒继续启用。

谱架五线谱由 App 从当前同版 MusicXML 原生生成，不再保存或分发静态谱页。呈现范围与几何契约见[配置](../../docs/configuration.md#音乐与空间归档)。

本地研究曲谱及 MIDI 的重新分发授权尚未核实；Git LFS 本地版本化不等于公开发布许可。曲谱与原 MIDI 使用 Git LFS，先执行 `git lfs pull`。原 MIDI 不是正式播放音源。

`RecitalCorpusTests` 在原生 visionOS test host 中逐曲核对唯一曲库来源、完整计划、每个触键的谱面对应和整曲 YDP 渲染的首尾音频，再复用该完整音频检查原生播放器的暂停、seek、自然结束、重播及关闭。实际 App 交互验收另检查五曲操作与切曲释放；仅导出或构建通过不代表原生验收完成。
