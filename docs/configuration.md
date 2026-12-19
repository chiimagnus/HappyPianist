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

启动打开舞台，并恢复上次成功载入的曲谱及演奏版本，不自动播放。
原演奏版本不可用时可按原谱播放；原谱已删除则不选其他曲目。
选出演奏版本后可按空格播放或暂停，拖动进度条定位。
macOS 与 visionOS 的舞台播放栏均可选择 0.5×、0.7× 或 1.0×，默认 1.0×。
调速不改变音高；进度条仍显示原曲时间，琴键及人物随同一时间播放。
默认从演奏者额头看向琴键，并随头部转动。
从视角菜单可切换到接近平视的侧面近景「观众视角」，重点观看演奏者的侧脸、双手与键盘。
捏合缩放只改变视野；双击舞台恢复倍率。

用 W/A/S/D（或方向键）水平移动，Q 下降、E 上升；可同时拖动转向。
移动或转向后由你控制相机，不再跟随角色。
切换到另一种视角时从该机位开始；再次选择当前视角不会改变位置或缩放。
若焦点在其他控件，先点一下舞台。移动不影响演奏者或钢琴，相机可穿过场景物体。
这些相机操作仅限 Mac，不改变 Vision Pro 的实际观察视角。

从舞台「曲目与版本」可打开[曲谱资源库](#曲谱资源库)，也可直接切换当前曲目的演奏版本。
用「乐谱」查看由当前曲谱生成的五线谱。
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
安装与重开只确认正式包和启动入口；行为验证走[测试入口](testing.md#运行入口)。

Mac App 从自己的 Application Support 中读取 `HappyPianist/UnravelReference/replay.json`；存在且匹配当前舞台时可回放，
该索引指定同目录 `unravel-timeline.json` 和 `motion.json` 的 SHA-256。文件不进 App 包。
该入口使用视频对齐的参考演奏事实来合成钢琴声音、回放琴键和驱动人物。它不是 MusicXML 曲库档案，不使用原视频音轨，不代表原演奏指法或触键验收。
只有真实完成 0–248 秒并通过舞台绑定的动作可随该曲播放；本地参考素材不加入仓库或发布包。

## 曲谱资源库

在 Mac 上，用「曲谱 → 曲谱资源库」（⇧⌘L）打开；在 Vision Pro 上，曲谱资源库是主窗口。
两端共用曲谱资源库。选择曲谱可预览乐谱和演奏版本，不会开始演出。
Mac 舞台菜单可直接切换当前曲目的演奏版本；选其他曲目会打开资源库并定位到该曲。
Vision Pro 启动时在曲库恢复上次演奏曲谱和版本，仍需点「欣赏」打开舞台。

- 工具栏「＋」可导入 MusicXML 或 MXL。选曲后，也可在同一菜单添加同谱的 `.hpperformance`。
- 在「⋯」中删除当前演奏版本，确认后回到「按谱播放」，保留原谱和其他版本。
  若要移除曲库里的整首曲谱，请选「删除曲谱…」。
- 点「欣赏」进入舞台。没有额外版本也能按谱播放音乐和琴键；
  缺少动作或超出动作片段时，人物保持停姿，音乐继续播放。

## 资源与权限

- App 图标在 `Resources/App/`。Mac 由 Xcode 编译 `MacAppIcon.icon`；
  它沿用 visionOS 图标中的钢琴线稿和水彩，在 Icon Composer 中使用方形画布和纸色底。
  visionOS 继续使用 `Assets.xcassets` 中的三层 `AppIcon`。
- `Resources/Piano/`、`Resources/Performer/` 各自保存正式模型和制作标定。
  Xcode 根据[舞台配置](#选择研发舞台)打包实际使用的 USDZ、标定及已有独立导入合同，不打包作者 Blend。
  自己的曲谱和演奏资料通过资源库导入，不随 App 打包。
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
Mac 与 visionOS 默认装配 Rain，不提供导入或切换人物的入口；旧人物和动作文件保留，不读回旧人物选择。
开发可从现有构建入口显式装配同版视觉候选，舞台标签不影响显示。包内舞台不携带研究动作；动作仍通过同版身份校验。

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
### 内部替换演奏人物

只在开发构建中显式指定 `R1_STAGE_CONFIGURATION`，不要改正式构建基线。
用同版 USDZ、rig、原生导入合同及个体标定更新配置，再按上文刷新 Xcode 输入清单。
可先对包含 `performer.usdz`、`performer.json`、`rig.json`、`native-import-contract.json` 的目录做预检（可附 `calibration.json`）：

```sh
swift run --package-path Tools/PerformanceExport PerformanceExport --validate-performer /path/to/performer
```

`package-valid` 只证明文件和绑定元数据通过预检；还须用宿主测试验证 RealityKit 读回、坐姿和同版动作。
资产制作见[人物资产制作](../Tools/Performer/README.md)。

### 运行时动作

人物动作随同版演奏文件导入，不另选或另存一个动作文件。App 核对实际曲谱、演奏计划和人物、琴凳、钢琴的物理身份。
动作片段只影响标注的时间区间，不裁掉音乐和琴键，也不被标为整曲动作。
旧版本与旧动作文件保留原件，但不自动导入新版。

### 音乐与空间归档

App 不预装曲谱或演奏版本。每个曲目只需两类文件：原始 MusicXML/MXL，及选用时的一份 `.hpperformance`。
演奏文件内含标题、原样 UTF-8 演奏计划（`planJSON`）及可选动作，格式见 [RecitalPerformanceFile](../Shared/Library/RecitalVersionImport.swift)。
选中曲谱和同版动作必须匹配演奏计划的原始身份；导入时从同版实谱精确复算，重开只核验已有指法，不重新挑选。新增或替换动作不改变演奏计划的字节身份。
「按谱播放」按曲谱的音符、速度、停顿和踏板回放，不推算指法，也不另存时间表或音频。

谱架由同版 MusicXML 生成原生谱纸和内存纹理，不打包 PDF/PNG；目前最多呈现开篇两页。
音频由统一音源生成临时 CAF，不随曲谱分发。运行中若音频中断或输出设备变化，会暂停并提示恢复。

仅 Debug 测试宿主的显式研发目录可从既有冻结清单复现实验；正常 App 不读取旧目录。
完整人物演奏仍须完成[演奏验收](testing.md#r1-quality)，格式读取通过不等于演奏通过。

空间坐标为米、Y 向上、+Z 朝演奏者。几何文件只由舞台持有，联合手别和指法规划、琴谱纸面都使用舞台实际核验过的同一份几何。计划的键盘身份与舞台不符时，拒绝演出。
空间描述为 schema 3，记录骨骼父子关系、源 primitive 的索引、对应原生 modelID 与 partID、顶点／三角形数、
实际形态通道及适用的左右手语义。
空间描述与几何各限 1 MiB，所选舞台的人物和钢琴 USDZ 各限 256 MiB；完整动作 JSON 上限 64 MiB。
原生空间归档不引用建筑、房间或捕获环境光；人物与钢琴使用同一舞台的必要照明。
当前用户演奏文件嵌入 `research-local-trs/v2` 动作；同版已验证范围以外保持停姿。内部完整演奏验收使用文档版本 7、`complete-local-trs/v1`，包含全部关节局部 TRS 与逐 primitive 形态权重；
正式与研究动作均须声明 `anatomical-parent-offset/slerp-anatomical-local-rotation/linear-morph`：局部旋转使用
SLERP、实际形态权重线性插值，许可的解剖父级补偿平移由固定静止偏移和当时父姿态计算；其余平移及全部 scale 固定。
原始端点先严格校验，旧插值标签拒绝；不要求固定骨数、角色专有骨名或形态通道。
`research-local-trs/v2` 独立保存研究来源与有效范围，只在同版计划和同一物理舞台回放。正式构造器拒绝这类候选。
正式动作绑定实际计划文件 SHA 及人物、骨架、钢琴、键盘身份；帧须从 0 覆盖到该计划的演奏终点，
并完整记录四个机械事件边界的接触。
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
带人物动作的版本必须有同版机械触键窗口；仅原谱播放按实际 MIDI 按住区间驱动琴键，不伪造手指或人物动作。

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
