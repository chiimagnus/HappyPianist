# HappyPianist

[English](./README.en.md) | 中文

HappyPianist 是面向 Apple Vision Pro 的原生空间钢琴应用。
打开曲谱，即可听演奏、看乐谱和琴键。当前在 Mac 开发和验收；产品方向见[路线图](docs/roadmap.md)。

## 使用方法

1. 在 Mac 菜单「曲谱 → 曲谱资源库」（⇧⌘L）中，选择存放 MusicXML/MXL 的文件夹。
2. 选中一首曲谱，点「欣赏」。同谱的演奏文件可作为可选版本；没有匹配的动作时，音乐继续播放，人物保持停姿。

详见[曲谱和演奏版本](docs/configuration.md#曲谱资源库)与[播放和视角](docs/configuration.md#mac-recital)。完整人物演出尚未通过验收。

Git 不包含 `Resources/`。从新检出构建或运行 App 前，必须在本机准备完整资源目录；资源不自动下载，也不由仓库恢复。

## 开发

先运行 `make doctor`，再按 [Mac 本机运行流程](docs/configuration.md#mac-recital)验证。工具链和平台边界见[配置](docs/configuration.md#vision-pro)。

[架构与数据契约](docs/architecture.md) · [配置](docs/configuration.md) · [验证与测试](docs/testing.md)
· [开发规范](AGENTS.md)

## 致谢

- [YDP Grand Piano 音源署名与许可](docs/third-party-assets.md)：Zenph Studios / FreePats，CC BY 3.0
- 感谢南客松 S2、`njuer勇闯互联网`、`罗恩`、`大宝哥` 对项目的支持

## 许可证

本项目基于 [AGPL-3.0](LICENSE.APGLv3) 开源。
