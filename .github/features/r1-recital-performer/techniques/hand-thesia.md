# Hand-thesia / 3D Piano Animator

所属：[T12](../plan-p1.md#p1-t12) · [技术研究](README.md)

## 技术原理与范围

[3D Piano Animator](https://github.com/mrbobbrick/3D-piano-animator) 复用 Hand-thesia 的离散指法、手型与连续腕指运动，离线导出每手 27 个三维点及实际演奏事件。固定版本 `a5b60bcafe174098a24666e7b4c4ba6917fce2ad`。该版本 README 明确说明原 Hand-thesia 未提供许可，衍生项目亦未声明可再分发的代码许可。因此只调用本机独立源码，不复制或随 App 分发代码。

用户指定进行一次有界整曲对照；不改变现有正式规划、原生运动生成、验收或播放路线。该工具不是 Rain 骨态生成器，也不是第二套播放器。

## 原始算法对照（2026-12-12）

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

## 固定演奏模式（2026-12-12）

用户要求只复用连续运动，不再允许上游解释或修改音乐。
本机独立仓库已修改至 `baa658caa1f0197c07d4afde3b66f581c556902d`，未推送。
新增 `--fixed-performance` 直接读取 JSON；精确起音分组，不调用指法规划、宽和弦滚奏、提前松键、延迟击键或腕部弹跳的截短规则。
同指重叠等不合法输入显式失败；空间不可达仍保留原始事件和真实失败轨迹。
继续使用原运动求解、速度限制、腕部表情及预备动作，不改独立 MIDI 播放器。
HappyPianist 适配器不再经过 MIDI 量化，直接投影冻结的演奏计划；逐音精确比较手别、指法、MIDI 力度及起止秒值，完整比较 CC64。

同一萨蒂计划实测：455/455 音、5,989 帧／手，57 秒求解；8,233,860 bytes 轨迹。
所有音符的手别、指法、力度、起音与松键均无差异（时间误差 0），157/157 CC64 事件一致。
实际指尖检查使用原算法键盘的有限键面、黑键遮挡和至少 40% 键程深度；跳过每音开头最多 60 ms，在 30 Hz 已输出帧中检查持键。
18,128 个样本中 17,646 个满足判据；445 音所有样本满足，9 音仅部分满足，1 音完全未命中。
失败集中于左手持键宽和弦，例如第 26 小节 C3 由小指演奏（64.699–66.261 秒，0/45）。
这只是原算法指尖几何采样，不代表真实 Rain 蒙皮、原生琴键回程或连续接触通过；原生 attackStart/releaseEnd 机械边界尚未进入该求解器。
不注册为正式或原生研究播放轨迹，仍需实际 Rain 绑定及接触验证。

曲目动作真源：`Resources/Music/satie-gymnopedie-1/motions/hand-thesia-fixed/landmarks.json`（仓库根目录相对路径）。这是尚未重定向的完整双手轨迹，不是可注册的 Rain `motion.json`。
本机研究证据：`research/2026-12-12/hand-thesia-fixed-satie/`，保留固定输入与逐音一致性、指尖命中报告；原始轨迹按报告 SHA-256 引用曲目目录中的唯一文件，不重复存储。
轨迹 SHA-256：`7f874a817d856e11ccf90e5bffcf004ec9a0863caed034602ddcf44904c73cf4`。
原项目 59 项测试、HappyPianist 适配器 7 项测试通过。

## 复现入口

从 HappyPianist 根目录运行。使用上述本地固定演奏版本及隔离 Python 环境：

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

输出目录必须是新目录。`input.json` 为固定演奏输入，`landmarks.json` 保存双手轨迹及事件，`comparison.json` 保存输入身份、逐音差异和实际指尖采样结果。音乐事实不一致时命令失败并保留报告。即使 `musicalFactsMatch: true` 也不表示原生动作准入；必须按同版 Rain 接触约束求解、验证，再输出现有 `research-local-trs/v1` 合同。
