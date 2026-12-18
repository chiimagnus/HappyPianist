# 人物资产制作

正式人物、源模型及标定位于 `Resources/Performer/Rain/`。钢琴见 [钢琴资产](../../Resources/Piano/README.md)。

## Rain 默认人物

[Rain 署名与许可](../../Resources/Performer/Rain/ATTRIBUTION.md) 单独管理。官方原始 `rain-v3.4.blend` 与生成的 `performer.usdz` 均由 Git LFS 管理。先执行 `git lfs pull`，再按以下命令转换：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --threads 4 --disable-autoexec \
  Resources/Performer/Rain/rain-v3.4.blend --python-exit-code 1 \
  --python Tools/Performer/native/export_rain_preview.py -- NEW_DIRECTORY
```

实际用 Blender 5.1.1 转换由 5.2 开发版制作的源文件；存在版本兼容警告。转换结果 16 个源网格、392 个原变形骨骼及一个新增根骨，macOS RealityKit 实际读回 393 个骨骼节点。皮肤 UDIM 转为普通 UV 图集，烘焙原基础色；不把离线控制器、形态驱动、复杂着色器伪称为原生等价实现。贴图烘焙后只保留实际非零的变形骨骼权重与最终 UV；不导出制作阶段的遮罩、重复顶点组及无用属性。重新转换的不同字节必须重新核验，不能冒用已有标定身份。

Rain 保持原始真人尺度（头顶至鞋底、不含头发约 1.623 m），不缩放人体或拉长骨骼。`rain_stage_fit.py` 用正式琴凳、琴键和踏板三角面做静态摆位；双手距 0.74 m 高白键约 4 mm，右鞋距踏板约 1 mm，具体见 `calibration.json` 的 `staticFit`。当前座面目标取整条裤子的最小间隙，可被前大腿近点主导，不证明双侧后坐区接触。实测后坐区在坐垫投影内仍留有间隙；只前后移动琴凳不能补上这一高度差，详见 [P1-T2 几何验收](../../.github/features/r1-recital-performer/plan-p1.md#p1-t2)。

`Tools/Build/stage-rain-v4.json` 是 Debug 与 Release 的唯一默认舞台配置；App 曲库显示 CC BY 署名。静态测量仅检查有限表面的顶点垂直间隙与关节摆位，不证明全表面碰撞、88 键可达性、连续触键或踏板运动。动态绑定与实际动作仍须按同版人物、钢琴重新验证。

### Rain 直立坐姿候选

使用 [坐姿标定工具](native/fit_rain_seating.py)，先在同版作者骨架和真实钢琴上搜索，
再导出通过静态筛选的角色模型与独立舞台配置。它检查后坐外裤面落在坐垫前缘起的 1/3–1/2、
坐垫交叠以及鞋底、踏板和双手间隙，不用总身高推算凳位，也不缩放骨架。
双侧外裤面是可量测代理，不证明臀部承重或演奏中的坐姿稳定。

从仓库根目录用 Blender 5.1.1 和原始 Rain 源运行：

```sh
mkdir -p "$PWD/.build"
trial="$(mktemp -d "$PWD/.build/rain-seat.XXXXXX")"
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" -b --threads 5 --disable-autoexec Resources/Performer/Rain/rain-v3.4.blend \
  --python-exit-code 1 --python Tools/Performer/native/fit_rain_seating.py -- "$trial/measures.json" --forward-bench
"$blender" -b --threads 5 --disable-autoexec Resources/Performer/Rain/rain-v3.4.blend \
  --python-exit-code 1 --python Tools/Performer/native/fit_rain_seating.py -- \
  "$trial/candidate" --export-static "$trial/measures.json"
```

要在 Mac 查看新坐姿，显式用该舞台构建 Debug 预览。普通 Release 仍会打包默认坐姿。

```sh
stage="$trial/candidate/stage.json"
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" --configuration Debug \
  --stage-configuration "$stage" --write-xcode-inputs
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistMac -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$trial/MacBuild" \
  R1_STAGE_CONFIGURATION="$stage" \
  PRODUCT_BUNDLE_IDENTIFIER=com.chiimagnus.HappyPianistMac.UprightPreview build
