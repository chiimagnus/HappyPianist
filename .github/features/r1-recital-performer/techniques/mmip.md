# MMIP · 多乐器表演动作数据

所属：[T14](../plan-p1.md#p1-t14) · [技术研究](README.md)

**结论（2026-12-10）：** 已查官方播放时钟和入口，未取得可复算的钢琴 FBX／MIDI 对；
不能报告样本重定向或同步误差。

## 数据与播放

[MMIP](https://www.theodoroskyriakou.com/projects/mmip/index.html)
公开说明钢琴、吉他、鼓的身体／手指动作与同步音频、MIDI。
[作者播放程序](https://github.com/tkyria06/Web-Mocap-Visualizer/blob/main/mocap-player.js)
只读取传入的 FBX 与音频 URL，用音频 `currentTime` 设置动作时间；
实现复用了一个时钟，却不能证明文件原始采样与音频标注已校准。
固定录制素材也不能生成未知曲目。

[数据许可](https://mmip.cs.ucy.ac.cy/License.html) 是 CC BY-NC-SA 4.0，
仅按实际许可进行非商业研究，拟商用须另获授权；不能用论文的许可代替数据许可。
Mac 直连解析超时，经指定代理可获取[目录首页](https://mmip.cs.ucy.ac.cy/)，
但装载列表的 `script.js` 在两种路径都未返回内容。
公开作者的播放仓库没有绑入具体钢琴文件，论文归档也仅公开论文文件；没有绕过或猜测下载 URL。

取得一条合法、同 ID 的 FBX／MIDI 后，先核父链、骨长、坐标、实际采样和逐音对时，
再决定是否适合做 R1 身体与双手基线。原文与早期对照见
[研究回执](../research/2026-12-07/native-performance/README.md#external-candidates-round2)，
项目共同验收见 [T16](../plan-p1.md#p1-t16)。
