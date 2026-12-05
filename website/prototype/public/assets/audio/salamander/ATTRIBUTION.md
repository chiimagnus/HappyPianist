# Salamander Grand Piano V3

Piano recordings by **Alexander Holm**, licensed under
[Creative Commons Attribution 3.0 Unported](https://creativecommons.org/licenses/by/3.0/).
The complete licence is in `LICENSE-CC-BY-3.0.txt`.

Source: [sfzinstruments / SalamanderGrandPiano](https://github.com/sfzinstruments/SalamanderGrandPiano),
revision `3382bf9496bba2486f5ab0de55a264d1dfc38404`.
Upstream instrument information is preserved in `UPSTREAM-README.md`.

## This browser adaptation

HappyPianist retains velocity layers 2, 7, 11 and 15 of the original 16 layers:
30 sampled pitches from A0 through C8, spaced in minor thirds, for 120 stereo files.
Other keys transpose the nearest recording by at most one semitone.
The browser keeps transport speed separate from pitch playback rate.

The adaptation trims each recording by the upstream attack offset,
retains the upstream tuning correction in the manifest,
encodes stereo AAC at 256 kbit/s and 48 kHz,
and limits each sample to 12 seconds with a final 300 ms fade.
There is no per-sample loudness normalization.
These modifications were made for the HappyPianist browser prototype.

This is a compact adaptation, not the complete SFZ instrument:
release-noise, pedal-noise, sympathetic-resonance samples and physical half-pedal modeling are not included.
A short algorithmic room tail and a compressor are applied in the browser.

`manifest.json` records each source URL, tuning correction, attack trim and distributed file SHA-256.
Run `python3 tools/prepare_assets.py` from the prototype directory to rebuild the bank.
