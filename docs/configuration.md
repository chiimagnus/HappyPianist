# 配置与运行环境

## 原生 App

当前工程为 `HappyPianist.xcodeproj`，App scheme 为 `HappyPianistAVP`。
当前唯一原生开发与验收基线为 Xcode 27.2、visionOS 27.2；App 与测试 target 使用 Swift 6，
共享包以 SwiftPM 6.2 为工具链基线。
现有 Xcode 与 SwiftPM 的最低部署目标仍是 visionOS 26.0，这只是构建配置，不代表已验证或承诺旧系统兼容。
不为兼容验收下载、安装、创建或启动旧版本 runtime／Simulator，也不将旧系统列为待补测试。
变更验收基线或最低部署目标须由用户明确决定。
App target 当前默认 actor 隔离为 nonisolated，需按实际类型及调用边界判断隔离，
不能假设整个 target 都在 MainActor。具体 SDK、签名和依赖以 Xcode 与 SwiftPM 配置为准。

```sh
make doctor
make destinations
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

从 visionOS 27.2 分组选择现有 Apple Vision Pro 设备的 UDID，替换上述占位符。
Makefile 默认按可用设备顺序选择，不能保证选中目标 runtime；模拟器构建、运行、测试及日志命令须显式传入已核对的 SIMULATOR_ID。
缺少目标设备时报告，不为本项目安装或启动旧系统。
使用 `make help` 查看构建、运行、日志及配置覆盖选项；
真机须已配对并具备相应签名与权限，使用 `make run:device DEVICE_ID=<udid>`。
测试命令和证据要求见[测试](testing.md)。

Makefile 与 Xcode 共用默认 DerivedData，测试报告默认位于 `.build/TestResults`。
并行任务不要争用同一构建产物和结果目录。

## 资源与权限

- `Resources/Music/` 按曲目保存 MusicXML、原谱、MIDI、录音及谱页；媒体与谱面数据使用 Git LFS，来源说明和元数据使用普通 Git。
  `Resources/Piano/`、`Resources/Performer/` 各自保存正式模型和制作标定。Xcode 根据[舞台配置](#选择研发舞台)打包实际使用的 USDZ、标定与独立导入合同，不打包作者 Blend、GLB。
  四首本地研究曲目的授权尚未核实；仅 Debug 复制四份 MusicXML 到构建产物的 `SeedScores/`，保持已保存曲目身份；Release 不包含它们。
  原始 MP3、MIDI、PDF 不参与 App 打包。参见[乐曲资源](../Resources/Music/README.md)。
- 本地 SoundFont、CoreML 模型和 `xiaocheng.usdz` 等部分资源未分发。
  资源缺失导致的构建错误、跳过或降级不等于对应功能通过验收。
- `Packages/RealityKitContent` 承载 Reality Composer Pro 场景及已入库的 USD 资产。
  示范双手的生成源和 runtime 契约见[数据流](data-flow.md)；
  修改 rig 时保持生成源、左右手资产与接触/关节契约一致。
- `Packages/PianoNotation` 独立拥有 Bravura 1.392 与 OFL 许可证，按进程注册包内字体；App 不再声明 `UIAppFonts` 或保留重复字体。
- MusicXML 和 MXL 的 imported type 由 App 的 Info.plist 声明，文件导入仍执行实际内容校验。
- 权限来自 App 的 Info.plist 与实际 provider：麦克风、Bluetooth MIDI、手部追踪、
  虚拟琴所需的 world sensing，以及所选网络 AI 后端所需的 Local Network / Bonjour。
  修改前按目标 SDK 核对实际权限；WorldTrackingProvider 本身不等于 world-sensing 授权。

## R1 欣赏资源

### 选择研发舞台

默认构建选择 `Resources/Stage/cc0.json`，曲库预览与欣赏共用该配置及已有归档加载者。
`Resources/Stage/korsica-v3.json` 选择已有 Korsica v3 静态候选；须先具备该文件引用的真实 USDZ 与标定，缺失或身份改变会报错，不回退默认人物。
这两份精确输入保存在原本地研究专题的 `korsica-v3-stage-inputs.zip`，压缩包约 2.64 MB；不含作者 Blend 或构建缓存，也不进入 Git、Release 或公开分发。
已有 `.build/R1Review/korsica-calibration-v3/` 可直接复用。需要恢复时，在仓库根目录执行：

```sh
set -e
shasum -a 256 -c <<'SHA256'
5cb2829a0bb68c36ce8933e658773f1598c2ecb1dd07222784756eac5f6232d8  .github/features/r1-recital-performer/research/2026-12-11/korsica-calibration/korsica-v3-stage-inputs.zip
SHA256
mkdir -p .build/R1Review/korsica-calibration-v3
unzip -n .github/features/r1-recital-performer/research/2026-12-11/korsica-calibration/korsica-v3-stage-inputs.zip \
  performer.usdz calibration.json -d .build/R1Review/korsica-calibration-v3
