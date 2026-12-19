# 人物资产制作

正式人物、源模型及标定位于 `Resources/Performer/Rain/`。钢琴见 [钢琴资产](../../Resources/Piano/README.md)。

## Rain 默认人物

[Rain 署名与许可](../../Resources/Performer/Rain/ATTRIBUTION.md) 单独管理。作者原始 `rain-v3.4.blend` 与两端默认直接装配的 `performer.usdz` 均由 Git LFS 管理，不从 `.build` 取资产。正常构建不启动 Blender；重建候选时先执行 `git lfs pull`，再按当前配方离线导出：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --threads 4 --disable-autoexec \
  Resources/Performer/Rain/rain-v3.4.blend --python-exit-code 1 \
  --python Tools/Performer/native/export_rain_preview.py -- NEW_DIRECTORY \
  --portrait-study --hand-study --forward-gaze --skin-finish reference-soft
```

实际用 Blender 5.1.1 转换由 5.2 开发版制作的源文件；存在版本兼容警告。转换结果 16 个源网格、392 个原变形骨骼及一个新增根骨，macOS RealityKit 实际读回 393 个骨骼节点。皮肤 UDIM 转为普通 UV 图集，独立烘焙暖米肤色与分区粗糙度；不把离线控制器、形态驱动、复杂着色器伪称为原生等价实现。贴图烘焙后只保留实际非零的变形骨骼权重与最终 UV；不导出制作阶段的遮罩、重复顶点组及无用属性。重新转换的不同字节必须重新核验，不能冒用已有标定身份。

Rain 保持原始真人尺度（头顶至鞋底、不含头发约 1.623 m），不缩放人体或拉长骨骼。
[坐姿标定](native/rain_stage_fit.py) 直接应用已选的米制骨盆、躯干与琴凳标定；常规重导不重新搜索候选。
在最终 USDZ 读回骨骼和实际三角面，核对直立躯干、左右后坐裤面位于坐垫深度 1/3–1/2、
落座垂直间隙、整琴及琴凳交叠、鞋底、踏板与双手间隙。
Rain 绑定姿态应为刚体变换；导出时把 Blender 的微量数值误差投影回旋转，按同一套绑定矩阵生成局部静止矩阵。
如果偏离已不能视作数值误差，导出失败，不靠放宽原生动作校验接受缩放或剪切。
外裤面只是可量测代理，不证明臀部承重、动态稳定、88 键可达性或连续触键。

更新生成物时，同步 `rig.json` 的模型身份及两份舞台配置中的模型、标定、rig 和琴凳，
用[研究绑定](#rain-研究绑定)重新捕获、比对并固定合同，再按[舞台配置](../../docs/configuration.md#选择研发舞台)核对实际打包。
旧动作绑定原物理身份，不沿用。上一版可沿 Git 与 Git LFS 历史恢复。只回归当前发行资产时，不打开作者 Blend、不重导贴图：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  --python-exit-code 1 --python Tools/Performer/tests/test_rain_seating.py
```

### Rain 局部造型研究

离线导出可加 `--portrait-study` 与／或 `--hand-study`，仅写新候选目录，不更改作者原件、正式认证资产或 App。
面部研究独立调眼周、鼻梁和颊颌过渡，保留发型和眼睛原骨架。默认沿用源肤色；
`--skin-finish warm-neutral` 独立烘焙面部、耳颈和双手肤色及分区粗糙度图集，保留原雀斑、衣饰和几何；
`--skin-finish ivory-warm` 重建浅暖象牙肤色，保留唇、耳颊、指节及甲面的色差；`soft-matte` 是低饱和对照。
`--skin-finish reference-soft` 用暖米底、薄暖颧颊及灰暖手背替代统一橙黄，添加无周期微纹理；`reference-neutral` 是偏中性对照。这两个处理不使用参考项目的模型或纹理。
导出回执记录各部位 UV 像素覆盖与实际色差，正式灯光下再用原生离屏截图对照。
手部研究在腕外逐渐加宽掌与手指、适量加长手指，同时重建相同指关节的绑定位置；
腕、前臂、身体、钢琴尺寸及放松姿态的指腹高度保持不变。
`--forward-gaze` 在坐姿标定后把双眼定向到前方略低处，眼睑轻随；不改变头骨、默认取景或按键动作。
候选使用独立的模型与绑定身份；旧动作文件保留，但不能自动用于新模型。

