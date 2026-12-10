# R1 资产与离线工具

演奏网页已退役。此目录暂保留原生资产的生成输入、曲谱、离线工具和研究夹具；
原生加载与导出见[配置](../../docs/configuration.md#r1-欣赏资源)。

| 用途 | 入口 |
| --- | --- |
| 钢琴、人物源与网格检查 | [演奏者资产说明](tools/r1-assets/performer-source.md)；同目录 `piano.py` 生成钢琴与键面几何 |
| 曲谱来源、编辑与复现 | [曲谱说明](scores/README.md) |
| 原生演奏数据 | [PerformanceExport](tools/PerformanceExport/README.md) |
| 完整钢琴采样的离线渲染 | [音频工具](tools/recital-audio/README.md) |
| 历史采样副本与许可 | [采样授权](public/assets/audio/salamander/ATTRIBUTION.md) |

在本目录运行 `npm ci`、`npm run typecheck`、`npm test`。
Node.js 基线为 25.9.0；独立工具仍需锁定的 npm 依赖，但不再构建演奏站点。

资产渲染探针可用 `npm exec -- vite --host 127.0.0.1` 启动，
在本机 Helium 打开工具路径 `/tools/render-check.html?model=piano`；根路径不再提供页面。
探针只用于模型检查，不代替实际 visionOS 验收。

## 导出同源房间候选

原生房间资源从实际 `Room.tsx` 场景生成，不另写一套建筑几何。
在本目录启动开发导出页，再用 Helium 打开打印的本地地址并点击导出：

```sh
node tools/r1-assets/export-room.mjs --out /tmp/happypianist-room-warm --atmosphere warm
node tools/r1-assets/export-room.mjs --out /tmp/happypianist-room-night --atmosphere night
```

输出目录必须全新、父目录已存在；仓库内输出只能放在 `.build/`。
每次命令在导出后结束，五分钟未完成会明确失败，不覆盖既有资源。
`environment.glb` 保存实际建筑网格及材质，`environment-review.json` 保存灯光、环境、
来源表面和浏览器回读检查，`receipt.json` 固定源码、贴图、依赖入口及产物摘要。
生成期间来源发生变化会拒绝完成。GLB 不包含钢琴、人物或动作。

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

若有历史录制及其冻结快照，使用相同版本的角色绑定和表面检测源码复核：

```sh
node tools/r1-assets/review-observed-motion.ts \
  --recording=/path/to/capture.webm.motion \
  --snapshot=/path/to/frozen-snapshot \
  --report=/tmp/recital-observed-review.json
```

工具核对录制清单、资产字节、骨骼层级与逆绑定后，
回放实际记录矩阵，复用同一套手部表面检测。
它不会根据音符重新生成动作，也不会为录制帧虚构目标点。
`observedJointMotion` 统计本角色 61 个骨骼的世界位移与记录父级下的局部四元数最短弧，
按实际 wall-time 计算相邻帧差商，并保留播放、变速和跳转上下文。
记录范围内的相邻对全部计入，不等于捕获了每个渲染帧；
差商也不是瞬时速度的连续上界或解剖学通过证明。
`--frames=start:end` 仅供定位问题；部分录制帧与短录像不能作为全曲验收。
