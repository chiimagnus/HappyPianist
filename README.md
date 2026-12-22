# HappyPianist

[English](./README.en.md) | 中文

HappyPianist 是面向 Apple Vision Pro 的原生空间钢琴应用。
打开曲谱，即可听演奏、看乐谱和琴键。当前在 Mac 开发和验收；产品方向见[路线图](docs/roadmap.md)。

## 使用方法

1. 在 Mac 打开「曲谱 → 曲谱资源库」（⇧⌘L），选择存放 MusicXML/MXL 的文件夹。
2. 选曲。若左栏顶部的「模型」可切换，先选模型，再选「按谱播放」或同谱的演奏版本。
3. 点「欣赏」，待舞台准备好后按空格播放。没有匹配动作时，仍可听音乐、看琴键。

详见[曲库、模型与播放](docs/recital.md)。

## 开发

仓库不附 `Resources/`。先准备[本机资源](docs/configuration.md#资源与权限)，再按 [Mac 构建与本机安装](docs/configuration.md#mac-recital)操作。

[架构与数据契约](docs/architecture.md) · [配置](docs/configuration.md) · [验证与测试](docs/testing.md)
· [开发规范](AGENTS.md)

## 致谢

- [YDP Grand Piano 音源署名与许可](docs/third-party-assets.md)：Zenph Studios / FreePats，CC BY 3.0
- 感谢南客松 S2、`njuer勇闯互联网`、`罗恩`、`大宝哥` 对项目的支持

## 许可证

本项目基于 [AGPL-3.0](LICENSE.APGLv3) 开源。
