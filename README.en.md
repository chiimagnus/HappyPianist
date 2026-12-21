# HappyPianist

[中文](./README.md) | English

HappyPianist is a native spatial piano app for Apple Vision Pro.
Open a score to hear it and see the notation and keys. Development and testing currently use macOS; see the [roadmap](docs/roadmap.md) for product direction.

## How to use

1. On Mac, open “曲谱 → 曲谱资源库” (Score Library, ⇧⌘L) and choose the folder that contains your MusicXML/MXL files.
2. Select a score and choose “欣赏” to listen. A matching performance file appears as an optional version. Without matching motion, the music still plays and the performer stays still.

See [scores and performance versions](docs/configuration.md#曲谱资源库) and [playback and views](docs/configuration.md#mac-recital). Full-length performer animation has not yet passed acceptance.

Git does not contain `Resources/`. A complete local resource directory is required before building or running from a fresh checkout; it is not downloaded or restored by the repository.

## Development

Run `make doctor`, then follow the [Mac setup](docs/configuration.md#mac-recital). See [configuration](docs/configuration.md#vision-pro) for the toolchain and platform limits.

[Architecture](docs/architecture.md) · [Configuration](docs/configuration.md) · [Testing](docs/testing.md)
· [Development rules](AGENTS.md)

## Acknowledgements

- [YDP Grand Piano soundfont attribution and license](docs/third-party-assets.md), Zenph Studios / FreePats, CC BY 3.0
- Special thanks to 南客松 S2, `njuer勇闯互联网`, `罗恩`, and `大宝哥` for supporting the project

## License

This project is licensed under [AGPL-3.0](LICENSE.APGLv3).
