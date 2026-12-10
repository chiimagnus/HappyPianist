# Pianoid · MIDI 驱动身体动作

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论（2026-12-10）：** 已实读作者同一谱段的生成与动捕对照，各 20 秒。
它能提供上身到脚的姿态参考；原轨既不保持 R1 骨长，也没有逐指触键或踏板证据。
这是作者公开结果的本机复算，不是重新运行模型。

## 原理与来源

[作者实现](https://github.com/joonhyungbae/pianoid/tree/8069839157a4a573ad8b1df3137ef7ef7e87895f)
为四阶段：MIDI 预测腕、基于腕生成头身、合成肘部、基于脊柱合成下肢。
26 个标记含肩、肘、腕、膝、踝、趾；两枚手背标记也不是手指。
作者 [v1.0.0](https://github.com/joonhyungbae/pianoid/releases/tag/v1.0.0)
提供 197,475,603 B 检查点包；原基准还依赖约 40 GB 的 [MOSA](https://zenodo.org/records/11393449)。
源码 MIT；模型、MOSA 档案及发布演示原件的产品重分发权不能从源码的许可推出。
只使用官方公开演示做本机复核，不分发原件，不下载权重、完整数据或安装依赖。

## 本机复算

固定 [发布快照第 00004 段](https://github.com/joonhyungbae/pianoid/tree/2600c35deeb351208c24398d9483c5fc5b4e1350/data/00004)：
`gen.bin` 与 `gt.bin` 各 374,400 B，1,200 帧、60 Hz；
页面元数据的 8,525 帧是更长原段，不能当此次分母。
跟随作者显示器剔除两枚手标记后，24 点图仍从胸、骨盆连续连到两侧踝、趾。
两端都有真实时变坐标，但本实验没有原谱的逐音事件或 CC64，不能据此确认按键或踏板时机。

| 同一画面时钟：作者生成 vs 参考 | 平均距离 | 最坏距离 |
| --- | ---: | ---: |
| 24 个可见点 | 80.36 mm | 277.65 mm |
| 双腕 | 31.42 mm | 83.34 mm |
| 双踝和趾 | 44.94 mm | 58.12 mm |

参考对自身为零，独立读取 Float32 复算总均差一致。
把参考错开 ±1 秒后，同一公共帧窗的均差从 81.43 mm 变为 81.60／81.47 mm；
整体位置均差不足以单独判断音画同步。脚随时间在动，不等于脚踏在音乐时刻落下。

按作者 1,247.03 mm 键盘宽度对齐 R1 的 1,221.20 mm 后，
右肩到腕最远 510.38 mm，未越 R1 刚体臂长的 518.09 mm 粗上限；
右上臂标记距仍在 239.07–355.79 mm 之间变动，不能直接当作固定 298.37 mm 的 R1 骨骼。
这只比较可达上限和标记距离，不是椅面、手指、脚踏、旋转或原生演出验证。

## 复核与采用边界

本机归档 `research/2026-12-07/native-performance/pianoid-published-pair-20261210-evidence.zip`
（不随 Git 检出），SHA-256 `04bb58025f314fde1ceffa16cb73af1446f3a1d186621b84f72eb0b7cc0a6003`。
包含 `audit_pianoid_preview.py`、报告与执行回执，不含第三方轨。
按上面的固定快照留 `gen.bin`／`gt.bin` 为 `author-generation.bin`／`author-reference.bin`，
同目录放 `info00004.json`、主源码树 API 的完整 `tree.json`、源码
`src/data/constants.py`（存为 `author-constants.py`）及 `projectPage/src/ComparisonViewer.tsx`。
用已有 Python／NumPy 执行：

```sh
python3 -B audit_pianoid_preview.py <HappyPianist根目录> <新报告路径>
```

脚本核对两轨 Git blob、R1 键盘和冻骨架指纹，未使用复制出来的拟合骨架。
以后可先把姿态当 R1 的腕／躯干方向参考，再用固定骨长、真实琴键与踏板事件重新求姿势；
身体先验不能替换双手连续触键，完整采用见 [T16](../plan-p1.md#p1-t16)。
