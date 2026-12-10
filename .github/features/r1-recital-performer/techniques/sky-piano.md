# SKY-Piano · 真人钢琴多模态动捕数据

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论：** 已复算一段公开双手和全身录制。适合研究骨架和演奏时序；关节存在缺测或补全，不能直接给 R1 当接触或足部基准。完整发行为受限数据，未访问。

## 原理与权利

[官方采集与处理仓库](https://github.com/joonhyungbae/skypiano) 将 120 Hz 动捕、Disklavier MIDI 和其他流映射到同一时钟和键盘坐标。手指标签有几何候选、起音深度规则和 BiLSTM 补全，不等同独立人工真值。MIT 仅代码；完整数据另用 CC BY-NC-ND 4.0 与研究附加许可。只取[公开演示](https://joonhyungbae.github.io/skypiano/explorer/)非视频样本，不将原数据或派生轨迹打进 Git/App。

## 公开 C 大调音阶 · 2026-12-10

固定 [公开样本版本](https://github.com/joonhyungbae/skypiano/tree/c68c25672b0c4bb0386d80d2e5c377e7f7c03038/explorer/samples/240828_C0_N4_T1_Scale_CMajor)，按演示播放器的 30 Hz 解释同起点的 709 行（首末 23.6 秒），核对 raw、imputed、身体线段及 MIDI：

- **时钟：** 272 个 MIDI 音符与 272 行标签都能按音高和时间配对；起止误差均小于 0.05 ms（检验标签取整，不是动捕精度）。231 行有指名。仅用 raw 仍可配对的相同事件，起音前 100 ms 下落中位 12.98 mm（128 个），松键后 100 ms 上抬 15.46 mm（122 个）；将动作早/晚取 250 ms 均转负。原作者指名可能由同一轨得到，不能拿这个对照当独立接触验收。
- **缺测：** raw 的右拇指指尖 709/709 帧全空，却有 46 个音符标为右拇指；补全后显示为完整。双腕和双肘 raw 则都为 709/709 帧、与 imputed 一致。即使两列均有值，左小指最大差仍达 151.77 mm。映射时不能默认补全只改空白，或拿补全指尖当触键真值。
- **全身：** 前臂到手、大腿到小腿、小腿到足的配对端点完整共享；但这份演示右足端点均距 509.17 mm，左足仅 41.20 mm，不能直接当 R1 足骨。MIDI 无 CC64，不支持验证踩踏。

本机忽略归档 `research/2026-12-07/native-performance/sky-public-20261210-evidence.zip` 保存脚本、输入 SHA 与数值，不含第三方数据。按固定版本取 `midi.mid`、`fingering_events.csv`、`motion_hand_raw_flagged.csv`、`motion_hand_imputed.csv`、`body_segments.csv` 和 `body_segment_centers.csv` 到同一目录后，运行 `python audit_sky_public.py <目录> 30 <新报告.json>`（需要 mido）。

## 公开踏板对照 · Mozart K.545

[同版演示](https://github.com/joonhyungbae/skypiano/tree/c68c25672b0c4bb0386d80d2e5c377e7f7c03038/explorer/samples/240828_C0_N8_T2_Mozart_K545) 有 1,805 帧和 1,332 条 CC64；在 65 个对照时间窗齐全、前后 100 ms 内 CC64 净变化至少 30 的踏板事件中，右中趾下踏/抬起分别 28/29、35/36 个方向正确，垂向中位 6.20/6.29 mm；移位 ±250 ms 后信号显著减弱或反向。右踝对应变化都不超过 0.03 mm（中位），不能用踝点判断踏板；演示缺左足线段。此结果仅适合做脚尖时序参考，不提供踏板碰撞或踏深标定。

本机忽略归档 `sky-pedal-20261210-evidence.zip` 与上例同目录。取本样本的 `midi.mid`、`body_segments.csv`、`motion_body_raw_flagged.csv`，运行 `python audit_sky_pedal.py <目录> <新报告.json>`。

## 独立腕部对照：PianoVAM 人工指法与 MIDI

SKY-Piano 的指法流程借鉴 [PianoVAM](https://huggingface.co/datasets/PianoVAM/PianoVAM_v1/tree/bf69587774aa67d034664eed8f27fde33d7943ac)。用后者两条公开演奏各取 4 MiB 手部数据，共读回 1,535 / 1,523 帧（60 Hz），并各与 150 条人工指法及原 MIDI 起止时间完全配对。先用前 24 音核对相机通道，两个样本均需互换原检测 L/R；仅映射横坐标到 R1 键盘等效尺寸。CC BY-NC 4.0 仅作研究，不分发录制、图像或动作轨。

- **格里格：** 12 个有前键持续的跳位中，4 个到新音时前键仍未松。其余 8 个固定同腕端点，允许提前移动的误差中位为 7.85 mm，松键才动为 17.32 mm，6/8 改善。直接续接原相机腕速度的最坏误差 281.84 mm，明确对应一帧左右手误识，不应拿其速度作动作先验。
- **萨蒂同谱：** 前四小节逐音同当前项目；腕点的 ±250 ms 负控未区别原相位，因此不从相机腕点推断精确启动时刻或触键。松键、踏板和指法用下方独立 MIDI 对照。

复验用本机忽略归档 `pianovam-two-wrist-takes-20261210-evidence.zip`，同上目录。按冻结版本取 `metadata.json`，以及 `2024-02-15_21-57-38` 和 `2024-09-05_13-25-10` 两段的 `Fingering_GT`、`MIDI` 和 `Handskeleton`（只取 0–4194303 字节）；依次另存为 `finger.tsv`、`piece.mid`、`partial.json`，另留 `partial.json.headers` 的终态 HTTP 和 Content-Range。运行 `python audit_pianovam_wrist.py <样本目录> <R1 piano-geometry.json> <新报告.json> <样本ID>`。脚本不带第三方数据。

### 萨蒂第 2、4 小节：左手换位并非只有一种解

在同一公开版本的三份《Gymnopédie n° 1》中，以前四小节的低音和和弦音高锁定位置，按 MIDI 次序核对起音、物理松键和 CC64。两次都是 D2 后接 A3/C♯4/F♯4，但三位演奏者的做法不同：

| 公开录制（标签来源） | D2 松键到和弦起音，第 2 / 4 小节 | 和弦指法 |
| --- | --- | --- |
| `2024-09-05_13-25-10`（人工） | 提前 705 / 731 ms；CC64 持续为 127 | 两次左 5/3/1，D2 也是左 5 |
| `2024-09-05_21-18-58`（自动，非真值） | 提前 742 / 636 ms；CC64 持续为 127 | 两次预测左 5/3/1 |
| `2024-09-04_22-00-35`（自动，非真值） | 晚 583 / 846 ms；整个和弦开始时 D2 仍按着 | 预测右 1/2/5、右 1/2/4 |

关掉 CC64 的反事实只去掉前两位的延音状态，不改变第三位的物理持键。第二位公开表的两条 `frame_offset` 等于物理松键，但原 MIDI 的 CC64 全踏贯穿和弦；不以该列或二值踏板模型断言实际声学尾音。

当前 R1 这两处的 D2 都在下一和弦前 208.33 ms 松键；扣除回程和下一键预压，完整松键到下一次开始按键只剩 128.33 ms。左 5/3 可作为第 2 小节候选，不能保证在这个窗口内换位，也不应为了复刻某位演奏者提前改写按键、踏板或录音。冻结项目计划、实际键面及连续双手验证不变。

复验用同目录忽略归档 `pianovam-satie-pedal-20261210-evidence.zip`。取三段原 `MIDI`、第一段的 `Fingering_GT`、另两段的 `Fingering` 及 `metadata.json`，按摘要中的文件名放在同一目录后运行 `python audit_pianovam_satie_pedal.py <样本目录> <R1Reference 目录> <新报告.json>`（mido）。不含第三方数据或原生演出结果。

### 右手闲指提前腾位：公开样本不足以验证

在同一版本的莫扎特 K.545、肖邦 Op.28 No.4 和双手技法段，核对 1,184 个 MIDI 按、松键事件与 5,498 帧原始手部数据。只选窗内指名明确、右手已持键或与左手同时起音的事件；保留实测腕掌，比较闲指原动作与“固定在腕掌坐标”的反事实。

46 个指尖可读窗口中，冻结闲指距左手落点最近 60.86 mm；12 个双方末节均可读窗口中，末节中心线最近 76.68 mm。没有进入预先设定的 55 mm 近邻研究窗，不计算“提前腾位成功率”。肖邦左侧五指末节的近端标记在 3,334 帧均缺失，不能用点替代骨段或用补全补出阳性。

这不否定真人能让位，也不证明 R1 能同样落键。需要同一拍高质量双手关节、已确认闲指与真实相邻键面，仍以连续全键与跨手验证为准。本机忽略归档 `sky-idle-digit-and-s2c-20261210-evidence.zip` 同上目录，保留输入版本、脚本和摘要，不含原数据。

另用同版 Clementi Op.36 No.1 和 Schubert Op.90 No.4 的 MIDI 与标签预筛 1,754 音。按左右已标手指、右手持键或共起、音高相距 1–3 个半音筛新窗口：Clementi 最近 9 半音；Schubert 有 6 个候选，但同窗都有未能确认手指的音，不能标定哪根右指空闲。未获取新几何，不把 0 个合格窗口算作零成功率。复算保存在同目录的本机忽略归档 `pandora-sky-adjacent-20261210-evidence.zip`。

## R1 对照：同一踏板时钟驱动 Warm 右脚

萨蒂参考谱的 157 条 CC64 与产品归档逐条同身份、同时间（含 1 秒引入）。复用已有两段腿／滚动鞋跟解，在当前 Warm 原生绑定的冻结坐姿和 USD 踏板真实三角面上离线重放；左腿、臀位及骨长保持，不把 SKY 动作幅度复制到项目。2,988 个采样中全程落点行程约 24 mm，78 次下踩与 78 次抬起都与原时钟同向；仅对脚移相 ±250 ms 或令 CC64 常为零，均为 0/156。45 帧作者鞋面抽检底面约高出地板 1 mm、踏板三角点最深入鞋 0.188 mm；不是全曲原生碰撞验收。

接入时应让同一 `pedalDepth` 推动踏板与右侧 `thigh_r → shin_r → foot_r`，并在首次呈现前就摆到未压踏板的坐姿。原预览与这份初态的脚尖相差 36.77 mm，等第一声踩踏才启用会出现跳变。首 0.8–8.8 秒按 60/120/240 Hz 加密，脚尖最大帧步长为 8.74/4.64/2.35 mm；这是数值连续性对照，不是原生帧率、脚感或真机观感。

本机忽略归档 `warm-pedal-canonical-20261210-evidence.zip` 与上例同目录，含只读脚本和三关节见证。用现版资产和同 SHA 的首轮原生预览 `.build/r1-bone-firstpass-20261209/R1ResearchMotion.json`。在独占临时目录内用 `usdcat --flatten --mask /root/piano/pedal_sustain` 从当前 `R1StageAssets.bundle/piano.usdz` 导出 `piano-pedal-test.usda`；运行 `node audit-warm-pedal.mjs <仓库> <hp-r1-ml.* 下的 warm-pedal.* 临时目录> float-control`。使用现有网页工具链做几何计算，不启动网页、App 或模拟器，不改正式动画。

## 采用条件

以已测的腕肘或有原始标记的片段做动作参考；用原始脚趾和 CC64 验证踏板的相对时序，不以演示线段代替 R1 骨骼、键盘或踏板。关联的 [Tipiano](https://tipiano.io/) 页面已核：公开 Benchmark 是预录多视角视频，不是传 MIDI 得轨迹的接口；代码/权重及 SKY 微调流水线仍未发布，不计生成复现。未执行训练、新推理或 R1 原生验收。
