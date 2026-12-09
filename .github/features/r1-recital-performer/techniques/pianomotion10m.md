# PianoMotion10M · 音频驱动双手动作数据与生成

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**研究结论（2026-12-09）：** 已实读一段原始双手动作和同源 MIDI；未执行检查点、生成动作或验证指腹触键。动作只能作参考，不替代原演奏时钟。

## 技术原理

[作者代码](https://github.com/agnJason/PianoMotion10M/tree/86539e5a16d10ba462005f1f2bd9d72459ac2000)先从视频估计双手姿态和腕位；模型通过音频特征预测连续动作。
数据中的 MANO 姿态、视频时钟和 MIDI 键事件是不同事实，不能从腕位或动画反推精确接触。

## 复现与实际结果

从 [Zenodo v1](https://zenodo.org/records/13297386) 分段读取归档排序的首段手形和同 ID 的 MIDI，合计 395,701 字节；两份成员均核对 CRC 和 SHA。
每手 900×62 个数，30 fps、30 秒。两手开头各 21 帧的有效标志为零，姿态全零。
若像作者示例送渲染时那样丢掉首列标志，零帧到第一有效帧的相机坐标步长约是同手最大连续有效步的 35.6 倍／31.1 倍。
本例缺帧只在首音之前，不能推断演奏中的缺失率；相机坐标也不等于 R1 键盘上的米。

同 ID 的 MIDI 在采样窗内有 150 次起音、146 次松键、37 条踏板事件；43 个 33 ms 帧桶同时含起音与松键。
对照按发布的帧标头与 MIDI 文件起点计算，未单独拟合音轨偏移。
这说明不能用降采样手形帧替代精确谱面时钟；样本没有真实的逐指指腹接触标签或到 R1 琴键的校准。

### 复核入口

本机复核脚本和摘要在本 Feature 的 `research/2026-12-07/native-performance/pianomime-pianomotion10m-20261209-evidence.zip`，不跟踪进 Git。
手形 ZIP 读取 `0-262143`、`262144-264628` 两段，MIDI ZIP 读取 `0-131071`；文件名、成员 CRC 和输入 SHA 见归档 `summary.json`。
按 `read_sample.py` 和 `audit_sample.py` 的文件名保存响应体和含 `Content-Range` 的响应头，不取整套数据。已有 NumPy、note-seq 的环境可运行：

```sh
python -B audit_sample.py annotation-midi-rerun.json
```

正式原报告 SHA-256：`22b1c3b7a363c8f004bc975077cec3990024a1a16818656e886b167dc353dc9b`。

## 下一步复现与采用判据

本次只在本机研究且不再分发：Zenodo v1 标为 CC BY-NC-ND 4.0，与项目页的 NC 标注不同；代码 Apache-2.0，[MANO](https://mano.is.tue.mpg.de/license.html)另有许可。
[模型](https://huggingface.co/agnJason/PianoMotion_models/tree/de146178457a4f4d262f4f4492597d5fdf76dd23)当前最小单权重仍超过 1.3 GB，无独立权重许可；未下载。
等获得可运行且权利明确的模型、人的手形与键盘标定后，再按 [T16](../plan-p1.md#p1-t16) 测同谱和连续实触，保留有效帧标志及谱面时钟。
