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

Rain 保持原始真人尺度（头顶至鞋底、不含头发约 1.623 m），不缩放人体或拉长骨骼。`rain_stage_fit.py` 以正式钢琴的实际琴凳、琴键及延音踏板三角面标定坐姿。当前 0.74 m 白键与 0.48 m 琴凳已能满足静态摆位，不改琴体；双手距键面最小约 4 mm，右鞋距踏板约 1 mm。实测数据、物理资产身份与适用边界见同目录角色 `calibration.json` 的 `staticFit`。

`Tools/Build/stage-rain-v4.json` 是 Debug 与 Release 的唯一默认舞台配置；App 曲库显示 CC BY 署名。静态测量仅检查有限表面的顶点垂直间隙与关节摆位，不证明全表面碰撞、88 键可达性、连续触键或踏板运动。动态绑定与实际动作仍须按同版人物、钢琴重新验证。

### 资产制作与原生运动

原始 Blender 文件及 Python 转换、静态坐姿标定仅负责资产制作和可重复导出；常规演奏求解不执行 Blender，不要求逐曲修改模型。
`Resources/Performer/Rain/rig.json` 记录同版 USDZ 的双臂、腕和十指骨骼语义。原生求解读取 RealityKit 的实际网格、蒙皮权重与逆绑定，按腕部后代骨骼的权重保留原始手部三角面及边界顶点；解剖运动链在求解空间中重建，再映回导入骨架，不改变原始网格、比例或权重。
CPU 线性蒙皮与原生骨骼状态可对照验证；这不等同于直接读回 GPU 最终顶点，也不自动证明自然关节域、连续碰撞或完整演奏。

Rain 实际原生部件的回归基准位于 `HappyPianistAVPTests/Recital/Fixtures/RainNativeBinding.json`：源 USD 的骨骼静止变换、16 个源网格与材质子集，以及独立 macOS RealityKit 捕获的 21 部件拓扑与几何哈希；visionOS 27.2 通过同版资产实测复核。原生部件以 modelID 与 partID 的组合标识，不假定一网格一材质。该夹具仅测试原生绑定，不是正式动态合同；模型身份改变时按同版资产重新捕获。