shasum -a 256 -c <<'SHA256'
bdbabafa993e1e3a1ebdd4aeab5307b6bf7aaeabb00f520515c23f826a072aba  .build/R1Review/korsica-calibration-v3/performer.usdz
40907c2faccdb3ccd4990d0a6b4130d5b850e0471a25c1bd3a17aa95c37f1ccd  .build/R1Review/korsica-calibration-v3/calibration.json
SHA256
```

恢复仅补缺失文件，已有异版文件不会被覆盖，末尾 SHA 校验仍会拒绝它们。
同目录 `korsica-v3-stage-inputs-receipt.json` 记录来源、制作脚本与回读身份；源 Blender SHA-256 为 `753ae790e4e557b8dd55e2a74ab6e9a22ad91aca66663257136fe2ef390df9fc`。
该候选保留 387 个骨骼节点及既有静态标定；自然关节域和连续演奏尚未建立。没有本地研究归档时，不能从 Git checkout 自动取得受限资产，也不能用重新导出的不同字节冒充此候选。

同一 Xcode 构建入口通过设置选择配置，无需改 Swift 源码或替换正式模型：

```sh
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistAVP \
  -configuration Debug -destination 'platform=visionOS Simulator,id=<27.2 Simulator UDID>' \
  R1_STAGE_CONFIGURATION="$PWD/Resources/Stage/korsica-v3.json" build
```

`R1_STAGE_ASSET_ROOT` 默认是仓库根目录；若真实资产位于仓库外，将其设为包含所选文件的资产根目录。
配置中的每个 `file` 都相对这个根目录，禁止绝对路径、越级与符号链接逃逸；每个引用逐文件核对 SHA-256。
Xcode 脚本沙箱保持开启，使用配置旁的 `.inputs.xcfilelist` 声明实际输入；CC0、Korsica 与固定研究 Demo 均提供对应清单。
新增配置或更改文件引用时，先用同一安装工具验证并更新清单，再执行上述构建命令：

```sh
/usr/bin/python3 scripts/install-recital-stage.py --source-root "$PWD" --configuration Debug \
  --stage-configuration "$PWD/Resources/Stage/korsica-v3.json" --asset-root "$PWD" --write-xcode-inputs
```

清单仍通过 `R1_STAGE_ASSET_ROOT` 解析资源，换仓库位置无需写入绝对路径；外部资产根须在生成和构建时一致。
包内输出采用固定的模型、几何、标定、合同及可选动作文件布局，配置切换会清理上一套选择。
构建脚本 `scripts/install-recital-stage.py` 只安装当前配置到 App 的 `R1Stage.bundle`，重写为包内相对引用。
Release 只接受仓库受控默认配置；显式传入研究或其它配置会构建失败，即使其自行标为 `distribution`。
正式模型与研究模型不交换同名源文件，也不把所有人物顺带打包。

| 配置内容 | 行为与边界 |
| --- | --- |
| `performer` | 引用原生模型、源身份、rig、个体标定、独立原生导入合同、实际骨数与许可。只有静态标定或未建立关节域的模型只能静态显示；Korsica 不继承 CC0 的动态合同。 |
| `piano` | 引用原生模型与同版键盘／键程／踏板／琴凳几何；音乐规划、琴键与踏板回放核对同一几何身份。 |
| `presentation.scale` | `(0, 1]` 的普通预览目标比例，默认 `1`，同时缩放人物与钢琴；窗口适配可进一步缩小。真实大小模式按源资产米制 1:1，外层补偿内部展示比例；系统限制空间时显示最终实际比例，不把半尺寸报为 100%。 |
| `presentation.yawRadians` | `[-π, π]` 的整体舞台朝向，默认 `0`；内部舞台节点保存该变换，窗口居中与尺寸适配不会覆盖它。 |
| `researchMotion` | 可选、仅 Debug 本地研究配置可声明的动作文件。候选必须与当前模型、个体标定、琴体、几何及曲目身份一致，不能放行正式完整动作。 |

身体尺度、坐姿与触键几何已烘焙在对应资产和标定中，不能用展示比例修改人物而保留旧接触轨迹。
替换任一物理输入后，`physicalIdentity` 改变；研究动作和配置化完整动作须重新产生对应身份。
正式空间描述携带 `stagePhysicalIdentity`，只有含动作时要求它与当前物理输入一致；无动作的完整音乐仍可使用静态人物和真实琴键／踏板回放。
原生资产导出器的 `--stage-configuration` 入口冻结已审核的原生资产，并把同一配置身份写入空间描述；与制作新模型的 `--performer/--piano` 转换互斥。
它逐字节复制配置选择的 USDZ，核对独立合同、rig 和几何；不匹配时拒绝，不能只修改动作哈希。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --threads 2 --disable-autoexec \
  --python-exit-code 1 --python Tools/Performer/native/export_recital_assets.py -- \
  --stage-configuration Resources/Stage/cc0.json --stage-asset-root . --output NEW_DIRECTORY
```

