# 人物资产制作

当前舞台使用林秋；模型、骨架、标定与导入合同保存在本机被 Git 忽略的 `Resources/Performer/`，不随新检出仓库提供。
钢琴见[钢琴资产](../../docs/piano-assets.md)。

### 林秋的袖口

袖口随远端前臂扭转骨移动，不继承手掌屈伸。导出器在摆坐姿后为袖口保留弯腕空间，
并将变化渐变到袖管，保留缝线两侧的位置一致。皮肤、指腹与骨骼不参与这项修形。
换毛衣或改坐姿后，用同版资产分别复查左右袖口；既看缝线和弯腕时的形变，也要核对不同织体的完整演奏，避免只适配一首曲子。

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
手部资产的 `rig.json` 记录同版 USDZ 的双臂、腕和十指骨骼语义。原生求解读取 RealityKit 的实际网格、蒙皮权重与逆绑定，按腕部后代骨骼的权重保留原始手部三角面及边界顶点；解剖运动链在求解空间中重建，再映回导入骨架，不改变原始网格、比例或权重。
仅足部的配置不声明手部 rig；从实际脚模型与琴踏板标定 `sustainFoot`，不从全身轨道提取一段当作新的足部动作。
CPU 线性蒙皮与原生骨骼状态可对照验证；这不等同于直接读回 GPU 最终顶点，也不自动证明自然关节域、连续碰撞或完整演奏。

### 林秋双手

独立双手模型只保留林秋的双手、指甲和前臂皮肤，保留原来的钢琴坐姿坐标、
相关关节、修形骨、各顶点权重与材质。前臂近肘端是开放的截取边界，不是完整人体。
用 Blender 打开 `Resources/Performer/LinQiuHands/LinQiuHands.blend`，打开视图叠加并进入姿态模式编辑；
为 `LinQiuHands.usdz` 生成独立原生合同，再加入 [Mac 模型配置](../../docs/configuration.md#mac-models)。
源舞台清单指向双手 USDZ 和同目录的 `rig.json`，填实际骨数，保留同一钢琴；
不要沿用全身的坐姿、足部校准、导入合同或动作。模型本身不带演奏动画。

在仓库根目录用 Blender 5.1 生成到新目录：

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
usd_python=/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13
output=Resources/Performer/LinQiuHands
"$usd_python" Tools/Performer/native/linqiu/export_hands.py Resources/Performer/LinQiu "$output"
"$blender" -b --factory-startup --python-exit-code 1 \
  --python Tools/Performer/native/linqiu/prepare_hands_blend.py -- "$output"
```

`.blend` 已打包纹理；`Hands.png` 可直接查看不带骨骼叠加的外观。
修形骨可驱动，但不含肌肉仿真或自动修形驱动；演奏与指腹接触需单独验证。

### 原生导入绑定

绑定来自两次独立读取：`capture_performer_binding.swift` 用 RealityKit 捕获实际原生数据，
`export_performer_binding.py` 用 OpenUSD 对照同版 USDZ；配置含手部能力时另核对 `rig.json`。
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
