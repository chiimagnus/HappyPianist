# R1 native recital music

The score edition and its original attribution are preserved in every bundled MusicXML.

| Complete score | Edition and editor | License and source |
|---|---|---|
| Erik Satie · Gymnopédie n° 1 | HappyPianist performance edition after Noctave / Mutopia / Evin Robertson | CC0 1.0; [source and editorial changes](satie-gymnopedie-1/README.md) |
| J. S. Bach · Prelude in C major, BWV 846 | Noctave after Mutopia / Tobias Erbsland | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/bach-prelude-bwv846/) |
| Friedrich Burgmüller · Arabesque, Op. 100 No. 2 | Noctave after Mutopia / Bas Wassink, after the nineteenth-century Collection Litolff | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/burgmuller-op100-2/) |
| W. A. Mozart · Minuet in F major, K. 2 | Noctave after Mutopia / Nicolas Morant, after Breitkopf & Härtel's Alte Mozart-Ausgabe | CC0 1.0; [source](https://noctavepiano.com/en/sheet-music/mozart-menuet-k2/) |

The three newly imported editions retain the exact XML extracted from each original MXL.
Their provenance is recorded in the Music README and the source MusicXML rights fields. No notes, markings or source credits were edited.
The Satie performance edition retains its documented pedal and tempo editing;
the original score has no such pedal markings.
The App renders the selected written MusicXML, including the documented performance-edition markings, for the piano music desk.

Audio is rendered locally from the same native performance plan using YDP Grand Piano.
See [sound bank attribution](../Audio/YDP-GrandPiano-LICENSE.txt) in the repository and Audio/ in the App bundle.
No pre-rendered audio is distributed with these archives.

Satie retains 455 physical strikes and 157 pedal events. Runtime version bindings are generated from the actual musical inputs during the build.

These complete music archives contain no performer motion.
The separate Debug research corpus has its own local-use boundary and is excluded from Release.

## Source-only holdout

Burgmüller · La candeur, Op. 100 No. 1 is preserved as an independent R1 T23 holdout source, with no performance archive or motion.
The Noctave edition is CC0 1.0; its Mutopia / Bas Wassink source is marked Public Domain. Original rights text is retained.
See [source identity and holdout boundary](burgmuller-op100-1/README.md). It is not included in the complete recital archives above.
