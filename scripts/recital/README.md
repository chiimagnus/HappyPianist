# R1 资产与离线工具

演奏网页已退役。此目录维护原生资产的生成输入、曲谱、离线工具和研究夹具；
原生加载与导出见[配置](../../docs/configuration.md#r1-欣赏资源)。

| 用途 | 入口 |
| --- | --- |
| 钢琴、人物源与网格检查 | [演奏者资产说明](tools/r1-assets/performer-source.md)；同目录 `piano.py` 生成钢琴与键面几何 |
| 曲谱来源、编辑与复现 | [曲谱说明](scores/README.md) |
| 原生演奏数据 | [PerformanceExport](tools/PerformanceExport/README.md) |
| 完整钢琴采样的离线渲染 | [音频工具](tools/recital-audio/README.md) |

在本目录运行 `npm ci`、`npm run typecheck`、`npm test`。
Node.js 基线为 25.9.0；独立工具仍需锁定的 npm 依赖，但不再构建演奏站点。

资产外观直接通过 Blender 或 visionOS 检查，不再维护网页渲染探针。

## 离线观测

数值检查与真实画面必须分别通过。

```sh
node tools/r1-assets/review-motion.ts
```

该工具默认检查实际全部手部表面、所有起音、轨道节点及其四等分采样，
加载实际 GLB 的骨架、蒙皮、三角面与键帽，
分别报告有限键面的掌侧间隙、目标拟合残差、完整手部和琴壳穿透、
指间相交、连续帧运动与运行版本哈希。
琴体检查同时保留顶点内入、双向三角面相交、共面接触与内部采样证据，
并以共享精确几何核检查完整三角面的向上退出深度，包括没有交线的完全内含面。
0.05 mm 穿透门使用精确值比较，显示值舍入不影响结果；退化或未解决的面不能通过。
交线长度不当作穿透深度，点采样通过不代表整个三角面通过。
离散皮面顶点只属于测得它的精确轨道节点；中间帧只插值计划触点，
没有显式顶点时相应残差保持空值，实际键面接触与皮面距离仍逐帧独立测量。
`review-pedal-contact.mjs` 单独检查实际鞋底与有限踏板；
`review-performer-poses.py` 提供完整角色的蒙皮与真实形变图审查。
报告中的限制是测量范围的一部分：
逐音保持时刻与边界抽样不能证明每一帧都没有碰撞，
指腹贴键也不能证明关节姿势自然。
`--cases=id1,id2` 或 `--study-window=...` 只用于局部诊断；
旧的 `--trial-fingering`、`--study-cases`、`--all-cases` 入口已经移除。
端点重求和跨资产初值的用法见 [离线导出说明](tools/PerformanceExport/README.md)。

旧网页舞台、房间及 AAC 采样副本可从退役前的 Git 历史追溯。网页渲染探针、跟谱、录制回放与止音器显示实现保留在 `97648475` 的历史版本中，不再作为维护入口。旧技术调查留在历史，同类现行判断见 [R1 技术专题](../../.github/features/r1-recital-performer/techniques/README.md)。
