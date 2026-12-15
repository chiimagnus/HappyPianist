# HappyPianist

[中文](./README.md) | English

HappyPianist is a native spatial piano app for Apple Vision Pro.
It currently focuses on native spatial piano recitals, including the score library, notation,
piano, audio and performer.
See the [roadmap](docs/roadmap.md) for the product direction.
Development and acceptance currently target visionOS 27.2 only; compatibility with older releases is not promised.

## How to use

1. The library shows an inline 3D piano and performer preview. Select a score using the score menu
   or the previous/next buttons; use the import button to add MusicXML files (.musicxml, .xml, .mxl).
2. Select “欣赏” to enter the native recital volume, with playback, pause, seek, notation and keyboard highlights.
3. Pieces with matching music archives support audio and key motion. Others show a static preview.
   A complete performer has not yet passed acceptance.

The waveform button toggles note beams (off by default; blue for the left hand, green for the right).
They appear up to 3.2 seconds before a strike and disappear on release,
indicating planned keys rather than actual fingertip contact.
See [configuration](docs/configuration.md#r1-欣赏资源) for research builds.

## Development

Use Xcode 27.2 and its SDK. Check the local [resources and configuration](docs/configuration.md) first.

```sh
make doctor
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

[Architecture](docs/architecture.md) · [Configuration](docs/configuration.md) · [Testing](docs/testing.md)
· [Development rules](AGENTS.md)

## Acknowledgements

- [YDP Grand Piano](Resources/Audio/YDP-GrandPiano-LICENSE.txt), Zenph Studios / FreePats, CC BY 3.0
- Special thanks to 南客松 S2, `njuer勇闯互联网`, `罗恩`, and `大宝哥` for supporting the project

## License

This project is licensed under [AGPL-3.0](LICENSE.APGLv3).
