# HappyPianist

[English](./README.en.md) | 中文

HappyPianist 是面向 Apple Vision Pro 的原生空间钢琴应用。
当前聚焦原生钢琴欣赏：曲库、乐谱、钢琴、音频和人物演出。未来方向见 [Roadmap](docs/roadmap.md)。
当前以 visionOS 27.2 为开发与验收目标，不承诺旧系统兼容性。

## 使用方法

1. 在[曲谱资源库](docs/configuration.md#曲谱资源库)点「选择曲谱文件夹…」。App 直接读取该目录里的 MusicXML/MXL，不复制原件；
   放在原谱旁边的同谱 `.hpperformance` 会显示为可选演奏版本。
2. 选中曲谱后点「欣赏」，即可查看乐谱、听音乐和看琴键。没有匹配的动作时人物保持停姿；完整人物演出尚未通过验收。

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
