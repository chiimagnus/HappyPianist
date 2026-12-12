# HappyPianist

[English](./README.en.md) | 中文

HappyPianist 是面向 Apple Vision Pro 的原生空间钢琴应用。
当前提供曲谱练习、空间引导与演奏回放；未来方向见 [Roadmap](docs/roadmap.md)。
当前以 visionOS 27.2 为开发与验收目标，不承诺旧系统兼容性。

![scene](docs/assets/scene1.jpg)

## 使用方法

1. 曲库中央显示三维钢琴与人物预览。使用「曲谱」菜单或两侧箭头选曲，点击「导入曲谱」批量导入 MusicXML（.musicxml、.xml、.mxl）。
2. 点击「选择钢琴」。使用真实钢琴时，先校准键盘；蓝牙 MIDI 琴还需连接 MIDI 输入。
   选择「虚拟钢琴」后可直接选曲。点击「开始练习」打开三角钢琴，允许手部追踪后用双手弹奏，不需要找桌面。
3. 在练习窗口查看双手五线谱、琴键和空间引导。
   通过「设置」调整手别、前进方式、速度与循环，修改可在下一轮生效或应用后重开本轮。
   启用「自动播放」可听参考演奏；打开演示手可观察已规划的演奏动作。
   完成一轮后可继续、按建议重练或返回曲库；点击「练习记录」可展开或收起当前曲目的记录。

练习设置的「高级功能」提供演奏录制、回放和 MIDI 导出。
蓝牙 MIDI 模式记录 MIDI 事件，其余模式依据琴键接触录制，不是麦克风原声录音。
已有即兴对弹功能可选择本地或[局域网 AI 后端](python_backend/README.md)；
普通练习不需要启动音乐模型服务。

正式练习曲库目前只支持 MusicXML，不支持 PDF 自动识谱或任意 MIDI 文件导入为练习曲谱。
在曲库选择曲目后点击「欣赏」，进入独立 R1 Volume。内置萨蒂基准曲支持同版音频和乐谱预览；
缺少音乐归档时仅显示静态预览，当前尚未提供通过整体验收的人物演出；
完整人物与空间演出、空间书册仍待交付。开发候选配置见[运行配置](docs/configuration.md#r1-欣赏资源)，
演奏与教学能力的实证边界见[质量说明](docs/piano-performance-quality.md)。

## 开发

开发使用 Xcode 27.2 与对应 SDK；首先检查本地[资源和运行配置](docs/configuration.md)。

```sh
make doctor
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

[项目文档](docs/overview.md) · [验证与测试](docs/testing.md) · [开发规范](AGENTS.md)

## 致谢

- [Anticipation](https://github.com/jthickstun/anticipation) 与
  [Anticipatory Music Transformer](https://arxiv.org/abs/2306.08620)
- [stanford-crfm/music-large-800k](https://huggingface.co/stanford-crfm/music-large-800k)
- [YDP Grand Piano](Resources/Audio/YDP-GrandPiano-LICENSE.txt)：Zenph Studios / FreePats，CC BY 3.0
- 感谢南客松 S2、`njuer勇闯互联网`、`罗恩`、`大宝哥` 对项目的支持

## 许可证

本项目基于 [AGPL-3.0](LICENSE.APGLv3) 开源。