只有具备独立原生绑定合同的配置能导出该空间描述。Korsica 静态配置直接使用构建安装器，不伪造完整骨架／形态合同。
音乐导出使用同样的配置选择入口，见 [PerformanceExport](../Tools/PerformanceExport/README.md)。

### 固定研究 Demo

`Resources/Stage/cc0-opening-research.json` 是第三个舞台选择，仅供 Debug。它复用同一加载者、原生 ECS 与音频采样时钟，把已有萨蒂开场候选限制在真实的 **0–3.440833 秒、111 个源帧** 内；暂停、定位、自然结束和重播都受此区间约束。

```sh
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistAVP \
  -configuration Debug -destination 'platform=visionOS Simulator,id=<27.2 Simulator UDID>' \
  R1_STAGE_CONFIGURATION="$PWD/Resources/Stage/cc0-opening-research.json" \
  R1_STAGE_ASSET_ROOT="$PWD" build
```

选择萨蒂进入固定样例。此配置下其它有合法音乐归档的曲目仍可完整播放音乐、琴键、踏板和乐谱；合法的异谱研究轨不会冒充它们的人物动作。默认 `cc0.json` 与完整五曲基准继续使用当前新琴，切回该配置即可播放没有人物动作约束的完整萨蒂。

样例保留旧琴和独立合同的原始字节，人物仍复用既有 CC0 模型。以下三个文件位于 `Resources/ResearchDemo/opening/`，只由选定配置打包：

| 文件 | SHA-256 |
| --- | --- |
| `piano.usdz` | `4569e052222ae33db608abe8804759857ddd27b4a8af0a35c9d2882fe4b14a36` |
| `native-import-contract.json` | `a9d38cc9abc25ddb774f2a9232d92ec918fa2a3dd9e5dcb817ba5221b3d5cb72` |
| `research-motion.json` | `ad58f1aeb865661eb0163bddf4640354cce6e00e141786af457bd10773b52e6e` |

`calibration` 明确为 `null`：原候选未记录可绑定的个体标定，不能借用后来的标定来补称已验证。该物理身份与研究轨一起冻结，后续换模型、合同、标定或琴体都必须重新核对。配置及旁边的 `.inputs.xcfilelist` 是长期入口，不依赖临时构建目录中的旧配置路径。

这是一段工程上可观看、可反复加载和比较的研究基线，末段左腕仍有短促的小幅抬落，部分指尖与踏板接触不可判；不表示通用动作、整曲人物运动或精细接触通过。候选替换命令与实际原生验收见[测试说明](testing.md)。Release 继续只接受默认 `cc0.json`，不会携带这段轨迹、旧琴或旧合同。

### 音乐与空间归档