使用 Blender 随附 Python 运行 `tests/test_rain_local_proportions.py` 和 `tests/test_rain_skin_finish.py`。
材质验收同时核对成品 USDZ 的头／身颜色与粗糙度引用，以及 Mac 默认舞台的 RealityKit 材质。
在替换正式资产前，按下文重新生成新模型的原生绑定，比较正面、侧面、三分之四视角与自然手型。
把真实琴键上的左右手白键、黑键八度与非活动手指一起验收；够到两个键面不等于真实按、持、松，也不保证任意曲目或原动作可继续使用。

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
删除完全重合的渲染面，优先保留底材而非描线。
露指手套、指端皮肤和前臂接缝合并为连续外表面，再按原表面映射材质、UV 和蒙皮并平滑指根权重。
保持原关节及指链，不放宽动作求解器的表面拓扑与触键校验。
素材许可未核实可再分发，只使用本机已有原件，模型、贴图和完整捕获不进 Git 或发行包。

```sh
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" --factory-startup -b --disable-autoexec "$source_blend" --python-exit-code 1 \
  --python Tools/Performer/native/export_peppermint_seated.py -- "$new_performer_directory"
```

生成目录与模型、坐姿标定一起用于[内部舞台配置](../../docs/configuration.md#performer-import)。
目录旁的 Blender 文件可编辑骨架，原件不改。仅数出骨骼或观察手靠近键盘不算演奏。

动态研究沿用下方的 RealityKit 捕获和独立 USD 对照。
用同版导出模型、`rig.json`、坐姿配置和当前钢琴建立离线研究舞台，
把待验证配置通过 `export_rain_binding.py --source-profile` 显式传入。
生成的合同只核实原生关节、网格、蒙皮和位姿身份；
随后用[Mac 宿主动作测试](../../docs/testing.md#运行入口)生成并检查真实音乐窗口。
未经同角色的触键及连续性检查，不发布动作、不复用 Rain 的候选。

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
`Resources/Performer/Rain/rig.json` 记录同版 USDZ 的双臂、腕和十指骨骼语义。原生求解读取 RealityKit 的实际网格、蒙皮权重与逆绑定，按腕部后代骨骼的权重保留原始手部三角面及边界顶点；解剖运动链在求解空间中重建，再映回导入骨架，不改变原始网格、比例或权重。
CPU 线性蒙皮与原生骨骼状态可对照验证；这不等同于直接读回 GPU 最终顶点，也不自动证明自然关节域、连续碰撞或完整演奏。

### Rain 研究绑定

`Tools/Build/stage-rain-research.json` 选择同版 Rain 与钢琴，引用
`Resources/Performer/Rain/native-import-contract.json`，用于明确选用的离线研究输入。
默认舞台也使用此同版绑定。保留研究配置是因为定向对照与研究改指要求 `localResearch`，不是第二套人物。可信导入绑定不等于完整动作或演出验收。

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

visionOS 测试直接装配上述同一份合同，不维护第二份夹具。
绑定复验覆盖真实导入、蒙皮槽、逆绑定和原生静止／采样写出，不证明触键、解剖关节域或完整演奏。
模型、rig 或验证 SDK 改变后须重新捕获与复验。
补偿平移与共享采样语义见[演奏质量](../../docs/testing.md#原生绑定与入场)；
曲目动作的生成与注册见 [PerformanceExport](../PerformanceExport/README.md#register-a-research-motion-candidate)。
