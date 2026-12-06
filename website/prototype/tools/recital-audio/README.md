# 完整钢琴音源与原生演出归档

从同一份原生 R1 演奏计划生成完整音频候选，用于音源比较和原生演出资源准备。
工具先调用现有 `PerformanceExport --recital-plan` 重建并核对演奏事实，
然后把物理触键、松键、力度和踏板投影到采样器。
不解析第二遍乐谱，不修改速度、分手、指法或演奏时序。

目前支持固定版本的完整 Salamander Grand Piano V3。
输出是未经增益、滤波或裁剪的 48 kHz 双声道 float32 WAV，
同时保留 MIDI、逐事件清单、原生计划、声部统计、输入与输出校验值。
成功渲染只证明声音生成流程完成；音乐表现力、听感、人物动作与全曲同步仍须验收。

## 构建

在仓库根目录执行。需要 Python 3.9+、CMake 3.24+ 和现有 Xcode 工具链。
已实际验证 Apple Silicon / Apple Clang 21；没有将该工具加入 visionOS App。

```sh
cmake -S website/prototype/tools/recital-audio -B .build/recital-audio \
  -DCMAKE_BUILD_TYPE=Release
cmake --build .build/recital-audio --parallel 4
cmake --build .build/recital-audio --target verify-engine

swift build --package-path website/prototype/tools/PerformanceExport \
  --scratch-path .build/recital-audio-native --triple arm64-apple-macosx15.0 \
  -c release --jobs 4
swift build --package-path website/prototype/tools/PerformanceExport \
  --scratch-path .build/recital-audio-native --triple arm64-apple-macosx15.0 \
  -c release --show-bin-path
```

最后一条命令显示 `PerformanceExport` 所在目录；不同 SwiftPM 构建后端的目录结构不同，
后面的 `--performance-export` 使用该目录中的实际可执行文件。

CMake 下载并核对固定的 sfizz 源码和七个子模块，静态链接采样器，不安装系统音源。
`verify-engine` 使用上游原有测试及其真实夹具目录，没有删除断言或修改容差。
Intel Mac 与其他编译器尚未验证；非 macOS 平台明确拒绝配置。

## 渲染同源演奏

