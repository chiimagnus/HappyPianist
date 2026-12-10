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

- `Resources/SeedScores` 是 Xcode 引用的本地曲谱资源目录；其内容不随 Git 分发。仅在该目录放置 MusicXML 曲谱；原本的独立音频、MIDI、PDF 等辅助资料可保存在不参与构建的 `Resources/SeedScoresArchive`。
  缺少目录时先补齐实际构建所需资源，不伪造曲谱。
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

原生欣赏从 App 资源根目录读取 `R1Recitals.bundle/catalog.json`。仓库随 App 分发许可明确的萨蒂《第一号吉姆诺佩蒂》（Gymnopédie n° 1）作为共同基准，位于 bundle 的 `SeedScores/R1Reference/`，优先于本地 `Resources/SeedScores`，不覆盖用户已保存的选曲。
曲库仅读取 MusicXML，欣赏从同版归档读取 48 kHz 双声道 WAV（9,775,616 帧，203.658667 秒）；源谱 SHA-256 为 `9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085`。
同版演奏计划采用当前联合指法 v2 candidate 7（与动作研究的共同音乐输入一致），包含 455 次物理击键、157 次踏板事件及 78 小节；不含未通过验收的人物动作。来源、授权及导出身份见 bundle 内 `ATTRIBUTION.md` 与许可证。
以所选曲库谱面的 SHA-256 匹配 manifest 的 score 字段。无音乐归档时只显示静态预览；有同版音乐但无完整动作时，明确标注音频与乐谱预览，允许播放、看谱和琴键提示。
`R1StageAssets.bundle` 内置同源 J8 人物与钢琴 USDZ，身份与 `J8-warm-native-import-contract.json` 一致；不包含房间、动作或音源。
人物沿用 CC0 基础人体衍生模型；钢琴改用 CC0 Baby Grand Piano，经离线校准与原生转换，复用既有键盘几何。
静态谱纸仅在实际谱面身份匹配时显示；通用曲库预览隐藏固定谱纸。来源与生成命令见 [R1 资产制作](../Tools/RecitalAssets/README.md)。
新琴体不继承旧人物／钢琴动态验收证据。
动作研究可在隔离构建副本中验证明确标注的空间候选，不替换共同音乐基准，也不把未验收的动作复制进正式默认资源。

目录为版本 1，每首曲目的 manifest 为版本 2。目录列出唯一 `id`、标题、作曲者及相对 manifest 路径；
manifest 记录相同 `id`、前奏等待秒数，以及下列同版文件。精确字段由 `Services/Recital/RecitalArchive.swift` 定义。

| 资源 | 契约 |
| --- | --- |
| `score` | 实际演奏版 MusicXML 文件和 SHA-256。 |
| `plan` | PerformanceExport `--recital-plan` 导出的完整原生计划 JSON 与 SHA-256；必须能从同一谱面精确重建。 |
| `performance` | schema 2 的物理演奏 JSON 与 SHA-256，含物理击键、所有者、踏板、小节与解释配置身份。 |
| `keyboard` | 联合手别／指法规划实际使用的键盘几何 JSON 与 SHA-256；必须与计划及 performance 的规划配置一致。 |
| `audio` | 同一计划渲染的完整音频与 SHA-256、实际采样率、1–2 声道、准确帧数；须覆盖演奏及完整踏板尾音。 |
| `spatial` | 可选空间描述文件和 SHA-256；记录人物／钢琴 USDZ、实际键盘几何、源资产身份、全部网格覆盖与关节静止姿态。正式演出还必须具备同版完整动作。 |

路径必须留在 bundle 内，拒绝绝对路径、越级与符号链接逃逸。
目录及 manifest 上限 1 MiB，谱面与计划等文档上限 64 MiB；音频按声明帧数限制文件大小并流式校验、播放。
曲目接入步骤和音源、资产、完整演出及真机质量门必须一起核销，格式校验成功不等于验收通过。
运行中若音频中断或输出设备变化，会暂停并提示恢复；不同真实音频 route 仍需逐项验证。

空间坐标为米、Y 向上、+Z 朝演奏者；键盘几何 SHA 必须等于该 performance 的手别分配输入身份。
空间描述为 schema 2，记录骨骼父子关系，以及每个 GLB primitive 的 node／mesh／primitive 索引、顶点／三角形数和源／原生形态通道名。
空间描述与几何各限 1 MiB，人物和钢琴 USDZ 各限 256 MiB；完整动作 JSON 上限 64 MiB。
原生空间归档不引用建筑、房间或捕获环境光；人物与钢琴使用同一舞台的必要照明。
动作使用 v4 `complete-local-trs/v1`，包含全部关节局部 TRS 与逐 primitive 形态权重；
绑定人物、rig、钢琴及实际 performance／geometry 文件 SHA，帧须覆盖 0 至同一演奏终点，并完整记录四个机械事件边界的接触。
正式构造器拒绝缺失覆盖、未解决的质量问题和来源不一致；失败窗口夹具不能充当完整动作。
经过完整验证的人物原生导入布局由 App 独立携带的 `R1NativeImportContracts.bundle` 固定。
`RecitalNativeImportContract` 保存实际导入的模型、网格部件、拓扑计数、材质索引及数量、骨架和形态组，
并绑定人物、rig、钢琴与几何身份；合同 JSON 上限 1 MiB，其 SHA 固定在 App 代码中，
不能由曲目归档自行声明信任。缺失、重复、损坏或未知人物包均拒绝。
每次加载再通过公开 API 检查实际模型／部件身份、材质数、全部关节路径与静止矩阵、形态组／名称／默认权重，
只准备一次映射供完整姿态消费者复用。
完整拓扑依赖独立固定的导入证据；此路径不逐次读取人物的 `MeshResource.contents`。
更换资产、转换器或验证 SDK 时，须重新完成实际完整导入、几何和 GPU 审查，再核对或更新合同与固定 SHA。
当前人物的导入布局仅在 visionOS Simulator 27.2 实测；同一系统基线的 Vision Pro 真机仍待验证。
静态转换可以不含 motion，用于明确标注的静态预览及候选审查；正式演出仍须通过同版完整动作与空间验收。
机械触键窗口须由演奏文件明确给出，缺少时拒绝空间播放，不凭默认毫秒数重建。