app="$trial/MacBuild/Build/Products/Debug/HappyPianistMac.app"
bundled_model="$app/Contents/Resources/R1Stage.bundle/Models/Performer/performer.usdz"
cmp "$trial/candidate/performer.usdz" "$bundled_model" && open "$app"
```

从观众视角看背部与琴凳；人物保持静止，音乐和琴键可正常播放。
舞台配置绑定该次生成物的 SHA-256，不复用旧动作。
要替换默认人物，仍须对同版资产重算并验证连续触键、踏板和完整表演。

### 从无骨架的 T-pose 制作静态坐姿

对扁平、米制、+Y 向上且面朝 +Z 的原模型，先在制作工具里量出骨盆、肩肘腕和髋膝踝，
再用 `bake_seated_tpose.py` 将测量配方烘焙成独立 USDZ。不覆盖源文件或已有产物。
有作者骨架时优先使用该骨架；这个工具不推断骨架，也不支持把任意造型自动坐好。

```sh
blender_python=/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13
"$blender_python" Tools/Performer/native/bake_seated_tpose.py \
  "$source_usd" "$pose_recipe" "$performer_directory/performer.usdz"
```

配方以 `version: 1`、`sourceSHA256` 固定输入。`sourcePelvis`、`targetPelvis` 使用米制世界坐标；
`arm` 的 `shoulder`、`elbow`、`wrist` 与 `leg` 的 `hip`、`knee`、`ankle`，
横向分量写相对于源角色中线的正偏移。目标腕、踝及肘膝偏向使用琴前坐标，另一侧镜像。
`blend` 记录平滑混合区间 `[起点, 宽度]`；`support` 在明确的横向、高度、深度范围内限制下沉的座面表皮。
输出保留原模型纹理和三角拓扑，但不含可用于演奏的骨骼。制作后必须执行下方的实际几何检查。

### Peppermint 本机坐姿与演奏研究

原预览 USDZ 没有骨架，原始 `Peppermint.blend` 有作者的全身及十指骨骼和蒙皮。
用原骨架制作坐姿并在该姿态重绑，不从预览形状猜权重。
生成时略去武器、垂带及原渲染器专用轮廓；保留原始比例和有效蒙皮。
位置和非零蒙皮权重完全相同的重复面只保留一片，优先保留底材而非描线；
不对近邻顶点做容差焊接，也不放宽动作求解器的表面拓扑校验。
素材许可未核实可再分发，只使用本机已有原件，模型、贴图和完整捕获不进 Git 或发行包。

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" --factory-startup -b --disable-autoexec "$source_blend" --python-exit-code 1 \
  --python Tools/Performer/native/export_peppermint_seated.py -- "$new_performer_directory"
```

