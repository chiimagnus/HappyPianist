# HappyPianist

[English](./README.en.md) | 中文

HappyPianist 是面向 Apple Vision Pro 的原生空间钢琴应用。
当前聚焦原生钢琴欣赏：曲库、乐谱、钢琴、音频和人物演出。未来方向见 [Roadmap](docs/roadmap.md)。
当前以 visionOS 27.2 为开发与验收目标，不承诺旧系统兼容性。

## 使用方法

1. 曲库中央显示三维钢琴与人物预览。使用「曲谱」菜单或两侧箭头选曲，点击「导入曲谱」批量导入
   MusicXML（.musicxml、.xml、.mxl）。
2. 点击「欣赏」，进入独立的原生演奏 Volume；可以播放、暂停、定位进度，查看乐谱与琴键提示。
3. 仅有同版音乐归档的曲目支持音频和琴键回放；缺少归档时显示静态预览。完整人物演出尚未通过验收。

波形按钮可单独开关「音符光柱」（默认关闭，左手蓝色、右手绿色；提前最多 3.2 秒显示，松键消失）。
它显示计划击键而非人物实际触键。开发候选见[运行配置](docs/configuration.md#r1-欣赏资源)。

## 开发

开发使用 Xcode 27.2 与对应 SDK；首先检查本地[资源和运行配置](docs/configuration.md)。

```sh
make doctor
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

[架构与数据契约](docs/architecture.md) · [配置](docs/configuration.md) · [验证与测试](docs/testing.md)
· [开发规范](AGENTS.md)

## 致谢

- [YDP Grand Piano](Resources/Audio/YDP-GrandPiano-LICENSE.txt)：Zenph Studios / FreePats，CC BY 3.0
- 感谢南客松 S2、`njuer勇闯互联网`、`罗恩`、`大宝哥` 对项目的支持

## 许可证

本项目基于 [AGPL-3.0](LICENSE.APGLv3) 开源。
