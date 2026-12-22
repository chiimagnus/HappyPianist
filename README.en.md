# HappyPianist

[中文](./README.md) | English

HappyPianist is a native spatial piano app for Apple Vision Pro.
Open a score to hear it and see the notation and keys. Development and testing currently use macOS; see the [roadmap](docs/roadmap.md) for product direction.

## How to use

1. On Mac, open “曲谱 → 曲谱资源库” (Score Library, ⇧⌘L) and choose your MusicXML/MXL folder.
2. Select a score. If the “模型” (Model) picker at the top of the sidebar is enabled, choose a model first. Then choose “按谱播放” (Play from Score) or a performance version for that score.
3. Click “欣赏” and press Space when the stage is ready. The music and keys still play without matching performer motion.

See the [guide to the library, models, and playback](docs/recital.md) (Chinese).

## Development

Git does not include `Resources/`. Prepare the [local assets](docs/configuration.md#资源与权限), then follow the [Mac build and installation instructions](docs/configuration.md#mac-recital).

[Architecture](docs/architecture.md) · [Configuration](docs/configuration.md) · [Testing](docs/testing.md)
· [Development rules](AGENTS.md)

## Acknowledgements

- [YDP Grand Piano soundfont attribution and license](docs/third-party-assets.md), Zenph Studios / FreePats, CC BY 3.0
- Special thanks to 南客松 S2, `njuer勇闯互联网`, `罗恩`, and `大宝哥` for supporting the project

## License

This project is licensed under [AGPL-3.0](LICENSE.APGLv3).
