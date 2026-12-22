# 人物资产制作

本页用于制作和核验 `Resources/Performer/` 的模型资产。装配见[舞台配置](../../docs/configuration.md#选择研发舞台)，
演奏验收见[完整演出](../../docs/testing.md#r1-quality)。常规求解和播放不运行 Blender。

## 林秋的袖口

袖口随远端前臂扭转骨移动，不继承手掌屈伸。导出器在摆坐姿后为袖口保留弯腕空间，
并将变化渐变到袖管，保留缝线两侧的位置一致。皮肤、指腹与骨骼不参与这项修形。
换毛衣或改坐姿后，用同版资产分别复查左右袖口；既看缝线和弯腕时的形变，也要核对不同织体的完整演奏，避免只适配一首曲子。

## 检查候选人物的静态坐姿

用 Blender 检查已烘焙成最终三角表面的坐姿。待测目录包含一个 `performer.usd`／`.usda`／`.usdc`／`.usdz`
和带 `seatFit` 的 `performer.json`；这不是 App 的 `stage.json`。
允许同一坐姿作为静止绑定姿态；检查器会核对原生蒙皮定义在静止态不会改变待测表面。
先从实际模型标定左右后坐测点，再把本次模型及钢琴的文件身份写入坐姿配置；不要从人物外接盒推算测点。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  --python-exit-code 1 --python Tools/Performer/native/check_seated_asset.py -- "$performer_directory"
```

该命令只读，核对同版文件、落座点到真实坐垫的间隙和前后位置，
并检查人物与琴凳、钢琴实际三角面的静态交叠。重导模型或更改凳位、座高后须重新核对。
通过不证明承重、封闭体包含、手键连续接触或演出质量；还需在实际舞台检查坐姿、手脚和观感。

<a id="林秋双手"></a>
## 生成林秋双手模型

独立双手模型只保留林秋的双手、指甲和前臂皮肤，保留原来的钢琴坐姿坐标、
相关关节、修形骨、各顶点权重与材质。前臂近肘端是开放的截取边界，不是完整人体。

在仓库根目录用 Blender 5.1 导出候选，不覆盖现有资产：

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
usd_python=/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13
mkdir -p .build
work="$(mktemp -d "$PWD/.build/linqiu-hands.XXXXXX")"
output="$work/LinQiuHands"
"$usd_python" Tools/Performer/native/linqiu/export_hands.py Resources/Performer/LinQiu "$output" &&
"$blender" -b --factory-startup --python-exit-code 1 \
  --python Tools/Performer/native/linqiu/prepare_hands_blend.py -- "$output"
```

`LinQiuHands.blend` 含纹理，可在 Blender 的姿态模式编辑；`Hands.png` 用于看外观。
为 `LinQiuHands.usdz` 与新 `rig.json` 制作下节的独立合同，舞台配置填写实际关节数并沿用同版钢琴。
不沿用全身坐姿、足部标定、合同或动作。将核验后的资产放入本机资源目录，再加入 [Mac 模型清单](../../docs/configuration.md#mac-models)。

## 原生导入绑定

绑定来自两次独立读取：`capture_performer_binding.swift` 用 RealityKit 捕获实际原生数据，
`export_performer_binding.py` 用 OpenUSD 对照同版 USDZ；配置含手部能力时另核对 `rig.json`。
捕获保留原 modelID／partID、所有位置与法线、原三角索引、每个蒙皮槽（包括零权重）
和完整 inverse bind 的 Float 位模式；导出器独立重算哈希。
源／原生顶点位置须精确相等，有向三角形按实际材质子集对应；
UV／法线缝的相同源材料顶点可组成等价类，原生索引不合并。
权重对比包括缺项的零值，原生全部槽仍精确固定。

在仓库根目录运行。示例使用完整林秋；切到双手时，把 `performer_usdz` 和 `source_profile` 都改成对应模型的绝对路径。
舞台清单中的路径以 `asset_root` 为根；两次读取都使用同一份 USDZ，不修改模型：

```sh
asset_root="$PWD"
performer_usdz="$asset_root/Resources/Performer/LinQiu/performer.usdz"
source_profile="$asset_root/Resources/Performer/LinQiu/stage.json"
mkdir -p "$PWD/.build"
HP_BINDING_CAPTURE="$(mktemp -d "$PWD/.build/performer-binding-capture.XXXXXX")"
HP_BINDING_REVIEW="$(mktemp -d "$PWD/.build/performer-binding.XXXXXX")"
xcrun --sdk macosx swiftc -parse-as-library \
  -module-cache-path "$HP_BINDING_CAPTURE/ModuleCache" \
  Tools/Performer/native/capture_performer_binding.swift \
  -o "$HP_BINDING_CAPTURE/capture-performer-binding" &&
"$HP_BINDING_CAPTURE/capture-performer-binding" \
  "$performer_usdz" "$HP_BINDING_CAPTURE/native-capture.json" &&
/Applications/Blender.app/Contents/Resources/5.1/python/bin/python3.13 \
  Tools/Performer/native/export_performer_binding.py --source-root "$asset_root" \
  --source-profile "$source_profile" \
  --native-capture "$HP_BINDING_CAPTURE/native-capture.json" \
  --output-contract "$HP_BINDING_REVIEW/native-import-contract.json" \
  --output-profile "$HP_BINDING_REVIEW/stage.json" \
  --receipt "$HP_BINDING_REVIEW/receipt.json"
```

使用新合同与相应舞台清单装配；移动合同后同步更新清单的资源路径。
App 与宿主测试读同一份合同。复验规则见[舞台与动作合同](../../docs/architecture.md#native-motion-contract)和[原生绑定验收](../../docs/testing.md#原生绑定与入场)。
