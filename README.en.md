# HappyPianist

[中文](./README.md) | English

HappyPianist is a native spatial piano app for Apple Vision Pro.
It currently focuses on native spatial piano recitals, including the score library, notation,
piano, audio and performer.
See the [roadmap](docs/roadmap.md) for the product direction.
The app targets visionOS 27.2. Day-to-day development and acceptance currently use macOS; older releases are not supported by this workflow.

## How to use

1. In the [score library](docs/configuration.md#曲谱资源库), select “选择曲谱文件夹…” (Choose Score Folder).
   The app reads MusicXML/MXL files in place. A matching `.hpperformance` beside a score appears as an optional performance version.
2. Select a score and choose “欣赏” to see the notation and watch the keys as the music plays.
   The performer remains still without matching motion; a full-length animated performance has not yet passed acceptance.

The waveform button toggles note beams (off by default; blue for the left hand, green for the right).
They appear up to 3.2 seconds before a strike and disappear on release,
indicating planned keys rather than actual fingertip contact.
See [configuration](docs/configuration.md#r1-欣赏资源) for research builds.

## Development

Use Xcode 27.2 and its SDK. Run `make doctor`, then follow the [Mac setup](docs/configuration.md#mac-recital).
Use a Vision Pro or its simulator only when acceptance on that platform is explicitly resumed.

[Architecture](docs/architecture.md) · [Configuration](docs/configuration.md) · [Testing](docs/testing.md)
· [Development rules](AGENTS.md)

## Acknowledgements

- [YDP Grand Piano](Resources/Audio/YDP-GrandPiano-LICENSE.txt), Zenph Studios / FreePats, CC BY 3.0
- Special thanks to 南客松 S2, `njuer勇闯互联网`, `罗恩`, and `大宝哥` for supporting the project

## License

This project is licensed under [AGPL-3.0](LICENSE.APGLv3).
