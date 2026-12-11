# R1 native recital music

The score edition and its original attribution are preserved in every bundled MusicXML.

| Complete score | Edition and editor | License and source |
|---|---|---|
| Erik Satie · Gymnopédie n° 1 | HappyPianist performance edition after Noctave / Mutopia / Evin Robertson | CC0 1.0; [source and editorial changes](../../Music/satie-gymnopedie-1/README.md) |
| J. S. Bach · Prelude in C major, BWV 846 | Noctave after Mutopia / Tobias Erbsland | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/bach-prelude-bwv846/) |
| Friedrich Burgmüller · Arabesque, Op. 100 No. 2 | Noctave after Mutopia / Bas Wassink, after the nineteenth-century Collection Litolff | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/burgmuller-op100-2/) |
| W. A. Mozart · Minuet in F major, K. 2 | Noctave after Mutopia / Nicolas Morant, after Breitkopf & Härtel's Alte Mozart-Ausgabe | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/mozart-menuet-k2/) |

The three newly imported editions retain the exact XML extracted from each original MXL.
Their complete provenance and compressed/extracted hashes are recorded in
`Resources/Music/<piece>/provenance.json`. No notes, markings or source credits were edited.
The Satie performance edition retains its documented pedal and tempo editing;
the original score has no such pedal markings.
Its two static score pages retain the original Noctave PDF engraving (CC0 1.0),
without the performance edition's added pedal or timing annotations. The bundled
`page-1.png` and `page-2.png` are byte-identical copies of the tracked pages in
`Resources/Music/satie-gymnopedie-1/`; their identities are recorded in the manifest.

Audio is rendered locally from the same native performance plan using YDP Grand Piano.
See [sound bank attribution](../../Audio/YDP-GrandPiano-LICENSE.txt) in the repository and Audio/ in the App bundle.
No pre-rendered audio is distributed with these archives.

Satie retains 455 physical strikes and 157 pedal events:
performance SHA-256 `8d7ca1ac5e5502566ffde6e848332d234892e7f21a1803a578b296c636cc93e3`;
plan SHA-256 `23f2e8f49e04d591c530c318fd6f959ea45c3a3507187c54533ffd37f3b0def6`.
Each manifest records the other pieces' exact source, performance, plan and keyboard identities.

These complete music archives contain no performer motion.
The separate Debug research corpus has its own local-use boundary and is excluded from Release.
