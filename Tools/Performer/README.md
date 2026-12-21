# 人物资产制作

当前两端使用[本机林秋舞台](../../Resources/Performer/LinQiu/README.md)。钢琴见[钢琴资产](../../Resources/Piano/README.md)。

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

### Peppermint 本机复现（不在当前范围）

Peppermint 不用于默认舞台。只能使用已有的作者 `Peppermint.blend` 和原骨架制作，不从无骨预览猜权重。
素材未核实再分发许可；模型、贴图和完整捕获不进 Git 或发行包。

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" --factory-startup -b --disable-autoexec "$source_blend" --python-exit-code 1 \
  --python Tools/Performer/native/export_peppermint_seated.py -- "$new_performer_directory"
```

生成目录与模型、坐姿标定一起用于[内部舞台配置](../../docs/configuration.md#performer-import)。
目录旁的 Blender 文件可编辑骨架，原件不改。仅数出骨骼或观察手靠近键盘不算演奏。

需复现绑定时，按[原生导入绑定](#原生导入绑定)提供同版候选舞台。

### 检查候选人物的静态坐姿

对已烘焙成最终三角表面的坐姿，在 Blender 中检查[内部人物配置目录](../../docs/configuration.md#performer-import)。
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
每个资产的 `rig.json` 记录同版 USDZ 的双臂、腕和十指骨骼语义。原生求解读取 RealityKit 的实际网格、蒙皮权重与逆绑定，按腕部后代骨骼的权重保留原始手部三角面及边界顶点；解剖运动链在求解空间中重建，再映回导入骨架，不改变原始网格、比例或权重。
CPU 线性蒙皮与原生骨骼状态可对照验证；这不等同于直接读回 GPU 最终顶点，也不自动证明自然关节域、连续碰撞或完整演奏。

### 原生导入绑定

绑定来自两次独立读取：`capture_performer_binding.swift` 用 RealityKit 捕获实际原生数据，
`export_performer_binding.py` 用 OpenUSD 对照同版 USDZ 和 `rig.json`。
捕获保留原 modelID／partID、所有位置与法线、原三角索引、每个蒙皮槽（包括零权重）
和完整 inverse bind 的 Float 位模式；导出器独立重算哈希。
源／原生顶点位置须精确相等，有向三角形按实际材质子集对应；
UV／法线缝的相同源材料顶点可组成等价类，原生索引不合并。
权重对比包括缺项的零值，原生全部槽仍精确固定。

`performer_directory` 包含当前 USDZ；`source_profile` 是原始舞台清单，相对路径以 `asset_root` 为根。
以下命令使用新目录，不覆盖先前证据；Blender 随附 Python 提供 OpenUSD，
这里只读取 USD，不运行 Blender 控制器或修改模型：

```sh
mkdir -p "$PWD/.build"
HP_BINDING_CAPTURE="$(mktemp -d "$PWD/.build/performer-binding-capture.XXXXXX")"
HP_BINDING_REVIEW="$(mktemp -d "$PWD/.build/performer-binding.XXXXXX")"
xcrun --sdk macosx swiftc -parse-as-library \
  -module-cache-path "$HP_BINDING_CAPTURE/ModuleCache" \
  Tools/Performer/native/capture_performer_binding.swift \
  -o "$HP_BINDING_CAPTURE/capture-performer-binding"
"$HP_BINDING_CAPTURE/capture-performer-binding" \
  "$performer_directory/performer.usdz" "$HP_BINDING_CAPTURE/native-capture.json"
/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13 \
  Tools/Performer/native/export_performer_binding.py --source-root "$asset_root" \
  --source-profile "$source_profile" \
  --native-capture "$HP_BINDING_CAPTURE/native-capture.json" \
  --output-contract "$HP_BINDING_REVIEW/native-import-contract.json" \
  --output-profile "$HP_BINDING_REVIEW/stage.json" \
  --receipt "$HP_BINDING_REVIEW/receipt.json"
```

把生成的合同放入本机舞台并更新清单；App 和宿主测试读同一份合同。
绑定复验覆盖真实导入、蒙皮槽、逆绑定和原生静止／采样写出，不证明触键、解剖关节域或完整演奏。
模型、rig 或验证 SDK 改变后须重新捕获与复验。
补偿平移与共享采样见[原生绑定验证](../../docs/testing.md#原生绑定与入场)；
已有曲目动作如何回放见 [PerformanceExport](../PerformanceExport/README.md#play-an-external-motion-candidate)。
