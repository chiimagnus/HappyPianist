# Hand-thesia / 3D Piano Animator

所属：[T12](../plan-p1.md#p1-t12) · [技术研究](README.md)

## 技术原理与范围

[3D Piano Animator](https://github.com/mrbobbrick/3D-piano-animator) 复用 Hand-thesia 的离散指法、手型与连续腕指运动，离线导出每手 27 个三维点及实际演奏事件。固定版本 `a5b60bcafe174098a24666e7b4c4ba6917fce2ad`。该版本 README 明确说明原 Hand-thesia 未提供许可，衍生项目亦未声明可再分发的代码许可。因此只调用本机独立源码，不复制或随 App 分发代码。

用户指定进行一次有界整曲对照；不改变现有正式规划、原生运动生成、验收或播放路线。该工具不是 Rain 骨态生成器，也不是第二套播放器。

## 实际复现（2026-12-12）

使用冻结的萨蒂第一号原生物理演奏计划（455 音，199.617 秒）及同版钢琴几何。将既有手别、指法、力度、起止时间和 CC64 编为带标记的 MIDI，调用原 CLI。CPython 3.12.12、Pygame 2.6.1、pretty_midi 0.2.11、NumPy 2.5.5、Mido 1.3.3。

| 指标 | 结果 |
| --- | --- |
| 双手轨迹 | 30 Hz，5,989 帧／手，27 点／手／帧 |
| 音符关联 | 455/455，无缺失、多余或歧义；手别、力度及输入松键保持 |
| 实际输出 | 8 音换指、4 音改起音、252 音提前松键 |
| 最大时间差 | 起音 130 ms，松键 2.570 s |
| CC64 | 157 → 156 条事件，不完全一致 |
| 轨迹文件 | 8,215,654 bytes（约 7.8 MiB） |

原始演奏事实不可被候选覆盖。上游键盘宽 1.22646 m，原生 1.222 m；前者 Z-up 且原点在最低白键左前侧，后者 Y-up、演奏者朝 +Z。不能仅转换坐标轴或替换物理身份即注册为 Rain 动作。原生重定向、真实指腹触键、碰撞、完整动画和 60 FPS 呈现尚未验收。

本机研究证据：`research/2026-12-12/hand-thesia-satie/`（相对于 Feature 根目录；Git 忽略）。保存输入 MIDI、原始 `landmarks.json` 与逐音 `comparison.json`，不包含第三方源码或可发行的动作资产。输出轨迹 SHA-256：`93aec28464b9a773b8d5eba04c07bf7933c98ccca43d36a0658bfdaac70f8f22`。已用提交的适配器复算并核对全部报告字段。

## 复现入口

从 HappyPianist 根目录运行。固定版本的独立 checkout 和隔离 Python 环境由研究者提供：

```bash
uv run --isolated --no-project --python 3.12 \
  --with pygame==2.6.1 --with pretty_midi==0.2.11 \
  --with numpy==2.5.5 --with mido==1.3.3 \
  python -B Tools/PerformanceExport/hand_thesia_candidate.py \
  --checkout ../3D-piano-animator \
  --performance Resources/Music/satie-gymnopedie-1/recital/performance.json \
  --keyboard Resources/Piano/piano-geometry.json \
  --output .build/hand-thesia-new --fps 30
python3 -B Tools/PerformanceExport/test_hand_thesia_candidate.py
```

输出目录必须是新目录。原始 `landmarks.json` 保存双手关节轨迹及候选演奏事件；`comparison.json` 保存曲目与几何哈希、逐音关联、差异和准入结果；`input.mid` 是一次性算法输入。5 项专项测试通过。实际结果为 `musicalFactsMatch: false`，不可直接交给研究回放注册。若以后采用该算法原理，须先保留原生冻结时序并满足同版 Rain 接触约束，再输出现有 `research-local-trs/v1` 合同。
