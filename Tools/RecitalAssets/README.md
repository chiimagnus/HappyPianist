# R1 资产制作

Blender 仅用于离线制作人物和钢琴；运行时使用原生 RealityKit。
源模型与标定位于 `Resources/Recital/Models/`，原始曲谱和谱纸见[曲谱资源](../../Resources/Recital/Scores/README.md)。
原生转换入口仍在 `Packages/RealityKitContent/`；演奏事实由 [PerformanceExport](../PerformanceExport/README.md) 导出，声音由 App 的统一原生音频引擎生成。

## 目录职责

| 目录 | 内容 |
| --- | --- |
| `piano/` | 钢琴源模型校准、机构与材质生成。 |
| `performer/` | 人物、手部、外观、离线预览及机械数据检查。 |
| `score/` | 静态谱纸生成。 |
| `tests/` | 离线资产回归与测试夹具。 |
| `sources/` | 自行下载的第三方原件，仅本地保存。 |

## 来源

### 钢琴

现用钢琴源为 Roy_1508348 的 [Baby Grand Piano](https://blendswap.com/blend/29080)，[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)；可商用、修改与重新分发。
从原网站下载原件并命名为 `sources/baby-grand.blend`（相对于本目录）；原件仅本地保存，Git 忽略，不上传 LFS。SHA-256 为 `779adaf320dc4b0f3182d4bb110ca8dd14c9d9fe16d989cd36cf3449b695eb42`。
原模型未声明具体厂商型号；保留原琴体、琴盖、琴凳、琴键和五金，按现有演奏坐标校准，修正白键缺口和支撑面，调整黑漆及其他 PBR 材质。
补全 229 根示意琴弦与 69 个独立制音器；不是特定厂商的精确配弦复刻。
不再维护旧自制琴体生成器。`piano-geometry.json` 是共享机械标定输入，不随外观替换重写。
原始资产只供离线生成，App 分发优化后的 USDZ。
项目模型统一走 Git LFS。钢琴仅保留 `Resources/App/R1StageAssets.bundle/piano.usdz`；制作直接走 Blender → USDZ，坐姿标定和人物预览都使用实际 USDZ，不再生成或保存钢琴 GLB。人物 GLB 仍是现有逐顶点蒙皮、形态及作者身份校验的输入，待同等原生证据成立后退役。
实际 Blender 5.1.1 人物直出对照：正式包为 22 个材质网格部件，118 个形态目标实例均有法线增量，全部网格固定四项蒙皮影响；直出为 15 网格、60 个形态实例、无形态法线增量，权重宽度为 1–5。三角面总数同为 283,436，骨数同为 61，但不能继承原生模型／部件和连续变形合同。须先建立等价 USD 源几何、法线、权重、形态与材质身份验证，不能仅删除人物 GLB。
2026-12-11：工具按上述职责重组后，33 项离线回归、真实人物及钢琴输入检查、钢琴 GLB/USDZ 再生成和 158 个动作节点回读通过；不等同于完整演出验收。

### 人物

- 基础人体、眼球与手部：Blender Foundation，Human Base Meshes v1.0.0。
- 官方说明：[Blender Demo Files](https://www.blender.org/download/demo-files/)。
- 下载：[human-base-meshes-bundle-v1.0.0.zip](https://download.blender.org/demo/bundles/bundles-3.6/human-base-meshes-bundle-v1.0.0.zip)。
- 许可：[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)。
  允许商业使用和修改；不要求把项目源码开放。
- 原始 ZIP 的 SHA-256：
  `46a912c0524072ac3b78c35d5d2471df7b8df102394a050ca8cd7184e3393648`。
- 实际使用对象：
  `GEO-body_male_realistic`、
  `GEO-body_male_realistic.eye.L`、
  `GEO-body_male_realistic.eye.R`、
  `Hand  - Realistic`。
- 原 blend 的逐项许可：`Body Male - Realistic` 集合由 Julien Kaspar 提供，包含上述人体及两眼，标记为 CC0；
  `Hand  - Realistic` 由 Dan Ulrich 提供，也标记为 CC0。
  包内 README 明确这些基础资产为 CC0；另存的 Rain Rig CC-BY 许可文本不作为本项目自建骨骼或其他资产的许可依据，本项目不分发该 Rig。
- 本项目新增：坐姿骨骼、蒙皮、手部衔接、衣服与短发、材质、面部控制、指腹标记。
  生成源与产物遵循本仓库的项目许可；不改变原 CC0 基础网格的许可。

资产不使用仓库中的 `xiaocheng.usdz`，也未使用 AI 生成图像、第三方视频或研究模型权重。

## 重新生成

需要 Blender 5.1 或兼容版本。
先获取 LFS 中的项目模型；只有重新制作钢琴时才需要自行从 BlendSwap 下载原件（网站可能要求登录）。输出目录必须不存在：

```sh
git lfs pull
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  --python-exit-code 1 --python Tools/RecitalAssets/piano/piano.py -- \
  --output /tmp/hp-piano --fixed-score-paper --preview
```

`--preview` 另存可编辑 Blend 和四个离线渲染视角；不向产品资产加入预览灯光或地面。
`--fixed-score-paper` 使用现有 CC0 萨蒂两页谱面，实际欣赏只在谱面 SHA 匹配时显示，曲库通用预览不冒充选中曲目。
直接生成 `piano.usdz`、`piano-geometry.json` 和 `piano-manifest.json`；不产生 GLB。检查清单、几何、原生实际导入后才替换正式 USDZ 和同版元数据，并更新独立身份合同。
本版 356,206 三角面、88 琴键、69 制音器和延音踏板；采样七个按压深度的 12,642 组邻键组合与 3,696 组键／琴体检查均未发现相交。
USD 回读检查 158 个动作节点；macOS RealityKit 实际导入的位置误差为 0，实体网格数 289。
这些证据不等于 visionOS 实际 GPU 画面、全身连续接触或真机验收。旧动作身份不迁移。
隔离 visionOS 27.2 冷构建（`82b7dfd1`）已到 App 模块编译，240 秒时中断，未进入测试；回执归档至 Feature 的 `research/2026-12-10/cc0-piano-import/`。
2026-12-11：钢琴 USD-only 生成和实际导入通过。直接导出的 289 个网格、158 个动作节点、三份贴图字节及旧版顶点位置已核对；不同三角化使两个内部五金网格减少 76 个三角面，新候选约 11.7 MB，未替换已验收静态导入的 9.1 MB 正式包。24 项离线回归通过，实际原生视觉与连续演奏仍待验收。

人物坐姿直接读取正式 `piano.usdz` 的真实坐垫三角面；不另存琴体。
将官方人体 ZIP 解压，再执行：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --threads 2 --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/performer.py -- \
  --source /path/to/human_base_meshes_bundle.blend --output-dir /tmp/hp-performer-base
/Applications/Blender.app/Contents/MacOS/Blender -b \
  --threads 2 --disable-autoexec --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/subdivide-performer-hands.py -- \
  --source /path/to/human_base_meshes_bundle.blend \
  --reference-dir /tmp/hp-performer-base --output-dir /tmp/hp-performer-subdiv2
/Applications/Blender.app/Contents/MacOS/Blender -b /tmp/hp-performer-subdiv2/performer.blend \
  --threads 2 --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/refine-performer-face.py -- \
  --source /path/to/human_base_meshes_bundle.blend --output-dir /tmp/hp-performer-candidate
```

以上依次生成完整源场景、重新绑定的完整人体源手及面部修整；前两步是中间产物。
手部候选入口从官方完整人体提取手部，独立手源仍供原始完整人物生成器使用。
这条生成链输出待验收候选，不会继承参考人物的手部动作或解剖通过状态。
新生成的每个源网格都有 `_R1_AUTHOR_VERTEX`：POINT 域的 Float32 属性，值为实际作者顶点索引，
取非负整数且小于 2²⁴；GLB 的 UV／材质拆分顶点保留同一源身份。
细分或重建拓扑后重新编号。读取时同时核对源属性和值、实际 Float32 POSITION 和完整覆盖，
不能用距离小于一微米的另一点替代，也不能在属性缺失或损坏后退回最近点匹配。
这项属性属于资产身份；给旧资产补属性会改变机械校验结果，必须作为新候选验收。
最后可在相同机械表面上应用手／脸／织物的光学修整，并保留 Blender 往返研究用的 USD：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b /tmp/hp-performer-candidate/performer.blend \
  --threads 2 --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/merge-performer-appearance.py -- \
  --donor /tmp/hp-performer-candidate --output-dir /tmp/hp-performer-final \
  --refine-hands --refine-surfaces --usd
python3 Tools/RecitalAssets/performer/verify-performer-mechanics.py \
  /tmp/hp-performer-candidate /tmp/hp-performer-final \
  --allow-hand-optics --allow-surface-optics --allow-limit-metadata-relabel
```

最终候选仍需实际动作、全身服装和画面验收，再按同一资产身份接入原生候选。
如果原始 ZIP 位于解压文件旁，脚本会校验其 SHA-256。
生成器只写离线人物文件，不修改 App 内置资产或原生手部生成器。

双手的掌背以官方未涂装网格的大鱼际、掌凹和掌骨背侧形状确认。
原始完整人物生成器使用独立手源：该源转换为琴键坐标后，须绕指向轴转 180°，再只对左手做镜像；
完整人体手部候选使用自身的刚体标定，不复用这组独立手转换。
代码用精确的轴置换和符号表达独立手的这组变换，避免浮点角度带来的无关变化。
中立姿态下，拇指朝身体中线、掌面朝键，大鱼际位于掌侧。
骨名、辅助法线和后绘指甲都不能独立证明源网格的掌背方向。
改变这组变换时须重新测量腕部中心、拟合真实指骨轴、生成蒙皮和指腹标记，
并重新验收触键与完整轨迹；旧动作文件不作为新手的通过证据。
替换手部时保留身体与腕关节的实际绑定帧，只烘焙本次重建的指骨。
袖口会使用腕骨权重，因此还须核对非手网格的真实骨依赖，不能只按网格名称排除影响。
非拇指的静态卷曲先从实际指骨轴测量，再拟合到掌指／近指／远指关节的 20°／25°／15° 初值；
这些角度只用于生成中立姿态，不代表人体角度标准或演奏验收。
源手方向或曲率变化后，不能继续叠加旧局部旋转量。
袖口及邻接袖缝按纠正后的真实腕面重新拟合，保留原衣物材质；
衣料仅由对应腕骨与前臂驱动，避免拇指根部的权重牵扯袖口。
生成记录列出袖缝实际移动的顶点，另外核对完整导出的衣袖／皮肤交叉及 Helium 屈腕近景。

绑定前会清空源网格的全部 deform layer，包括没有组名的旧索引，
避免新建 pelvis 组误继承旧遮罩；随后逐顶点检查有限、非负、归一化权重。
下颌随头骨，颈部保留连续过渡。
毛衣初次绑定先将继承的人体 `head` 影响合入 `neck`，不改解剖皮肤的绑定。
坐姿烘焙后，从衣领上缘对应的真实皮肤三角面测量颈／头比例，
再沿颈轴平滑分配毛衣原有的颈／头权重池；环周按真实边界插值，其他源骨权重保留。
领口整列沿用相邻毛衣边界的权重，避免上缘单独跟随头部而把短领圈压折。
三个领口边界点和一个内部点组成的四边形，连接内部点与对面边界点，
避免导出三角面跨过弯曲的接缝；源顶点坐标、UV 值和边界边保留。
实际 glTF 会舍弃不超过 0.0001 的微小影响并重新归一化，因此源权重不变不等于导出权重逐字相同；
动作复核始终消费最终 GLB，不改导出器或放宽物理门来掩盖差异。
衣料厚度、倒角改变拓扑后，袖口与领口从修改前的实际三角面重新插值权重。
毛衣外扩前先检查凹陷部位的真实对向间隙；若外扩后的非相邻、非共面三角面形成超过 0.001 mm 的交线，
只缩小受影响区域的法线扩张量并重新验证。
这避免腋窝两侧同时外扩 6 mm 而在坐姿烘焙前互穿，其他区域保留原定厚度，不改骨、权重或面连接。
`garmentNormalOffset` 记录实际最小扩张量、受限顶点数和迭代结果；这是美术几何约束，不是布料物理模拟。
三角交线使用居中、尺度归一化的双精度求交，并合并原尺度与毫米尺度的 BVH 候选。
不再使用会因绝对行列式阈值漏检毫米三角形的 Blender `intersect_ray_tri`。
同一阈值下的修正会改变局部衣料形状，必须重新生成并审查；不能直接给旧资产贴上新通过结论。
这个生成约束不覆盖共面重叠及共享源顶点的三角对，也不证明源手无折返或动作自然。
24 对真实皮肤见证及排列、缩放、平移、旋转、阈值和异常输入回归可执行：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --threads 2 --python-exit-code 1 \
  --python Tools/RecitalAssets/tests/test-performer-geometry.py
```

肩腋保留源人体的连续轮廓；下臂衣料才逐渐过渡到较宽松的袖形。
不再在同一区域叠加躯干椭圆与上臂圆柱塑形，避免中立姿态已经折返穿过胸侧。
上述肩腋整形保留源四边面连接；GLB 的三角对角线可能随新表面几何重新选择。
领口边界的明确重剖另按前述接缝规则处理。
鞋面曲线转换后固定 UV 层名，避免 Blender 界面语言导致合并时产生不同的 UV 层。
鞋材质使用常量颜色和粗糙度，不采样这些 UV；鞋面位置、法线、权重和脚骨仍独立核验。
鞋源先封闭四个装饰管端，再以精确布尔合并得到单一闭合边界，保留鞋底接触轮廓与材质分区。
布尔结果中逐值相同的重复源点在同一鞋内合并，避免实际 GLB 留下零面积三角形；不合并仅仅靠近的点。
新增点全部恢复到该鞋唯一脚骨的权重 1，并检查闭合、体积、导出三角形及实际踝关节变形。
这是源几何修复；碰撞审查仍须依据真实源拓扑，不以坐标焊接制造相邻关系。
领口贴合源颈面，并在皮肤实际裁切高度保留一圈顶点。
重建已裁切的人物时，衣领三角面不能跨过射线未命中的断口；仅顶点位于皮肤外侧仍可能整面穿入。
各上层环位于明确的轴向高度，裁切边界处的射线在剩余皮肤内侧查询，实际环仍留在裁切平面。
衣料厚度向外展开，保留既有下沿拟合与毛衣绑定；不能让新增厚度重新侵入颈部。
拟合与裁切必须读取同一个源表面：有形态键时使用实际 reference key，通常为 Basis。
BMesh 往返不能把普通网格坐标覆盖到基础形状和表情键；已有键坐标、值、相对键、活动键和权重必须保留。
源身体的解剖绑定与毛衣初次绑定必须先于坐姿烘焙；领口贴合和局部颈场随后按真实边界构建。
局部颈场只分配既有颈／头权重池，不改变烘焙后的坐标，也不能恢复先前被错误蒙皮烘入的位置。
裤管整形保留源人体的臀部体积。
随后按 2 mm 网格比较实际臀裤表面与坐垫曲面，标定骨盆／躯干高度，目标静态间隙为 0.5 mm。
这个间隙是美术与数值容差，不是软组织压缩模型。
标定保持双腕、双踝位置及臂腿骨长，用两节链重解肘和膝；`seating` 记录输入钢琴身份、采样面、迭代和接触点。
运行时地面、踏板和整曲坐姿仍须另验，不能把静态标定当作动态通过。

外观试验可追加 `--output-dir /tmp/hp-performer-candidate`；该选项把 GLB、合同和可编辑 blend 全部写入独立目录，不覆盖正在验收的版本。

如果仅改外观、且动作验收已固定另一份骨架，可将新外观合并到那份已审查的 blend，随后做机械数据逐字节核对。
坐姿、关节帧或蒙皮变化必须使用完整新候选重验，不能通过外观合并保留旧机械合同：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b /path/to/reviewed/performer.blend \
  --python-exit-code 1 --python Tools/RecitalAssets/performer/merge-performer-appearance.py -- \
  --donor /path/to/visual-candidate --output-dir /path/to/merged-candidate
python3 Tools/RecitalAssets/performer/verify-performer-mechanics.py \
  /path/to/reviewed /path/to/merged-candidate
```

合并仅替换脸、眼球外观、头发、衣料和裤装；参考骨架、两手、鞋及接触标记保留。
属性格式由经过实际源映射校验的参考资产决定：带作者身份的参考必须完整保留该属性，
旧参考与旧源都未声明时保留原匹配路径；外观来源不能替参考升级格式。
参考与外观来源为同一文件时直接使用已加载的对象，随后执行相同光学处理和导出检查。
保存的 `.blend` 保留真正生成 GLB 的作者权重；四项影响的对齐只用于本次内存中的蒙皮和可选 USD 校验。
不能把已归一化的导出权重再次保存为作者输入，否则下一次导出会再次归一化并改变机械属性。
保存源重新打开后，必须能通过实际细分入口的精确重新导出检查。
校验直接解析最终 GLB：比较手／鞋全部属性访问器（包括位置、法线、UV、JOINTS_0、WEIGHTS_0）、索引、蒙皮骨顺序与 inverse-bind，
并核对实际骨节点、网格节点、根节点的变换和父子关系，以及 JSON 中的骨／手／脚合同。
`mechanical-identity.json` 记录参考与候选 SHA-256；默认模式下，受保护的访问器或材质差异都会让命令失败。
这只能证明机械数据未变，不会自动通过新外观的穿衣、表情或实际画面检查。

手的甲片与轻微肤色变化由 `refine_performer_surfaces.py` 烘焙到原有 UV 的 1024 × 1024 纹理：
按照真实表面的末节骨坐标、蒙皮影响和背侧法线生成圆角甲片掩模，保留旧材质分区和全部顶点顺序。
纹理光栅化使用实际三角形的重心坐标；若同一 UV 像素对应相距超过 1 mm 的不同表面，脚本会停止。
基础颜色明确编码为 sRGB，粗糙度保留线性数据，纹理岛扩展 8 像素以减少边缘漏色，全部图片内嵌到 GLB。
保留原始 UV、几何法线及皮肤权重；颜色由内嵌纹理提供，不添加漂浮甲片或改变碰撞表面。
额外的原 UV 法线贴图只影响材质：少量关节褶纹、宽而弱的腱线和甲床／甲缘来自实际骨轴与表面的连续函数，未铺全表面噪声。
高度幅度为美术选定值（约 0.03–0.18 mm），不是实测皮肤参数；用 0.05 mm 物理步长计算表面方向导数，并限制局部法线偏转至 20°。
`hand-optics.json` 记录实际高度范围、法线偏转分布及裁限数量。细小褶纹另有克制的局部色差，使宽柔光下的结构可读。
非拇指掌指关节不再额外绘制双弧：相邻四指的短弧会连成手背横纹，容易误读为掌纹。
拇指与其余指节、掌指关节的局部暖色和纵向提示保持原规则。
这项修改只影响贴图，不能修正源手体块或蒙皮形变；新资产仍须按其身份完成动作与外观验收。
要在已审查的手上应用这项光学修正，给合并命令追加 `--refine-hands`，
给校验命令追加 `--allow-hand-optics`。
这个显式选项只允许双手的材质及其纹理变化；包括 UV 在内的全部属性、索引、骨架、inverse-bind 和双鞋仍必须完全相同。
报告分别列出材质差异、`mechanicallyIdentical` 和 `identical`，不会把新材质说成整个资产字节相同。
衣料形状修正使用 `--allow-sweater-surface`：检查全部网格，仅允许毛衣位置、法线、同数量三角形的对角线及其材质改变。
毛衣 UV、权重、所有骨矩阵和其他网格机械属性仍受保护，报告也明确整个人物并非机械数据完全相同。
颈口绑定、独立衣领重建及隐藏皮肤裁切超出这个表面选项，严格比对会明确报告差异。
这类修正须逐位置区分下颈更新与脸部索引重排，核对共有表面的权重和形变，重新检查完整蒙皮与接缝画面。
必要的鞋面 UV 层规范化另用 `--allow-footwear-uv-normalization`；只有材质不使用纹理且其他鞋数据不变时才允许。
`--refine-surfaces` 同时完善真实面部区域的颜色／粗糙度和低反光衣料。
掌指关节的局部色差按实际关节坐标及背侧表面定位，不用手指骨权重错误地排除主要由手掌驱动的关节皮肤。
毛衣和裤装沿原 UV 烘焙细织物法线与粗糙度；原 UV 跨多个整数区间时，材质显式记录比例和偏移，不改 UV 访问器。
约 6 μm 的织纹高度是美术选定幅度，仅改变材质法线，不改变衣料表面。
没有 UV 的领口和袖口保留已有真实罗纹几何，使用常量哑光材质。
`surface-optics.json` 记录烘焙范围与参数；`--allow-surface-optics` 会检查全部 15 个网格及形变目标，
只额外允许脸部 `COLOR_0` 和明确列出的光学材质变化，不能放过位置、几何法线、权重、UV、索引或骨矩阵差异。

- `Resources/Recital/Models/performer.blend`：参考人物的可编辑完整源场景。
- `Resources/Recital/Models/performer.glb`、`performer-rig.json`：冻结参考人物、骨架与几何合同。
  候选须按[原生资源契约](../../docs/configuration.md#r1-欣赏资源)转换并独立验收；未完成片段不作为正式接触验收证据。
- `.build/R1Review/`：独立冻结生成源码、研究输入和审查报告；不随 App 分发。
- 原生静态候选中的 `performer.usdc`、`performer.usdz`、`piano.usdz` 与 `textures/`：由下述独立转换入口生成，尚不包含演奏轨迹。

## USD 导出与回读

原生人物候选仍从选定的完整人物 GLB 转换，保留材质分组、三角网格、骨架与表情形变；钢琴直接使用已生成且验证的 USDZ，按原字节复制。
在仓库根目录执行：

```sh
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python Packages/RealityKitContent/export_recital_assets.py -- \
  --performer /path/to/frozen-performer --piano /path/to/frozen-piano \
  --output /tmp/hp-r1-native-static
```

人物目录必须包含 `performer.blend`、`performer.glb` 和 `performer-rig.json`；
钢琴候选目录必须包含 `piano.usdz`、`piano-geometry.json` 和 `piano-manifest.json`，即钢琴生成器的输出。
输出目录必须全新，并位于这两个冻结来源目录之外。
入口核对骨名、父层级、静止矩阵、钢琴机构与原文件身份，只转换完整字节的私有副本。
原件或副本中途改变、几何与清单不符、输出被其他任务占用都会失败，不覆盖既有目录。
`spatial-assets.json` 最后发布；出现发布 I/O 错误时，可能留下部分资源，不能把它当成完整输出。

人物的 POSITION、NORMAL、三角面顺序、四项权重、骨索引、UV、顶点色及全部形态 POSITION/NORMAL
均在 USD 保存后逐数组回读。已声明的作者身份也按顶点 primvar 完整保留，回读使用实际展开的值，
并核对身份的 vertex 插值方式；缺失、畸形、分组遗漏与错误索引均拒绝。
骨架保留源坐标和双精度矩阵，UV 只作 glTF／USD 的纵轴约定转换。
形态通道以源网格和目标名确定全局身份，同名眉形不会互相覆盖；驱动器读取报告中的明确映射。
`performer-source-validation.json` 另核对实际 GLB 与可编辑 Blender 表面的对应与中立蒙皮。
它会在私有 Blender 场景中对齐导出器舍弃的微小骨影响，不修改来源文件。
钢琴逐项核对键、踏板和制音器的静止矩阵及几何轴心，保留米制、Y 向上约定。

人物材质通过 MaterialX 消费真实顶点色和原 PNG 字节，共用静态转换器的贴图读取与采样约定。
已验证的范围要求不透明表面；法线贴图限 UV0、正轴缩放和偏移。
UV1、旋转或镜像法线基、顶点色与颜色贴图相乘、非中性颜色贴图倍率均明确拒绝，不能静默近似。
高光映射尚未证明与 glTF 的完整反射公式等价。
原生实际颜色与 UV 对照已有证据，完整人物在多骨及形态变形下仍有法线差异，尚未通过画面验收。
数据回读、生成成功和 Simulator 运行都不能代替完整曲目及当前系统基线的 Vision Pro 真机验收。

该入口当前只转换静态候选，不接受 `--motion`，也不替换默认资产。
完整同版轨迹的原生导出继续单独开发和验收。
上方 `merge-performer-appearance.py --usd` 仍供既有 Blender 往返研究，
其 USDPreview 材质和通道别名不能当作这一原生转换合同，也不用于正式资源提升。

鞋源、领口和身份的回归入口：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 \
  --python Tools/RecitalAssets/tests/test-performer-footwear.py
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 \
  --python Tools/RecitalAssets/tests/test-performer-collar.py -- \
  --blend /path/to/frozen-already-cut-actor/performer.blend
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 \
  --python Tools/RecitalAssets/tests/test-performer-author-identity.py -- \
  --source-dir /path/to/frozen-actor-with-author-ids \
  --legacy-source-dir /path/to/frozen-actor-without-author-ids --work-dir /tmp/new-identity-checks
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 \
  --python Packages/RealityKitContent/test_recital_performer_assets.py
```

领口测试分别用无表情、活动表情、相对表情与无形态键的构造状态，核对 Basis 的真实皮肤／衣领交叉，
并保护原表情数据、权重和形态键设置；这四项不代表各表情变形后的碰撞验收。
同一入口另检查 44 个颈头方向／幅度组合的真实线性蒙皮，包含毛衣、领口自身及其与皮肤的交叉。
三角形必须固定在绑定姿态；变形后重新划分四边形会漏掉实际 GLB 的接缝问题。
角度取自当前作者设定，测试不证明人体活动范围、这些姿态之间的连续性或完整演出。
身份测试使用完整的同版 GLB／blend／rig，包括真实布尔鞋的亚微米近邻，
并检查旧／新参考与外观来源的四种组合、保存后重新打开并由实际生产入口验证、坏源拒绝与恢复。
这些测试和中立蒙皮回读不代替整曲动作、衣物、GPU 或现场画面验收。

## Blender 中立外观检查

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b /path/to/candidate/performer.blend \
  --threads 2 --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/render-performer-preview.py -- \
  --output-dir /tmp/hp-performer-preview --details hands,face,body
```

使用当前真实钢琴，不再创建替代琴键或琴凳；检查人物与 GLB 的对应关系及中立外观。
可用 `--piano` 和 `--geometry` 指定待审查的同版真实钢琴 USDZ 和标定，`--verify-only` 仅核对输入。
历史网页姿态回放不再维护，按原 Git 版本复现。实际演奏中的衣料、手部和连续运动在原生候选上独立核对。

## 衣料候选与审查范围

新的领口源修复尚未替换默认人物。
独立完整候选的 14 个演奏采样时刻及 49 个颈头姿态中，皮肤／领口／毛衣交叉未再出现；
其他对象的每条交叉见证及线端点精确不变，既有手琴、座面和解剖失败仍保留。
原 CC0 重新生成、旧／新人物各四种构造状态，以及能分别拦住旧绑定和旧接缝的动态回归均已执行。
这些结果支持源修复；连续演出、接缝外观和完整原生迁移仍须使用同一新资产身份验收。

以下为保留的早期对照，不能作为新候选的通过证据。
v31 → v34 的必要变化是凹陷腋窝的局部外扩限制、毛衣颈口的衣料绑定及对应独立领口重建。
下颈隐藏边界随之重裁，脸网格发生索引重排；共有的 16,998 个表面位置，其权重与表情位置增量精确不变。
毛发重新贴合产生的最大坐标分量差约 0.058 mm，已作为真实差异记录，不宣称全人物机械数据完全相同。
双手、双鞋的全部属性、材质、索引、inverse-bind，以及 61 骨和手／足合同与 v31 精确一致。

已检查实际 GLB 中立状态和三组按／松键共 6 个姿势：整件毛衣、独立衣领的非邻接面交线均为零。
15 个网格的全部 124,005 个导出顶点另完成 Blender 与 USD 的非中立蒙皮比对。
这些姿势仍是离线诊断输入，并非最终双手连续轨迹。
旧 v30 固定的 28 个 reach／表情边界组合使用另一份肘姿，毛衣仍有 19–600 对交线，衣领交线为零；该失败对照不能冒充当前 FK 或实际曲目通过。
最终候选必须使用同一资产身份、当前双手动作、全身衣料与实际场景光照重新验收，不能只改动作文件中的哈希。

## 成年手尺寸与腕线定标

`measure-hand-calibration.py` 从同一份 CC0 源网格测量腕部截面，
将结果写入 `Resources/Recital/Models/hand-calibration.json`；人物生成器直接读取该记录，不再另存一组尺度常数。
测量先在腕部限定区域取横截面，选择面积最小的一圈，再用实际交点的均值作为几何腕线中心。

同源完整男性人体的腕线到最远指端为 195.092 mm。
原来独立手的 0.64 比例下，同一测法得到 143.895 mm；
旧根点 Y = −45 mm 位于前臂截断边，真实窄腕截面约在 Y = −12 mm。
因此整只独立手采用统一比例 0.867712（原比例的 1.355801 倍），
并把真实腕线对齐现有手腕世界位置。
手指网格不做非均匀拉伸，MCP 不为增加琴键跨度而任意后移。
源手包含的前臂残段使用 forearm 权重，在实际腕线附近渐变到 hand。

这是基于本资产表面的几何标定；它不冒充医学影像测得的关节中心。
新尺度、新腕轴和新蒙皮必须重新通过实际曲目、关节限制与皮肤接触验收，
旧手资产的曲目结果不自动适用于新资产。

重新测量：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/measure-hand-calibration.py -- \
  --source /path/to/human_base_meshes_bundle.blend
```

## 独立的手部生成候选

手部入口直接读取官方 CC0 完整男性人体、已有腕线标定及明确指定的参考人物目录。
无需私有研究脚本或预先生成的手部 blend。
原 blend 的 SHA-256 必须为
`660e245812ef56768bc71293bd4c8bc1fd19a63710e16aafc8258a7351cbc35e`；
参考目录须包含同版 `performer.blend`、`performer.glb` 和 `performer-rig.json`。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b \
  --threads 2 --disable-autoexec --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/subdivide-performer-hands.py -- \
  --source /path/to/human_base_meshes_bundle.blend \
  --reference-dir /path/to/reviewed \
  --output-dir /path/to/new-hand-candidate
```

输出目录必须尚不存在；参考目录和离线工具的默认输入目录不能作为输出。
工具记录所有实际输入和生成源码的摘要，并在完成时再次核对输入未变。
创建候选输出之前，入口解析完整 GLB 容器与所有访问器，并复用 Blender glTF 模式检查。
参考合同的骨帧、父子关系、足接触位置／局部偏移／法线须与实际 GLB 和 blend 一致；
全部 15 个可编辑表面、形态和原生导出后的骨／权重／材质还要通过现有完整机械比对。
源 blend 的微小权重可能被 glTF 导出器舍弃并重新归一化，因此校验实际导出结果，不放宽原权重门值或静默修复错误参考。
这验证本项目实际嵌入式 GLB 子集及三份输入的一致性，不宣称任意 glTF 扩展的通用规范认证。
候选只生成新人物、骨架和诊断资料，不生成或继承曲目轨道，也不会覆盖默认参考资产。

处理顺序为源手提取、腕部截断封口、手指截面定轴、原生热权重绑定、
一级 Catmull–Clark 细分与四影响归一化、静止姿态烘焙、指腹重测和实际 GLB 导出。
提取使用刚体变换，源手尺度不拉伸；8° 掌面校准和指骨初始点属于工程设定。
CMC 使用独立的腕参考姿态轴，MCP／IP 使用实际拇指远节表面截面确定的参考方向；
这些表面测量不等同于人体内部关节影像。
运行时必须读取新的静止骨帧、接触点与网格身份，不能套用旧拇指 Euler 角或接触缓存。

参考人物的腕骨及其他非手指骨、非手网格、袖口和整件衣袖保持原样。
手部绑定保留原生前臂影响，仅将第一掌骨近端的部分影响连续转给既有手掌骨，
避免拇指根部单独拖动腕下皮肤；衣袖间隙仍须在新动作下重新验证。
原生自动绑定若缺失权重或失败会直接报错，没有备用绑定路径。
每手 7,504 个源顶点在封口和一级细分后为 29,966 个源顶点；
导出会因材质、UV 等重新拆分顶点，源编号不能直接当 GLB 编号。
原始 UV 保留，腕截面新封口使用独立纹理区域；材质按实际 UV 范围映射。

`--cmc-source-correctives` 只用于复现已有、尚未通过的 J6／J8 形态对照：
每手 27 个形变目标以静止帧相对旋转向量驱动，中立权重全部为零。
不带该参数时不生成这组额外手部形态。
它的有限参数立方体不是人体活动许可域；当前正式接触求解器尚不消费这组动态形态，
完整人物的 RealityKit 资源成本也未通过，不能由生成成功推断可正式演出或原生迁移。
人物合同会明确记录解剖、完整演出及原生验收未通过。

保留的源提取与真实入口边界回归：

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b \
  --threads 2 --disable-autoexec --python-exit-code 1 \
  --python Tools/RecitalAssets/tests/test-performer-hand-source.py -- \
  --source /path/to/human_base_meshes_bundle.blend \
  --reference-dir /path/to/reviewed --work-dir /path/to/new-test-output
```

这些回归使用隔离工具和参考文件副本检查失败路径，不写默认资产或真实参考目录。
完整动作还须逐 primitive 检查实际蒙皮、掌根折叠、指间接触及衣袖，并看同姿态的掌背画面。
数值和孤立图像都不能代替[质量边界](../../docs/piano-performance-quality.md)要求的同版全曲演出。

### 源甲沟折返修复

完整人体源手的侧甲沟存在非相邻表皮折返。
修复在封口、绑定与细分之前，对冻结源身份中的 136 个顶点做一次局部调和重排，
其余源顶点、四边面连接、UV、材质和既有权重精确不变；最大源位移约 1.034 mm。
它修正静止源形状，不在动画后按姿态推点，也不改变 CMC／MCP／IP 轴、腕部参数或形态场算法。
输入位置和边连接摘要必须完全匹配；重复修复、变更源或非有限坐标会被拒绝。

同一修正谓词在原始源测得 102 对超过 0.05 mm 的非相邻、非共面三角交线；
使用更小的 0.001 mm 阈值时为 167 对。
修复后的源与一级细分均为零；现有 Three 求交入口另外核对了该静态输入，没有检出共面重叠。
这些交线长度不是穿透深度；检查仍不覆盖共享源顶点的三角对，不能称为完整几何无缺陷证明。

J8 实际导出的 140 姿态、280 行单手记录中，中立交线为零，
但仍有 40 行失败、累计 5,327 对交线。
其中 2,534 对发生在每个三角完全由单骨驱动且形态位移为零的拇指／食指表面，
证明对应关节组合主动将手指压进彼此；另有 2,315 对涉及指节过渡权重。
其余 478 对位于掌根／CMC 混合区，仍须分别分析骨架线性蒙皮和形态场。
不能把全部失败归为蒙皮缺陷，也不能删姿态、扩大容差或将通过的有限样本解释为演奏可用域。
宽展第一指蹼和复合屈曲的大鱼际外观仍未通过，J8 不具备正式演出资格。

同一保留测试入口还核验 136 点外精确不变、源与细分真实交线、
实际生成 loader 消费修复，以及异常和重复输入拒绝。
`source-fold-repair.json` 和人物来源合同记录修复身份；
新 GLB、指腹法线、导出索引与热权重须按新身份重新核对，不能继承旧动作缓存。

## 独立的面部修正候选

眼球旋转中心应取原 CC0 眼对象的原点。
眼网格还包含虹膜内部表面，全部顶点的均值会偏向前方；球面拟合也不等同于源对象原点。
`refine-performer-face.py` 用源网格与当前网格的对应顶点恢复完整变换，
移动 `eye_l/r` 的骨轴心并重新导出逆绑定，保持中立眼球表面不动。
它同时按真实眼轴的径向遮挡边界修整眼睑，
用单调的角度变化生成闭眼形变，保留内外眼睑皮肤的径向顺序，
并从真实头皮表面生成有分区流向的短发。
唇部与鼻翼颜色以实际面部截面为定位依据；颜色与毛发密度仍是美术设定。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b /path/to/reviewed/performer.blend \
  --threads 2 --disable-autoexec --python-exit-code 1 \
  --python Tools/RecitalAssets/performer/refine-performer-face.py -- \
  --source /path/to/human_base_meshes_bundle.blend \
  --output-dir /path/to/face-candidate
```

`--eye-pivots-only` 可单独生成眼轴校准候选。
完整命令要求从已清除源权重残留的原始生成链重建，随后可应用手部细分，再运行面部修整。
脚本会拒绝没有新绑定合同的旧人物；不能把同一面部修整反复叠加。
闭眼遮挡、眼睑折叠与头颈组合须分别检查，完全遮住眼球本身不代表形变正确。
`facial-mechanical-identity.json` 对比最终 GLB 的逐访问器摘要、非眼骨逆绑定和节点变换：
双手、双鞋、衣料、手脚合同与所有非眼骨帧必须一致，连中立眼网格本身也不得改变。
允许的差异仅包括脸／眉／发外观和这两个经校准的眼骨；该报告不等同于全资产字节相同。

新候选还须检查实际闭眼与视线极值、头颈组合、演奏袖口和最终房间光照。
动作文件绑定完整 GLB 与骨架合同身份；即使手部机械数据相同，
也须由动作验证工具重新读取最终候选并核对后才能绑定新身份，不能只替换哈希。

## 动画合同

单位是米，glTF 的 +Y 向上、-Z 朝琴键；演奏者左侧为 -X。
零姿态已经坐在琴凳位置，并向键盘前倾 9°，以增加黑键区域的真实可达范围。
手腕的世界位置保持约 (±0.17, 0.80, 0.25)；运行时应读取实际骨链长度。
根节点为 `PerformerRig`，躯干链为
`pelvis → spine → chest → neck → head`。

左右臂分别为
`upperarm_l/r → forearm_l/r → hand_l/r`。
每手有 thumb、index、middle、ring、little 五指，
命名为 `<finger>_1_<side> → <finger>_2_<side> → <finger>_3_<side> → <finger>_tip_<side>`。
末尾 tip 是第 3 节的非形变子节点，位于实际网格的指腹表面。
它不是骨头末端，不能用它替代骨轴定义。

`performer-rig.json` 提供每骨的世界头尾坐标与 restWorldMatrix，
以及指腹的 padWorld、相对末节的 padLocalOffset 和真实表面法线。
手部骨轴重新根据本资产的手指管截面标定；原生示意手的参考坐标不直接用于该网格。
390 个轴内样点通过双向表面射线校验，指间权重沿真实网格邻接平滑。
运行时须从实际 bind pose 读取骨轴，不要假设 Euler 轴或左右手相同的旋转符号。
sourceVertexIndex 是 Blender 源网格的顶点索引，不能当作 glTF 顶点索引；
glTF 导出会按材质和顶点属性重新分配索引。
生成器还会比较 bind、屈曲和伸展状态下的真实蒙皮顶点与指腹标记，
并把实际最大误差写入 validation 字段。
验证使用与 glTF 同类的四影响线性蒙皮，另检查十次逐指独立屈曲的真实网格边长变化。
这些检查不能替代实际曲目中的穿键、指间碰撞、关节范围和连续速度验收。
`historicalIsolatedSkinTestEnvelope` 保留早期单独皮肤姿态检查所用的数字；它不是当前求解器配置、医学范围或全组合许可。
其中 mcp/pip/dip 表示链的三个槽位；拇指对应 CMC/MCP/IP。
`motionValidation.authority` 记录验证边界；冻结旧资产中的网页求解器路径仅是历史出处，不再是现行权威。新生成资产指向原生演奏质量说明，不在资产中宣称运动已经通过。
实际轨迹通过范围以绑定同一资产身份的独立检查为准；求解器搜索盒本身不代表全曲已通过。
`--allow-limit-metadata-relabel` 只允许旧 `engineeringLimitsRelativeToBind` 的键名和作用域说明调整，
仍逐项比较所有历史数字及骨长、轴、指腹与脚部合同，并在报告中明确元数据并非逐字相同。

右足的 heel_r 和 pedal_contact_r 是 foot_r 的非形变子节点，
分别取自实际鞋底的后跟与前掌支撑区。
feet.right.contacts 提供其世界坐标、足骨局部偏移和表面法线。
脚跟地面锚点须先满足踏板目标的刚性距离；不能固定不可达的脚跟位置，再伸长鞋或骨骼补偿。

`Performer_Skin` 带 blink_l、blink_r、brow_up、jaw_open 四个轻量形变目标。
eye_l / eye_r 可控制眼球朝向。
Performer_Brow_l / Performer_Brow_r 各自还有 brow_up，用于同步眉毛几何。
全部表情默认值为 0。
眉毛与短发从实际面部／头皮表面采样，发色留在真实头皮上，密度按发际线距离渐变；虹膜使用本脚本绘制的圆形数学纹理并内嵌到 GLB，不依赖外部图片。
这些控制用于演奏表现，尚不是完整表情捕捉或语音口型系统。
面部颜色按眼周、耳部、唇部等区域逐顶点表达；粗糙度从同一空间分区烘焙到原 UV，鼻部中心取自源网格实际前凸点。
这些光学分区是本项目的美术设定，不改变脸部几何、表情目标或骨骼。

人物只是乐谱与演奏时钟的呈现对象，不产生用户演奏证据。
动作仍需由实际音符、键面接触目标与连续关节限制驱动。

## 共享 GLB 读取器边界回归

纯 Python 入口使用实际生成 GLB，检查严格整数、正计数、索引范围、类型、稀疏索引与字节对齐。
不启动 Blender，也不生成或替换资产。

```sh
python3 Tools/RecitalAssets/tests/test-performer-mechanics.py \
  --reference /path/to/reviewed/performer.glb
```

可传 --baseline-reader 与 --additional-asset，在同一实际输入上逐 accessor 对照 raw 字节与 decoded 数值。
检查器只覆盖项目嵌入式生成 GLB 子集，不是任意 glTF 扩展的一致性认证。