原生欣赏从 App 资源根目录读取 `R1Recitals.bundle/catalog.json`。公开与 Debug 多曲目清单、完整计数及尚未通过原生规划的曲目限制统一见[乐曲资源](../Resources/Music/README.md)。仓库随 App 分发许可明确的萨蒂《第一号吉姆诺佩蒂》（Gymnopédie n° 1）作为共同基准，位于 bundle 的 `SeedScores/R1Reference/`，优先于 Debug 构建的本地研究曲目，不覆盖用户已保存的选曲。
曲库仅读取 MusicXML，欣赏使用同版原生演奏计划与统一 YDP Grand Piano 音源实时生成声音，归档不再分发 WAV；源谱 SHA-256 为 `9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085`。
同版演奏计划采用当前联合指法 v2 candidate 7（与动作研究的共同音乐输入一致），包含 455 次物理击键、157 次踏板事件及 78 小节；不含未通过验收的人物动作。来源、授权及导出身份见 bundle 内 `ATTRIBUTION.md` 与许可证。
以所选曲库谱面的 SHA-256 匹配 manifest 的 score 字段。无音乐归档时只显示静态预览；有同版音乐但无完整动作时，明确标注音频与乐谱预览，允许播放、看谱和琴键提示。
默认舞台选择 `Resources/Performer/performer.usdz` 和 `Resources/Piano/piano.usdz`，身份与配置引用的 `J8-warm-native-import-contract.json` 一致；不包含房间。音乐音源独立复用下述 YDP 资源。
人物沿用 CC0 基础人体衍生模型；钢琴改用 CC0 Baby Grand Piano，经离线校准与原生转换，复用既有键盘几何。
钢琴 USDZ 不包含曲谱。欣赏归档可声明 `engraving`，按同版谱面身份读取真实印刷谱页；RealityKit 使用 `musicDesk` 标定生成独立薄纸实体，仅在曲目加载时创建，通用曲库预览不显示谱纸。未提供真实谱页的曲目不显示纸张。来源与维护入口见 [钢琴资产](../Resources/Piano/README.md)与[人物资产](../Tools/Performer/README.md)。
新琴体不继承旧人物／钢琴动态验收证据。
动作研究可在隔离构建副本中验证明确标注的空间候选，不替换共同音乐基准，也不把未验收的动作复制进正式默认资源。

目录为版本 1，每首曲目的 manifest 为版本 3。目录列出唯一 `id`、标题、作曲者及相对 manifest 路径；
manifest 记录相同 `id`、前奏等待秒数，以及下列同版文件。精确字段由 `Services/Recital/RecitalArchive.swift` 定义。

| 资源 | 契约 |
| --- | --- |
| `score` | 实际演奏版 MusicXML 文件和 SHA-256。 |
| `plan` | PerformanceExport `--recital-plan` 导出的完整原生计划 JSON 与 SHA-256；必须能从同一谱面精确重建。 |
| `performance` | schema 2 的物理演奏 JSON 与 SHA-256，含物理击键、所有者、踏板、小节与解释配置身份。 |
| `keyboard` | 联合手别／指法规划实际使用的键盘几何 JSON 与 SHA-256；必须与计划及 performance 的规划配置一致。 |
| `engraving` | 可选：对应 `score.sha256` 的印刷谱面身份及按顺序排列的 1–2 张真实谱页，逐文件 SHA-256 校验。源图片归曲目，Xcode 复制到同版演奏归档；不属于钢琴模型。 |
| `spatial` | 可选空间描述文件和 SHA-256；记录人物／钢琴 USDZ、实际键盘几何、源资产身份、全部网格覆盖与关节静止姿态。正式演出还必须具备同版完整动作。 |

路径必须留在 bundle 内，拒绝绝对路径、越级与符号链接逃逸。
目录及 manifest 上限 1 MiB，谱面与计划等文档上限 64 MiB，独立谱页每张上限 16 MiB；文件按 SHA-256 流式校验。
曲目接入步骤和音源、资产、完整演出及真机质量门必须一起核销，格式校验成功不等于验收通过。
运行中若音频中断或输出设备变化，会暂停并提示恢复；不同真实音频 route 仍需逐项验证。

空间坐标为米、Y 向上、+Z 朝演奏者；键盘几何 SHA 必须等于该 performance 的手别分配输入身份。
空间描述为 schema 2，记录骨骼父子关系，以及每个 GLB primitive 的 node／mesh／primitive 索引、顶点／三角形数和源／原生形态通道名。
空间描述与几何各限 1 MiB，人物和钢琴 USDZ 各限 256 MiB；完整动作 JSON 上限 64 MiB。
原生空间归档不引用建筑、房间或捕获环境光；人物与钢琴使用同一舞台的必要照明。
正式动作使用文档版本 5、`complete-local-trs/v1`，包含全部关节局部 TRS 与逐 primitive 形态权重；
平移与非 CMC 形态权重线性插值、局部旋转使用 SLERP，CMC 修正从当前姿态计算。Debug 的 `research-local-trs/v1` 独立保存研究来源与有效时间范围；正式构造器继续拒绝这类候选。
绑定人物、rig、钢琴及实际 performance／geometry 文件 SHA，帧须覆盖 0 至同一演奏终点，并完整记录四个机械事件边界的接触。
正式构造器拒绝缺失覆盖、未解决的质量问题和来源不一致；失败窗口夹具不能充当完整动作。
经过完整验证的人物原生导入布局由受控舞台配置引用的独立原生导入合同固定，随当前选择安装到 `R1Stage.bundle/Contracts/`。
`RecitalNativeImportContract` 保存实际导入的模型、网格部件、拓扑计数、材质索引及数量、骨架和形态组，
并绑定人物、rig、钢琴与几何身份；合同 JSON 上限 1 MiB，其 SHA 来自 App 独立受控配置，
不能由曲目归档自行声明信任。缺失、重复、损坏、所选资产或标定错配均拒绝。
每次加载再通过公开 API 检查实际模型／部件身份、材质数、全部关节路径与静止矩阵、形态组／名称／默认权重，
只准备一次映射供完整姿态消费者复用。
完整拓扑依赖独立固定的导入证据；此路径不逐次读取人物的 `MeshResource.contents`。
更换资产、转换器或验证 SDK 时，须重新完成实际完整导入、几何和 GPU 审查，再核对或更新合同与固定 SHA。
当前人物的导入布局仅在 visionOS Simulator 27.2 实测；同一系统基线的 Vision Pro 真机仍待验证。
静态转换可以不含 motion，用于明确标注的静态预览及候选审查；正式演出仍须通过同版完整动作与空间验收。
机械触键窗口须由演奏文件明确给出，缺少时拒绝空间播放，不凭默认毫秒数重建。