准备 [SalamanderGrandPiano 固定源版本](https://github.com/sfzinstruments/SalamanderGrandPiano/tree/3382bf9496bba2486f5ab0de55a264d1dfc38404)。
传入包含 `Salamander Grand Piano V3.sfz`、`Data/` 和 `Samples/` 的目录。
工具依据 `salamander.sha256` 核对全部 641 个原始 FLAC、
SFZ、映射、调音与授权文件，缺失或改动时停止。
它不会自动下载采样，也不会通过移除释放音、共振或踏板噪声来消除故障。

```sh
python3 website/prototype/tools/recital-audio/render.py \
  --source /path/to/matched-source.musicxml \
  --performance /path/to/performance.json \
  --keyboard /path/to/matched-piano-geometry.json \
  --samples /path/to/SalamanderGrandPiano \
  --performance-export /path/to/built/PerformanceExport \
  --renderer .build/recital-audio/recital-audio-render \
  --output .build/my-recital-audio
```

输出目录必须尚不存在，并位于仓库的 `.build/` 内或仓库之外。
必须使用演奏数据记录的原始 MusicXML 和键盘字节；
当前公开曲谱不能代替某个旧候选的冻结输入。
原生门会核对音乐、物理触键归属、分手、指法与机械时序，失败不会生成可用音频。

每个 MIDI tick 对应一个 48 kHz 采样。
文件中的 120 BPM 仅编码已经解释完成的演奏秒数，原谱速度及其变化保留在原生计划中。
同一时刻按松键、踏板、触键排序，保留同类事件顺序。
音高与 7 位力度不作额外的人性化处理；
无法表示的零时长触键或零力度会明确失败。

采样预设为 retuned、CC98=127，其余控制保留上游 SFZ 默认值。
采样器使用 256 帧音频块、256 声部与离线质量 2。
渲染持续到完整计划结束、声部归零且连续两秒静音。
计划结束后的 64 秒仅是失败上限，不能把仍在发声的尾音裁掉并报告成功。
达到全局声部容量、非有限 PCM、损坏事件或写入失败同样返回非零状态。

只有输入、工具和完整采样再次核对一致后，才生成 `audio.wav`。
失败保留日志、`receipt.json` 及已有的 `audio.partial.wav`，不会覆盖既有音频。
渲染不替换浏览器默认采样或原生曲库。

## 原生音频、琴键与乐谱归档

成功渲染后，同一入口在输出目录内生成 `R1Recitals.bundle`。
它只接受当前 R1 profile v6、physical schema 3 及 Core 已选定的联合分手、指法与机械时序配置。
`PerformanceExport --recital-plan` 必须先从同一原谱和键盘字节重建完整计划；
这里不运行另一个规划器，也不把原谱指法改写成自动选择的指法。

归档包含原始曲谱、原始 performance JSON、完整原生 plan、实际 `piano-geometry.json` 和未经增益处理的 `audio.wav`。
MusicXML 压缩输入保留 `.mxl` 后缀。
manifest version 2 对这些文件逐项记录 SHA-256，`keyboard` 是必需项；
音频的采样率、通道数和 frameCount 从实际 float32 WAV 头及有效 PCM 长度核验，拒绝非有限 PCM。
catalog version 1 在文件复制及所有输入复查成功后最后发布，不覆盖现有归档。

若中途失败，工具保留 receipt、日志和已有文件；不发布可用于选曲的 catalog。
这个归档只证明同源音频、琴键和记谱资源可被重建与校验。
它不包含人物动作或空间资产，不安装默认曲库，也不代表完整 R1 验收。
后续空间资源必须与同一 performance 身份通过独立全曲验收后接入。

归档事务测试先调用真实 Core 重建，再使用明确标记的静音 PCM 控制样本检查文件格式和失败边界：

```sh
python3 website/prototype/tools/recital-audio/test_archive.py \
  --source /path/to/matched-source.musicxml \
  --performance /path/to/performance.json \
  --keyboard /path/to/matched-piano-geometry.json \
  --performance-export /path/to/built/PerformanceExport \
  --output .build/recital-archive-tests -v
```

这些测试覆盖旧契约拒绝、几何或计划身份不一致、源文件缺失或改动、WAV 元数据与实际帧数不符、
非有限 PCM、复制后校验失败以及已有归档不覆盖。静音控制样本不用于听感或音乐质量结论；
真实整曲音频仍由上面的完整采样入口生成和验收。

## 验证与听感

```sh
python3 website/prototype/tools/recital-audio/test_render.py \
  --renderer .build/recital-audio/recital-audio-render \
  --samples /path/to/SalamanderGrandPiano \
  --output .build/recital-audio-tests -v
```

测试使用真实采样器检查全部 256 个块内释放相位、尾音终止、容量失败、
事件与时长异常、输出不覆盖及 MIDI 的实际时间与事件顺序。
完整曲目另用上面的原生门和渲染入口验证，不能用短序列替代。

此次固定到 sfizz `342cd99dd9eec2cab8f750db23f32f77492177df`：
该上游版本修复了采样初始延迟与释放延迟相遇时的包络状态错误。
旧版 1.2.3 在真实踏板重复音中会留下不结束的释放声部。
同编译器对照已复现并消除这一故障。
构建显式关闭 fast-math 和浮点收缩，保留有限值检查与曲线边界语义。

听感比较应保持同一 MIDI、力度与全曲范围，再施加明确记录的统一响度条件。
保留原始 WAV，不把去直流、增益或裁剪后的副本当作采样器故障修复。
实际听感、表现力和音画延迟尚需在 Helium 与原生完整演出中分别核验。

### 已完成的同源对照

2026-12-06 已在本机 Helium 自然播放完整的 8 段对照，共 982.208 秒：
萨蒂全曲与力度、音域、重复音及踏板短序列，各比较原四层和完整音源的干声、同房间输出。
所有副本统一至 −27 LUFS，保留未处理原音频；没有用不同演奏或不同力度代替音源比较。

数字输出录音全部可解码，无非有限样本、削波、跳转或卡顿事件；
相对输入的响度偏差最大 0.1 LU，最高真峰值为 −1.6 dBFS。
100 ms 观察记录中，媒体时间与 AudioContext 时间的线性拟合残差最大 7.20 ms。
MediaRecorder 输出比输入短 33.3–58.7 ms，因此录音不作为逐样本等价证据。
这些是浏览器数字输出测量，不是扬声器声压、物理延迟或专业听感评价。

同源完整采样另已渲染本地《The Awesome Piano》提供的全部 28 小节、291 次物理触键，
自然尾音后声部归零；该文件不代表原作品的完整谱本，也不代表人物动作验收。
原始数据、录音与独立解码回执位于
`.build/R1Review/2026-12-06/audio-comparison/`，默认资产未因此替换。

## 来源

采样由 Alexander Holm 录制，Markus Fiedler 调音，kinwie 重建 SFZ，
采用 [CC BY 3.0 Unported](https://creativecommons.org/licenses/by/3.0/)。
固定源保留 16 个力度层、30 个采样音高，以及独立释放、共振与踏板采样。
`salamander.sha256` 仅记录原文件校验值，不包含采样音频。
sfizz 使用其[上游源码与授权](https://github.com/sfztools/sfizz/tree/342cd99dd9eec2cab8f750db23f32f77492177df)。