静态钢琴使用 `Packages/RealityKitContent/recital_static_assets.py` 从冻结 GLB 直接写标准 USD，
保留局部 double 矩阵、原始 POSITION/NORMAL、全部 UV、三角面序和材质身份，避免 Blender 往返的量化与节点丢失。
当前明确支持实际资源中的单 primitive TRIANGLES、float32 顶点属性、UV0/UV1、嵌入 PNG/JPEG、
不透明 PBR/clearcoat/unlit 及纹理变换；越界引用、缺失 UV、非法索引或非有限材质值直接拒绝。
材质保留原贴图字节、颜色空间、倍率和法线强度；unlit 使用黑色金属反射项与源颜色发光项，仍须检查原生实际效果。
用 Blender 的 `--python-exit-code 1 --python Packages/RealityKitContent/recital_static_assets.py -- --source PATH --output NEW_DIRECTORY`
运行，输出同名 USD、USDZ 和来源校验报告；输出目录必须尚不存在。
该静态入口不处理人物蒙皮或形态。原生照明、采样过滤及实际空间画面另行验收。

完整人物与钢琴使用 `export_recital_assets.py -- --performer SOURCE --piano SOURCE --output NEW_DIRECTORY`。
工具冻结并复核两组源文件，最后才发布空间描述。

### 历史本地骨架预览

以下步骤仅对应旧自制钢琴的冻结输入（提交 `b370b6fb`），不能用于新 CC0 钢琴构建。
当前不维护第二套琴体；重现历史结果须使用原提交与原合同，不能改写旧 SHA 混用轨迹。
仅用于单独的 visionOS 27.2 模拟器 App。用 Xcode 27.2 的 `HappyPianistAVP` scheme 构建 Debug，保留默认 Debug dylib，
设置 `PRODUCT_BUNDLE_IDENTIFIER=com.chiimagnus.HappyPianistAVP.R1SkeletonPreview` 和 `CODE_SIGNING_ALLOWED=NO`。
从仓库根运行下列命令（Python 3.11+；`DEBUG_APP` 指向刚构建的 `.app`）：

```sh
D=$(mktemp -d)
python3 scripts/stage-r1-skeleton-preview.py "$DEBUG_APP" "$D/HappyPianistAVP.app"
```

脚本校验曲谱、琴体和同版资源，只生成新的 App 副本，不安装、不覆盖。将输出副本安装到专用模拟器后，
在曲库选随包的萨蒂《第一号吉姆诺佩蒂》，进入「欣赏」。骨架仅在曲谱时钟的 0–6.670 秒（含两端）显示；
超出后只隐藏骨架，声音、乐谱和琴键照常继续。不从 Documents 读取，普通构建和 Release 不变。

已实际构建并装配同版私有 Debug App，尚未安装；编译与资源校验不替代从原生曲库验证播放、跳转及窗口内外的显隐。
短段只用于看同钟骨架，不代表正式触键、完整演出或真机验收；正式标准见[测试](testing.md#原生-r1-欣赏)。

## R1 离线工具

浏览器演奏与 TypeScript 工具链已退役。模型制作见 [R1 资产制作](../Tools/RecitalAssets/README.md)，原始曲谱及演奏版见 [曲谱资源](../Resources/Recital/Scores/README.md)，
演奏计划使用 [PerformanceExport](../Tools/PerformanceExport/README.md) 导出；App 内使用统一原生音频引擎，不再依赖单独的音频构建工具。

## 钢琴音源

唯一音源为 FreePats 2016-08-04 YDP Grand Piano（Yamaha Disklavier Pro 录音，CC BY 3.0），存于 [Resources/Audio](../Resources/Audio/)，通过 Git LFS 跟踪。
克隆后执行 `git lfs install` 与 `git lfs pull` 获取实际 SF2；Xcode 直接打包 Audio 文件夹，不下载或解压额外音源。
署名与许可随 App 分发，源文件 SHA-256 为 `8757076aecf80abdad1e8f8f6168370399b06f94481796986e6e75ceca09ad21`。
实时及离线共用 AVAudioUnitSampler、program 0 和固定 -15 dB 余量；欣赏按需生成临时 48 kHz 立体声 CAF，播放、暂停、跳转和结束使用实际样本位置，不随曲谱预存整曲音频。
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