选择生成目录[导入人物](../../docs/configuration.md#performer-import)，不要只选 USDZ 文件，
否则不会带入同版琴凳标定。目录旁的 Blender 文件可编辑骨架，原件不改。
普通人物导入仍是静态预览；仅数出骨骼或观察手靠近键盘不算演奏。

动态研究沿用下方的 RealityKit 捕获和独立 USD 对照。
用同版导出模型、`rig.json`、坐姿配置和当前钢琴建立本机 Debug 舞台，
把待验证配置通过 `export_rain_binding.py --source-profile` 显式传入。
生成的合同只核实原生关节、网格、蒙皮和位姿身份；
随后才用[原生动作测试](../Testing/rain-research.md)生成并检查真实音乐窗口。
未经同角色的触键及连续性检查，不发布动作、不复用 Rain 的候选。

### 检查导入人物的静态坐姿

对已烘焙成最终三角表面的坐姿，在 Blender 中检查[人物导入配置目录](../../docs/configuration.md#performer-import)。
允许同一坐姿作为静止绑定姿态；检查器会核对原生蒙皮定义在静止态不会改变待测表面。
先从实际模型标定左右后坐测点，再把本次模型及钢琴的文件身份写入坐姿配置；不要从人物外接盒推算测点。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  --python-exit-code 1 --python Tools/Performer/native/check_seated_asset.py -- "$performer_directory"
```

该命令只读，核对同版文件、落座点到真实坐垫的间隙和前后位置，
并检查人物与琴凳、钢琴实际三角面的静态交叠。重导模型或更改凳位、座高后须重新核对。
通过不证明承重、封闭体包含、手键连续接触或演出质量；还需在实际舞台检查坐姿、手脚和观感。

### 资产制作与原生运动

原始 Blender 文件及 Python 转换、静态坐姿标定仅负责资产制作和可重复导出；常规演奏求解不执行 Blender，不要求逐曲修改模型。
`Resources/Performer/Rain/rig.json` 记录同版 USDZ 的双臂、腕和十指骨骼语义。原生求解读取 RealityKit 的实际网格、蒙皮权重与逆绑定，按腕部后代骨骼的权重保留原始手部三角面及边界顶点；解剖运动链在求解空间中重建，再映回导入骨架，不改变原始网格、比例或权重。
CPU 线性蒙皮与原生骨骼状态可对照验证；这不等同于直接读回 GPU 最终顶点，也不自动证明自然关节域、连续碰撞或完整演奏。

### Rain 研究绑定

`Tools/Build/stage-rain-research.json` 选择同版 Rain 与钢琴，引用
`Resources/Performer/Rain/native-import-contract.json`，仅用于 Debug 研究。
默认配置仍为 `staticPreview`；可信导入绑定不等于完整动作或演出验收。

绑定来自两次独立读取：`capture_rain_binding.swift` 用 RealityKit 捕获实际原生数据，
`export_rain_binding.py` 用 OpenUSD 对照同版 USDZ 和 `rig.json`。
捕获保留原 modelID／partID、所有位置与法线、原三角索引、每个蒙皮槽（包括零权重）
和完整 inverse bind 的 Float 位模式；导出器独立重算哈希。
源／原生顶点位置须精确相等，有向三角形按实际材质子集对应；
UV／法线缝的相同源材料顶点可组成等价类，原生索引不合并。
权重对比包括缺项的零值，原生全部槽仍精确固定。

以下命令使用新目录，不覆盖先前证据；Blender 随附 Python 提供 OpenUSD，
这里只读取 USD，不运行 Blender 控制器或修改模型：

```sh
mkdir -p "$PWD/.build"
HP_BINDING_CAPTURE="$(mktemp -d "$PWD/.build/rain-binding-capture.XXXXXX")"
HP_BINDING_REVIEW="$(mktemp -d "$PWD/.build/rain-binding.XXXXXX")"
xcrun --sdk macosx swiftc -parse-as-library \
  -module-cache-path "$HP_BINDING_CAPTURE/ModuleCache" \
  Tools/Performer/native/capture_rain_binding.swift \
  -o "$HP_BINDING_CAPTURE/capture-rain-binding"
"$HP_BINDING_CAPTURE/capture-rain-binding" \
  Resources/Performer/Rain/performer.usdz "$HP_BINDING_CAPTURE/native-capture.json"
/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13 \
  Tools/Performer/native/export_rain_binding.py --source-root "$PWD" \
  --native-capture "$HP_BINDING_CAPTURE/native-capture.json" \
  --output-contract "$HP_BINDING_REVIEW/native-import-contract.json" \
  --output-profile "$HP_BINDING_REVIEW/stage-rain-research.json" \
  --receipt "$HP_BINDING_REVIEW/receipt.json"
```

本次独立比较和环境／工具身份保存在
[本地研究证据](../../.github/features/r1-recital-performer/research/2026-12-12/rain-research-binding/receipt.json)及
[本地执行记录](../../.github/features/r1-recital-performer/research/2026-12-12/rain-research-binding/execution.json)。
`HappyPianistAVPTests/Recital/Fixtures/RainNativeBinding.json` 原样来自本次产物。
同版 visionOS Simulator 已验证实际导入、全部蒙皮槽与 inverse bind、静止姿态发布，
以及保留捕获 TRS 固定通道的零参数、非零扰动和共享采样中点。
原生原始静止 TRS 与合同源值逐 Float32 位一致；序列化往返没有固定通道或所测原始手部材料顶点的位置差异。
这些检查只验绑定与写出，不证明触键、解剖关节域或完整演奏；命令、回执与限制见[运行与验收](../../docs/testing.md)。
模型、rig 或验证 SDK 改变后须重新捕获与复验。
补偿平移与共享采样语义见[演奏质量](../../docs/testing.md#原生绑定与入场)；
曲目动作的生成与注册见 [PerformanceExport](../PerformanceExport/README.md#register-a-research-motion-candidate)。
