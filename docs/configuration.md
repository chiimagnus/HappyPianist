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
在[曲谱资源库](#曲谱资源库)切换模型不会重选正在演奏的曲目或重启音频。
原版本的动作若与新模型不匹配，声音与琴键继续，不播放该动作。
要欣赏另一份动作，在曲库选中对应演奏版本再点「欣赏」。
双手等无头部模型和骨架模型使用观众视角。
完整林秋默认从额头看向琴键，并随头部转动。
从视角菜单可切换到接近平视的侧面近景「观众视角」，重点观看演奏者的侧脸、双手与键盘。
捏合缩放只改变视野；双击舞台恢复倍率。

焦点在舞台时，←／→回退／前进 5 秒（按原曲进度），↑／↓不控制相机。
用 W/A/S/D 水平移动，Q 下降、E 上升；可同时拖动转向。
移动或转向后由你控制相机，不再跟随角色。
切换到另一种视角时从该机位开始；再次选择当前视角不会改变位置或缩放。
若焦点在其他控件，先点一下舞台。移动不影响演奏者或钢琴，相机可穿过场景物体。
「正面看手」从琴的另一侧面对演奏者，挡手的琴身会暂时透视，仍显示琴键和已开启的触键提示。
Mac 从视角菜单切换；Vision Pro 从舞台控制栏开启，只有舞台转向，不移动你的视点。
退出该视角恢复琴身；演奏动作、进度和速度不变。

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

替换工具核对签名和标识，正常退出正在运行的安装实例，完整替换 `/Applications/HappyPianistMac.app` 并从安装路径重开。
它会打印上一个包的备份路径，不把新旧资源混拷，不重置 App 设置。真实验收确认运行的是新版。
安装与重开只确认正式包和启动入口；行为验证走[测试入口](testing.md#运行入口)。

## 曲谱资源库

在 Mac 上，用「曲谱 → 曲谱资源库」（⇧⌘L）打开；在 Vision Pro 上，曲谱资源库是主窗口。
选一次「选择曲谱文件夹…」，App 会直接读取其中的 MusicXML/MXL。把同谱的 `.hpperformance` 放在谱子旁边，
就会出现为可选演奏版本，无需逐个导入。可在所选文件夹内按曲目建子文件夹。

- Mac 曲库左侧曲目列表顶部的「模型」列出[本次装配的模型](#mac-models)，例如完整林秋与林秋双手。
  同一份曲谱下只显示匹配所选模型的动作版本；「按谱播放」及没有动作的演奏版本适用于所有模型。
  关闭舞台后也可以先选模型，点「欣赏」才打开舞台。
- 打开曲库或回到前台会刷新，也可以点「刷新」。目录暂时不可用时，接回磁盘、恢复文件访问或重新选择目录。
  在 Vision Pro 上，只能选系统「文件」中可用的目录，不能直接选 Mac 的本地路径。
- 请在 Finder 或「文件」中整理原件。在 App 里点「断开文件夹」只会移除连接，不会删除文件。
  App 不读取旧导入副本，请选择存放原件的目录。
- 选曲只预览乐谱和候选版本。点「欣赏」进入舞台流程后，App 才验证所选版本并准备播放。没有额外版本也能按谱播放音乐和琴键；
  缺少动作或超出动作片段时，人物保持停姿，音乐继续播放。
  Mac 舞台菜单可切换当前曲目的演奏版本；切到其他曲目时先按原谱准备演奏。
- 播放工具栏的「音符光柱」默认关闭，有机械触键计划的演奏开启后，最多预示 3.2 秒的音符；光柱提示左右手和时序，不证明手指触键。

## 资源与权限

- App 图标在 `Resources/App/`。Mac 由 Xcode 编译 `MacAppIcon.icon`；
  它沿用 visionOS 图标中的钢琴线稿和水彩，在 Icon Composer 中使用方形画布和纸色底。
  visionOS 继续使用 `Assets.xcassets` 中的三层 `AppIcon`。
- 整个 `Resources/` 均为本机私有资源，不进入 Git 或随仓库分发。它包含 App 图标、音源、舞台、钢琴和人物资产。
  新检出仓库没有自动恢复机制；构建、安装和依赖真实舞台的测试前须先准备完整本机目录。
  Xcode 根据[舞台配置](#选择研发舞台)打包实际使用的 USDZ、标定及已有独立导入合同，不打包作者 Blend。
  正常曲库的曲谱与演奏文件从授权目录读取，不随 App 打包。
- 部分本地研究素材不随源码分发。
  资源缺失导致的构建错误、跳过或降级不等于对应功能通过验收。
- `Packages/RealityKitContent` 保留左右手 USD 和骨架，供人物建模与[导入验证](testing.md#手部建模素材)使用。
  修改绑定时同步更新生成源、两份资产与测试参考姿态。
- `Packages/PianoNotation` 独立拥有 Bravura 1.392 与 OFL 许可证，按进程注册包内字体；
  App 不再声明 `UIAppFonts` 或保留重复字体。

## R1 欣赏资源

### 选择研发舞台

Mac 和 visionOS 共用同一个默认林秋舞台，所有构建配置都读本机
`Resources/Performer/LinQiu/stage.json`。新检出仓库需先准备私有角色资产；资产制作及原生绑定流程见[人物工具说明](../Tools/Performer/README.md)。
模型与钢琴按配置引用并核对身份，不把一份模型的动作贴到其他模型。

`R1_STAGE_ASSET_ROOT` 默认是仓库根目录。修改资源引用后刷新 Xcode 沙箱输入：

```sh
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" --write-xcode-inputs
```

构建把本次选定的舞台装入 `R1Stage.bundle`，不装配曲目或动作。复现历史研究用当时的冻结素材与构建命令。

| 配置内容 | 行为与边界 |
| --- | --- |
| `performer` | 引用原生模型、源身份、实际骨数、许可及独立原生导入合同。有 `rig` 才能求解腕臂和手指；`calibration` 引用的文件含 `sustainFoot` 才驱动足部。两项可分别配置；静态模型不发布骨骼动作。 |
| `performer.seating` | 可选的角色坐姿标定。用整数毫米指定 `depthOffsetMM`（−250 至 250，负值向琴）和 `seatHeightMM`（350 至 600，琴底坐标中的座面高度）。省略时保持资产制作时的凳位和座高。 |
| `piano` | 引用原生模型与同版键盘／键程／踏板／琴凳几何；音乐规划、琴键与踏板回放核对同一几何身份。 |
| `presentation.scale` | `(0, 1]` 的普通预览目标比例，默认 `1`，同时缩放人物与钢琴；窗口适配可进一步缩小。真实大小模式按源资产米制 1:1，外层补偿内部展示比例；系统限制空间时显示最终实际比例，不把半尺寸报为 100%。 |
| `presentation.yawRadians` | `[-π, π]` 的整体舞台朝向，默认 `0`；内部舞台节点保存该变换，窗口居中与尺寸适配不会覆盖它。 |
| 动作 | 源舞台配置不声明动作；Debug 与 Release 均通过[运行时动作](#运行时动作)加载。 |

身体尺度、坐姿与触键几何已烘焙在对应资产和标定中，不能用展示比例修改人物而保留旧接触轨迹。
座高只沿竖直方向调整琴凳，保留凳脚基面及凳面前后尺寸；键盘与踏板不移。
有坐姿时按所选模型的髋位、大小腿和足底标定；目标为从实际坐垫前缘量起的 1/3–1/2，不按总身高套用同一凳位。
配置不会自动改变骨架或修复接触。先验证该模型实际具备的骨骼、静姿和接触，再计算对应动作。
替换任一物理输入后，`physicalIdentity` 改变；研究动作和配置化完整动作须重新产生对应身份。
正式空间描述携带 `stagePhysicalIdentity`，只有含动作时要求它与当前物理输入一致；
无动作的完整音乐仍可使用静态人物和真实琴键／踏板回放。
完整空间动作必须重新建立同版角色的独立可信绑定；不得仅修改动作哈希。静态配置直接由构建安装器装配。

<a id="performer-import"></a>
### 内部替换演奏模型

只在开发构建中显式指定 `R1_STAGE_CONFIGURATION`，不要改正式构建基线。
用同版 USDZ、原生导入合同及该模型所需的标定更新配置，再按上文刷新 Xcode 输入清单。
最终用宿主测试验证 RealityKit 读回和适用的静姿、接触与动作。
资产制作见[人物资产制作](../Tools/Performer/README.md)。

<a id="mac-models"></a>
### 配置 Mac 曲库模型

主模型由 `R1_STAGE_CONFIGURATION` 选择，Mac 默认模型清单另外装配「林秋骨架」。
需要并列查看其他模型时，创建本机 JSON 清单：

```json
{
  "version": 1,
  "configurations": [
    "Resources/Performer/LinQiuHands/stage.json",
    "Tools/Build/linqiu-skeleton.json"
  ]
}
```

各路径相对于 `R1_STAGE_ASSET_ROOT`。模型 ID 不重复，所有模型使用同版钢琴和几何。
独立物理模型须先生成[独立导入合同](../Tools/Performer/README.md#原生导入绑定)；
「林秋骨架」引用林秋的配置，仍用同一个物理绑定和演奏动作，只画清单声明的可见关节。
将「林秋骨架」加入清单后，可从曲谱资源库左栏的「模型」下拉选择。
刷新 Xcode 输入后，
为上文的 Mac 构建命令追加 `R1_MAC_MODEL_LIST="$models"`。

```sh
models="/absolute/path/to/models.json"
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" --model-list "$models" --write-xcode-inputs
```

要仅装配主模型，传入 `configurations` 为空数组的模型清单。
更换钢琴时，清单中的其他模型也必须改用同版钢琴；骨架展示配置只用于 Mac。
模型下拉不创建、复制或导入曲谱；
用普通[曲谱资源库](#曲谱资源库)加载同谱、同模型的演奏文件。

### 运行时动作

模型动作从同版演奏文件中读取，不另选或另存一个动作文件。
动作片段只影响标注的时间区间，不裁掉音乐和琴键，也不被标为整曲动作。

### 音乐与空间归档

曲库不预装曲目。每首只需原始 MusicXML/MXL 和可选的 `.hpperformance`。
「按谱播放」使用原谱的音符、速度、停顿和踏板，不预测指法或踏板，也不另存时间表或音频。
联评版不含人物动作。可以比较踏板带来的延音；只换指法不会改变声音。详见[归档与播放契约](architecture.md#r1-欣赏归档与播放)。

谱架由同版 MusicXML 生成原生谱纸和内存纹理，不打包 PDF/PNG；目前最多呈现开篇两页。
音频由统一音源生成临时 CAF，不随曲谱分发。运行中若音频中断或输出设备变化，会暂停并提示恢复。

仅 Debug 测试宿主的显式研发目录可从既有冻结清单复现实验；正常 App 不读取旧目录。
完整人物演奏仍须完成[演奏验收](testing.md#r1-quality)，格式读取通过不等于演奏通过。

#### 原生空间动作合同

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
内置林秋包含独立核验的原生绑定，不包含随包动作。原生固定通道、解剖补偿及完整动作的验收判据见[原生绑定与入场](testing.md#原生绑定与入场)；
研究操作见 [原生动作运行手册](../Tools/Testing/native-motion-research.md)。
静态转换可以不含 motion，用于明确标注的静态预览及候选审查；正式演出仍须通过同版完整动作与空间验收。
带人物动作的版本必须有同版机械触键窗口；仅原谱播放按实际 MIDI 按住区间驱动琴键，不伪造手指或人物动作。

资产制作与验证见[钢琴资产说明](piano-assets.md)与[人物资产工具说明](../Tools/Performer/README.md)。

## 钢琴音源

唯一音源为 FreePats 2016-08-04 YDP Grand Piano（Yamaha Disklavier Pro 录音，CC BY 3.0），
由本机私有 `Resources/Audio/` 提供；Xcode 打包整个 Audio 文件夹，不下载额外音源。
署名与许可随 App 分发；音源身份由本机资源文件校验。来源与许可见[第三方资源署名](third-party-assets.md)。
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
