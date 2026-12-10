# 钢琴资产制作

## 来源

现用钢琴源为 Roy_1508348 的 [Baby Grand Piano](https://blendswap.com/blend/29080)，[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)；可商用、修改与重新分发。
从原网站下载原件并命名为 `sources/baby-grand.blend`（相对于本目录）；原件仅本地保存，Git 忽略，不上传 LFS。SHA-256 为 `779adaf320dc4b0f3182d4bb110ca8dd14c9d9fe16d989cd36cf3449b695eb42`。
原模型未声明具体厂商型号；保留原琴体、琴盖、琴凳、琴键和五金，按现有演奏坐标校准，修正白键缺口和支撑面，调整黑漆及其他 PBR 材质。
补全 229 根示意琴弦与 69 个独立制音器；不是特定厂商的精确配弦复刻。
不再维护旧自制琴体生成器。`piano-geometry.json` 是共享机械标定输入，不随外观替换重写。
原始资产只供离线生成，App 分发优化后的 USDZ。
钢琴的唯一正式模型与标定位于 `Resources/Piano/`，项目模型通过 Git LFS 管理。

## 重新生成

需要 Blender 5.1 或兼容版本。
先获取 LFS 中的项目模型；只有重新制作钢琴时才需要自行从 BlendSwap 下载原件（网站可能要求登录）。输出目录必须不存在：

```sh
git lfs pull
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  --python-exit-code 1 --python Tools/Piano/piano.py -- \
  --output /tmp/hp-piano --preview
```

`--preview` 另存可编辑 Blend 和四个离线渲染视角；不向产品资产加入预览灯光或地面。
钢琴 USDZ 不包含任何曲目的谱纸、谱面材质或贴图。谱架标定保留在 `piano-geometry.json`，纸张由 App 的 RealityKit 呈现层按曲目资源生成。
直接生成 `piano.usdz`、`piano-geometry.json` 和 `piano-manifest.json`；不产生 GLB。检查清单、几何、原生实际导入后才替换正式 USDZ 和同版元数据，并更新独立身份合同。
正式包移除谱纸后为 356,178 三角面、88 琴键、69 制音器和延音踏板；采样七个按压深度的 12,642 组邻键组合与 3,696 组键／琴体检查均未发现相交。
USD 回读检查 158 个动作节点；macOS RealityKit 实际导入的位置误差为 0，移除谱纸后 USD 网格数为 285。
这些历史证据不等于 visionOS 实际 GPU 画面、全身连续接触或真机验收。旧动作身份不迁移。
隔离 visionOS 27.2 冷构建（`82b7dfd1`）已到 App 模块编译，240 秒时中断，未进入测试；回执归档至 Feature 的 `research/2026-12-10/cc0-piano-import/`。
2026-12-11：钢琴 USD-only 生成和实际导入通过。直接导出的 289 个网格、158 个动作节点、三份贴图字节及旧版顶点位置已核对；不同三角化使两个内部五金网格减少 76 个三角面，新候选约 11.7 MB，未替换已验收静态导入的 9.1 MB 正式包。24 项离线回归通过，实际原生视觉与连续演奏仍待验收。
