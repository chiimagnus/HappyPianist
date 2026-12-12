# HappyPianist

[中文](./README.md) | English

HappyPianist is a native spatial piano app for Apple Vision Pro.
It currently provides score-based practice, spatial guidance, and performance playback.
See the [roadmap](docs/roadmap.md) for the product direction.
Development and acceptance currently target visionOS 27.2 only; compatibility with older releases is not promised.

![scene](docs/assets/scene1.jpg)

## How to use

1. The library shows an inline 3D piano and performer preview. Select a score using the score menu or the previous/next buttons; use the import button to add MusicXML files (.musicxml, .xml, .mxl).
2. Calibrate the keyboard for a real piano. For Bluetooth MIDI, also connect the MIDI input.
   If you choose the virtual piano, select a piece and start practicing to open the grand piano.
   Allow hand tracking to play with both hands. No tabletop is required.
3. Read grand staff notation, keyboard highlights, and spatial guidance in the practice window.
   Use Settings to adjust hands, advancement, tempo, and looping for the next round,
   or apply the changes and restart the round.
   Turn on autoplay to hear a reference performance and follow the key highlights and any fingerings marked in the score.
   After a round, continue, practice the suggested passage, or return to the library. Use the practice history button to show or hide the selected piece’s history.

Advanced features in practice settings provide performance recording, playback, and MIDI export.
Bluetooth MIDI mode records MIDI events; the other modes record inferred key contacts,
not raw microphone audio.
Existing improvisational duet features support local or [LAN AI backends](python_backend/README.md).
Ordinary practice does not require a music model server.

The practice library currently accepts MusicXML only; automatic PDF recognition and arbitrary MIDI
file import as practice scores are not supported.
Select a score in the library and use “欣赏” to open the independent R1 volume. The bundled Satie reference supports synchronized audio and notation; pieces without a matching music archive show a static preview only. No complete performer has passed acceptance yet.
The full performer, spatial recital, and spatial score book remain undelivered.
See [configuration](docs/configuration.md#r1-欣赏资源) for development candidates and
[quality boundaries](docs/piano-performance-quality.md) for the limits of the available evidence.

## Development

Use Xcode 27.2 and its SDK. Check the local [resources and configuration](docs/configuration.md) first.

```sh
make doctor
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

[Project documentation](docs/overview.md) · [Testing](docs/testing.md) · [Development rules](AGENTS.md)

## Acknowledgements

- [Anticipation](https://github.com/jthickstun/anticipation) and
  [Anticipatory Music Transformer](https://arxiv.org/abs/2306.08620)
- [stanford-crfm/music-large-800k](https://huggingface.co/stanford-crfm/music-large-800k)
- [YDP Grand Piano](Resources/Audio/YDP-GrandPiano-LICENSE.txt), Zenph Studios / FreePats, CC BY 3.0
- Special thanks to 南客松 S2, `njuer勇闯互联网`, `罗恩`, and `大宝哥` for supporting the project

## License

This project is licensed under [AGPL-3.0](LICENSE.APGLv3).
