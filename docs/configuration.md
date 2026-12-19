# 配置与运行环境

## 原生 App

`HappyPianist.xcodeproj` 提供 Vision Pro 应用和 [Mac 欣赏入口](#mac-recital)。

### Vision Pro

目前日常验收只在 [Mac App](#mac-recital) 进行，不启动 Vision Pro 真机或 Simulator。
下述 visionOS 流程只在明确重启该平台验收时使用。SDK 基线为 Xcode 27.2、visionOS 27.2，App 与测试 target 使用 Swift 6，
共享包以 SwiftPM 6.2 为工具链基线。
Vision Pro App 与共享包的最低部署目标仍是 visionOS 26.0，这只是构建配置，不代表已验证或承诺旧系统兼容。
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
Makefile 默认按可用设备顺序选择，不能保证选中目标 runtime；
模拟器构建、运行、测试及日志命令须显式传入已核对的 SIMULATOR_ID。
缺少目标设备时报告，不为本项目安装或启动旧系统。
使用 `make help` 查看构建、运行、日志及配置覆盖选项；
真机须已配对并具备相应签名与权限，使用 `make run:device DEVICE_ID=<udid>`。
测试命令和证据要求见[测试](testing.md)。

Makefile 与 Xcode 共用默认 DerivedData，测试报告默认位于 `.build/TestResults`。
并行任务不要争用同一构建产物和结果目录。

<a id="mac-recital"></a>
### Mac 欣赏

在 macOS 27.2 及以上直接欣赏演出，不启动模拟器。

默认选中萨蒂。空格播放或暂停，拖动进度条定位。
默认从演奏者额头看向琴键，并随头部转动。
从视角菜单可切换到接近平视的侧面近景「观众视角」，重点观看演奏者的侧脸、双手与键盘。
捏合缩放只改变视野；双击舞台恢复倍率。

用 W/A/S/D（或方向键）水平移动，Q 下降、E 上升；可同时拖动转向。
移动或转向后由你控制相机，不再跟随角色。
切换到另一种视角时从该机位开始；再次选择当前视角不会改变位置或缩放。
若焦点在其他控件，先点一下舞台。移动不影响演奏者或钢琴，相机可穿过场景物体。
这些相机操作仅限 Mac，不改变 Vision Pro 的实际观察视角。

从菜单「曲谱 → 曲谱资源库」（⇧⌘L）打开独立窗口。舞台「曲目与版本」保留内置演出，并显示资源库中已有演出计划的曲目；版本子菜单按实际载入项勾选。
没有动作的演奏档案仍可播放音乐和琴键；用「乐谱」查看由当前曲谱生成的五线谱。
琴键在实际按住的时段亮起，松键即熄；延音踏板不会延长亮灯。
亮键和「音符光柱」沿用相同手别颜色：左手蓝色、右手绿色。关闭光柱不影响琴键高亮。
Mac 预览不能代替 Vision Pro 空间交互或动作质量验收。

本机安装用 `HappyPianistMac` 的 Release 产品（显示名 **Happy Pianist**，
标识 `com.chiimagnus.HappyPianistMac`），放在 `/Applications/HappyPianistMac.app`。
代码与随包资源不按 Debug／Release 提供不同功能。安装使用常规优化构建；不用特殊宏，也不用混装旧 App 的资源。

```sh
build="$PWD/.build/mac-local-release"
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistMac -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$build" build
codesign --verify --strict --deep "$build/Build/Products/Release/HappyPianistMac.app"
bash Tools/Build/replace-mac-app.sh "$build/Build/Products/Release/HappyPianistMac.app"
```

旧 Study 目录保留原文件，但不再迁移或自动加载；需要的曲谱和演奏版本从资源库导入。

替换工具核对签名和标识，正常退出正在运行的安装实例，完整替换 `/Applications/HappyPianistMac.app` 并从安装路径重开。
它会打印上一个包的备份路径，不把新旧资源混拷，不重置人物、曲库或设置。真实验收确认运行的是新版。
日常交付都从正式安装路径重开，检查曲目菜单、舞台和操作入口。未加载同版动作时，打开仍是萨蒂的音乐与琴键。

Mac App 从自己的 Application Support 中读取 `HappyPianist/UnravelReference/replay.json`；存在且匹配当前舞台时可回放，
该索引指定同目录 `unravel-timeline.json` 和 `motion.json` 的 SHA-256。文件不进 App 包。
该入口使用视频对齐的参考演奏事实来合成钢琴声音、回放琴键和驱动人物。它不是 MusicXML 曲库档案，不使用原视频音轨，不代表原演奏指法或触键验收。
只有真实完成 0–248 秒并通过舞台绑定的动作可随该曲播放；本地参考素材不加入仓库或发布包。

## 曲谱资源库

Mac 与 visionOS 共用原生曲谱视图。新曲库不自动加入曲目：
点「导入曲谱」可多选 MusicXML／MXL，打开封面可看实际谱面。
选择预览人物不会换舞台；只在点「欣赏」后按选定版本和人物准备演出。没有匹配演出时仍可看谱。

- **人物**：从资源库「导入人物」选合规目录。通过校验后进入共用人物列表，不替换当前角色。见[人物目录](#performer-import)。
- **演奏版本**：在目标曲谱内选「添加到此曲谱 → 导入演奏版本」。目录包含 `manifest.json` 及清单引用的曲谱、演奏计划、演奏数据和钢琴几何，不包含内嵌动作。
  不同谱文件须附 `owner-score.json`，写入 `ownerScoreSHA256` （目标曲谱）和 `versionScoreSHA256` （版本曲谱），并核对开篇音符；同谱多计划无需此文件。
- **动作**：选定版本和人物后，从同一个「添加到此曲谱」菜单导入动作 JSON。只有同版曲谱、计划及人物与琴匹配的文件才可用；动作片段不是整曲。

## 资源与权限

- `Resources/Music/` 按曲目保存 MusicXML、原谱、MIDI、录音及谱页；媒体与谱面数据使用 Git LFS，
  来源说明和元数据使用普通 Git。
  `Resources/Piano/`、`Resources/Performer/` 各自保存正式模型和制作标定。
  Xcode 根据[舞台配置](#选择研发舞台)打包实际使用的 USDZ、标定及已有独立导入合同，不打包作者 Blend。
  App 包只装配已审核的内置曲谱；本机 Study 在运行时从 App Support 加载。具体曲目以乐曲资源清单为准。
  原始 MP3、MIDI、PDF 不参与常规 App 打包。参见[乐曲资源](../Resources/Music/README.md)。
- 部分本地研究素材不随源码分发。
  资源缺失导致的构建错误、跳过或降级不等于对应功能通过验收。
- `Packages/RealityKitContent` 保留左右手 USD 和骨架，供人物建模与[导入验证](testing.md#手部建模素材)使用。
  修改绑定时同步更新生成源、两份资产与测试参考姿态。
- `Packages/PianoNotation` 独立拥有 Bravura 1.392 与 OFL 许可证，按进程注册包内字体；
  App 不再声明 `UIAppFonts` 或保留重复字体。
- MusicXML 和 MXL 的 imported type 由 App 的 Info.plist 声明，文件导入仍执行实际内容校验。

## R1 欣赏资源

### 选择研发舞台

内置人物为 Rain。Vision Pro 默认构建与 Mac Release 使用 `Tools/Build/stage-rain-v4.json`，
曲库预览、欣赏及离线导出共用该配置与归档加载者。
Rain 的 CC BY 4.0 USDZ、原始尺度及静态标定由仓库管理，详见[人物资产制作](../Tools/Performer/README.md#rain-默认人物)。
正式舞台随包提供已核对的绑定及静止人物；有同版音乐时可回放琴键与踏板，动作另行加载。

Rain 的离线研究配置为 `Tools/Build/stage-rain-research.json`，引用同版实际原生捕获与独立源对照产生的绑定；
它与发行配置使用同一人物模型、标定和琴凳。
制作及复现见[研究绑定](../Tools/Performer/README.md#rain-研究绑定)。该配置不包含已验收的完整动作。
调整物理标定或可信合同继续复用现有构建配置与安装工具。
`R1_STAGE_ASSET_ROOT` 默认是仓库根目录；每个 `file` 相对此根解析，禁止绝对路径、越级与符号链接逃逸，并核对 SHA-256。
Xcode 脚本沙箱使用配置旁的 `.inputs.xcfilelist` 声明真实输入；修改引用后刷新清单：

```sh
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" \
  --stage-configuration "$PWD/Tools/Build/stage-rain-v4.json" --write-xcode-inputs
```

构建工具仅安装所选配置到 App 的 `R1Stage.bundle`，替换旧的构建产物并重写包内相对引用。
产品构建默认装配同一仓库舞台；其他演奏人物通过运行时导入，不改安装包。离线研究可显式选择独立舞台，不作为产品构建配置。

| 配置内容 | 行为与边界 |
| --- | --- |
| `performer` | 引用原生模型、源身份、rig、个体标定、独立原生导入合同、实际骨数与许可。只有静态标定或未建立关节域的模型只能静态显示；静态资产不提供完整动作绑定。 |
| `performer.seating` | 可选的角色坐姿标定。用整数毫米指定 `depthOffsetMM`（−250 至 250，负值向琴）和 `seatHeightMM`（350 至 600，琴底坐标中的座面高度）。省略时保持资产制作时的凳位和座高。 |
| `piano` | 引用原生模型与同版键盘／键程／踏板／琴凳几何；音乐规划、琴键与踏板回放核对同一几何身份。 |
| `presentation.scale` | `(0, 1]` 的普通预览目标比例，默认 `1`，同时缩放人物与钢琴；窗口适配可进一步缩小。真实大小模式按源资产米制 1:1，外层补偿内部展示比例；系统限制空间时显示最终实际比例，不把半尺寸报为 100%。 |
| `presentation.yawRadians` | `[-π, π]` 的整体舞台朝向，默认 `0`；内部舞台节点保存该变换，窗口居中与尺寸适配不会覆盖它。 |
| 动作 | 源舞台配置不声明动作；Debug 与 Release 均通过[运行时动作](#运行时动作)加载。 |

身体尺度、坐姿与触键几何已烘焙在对应资产和标定中，不能用展示比例修改人物而保留旧接触轨迹。
座高只沿竖直方向调整琴凳，保留凳脚基面及凳面前后尺寸；键盘与踏板不移。
按所选人物的髋位、大小腿和足底标定；目标为从实际坐垫前缘量起的 1/3–1/2，不按总身高套用同一凳位。
配置不会自动改变骨架或修复接触。应先验证同版自然坐姿、脚底、踏板和触键，再计算动作，不在播放中调整。
替换任一物理输入后，`physicalIdentity` 改变；研究动作和配置化完整动作须重新产生对应身份。
正式空间描述携带 `stagePhysicalIdentity`，只有含动作时要求它与当前物理输入一致；
无动作的完整音乐仍可使用静态人物和真实琴键／踏板回放。
完整空间动作必须重新建立同版角色的独立可信绑定；不得仅修改动作哈希。静态配置直接由构建安装器装配。
音乐导出使用同样的配置选择入口，见 [PerformanceExport](../Tools/PerformanceExport/README.md)。

<a id="performer-import"></a>
### 人物选择与导入

Mac 从系统菜单栏的「人物」切换；Vision Pro 在曲库的「人物」菜单切换，再进入欣赏。
选「导入人物预览…」，直接选 USD、USDA、USDC 或 USDZ 文件即可预览；直接导入沿用琴凳的原始位置和座高。
原生模型成功加载后立即替换当前人物；站姿或坐姿不符时仍可预览，只提示「坐姿未验证」。
真正的文件或模型加载失败才保留旧人物。重开 App 保留上次选择。
要为人物指定琴凳位置、座高与署名，选择包含以下文件的配置目录。
Mac 切换时保留所选曲目、重新开始播放；同一来源和谱面计划不必重算。
导入人物在 Mac 使用观众视角；不继承上一位人物的姿态或动作。

- `performer.usdz`、`performer.usd`、`performer.usda` 或 `performer.usdc`，四选一。
  模型需要自包含；使用外部纹理或子层时先打包成 USDZ。
  舞台使用米、+Y 朝上、+Z 朝演奏者；需要坐姿时，模型须已相对于钢琴坐好。
  App 不自动绑骨、缩放、摆坐姿或修整模型。
- `performer.json`：名称、许可与琴凳标定。可省略 `jointCount`，由 RealityKit 读取；不填 `seating` 则维持琴凳原位。

```json
{
  "version": 1,
  "title": "我的演奏者",
  "license": "模型的许可或署名",
  "seating": { "depthOffsetMM": -170, "seatHeightMM": 440 }
}
```

琴凳范围与单位沿用[舞台配置](#选择研发舞台)，琴键和踏板保持原位。
模型最多 256 MiB。可选的 `seatFit` 包含同版模型的 `performerSHA256`、
同版钢琴的 `pianoModelSHA256` 与 `pianoGeometrySHA256`，以及按米记录的三维 `leftSupport`、`rightSupport`。
App 核对测点在实际模型表面和凳面前缘 1/3–1/2；制作及整面穿模检查见[人物资产制作](../Tools/Performer/README.md)。
没有证明或读回核对不符，只影响坐姿告警，不阻止预览，不授予动作。

#### 演奏人物目录

「导入演奏人物…」要求一个目录，包含自包含的 `performer.usdz`、上述 `performer.json`（必须有 `seating`）、
`rig.json` 和 `native-import-contract.json`；有同版标定时可附 `calibration.json`。
`rig.json` 版本为 1，填写实际 `modelSHA256`、`left`、`right` 两侧的 `arm`（上臂、前臂、腕）和 `digits`
（拇指至小指，每条链至少三节，从掌骨侧开始）。用原生完整关节路径，不必改成 Rain 的名称。
绑定证明版本为 3，须由同版 USDZ 的原生读回和独立 USD 对照工具生成；不要让 AI 猜测骨数、权重或摘要。
制作和导出见[人物资产制作](../Tools/Performer/README.md#rain-研究绑定)。

```sh
swift run --package-path Tools/PerformanceExport PerformanceExport --validate-performer /path/to/performer
```

CLI 在标准输出返回 JSON：`package-valid` 表示文件、坐姿参数、版本、身份及手指路径预检通过；
失败返回应修改的 `file`、`problem` 和非零退出码，可交给外部建模工具后再做预检。
App 还要在实际 RealityKit 舞台读回原生骨架、蒙皮与对应钢琴；文件预检不等于动作或整曲通过。

### 运行时动作

在选定演奏人物和曲目后，用「演奏动作」菜单准备整曲或导入匹配的外部动作 JSON。
准备在本机执行，可以取消；已经可播放的音乐与琴键不必等候。模型通过不保证某首曲子一定求解成功。
整曲生成只接收覆盖所选整曲并通过原生逐样本及插值检查的输出；失败不替换原动作。
外部文件核对曲谱、演奏计划、演奏事实和舞台的同版身份与文件覆盖，片段按自身范围播放，不补尾、不冒充正式整曲验收。
也可先在系统下载文件，再从菜单选入；App 不依赖网络服务。

本机可播放动作保存在 App 自身的 Application Support。重新打开同版人物和曲目可直接载入；
整曲与片段分开保存，冷载优先整曲，导入片段不覆盖整曲。
改换模型、琴凳或曲谱后不会复用旧结果。Debug 和 Release 都不扫描或打包动作，不需要 Xcode 注册或重装。

### 音乐与空间归档

原生欣赏从 App 资源根目录读取 `R1Recitals.bundle/catalog.json`。
内置与本机多曲目清单、尚未通过原生规划的曲目限制统一见[乐曲资源](../Resources/Music/README.md)。
仓库随 App 分发许可明确的萨蒂《第一号吉姆诺佩蒂》（Gymnopédie n° 1）作为共同基准，位于 bundle 的
`SeedScores/R1Reference/`，优先于 Debug 构建的本地研究曲目，不覆盖用户已保存的选曲。
曲库仅读取 MusicXML，欣赏按同版演奏计划与统一音源生成临时音频，不分发 WAV。
曲谱与计划的实际版本、计数、哈希及授权由归档和乐曲资源说明维护。
以所选曲库谱面的 SHA-256 匹配 manifest 的 score 字段。无音乐归档时只显示静态预览；
有同版音乐但无完整动作时，明确标注音频与乐谱预览，允许播放、看谱、琴键提示和音符光柱。

谱架按 `musicDesk` 标定生成同版 MusicXML 的原生谱纸及内存纹理，不打包静态 PDF/PNG；曲库预览不显示谱纸，
目前最多呈现开篇两页。完整分页归记谱引擎后续阶段。

每首曲目的计划和演奏数据保存在 Resources/Music 对应目录；Xcode 直接从这些目录和共享钢琴几何装配运行资源，
生成包内 catalog 与 manifest。曲目发现及资源清单刷新见[乐曲资源](../Resources/Music/README.md)。
包内目录为版本 1，每首曲目的 manifest 为版本 3。目录列出唯一 `id`、标题、作曲者及相对 manifest 路径；
manifest 记录相同 `id`、前奏等待秒数，以及下列同版文件。
精确字段见 [RecitalArchive.swift](../Shared/Recital/RecitalArchive.swift)。

| 资源 | 契约 |
| --- | --- |
| `score` | 实际演奏版 MusicXML 文件和 SHA-256。 |
| `plan` | PerformanceExport `--recital-plan` 导出的完整原生计划 JSON 与 SHA-256；必须能从同一谱面精确重建。 |
| `performance` | schema 2 的物理演奏 JSON 与 SHA-256，含物理击键、所有者、踏板、小节与解释配置身份。 |
| `keyboard` | 联合手别／指法规划实际使用的键盘几何 JSON 与 SHA-256；必须与计划及 performance 的规划配置一致。 |
| `spatial` | 可选空间描述文件和 SHA-256；记录所选舞台的人物／钢琴、实际键盘几何、源资产身份、全部网格覆盖与关节静止姿态；不另行加载归档内模型。正式演出还必须具备同版完整动作。 |

局部改指只接受本机 Study 归档或显式加载的研究舞台，不装进默认曲库。规划配置中的 `retaining` 绑定原候选及其计划摘要；冷载时先从谱面复建原计划，再重算指定范围内的自动指号，不改手别或明示指法。
同手同指快速复击须整组处理，不能只改一端。Release 不装配或读取这类候选。

路径必须留在 bundle 内，拒绝绝对路径、越级与符号链接逃逸。
目录及 manifest 上限 1 MiB，谱面与计划等文档上限 64 MiB；文件按 SHA-256 流式校验。
曲目接入步骤和音源、资产、完整演出及真机质量门必须一起核销，格式校验成功不等于验收通过。
运行中若音频中断或输出设备变化，会暂停并提示恢复；不同真实音频 route 仍需逐项验证。

空间坐标为米、Y 向上、+Z 朝演奏者；键盘几何 SHA 必须等于该 performance 的手别分配输入身份。
空间描述为 schema 3，记录骨骼父子关系、源 primitive 的索引、对应原生 modelID 与 partID、顶点／三角形数、
实际形态通道及适用的左右手语义。
空间描述与几何各限 1 MiB，所选舞台的人物和钢琴 USDZ 各限 256 MiB；完整动作 JSON 上限 64 MiB。
原生空间归档不引用建筑、房间或捕获环境光；人物与钢琴使用同一舞台的必要照明。
正式动作使用文档版本 6、`complete-local-trs/v1`，包含全部关节局部 TRS 与逐 primitive 形态权重；
正式与研究动作均须声明 `anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph`：局部旋转使用
SLERP、实际形态权重线性插值，许可的解剖父级补偿平移由固定静止偏移和当时父姿态计算；其余平移及全部 scale 固定。
原始端点先严格校验，旧插值标签拒绝；不要求固定骨数、角色专有骨名或形态通道。
Debug 的 `research-local-trs/v1` 独立保存研究来源与有效时间范围，正式构造器继续拒绝这类候选。
绑定人物、rig、钢琴及实际 performance／geometry 文件 SHA，帧须覆盖 0 至同一演奏终点，并完整记录四个机械事件边界的接触。
正式构造器拒绝缺失覆盖、未解决的质量问题和来源不一致；失败窗口夹具不能充当完整动作。
经过完整验证的人物原生导入布局由受控舞台配置引用的独立原生导入合同固定，随当前选择安装到 `R1Stage.bundle/Contracts/`。
`RecitalNativeImportContract` 保存实际导入的模型、网格部件、拓扑计数、材质索引及数量、骨架和形态组，
并绑定人物、rig、钢琴与几何身份；合同 JSON 上限 1 MiB，其 SHA 来自 App 独立受控配置，
不能由曲目归档自行声明信任。缺失、重复、损坏、所选资产或标定错配均拒绝。
每次准备发布者时，通过公开 API 检查实际模型／部件身份、材质数、全部关节路径与静止矩阵、形态组／名称／默认权重，
并在同一次 `MeshResource.contents` 捕获中核对全部部件几何、原序蒙皮槽和 inverse bind 哈希。
模型相对资产根的变换也须匹配。映射及姿态约束只准备一次，逐帧发布不重新读取网格。
更换资产、转换器或验证 SDK 时，须重新完成实际完整导入、几何和 GPU 审查，再核对或更新合同与固定 SHA。
内置 Rain 包含已核对的原生绑定，不包含随包动作。原生固定通道、解剖补偿及完整动作的验收判据见[原生绑定与入场](testing.md#原生绑定与入场)；
研究操作见 [Rain 运行手册](../Tools/Testing/rain-research.md)。
静态转换可以不含 motion，用于明确标注的静态预览及候选审查；正式演出仍须通过同版完整动作与空间验收。
机械触键窗口须由演奏文件明确给出，缺少时拒绝空间播放，不凭默认毫秒数重建。

资产制作与验证见 [钢琴资产](../Resources/Piano/README.md)、[人物资产](../Tools/Performer/README.md)；
音乐重建见 [PerformanceExport](../Tools/PerformanceExport/README.md)。

## 钢琴音源

唯一音源为 FreePats 2016-08-04 YDP Grand Piano（Yamaha Disklavier Pro 录音，CC BY 3.0），
存于 [Resources/Audio](../Resources/Audio/)，通过 Git LFS 跟踪。
克隆后执行 `git lfs install` 与 `git lfs pull` 获取实际 SF2；Xcode 直接打包 Audio 文件夹，不下载或解压额外音源。
署名与许可随 App 分发；实际音源身份由资源文件与 Git LFS 管理。
双端离线合成共用 AVAudioUnitSampler、program 0、+3 dB 采样增益及 Apple 原生峰值限制器
（1 ms 前瞻、约 1 dB 输出余量），生成临时 48 kHz 立体声 CAF。用户通过系统音量控制播放；
运行时资源所有权见[架构](architecture.md#现有用户流程)。
YDP 不具有完整 Salamander 的独立琴弦共鸣、松键与踏板噪声采样；标准延音踏板及动态表现仍须实际验证。

## 常见问题

| 现象 | 先检查 |
| --- | --- |
| Simulator 不可用 | `make destinations`、SIMULATOR_ID 与 Xcode SDK。 |
| 测试超时 | result bundle、Simulator 诊断和测试生命周期；不要移除 timeout 掩盖卡死。 |
| 音频或模型资源缺失 | Xcode 资源引用、本地 SoundFont/模型是否存在。 |