钢琴只维护正式 USDZ、共享机械标定及来源清单，不再维护钢琴制作生成器、原始 Blend 或 GLB。
原生包的几何与全部动作局部矩阵由 `Tools/Performer/native/piano_asset.py` 只读校验；
人物坐姿读取同一 USDZ 的实际坐垫三角面。维护入口见 [钢琴资产](../Resources/Piano/README.md)与[人物资产](../Tools/Performer/README.md)。

完整人物与钢琴使用 `Tools/Performer/native/export_recital_assets.py -- --performer SOURCE --piano SOURCE --output NEW_DIRECTORY`。
人物暂时保留精确 GLB 蒙皮输入；钢琴目录为正式资产的 USDZ、几何和清单。工具冻结复核输入，逐字节复制已验证钢琴包，最后才发布空间描述。

## R1 离线工具

浏览器演奏与 TypeScript 工具链已退役。模型制作见 [钢琴资产](../Resources/Piano/README.md)与[人物资产](../Tools/Performer/README.md)，原始曲谱及演奏版见 [乐曲资源](../Resources/Music/README.md)，
演奏计划使用 [PerformanceExport](../Tools/PerformanceExport/README.md) 导出；App 内使用统一原生音频引擎，不再依赖单独的音频构建工具。

## 钢琴音源

唯一音源为 FreePats 2016-08-04 YDP Grand Piano（Yamaha Disklavier Pro 录音，CC BY 3.0），存于 [Resources/Audio](../Resources/Audio/)，通过 Git LFS 跟踪。
克隆后执行 `git lfs install` 与 `git lfs pull` 获取实际 SF2；Xcode 直接打包 Audio 文件夹，不下载或解压额外音源。
署名与许可随 App 分发，源文件 SHA-256 为 `8757076aecf80abdad1e8f8f6168370399b06f94481796986e6e75ceca09ad21`。
实时及离线共用 AVAudioUnitSampler、program 0、+3 dB 采样增益及 Apple 原生峰值限制器（1 ms 前瞻、约 1 dB 输出余量）；普通演奏不再整体衰减，用户音量仍由原有设置控制。欣赏按需生成临时 48 kHz 立体声 CAF，播放、暂停、跳转和结束使用实际样本位置，不随曲谱预存整曲音频。
YDP 不具有完整 Salamander 的独立琴弦共鸣、松键与踏板噪声采样；标准延音踏板及动态表现仍须实际验证。

## 可选 AI 服务

原生 App 的启动和普通练习不依赖电脑端音乐模型。
如使用已有局域网 AI 陪伴，按[后端运行说明](../python_backend/README.md)安装和启动服务。
后端身份、网络协议和决策规则由 [AI 陪伴](ai-companion-requirements.md) 统一说明。
只在需要并明确选择对应网络服务时连接；局域网服务不应暴露到公网。

## 常见问题

| 现象 | 先检查 |
| --- | --- |
| Simulator 不可用 | `make destinations`、SIMULATOR_ID 与 Xcode SDK。 |
| 测试超时 | result bundle、Simulator 诊断和测试生命周期；不要移除 timeout 掩盖卡死。 |
| 手部或虚拟琴不可用 | 沉浸空间、provider 状态、权限及设备能力。 |
| 音频或模型资源缺失 | Xcode 资源引用、本地 SoundFont/模型是否存在。 |
| 找不到 AI 后端 | 用户选择、同一局域网、Bonjour、服务端口与防火墙。 |
