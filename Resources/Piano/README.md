# 钢琴资产

唯一正式钢琴模型为 `piano.usdz`，使用 Git LFS 管理；`piano-geometry.json` 保存真实尺寸、琴键／踏板／制音器及谱架的共享机械标定，`piano-manifest.json` 记录来源、授权、模型身份和已验证的几何结果。
App 直接使用 USDZ，不再维护钢琴制作生成器、原始 Blend、独立 GLB 或内嵌谱纸。

## 来源与维护

模型改编自 Roy_1508348 的 [Baby Grand Piano](https://blendswap.com/blend/29080)，[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)；原件仅在需要时从网站下载，SHA-256 见清单。
保留供体琴体、琴盖、琴凳、琴键和五金，按演奏坐标校准；补全示意琴弦及独立制音器，并调整键帽、支撑面和 PBR 材质。并非特定厂商型号的精确复刻。
后续直接以正式 USDZ 为编辑基准，保持真实尺度、键轴、行程、接触面和语义节点；原始制作脚本的历史版本可从 Git 取回，不作为持续维护入口。

## 验证

[原生资产回归](../../docs/testing.md)检查实际 USDZ 的材质、几何、158 个动作节点、坐垫支撑与逐字节装配；人物坐姿使用同一模型的实际坐垫三角面。
替换模型或标定时同步清单、同版演奏资产及独立原生导入合同，并按当前 visionOS 基线重新验证。
纸张由 RealityKit 按当前曲目生成，不属于钢琴模型。
