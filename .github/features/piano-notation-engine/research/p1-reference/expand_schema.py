"""Resolve MusicXML 4.0 element, group, type and attribute-group uses.

This is an offline research census, not a validation engine. xmllint validates
inputs. Per-use rows record source scope and task routing; they are not automatic
claims about implementation coverage.
"""
from collections import Counter, defaultdict
from pathlib import Path
import csv
import json
import xml.etree.ElementTree as ET

ROOT = Path.cwd()
RESEARCH = ROOT / ".github/features/piano-notation-engine/research/p1-reference"
SCHEMA = ROOT / ".build/piano-notation-engine/p1-reference/schema/musicxml.xsd"
NS = "{http://www.w3.org/2001/XMLSchema}"
schema = ET.parse(SCHEMA).getroot()
types = {e.attrib["name"]: e for e in schema if e.tag == NS + "complexType"}
simple = {e.attrib["name"]: e for e in schema if e.tag == NS + "simpleType"}
groups = {e.attrib["name"]: e for e in schema if e.tag == NS + "group"}
attributes = {e.attrib["name"]: e for e in schema if e.tag == NS + "attributeGroup"}
globals_ = {e.attrib["name"]: e for e in schema if e.tag == NS + "element"}
rows = {}
referenced = defaultdict(set)
unresolved = set()


def record(path, kind, owner, node, trail):
    name = node.get("name") or node.get("ref")
    typ = node.get("type") or node.get("ref") or ""
    key = (path, kind, typ, owner)
    if key not in rows:
        rows[key] = dict(path=path, kind=kind, type=typ, owner=owner,
                         declarations=[], type_choices=[])
    entry = dict(node.attrib)
    entry["via"] = "/".join(trail)
    if entry not in rows[key]["declarations"]:
        rows[key]["declarations"].append(entry)
    if typ in simple:
        referenced["simpleType"].add(typ)
        values = [e.attrib["value"] for e in simple[typ].iter(NS+"enumeration")]
        rows[key]["type_choices"] = values


def resolve(name, mapping, kind, path, trail):
    if not name:
        return
    if name not in mapping:
        if not name.startswith(("xs:", "xml:", "xlink:")) and name not in simple:
            unresolved.add((kind, name, path))
        elif name in simple:
            referenced["simpleType"].add(name)
        return
    key = kind + ":" + name
    if key in trail:
        raise ValueError("Unexpected schema cycle: " + "/".join(trail+[key]))
    referenced[kind].add(name)
    walk(mapping[name], path, name, trail+[key])


def walk(node, path, owner, trail):
    tag = node.tag.removeprefix(NS)
    if tag in ("annotation", "documentation", "appinfo"):
        return
    if tag == "element":
        name = node.get("name") or node.get("ref")
        p = path + "/" + name
        record(p, tag, owner, node, trail)
        if node.get("ref"):
            resolve(node.get("ref"), globals_, "element", path, trail)
        if node.get("type"):
            resolve(node.get("type"), types, "complexType", p, trail)
        for child in node:
            walk(child, p, owner, trail)
        return
    if tag == "attribute":
        record(path + "/@" + (node.get("name") or node.get("ref")), tag, owner, node, trail)
        return
    if tag == "group" and node.get("ref"):
        resolve(node.get("ref"), groups, "group", path, trail)
        return
    if tag == "attributeGroup" and node.get("ref"):
        resolve(node.get("ref"), attributes, "attributeGroup", path, trail)
        return
    if tag in ("extension", "restriction") and node.get("base"):
        resolve(node.get("base"), types, "complexType", path, trail)
        # The enum values of simple-content types apply to the containing
        # element, not to a second synthetic XML element.
        base = node.get("base")
        if base in simple:
            values = [e.attrib["value"] for e in simple[base].iter(NS+"enumeration")]
            for row in rows.values():
                if row["kind"] == "element" and row["path"] == path:
                    row["type_choices"] = values
    for child in node:
        walk(child, path, owner, trail)


for name in ("score-partwise", "score-timewise"):
    walk(globals_[name], "", "schema", [])
assert not unresolved, unresolved

# Context matters: the same generic empty-placement type can be an accent or
# a string-only bow symbol. Do not classify by the bare type alone.
NON_PIANO_ELEMENTS = {
    "harp-pedals", "accordion-registration", "percussion", "string-mute",
    "scordatura", "up-bow", "down-bow", "thumb-position",
    "double-tongue", "triple-tongue", "fret",
    "hammer-on", "pull-off", "bend", "heel", "toe", "hole", "handbell",
    "brass-bend", "flip", "harmon-mute", "golpe", "staff-tuning", "capo",
}
# Remaining conditional contexts have no more specific reviewed entry below.
CONDITIONAL_ELEMENTS = {
    "other-play", "other-listening", "for-part", "transpose", "instrument-change",
}
METADATA_ELEMENTS = {
    "work", "movement-number", "movement-title", "identification", "defaults", "credit",
    "part-list", "opus", "encoding", "miscellaneous", "creator", "rights", "source",
    "supports", "player", "score-instrument", "midi-instrument", "midi-device",
    "part-link", "instrument-link", "virtual-instrument", "footnote", "level",
    "listening", "listen", "play", "sound",
}
PRINT_ATTRS = {
    "default-x", "default-y", "relative-x", "relative-y", "font-family", "font-style",
    "font-size", "font-weight", "color", "halign", "valign", "print-object",
    "print-spacing", "print-dot", "print-lyric", "justify", "enclosure", "rotation",
    "letter-spacing", "line-height", "text-direction", "underline", "overline",
    "line-through", "id",
}


# Scope decisions are about the authored musical context, never a support claim.
# Instrument-specific meanings stay distinct from explicitly named reusable ink.
SCOPE_REVIEW = {
    "eyeglasses": ("applicable", "P1-T4", "generic visual attention mark; historical missing-ink Red: ../p1-scope-audit-20261214/red-02; current native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md"),
    "harmonic": ("applicable", "P1-T3", "natural/artificial harmonic indication is not restricted to bowed strings; explicit piano written symbol, not inferred playback timbre; current native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md; original red-02 retained"),
    "arrow": ("applicable", "P1-T3", "generic technical arrow retains direction/style/head/circular and explicit canonical glyph; current typed/native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md; original red-02 retained"),
    "principal-voice": ("applicable", "P1-T4", "visible piano voice indication with start/stop and source scope; symbol=none remains nonvisual analysis; current typed/native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md"),
    "staff-divide": ("applicable", "P1-T4", "visible staff-division arrows in piano writing; current typed/native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md"),
    "part-symbol": ("applicable", "P1-T4", "piano staff connector with actual member/source extent; current additional-staff evidence: ../p1-staff-layout-20261214/verification.md; original red-01 retained"),
    "staff-details": ("applicable", "P1-T4", "piano staff definition, additional ossia and finite size/line-count boundaries; current evidence: ../p1-staff-layout-20261214/verification.md; original red-01/red-03 retained; staff-tuning/capo retain instrument-specific scope"),
    "harmony": ("applicable", "P1-T4", "authored piano chord label: ordered root/numeral/function/kind/bass/degree, not generated accompaniment; guitar frame separately conditional"),
    "figured-bass": ("applicable", "P1-T4", "authored keyboard figured-bass text, duration and extension ownership; no accompaniment inference; current typed/native evidence: ../p1-lexical-20261214/harmony-figured-bass/implementation-receipt.md"),
    "image": ("conditional", "P1-T4/P4", "authored musical diagram with explicitly supplied authorized resource bytes; typed/native evidence: ../p1-lexical-20261214/images/implementation-receipt.md; product import/exchange resource transactions remain P4; not arbitrary publisher artwork or a SMuFL-name substitute"),
    "other-technical": ("conditional", "P1-T3", "explicit canonical SMuFL piano technical ink or authored interoperable text; unknown vendor semantics are not guessed; current native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md; original red-02 retained"),
    "other-direction": ("conditional", "P1-T4", "authored text and explicit canonical SMuFL empty elements have distinct typed/native paths; unknown vendor semantics remain diagnostic; evidence: ../p1-metronome-20261214/canonical-symbols/verification.md; original red-02 retained"),
    "other-articulation": ("conditional", "P1-T3", "explicit canonical SMuFL reusable articulation is applicable; unknown text is not a glyph name; current typed/native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md"),
    "other-notation": ("conditional", "P1-T3", "explicit canonical SMuFL note-owned indication preserves source type/number/ownership and visibility; current typed/native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md"),
    "other-ornament": ("conditional", "P1-T3", "existing named ornament decoder and native subsets are retained; do not reimplement the family; unknown canonical names/untested combinations stay explicit"),
    "other-dynamics": ("conditional", "P1-T3/T4", "literal text and explicit canonical dynamic declaration differ; direction and note-owned containers require separate attachment branches"),
    "symbol": ("conditional", "P1-T4", "NMTOKEN canonical symbol is resolved through the matching bundled font independently of internal enum spelling; native evidence: ../p1-metronome-20261214/canonical-symbols/verification.md; per-use verification remains separately bounded"),
    "fingernails": ("conditional", "P1-T1/T3", "W3C assigns the sign to harp and other plucked strings; inside-piano use needs an authored piano indication, not inference from the element name; retain explicit reusable glyph/text path"),
    "snap-pizzicato": ("conditional", "P1-T1/T3", "distinct circular snap-pizzicato sign; establish authored piano string use before claiming a piano performance meaning; shared written sign must not be confused with thumb-position"),
    "open-string": ("conditional", "P1-T1/T3", "authored inside-piano open/no-node zero-shaped indication; no automatic fingering or sounding-pitch meaning; native evidence: ../p1-lexical-20261214/conditional-technical/verification.md; individual style rules and global font-size=0 remain separately bounded"),
    "string": ("conditional", "P1-T1/T3", "numbered string indication is not a keyboard key number; authored inside-piano source and native evidence: ../p1-lexical-20261214/conditional-technical/verification.md; no inferred pitch or fingering"),
    "stopped": ("conditional", "P1-T1/T3", "default brassMuteClosed is instrument-specific; an explicit canonical reusable symbol is a separate written condition, never inferred piano damping"),
    "half-muted": ("conditional", "P1-T1/T3", "default brassMuteHalfClosed is instrument-specific; explicit canonical reusable written symbol is a separate condition"),
    "open": ("conditional", "P1-T1/T3", "default brassMuteOpen is instrument-specific; explicit canonical reusable written symbol is a separate condition"),
    "unpitched": ("conditional", "P1-T1/T3", "authored piano percussive/spoken writing permits omitted display position (staff middle), explicit position or an invalid declaration without fabricated pitch; written-only/native evidence: ../p1-lexical-20261214/unpitched/verification.md; general percussion instrumentation remains outside the piano engine"),
    "lyric": ("conditional", "P1-T3", "authored piano-associated words/lyrics retain existing typed, scope, extension and native subsets; humming/laughing are source metadata, not inferred piano sound"),
    "link": ("metadata/layout", "P1-T1/P4", "outgoing XLink target and source identity; not automatically visible notation or an instruction to fetch a remote resource"),
    "bookmark": ("metadata/layout", "P1-T1/P4", "incoming XLink target identity; not a visible musical mark"),
    "grouping": ("metadata/layout", "P1-T1/P4", "musical analysis hierarchy and features; no visible sign implied by the grouping element"),
}
SPECIFIC_NON_PIANO = {
    "damp": "W3C explicitly defines a harp damping mark; piano damper pedal and explicit other-technical declarations have different source meanings",
    "damp-all": "W3C explicitly defines damping all harp strings; not an implicit piano controller instruction",
    "pluck": "W3C fretted-instrument plucking fingering (p/i/m/a); not a generic request to pluck a piano string",
    "tap": "W3C tap on a fretboard, including tap-hand; not a generic piano percussion mark",
    "smear": "W3C brass-specific tilde-shaped smear; shared piano glissando/pitch gestures have their own source declarations",
}

def classify(row):
    parts = row["path"].split("/")[1:]
    leaf = parts[-1]
    for element, rationale in SPECIFIC_NON_PIANO.items():
        if element in parts:
            return "non-target", "P1-T1", rationale
    if any(p in NON_PIANO_ELEMENTS for p in parts):
        return "non-target", "P1-T1", "instrument-specific source meaning; shared named glyphs and original source provenance remain separate; see coverage-baseline.md#current-scope-review"
    if "harmony" in parts and "frame" in parts:
        return "conditional", "P1-T1", "fretted chord diagram is not a piano chord label; requires an explicitly in-scope piano instructional source, not automatic inclusion with harmony"
    for element in parts:
        if element in SCOPE_REVIEW:
            return SCOPE_REVIEW[element]
    if any(p in CONDITIONAL_ELEMENTS for p in parts):
        return "conditional", "P1-T3" if "note" in parts else "P1-T4", "legal piano context may require source fidelity; not globally excluded"
    if any(p in METADATA_ELEMENTS for p in parts):
        if "sound" in parts or "play" in parts or "listen" in parts or "listening" in parts:
            return "format/performance", "P1-T4/P4", "sound-only versus written marks; preserve source and do not infer visible notation"
        return "metadata/layout", "P1-T4/P4", "source identity, metadata and applicable layout; no publisher editor"
    if "wedge" in parts:
        return "applicable", "P1-T2", "extreme; Satie; source identity and paired pixel Red"
    if "note" in parts:
        return "applicable", "P1-T3", "note-semantics; existing notation tests; per-use evidence pending unless explicitly verified"
    if "direction" in parts and leaf in {"@placement", "staff", "voice", "offset", "@sound"}:
        return "applicable", "P1-T2/T4", "shared direction scope, offset and placement"
    if leaf in {"@implicit", "@non-controlling", "@text", "@width"} and parts[-2] == "measure":
        return "applicable", "P1-T4/P2", "measure identity, pickup, printed number and source layout"
    if any(p in parts for p in ("direction", "attributes", "barline", "print", "backup", "forward")):
        return "applicable", "P1-T4", "direction-semantics; existing format/attribute tests; per-use evidence pending"
    if leaf in {"score-partwise", "score-timewise", "part", "measure", "@number", "@version", "@id"}:
        return "applicable", "P1-T1", "P0 partwise/timewise, source and measure identity; review contextual attrs"
    if leaf.startswith("@") and leaf[1:] in PRINT_ATTRS:
        return "applicable", "P1-T4/P2", "review source style and native layout policy"
    return "unreviewed", "P1-T1", "requires explicit scope and evidence"

ordered = sorted(rows.values(), key=lambda r:(r["path"],r["kind"],r["owner"],r["type"]))
# Evidence is intentionally scoped to the tested partwise occurrence; do not
# propagate a passing assertion to the timewise form or untested combinations.
NOTE_SUBSET_EVIDENCE = {
    "@color": "NoteColor: parent color for visible note/rest body, independent dot, accidental, shaft, flag/slash; valid component override, alpha, hidden controls and repeats; beam/ledger independent",
    "@print-object": "Printout/HiddenPrintout: visible/hidden note and rest body; independent dots/ledger; repeats",
    "@print-dot": "Printout/HiddenPrintout: independent inheritance and explicit override; repeats",
    "@print-leger": "Printout/HiddenPrintout: pitched ledger ink; not rest glyph ledgers; repeats",
    "@print-spacing": "DotSpacing: absent/yes/no invisible rhythmic spacing without printed components; lyrics not covered",
    "accidental/@size": "AccidentalStyle: four independent symbol sizes over four contextual note sizes; measured ink, repeats and hidden controls",
    "accidental/@font-size": "AccidentalStyle: font-size ratio combined with symbol size; numeric/CSS and invalid controls, measured native ink",
    "accidental/@default-x": "AccidentalStyle: written x from actual owning note left edge; measured ink and fixed column reservation",
    "accidental/@default-y": "AccidentalStyle: written y from staff top line; actual ink, staff extent and displaced viewport controls",
    "accidental/@relative-x": "AccidentalStyle: measured horizontal displacement, automatic collision column and equivalent absolute/relative coordinates",
    "accidental/@relative-y": "AccidentalStyle: measured vertical displacement and equivalent absolute/relative coordinates, independent of sound",
    "notations/arpeggiate": "ArpeggioIdentity: written source groups across voices/staves/repeats, visible versus hidden, native ink and unchanged performance for styling",
    "notations/arpeggiate/@number": "ArpeggioIdentity: equal versus distinct numbers, 01/1 equivalence, multiple declarations and separate repeated group identities",
    "notations/arpeggiate/@direction": "ArpeggioIdentity: absent, explicit up/down, late member direction and native arrows",
    "notations/arpeggiate/@unbroken": "ArpeggioIdentity: same/staff-crossing sign with yes hint versus default, identical native ink; no claimed exhaustive values",
    "notations/arpeggiate/@color": "ArpeggioIdentity: measured RGB/ARGB, alpha and hidden controls; group color policy",
    "notations/arpeggiate/@relative-x": "ArpeggioIdentity: relative origin shift and measured native horizontal bounds",
    "notations/arpeggiate/@relative-y": "ArpeggioIdentity: independent written upper/lower endpoints, native ink height and position",
    "notations/arpeggiate/@id": "ArpeggioIdentity: retain independent source declarations and unique original id attributes; repeated occurrence identity",
    "dot/@placement": "DotSpacing: above/below on staff lines, space notes ignore placement",
    "dot/@default-x": "DotSpacing: absolute/relative position; note/rest, repeat, viewport",
    "dot/@default-y": "DotSpacing: absolute/relative position; note/rest, repeat, viewport",
    "dot/@relative-x": "DotSpacing: measured horizontal displacement",
    "dot/@relative-y": "DotSpacing: measured vertical displacement",
    "dot/@font-size": "DotSpacing: independent size/ink; physical scaling still pending",
    "dot/@color": "DotSpacing: independent color and alpha; hidden control",
    "stem/@default-x": "Stem: written endpoint, notehead anchor; common beam constraints",
    "stem/@default-y": "Stem: written endpoint, staff-top anchor; common beam constraints",
    "stem/@relative-x": "Stem: measured slant; common beam constraints",
    "stem/@relative-y": "Stem: direction-relative length and non-reversal",
    "stem/@color": "Stem: pitched single-stem color/alpha; hidden control",
    "beam/@color": "BeamStyle: each level and independent hook color/alpha, full occurrence group before clipping",
    "beam/@id": "BeamStyle: retained source ID; independent occurrence identity, identical ink with ID only",
    "beam/@number": "BeamStyle: seven continuous levels and two independent level-eight hooks",
}
# Link verified historical subsets at their exact element/attribute use, without
# assigning verification to all uses of the same type or to untested combinations.
HISTORICAL_NOTE_EVIDENCE = {}

def note_evidence(folder, paths, detail):
    assert (RESEARCH.parent / folder / "verification.md").is_file(), folder
    for path in paths.split():
        assert path not in HISTORICAL_NOTE_EVIDENCE, path
        HISTORICAL_NOTE_EVIDENCE[path] = (folder, detail)

note_evidence("p1-note-symbols", "notehead/@filled notehead/@parentheses accidental/@cautionary accidental/@editorial accidental/@parentheses accidental/@bracket", "explicit fill, cautionary/editorial identity and enclosure glyph/ink controls")
note_evidence("p1-extended-noteheads", "notehead notehead/@smufl", "25 standard values and 158 measured named independent glyphs; named clusters and primitives have separate evidence")
note_evidence("p1-note-symbols", "accidental", "40 specific standard accidental values and actual glyph/ink controls; other names separately tested")
note_evidence("p1-written-colors", "notehead/@color accidental/@color", "independent RGB/ARGB, alpha, enclosures, highlight and invalid-value controls")
note_evidence("p1-notehead-text", "accidental/@smufl notations/accidental-mark/@smufl notations/ornaments/accidental-mark/@smufl", "NamedOutside: 491 valid SMuFL names, ordinary and auxiliary ink, explicit override and invalid name diagnostics")
note_evidence("p1-notehead-text", "notehead-text notehead-text/display-text notehead-text/accidental-text", "ordered text/accidental runs, native glyph/paths and repeated occurrences; named glyph, size, alignment and cluster controls")
note_evidence("p1-rest-position", "rest/display-step rest/display-octave rest/@measure", "210 written position controls, rest without sounding pitch, centered full-measure rest and attached fermata")
note_evidence("p1-grace", "grace/@slash", "written slash, actual stem direction, independent and beamed grace notes; repeat and hidden controls")
note_evidence("p1-cue", "cue type/@size", "cue silence, occurrence retention, full/cue/grace-cue/large and contextual defaults; mixed chord dimensions")
note_evidence("p1-fermata", "notations/fermata notations/fermata/@type", "eight written shapes, upright/inverted, hidden and repeated note/rest attachments")
note_evidence("p1-point-ornaments", "notations/ornaments/trill-mark notations/ornaments/trill-mark/@placement", "native local ornament glyph and above/below, hidden and repeat controls")
note_evidence("p1-extended-ornaments", "notations/ornaments/shake notations/ornaments/haydn notations/ornaments/schleifer notations/ornaments/other-ornament notations/ornaments/other-ornament/@smufl", "extended written ornament mapping and 40 measured glyphs, repeat and hidden controls; unknown names diagnosed")
note_evidence("p1-compound-ornaments", "notations/ornaments/mordent notations/ornaments/inverted-mordent notations/ornaments/turn notations/ornaments/inverted-turn notations/ornaments/delayed-turn notations/ornaments/delayed-inverted-turn", "44 compound mordent/turn combinations with prefix/suffix, length, slash or delayed midpoint, native ink")
note_evidence("p1-note-lines", "notations/glissando notations/glissando/@type notations/glissando/@number notations/glissando/@line-type notations/glissando/@dash-length notations/glissando/@space-length notations/glissando/@color", "paired line identity, four native line styles and explicit dash/space, direction/cross-staff and color controls")
note_evidence("p1-note-lines", "notations/slide notations/slide/@type notations/slide/@number notations/slide/@line-type notations/slide/@dash-length notations/slide/@space-length", "paired native slides, four line styles, explicit dash/space, text and cross-staff/repeat controls")
note_evidence("p1-note-lines", "notations/ornaments/wavy-line notations/ornaments/wavy-line/@type notations/ornaments/wavy-line/@number notations/ornaments/wavy-line/@placement notations/ornaments/wavy-line/@smufl notations/ornaments/wavy-line/@default-y notations/ornaments/wavy-line/@relative-y notations/ornaments/wavy-line/@color", "paired start/continue/stop, 84 named glyphs and two placements, explicit vertical coordinates/color/caps, actual ink and repeat clipping")
note_evidence("p1-point-ornaments", "notations/ornaments/vertical-turn notations/ornaments/inverted-vertical-turn notations/ornaments/vertical-turn/@placement notations/ornaments/inverted-vertical-turn/@placement notations/ornaments/mordent/@placement notations/ornaments/inverted-mordent/@placement notations/ornaments/turn/@placement notations/ornaments/inverted-turn/@placement", "eight point shapes, above/below, hidden controls and source identity")
note_evidence("p1-compound-ornaments", "notations/ornaments/mordent/@long notations/ornaments/mordent/@approach notations/ornaments/mordent/@departure notations/ornaments/inverted-mordent/@long notations/ornaments/inverted-mordent/@approach notations/ornaments/inverted-mordent/@departure notations/ornaments/turn/@slash notations/ornaments/inverted-turn/@slash notations/ornaments/delayed-turn/@slash notations/ornaments/delayed-inverted-turn/@slash", "36 mordent modifier combinations and eight turn slash/delay combinations with actual native glyphs")
note_evidence("p1-double-tremolo", "notations/ornaments/tremolo notations/ornaments/tremolo/@type", "single/double measured and unmeasured rules, paired endpoints and repeats; 0–8 strokes, hidden, diagnostics")
note_evidence("p1-tuplet", "notations/tuplet notations/tuplet/@bracket notations/tuplet/@show-number notations/tuplet/@show-type notations/tuplet/@line-shape notations/tuplet/tuplet-actual/tuplet-number notations/tuplet/tuplet-normal/tuplet-number notations/tuplet/tuplet-actual/tuplet-type notations/tuplet/tuplet-normal/tuplet-type notations/tuplet/tuplet-actual/tuplet-dot notations/tuplet/tuplet-normal/tuplet-dot", "independent display ratio, actual/both/none, written duration and dots, bracket/curve controls; not playback ratio")
note_evidence("p1-nested-tuplet", "notations/tuplet/@number notations/tuplet/@type notations/tuplet/@placement", "paired nested groups, side-separated collision levels, repeated appearances and stable clipping")
note_evidence("p1-nonarpeggio", "notations/non-arpeggiate notations/non-arpeggiate/@number notations/non-arpeggiate/@type", "paired endpoints, reused number, cross-staff span, isolated repeat appearances and hidden controls")
note_evidence("p1-notehead-text", "notations/non-arpeggiate/@color notations/non-arpeggiate/@default-x notations/non-arpeggiate/@default-y notations/non-arpeggiate/@relative-x notations/non-arpeggiate/@relative-y notations/non-arpeggiate/@id", "NonArpeggiateStyle: independent endpoints, actual bracket ink, color priority and alpha, source id, hidden and repeat controls")
for curve in ("tied", "slur"):
    note_evidence("p1-notehead-text", " ".join([f"notations/{curve}"] + [f"notations/{curve}/@{a}" for a in ("type", "line-type", "dash-length", "space-length", "color", "orientation", "placement", "default-x", "default-y", "relative-x", "relative-y", "bezier-x", "bezier-y", "id")]), "CurveStyle: paired start/stop subset; raw source and hidden notation, four line types, RGB/ARGB, independent endpoint/control coordinates, both staves and repeats; default-x/id source/projection only; CurvePairing adds tested continue/let-ring, one-note ties and written identity; full curve clipping not verified")
note_evidence("p1-notehead-text", "notations/tied/@number notations/slur/@number notations/slur/@bezier-x2 notations/slur/@bezier-y2", "CurvePairing: source number equivalence/range and ambiguity, enharmonic/cross-staff, continue and independent incoming/outgoing controls, local ties, repeat identity and actual ink; complex system/visit clipping remains open")
note_evidence("p1-fingering", "notations/technical/fingering notations/technical/fingering/@substitution notations/technical/fingering/@alternate notations/technical/fingering/@placement", "source order, substitutions, alternatives, side grouping, hidden and repeat appearances")
note_evidence("p1-feathered-beam", "beam/@fan", "accel/rit/none, multi-level geometry, three-section transitions and hidden group lead")
note_evidence("p1-beam-occurrence", "beam", "cross-measure/cross-staff explicit group identity, hidden members, repeats and stable clipping")
note_evidence("p1-notehead-text", "stem", "Stem and DoubleStem: up/down/none/double, independent opposing shaft and rest stemlet, repeat and print controls")
for mark in ("accent", "detached-legato", "staccato", "staccatissimo", "strong-accent", "tenuto", "soft-accent", "spiccato", "stress", "unstress", "breath-mark", "caesura"):
    note_evidence("p1-articulations", f"notations/articulations/{mark} notations/articulations/{mark}/@placement", "written shape, note/rest attachment, above/below and hidden/repeat native ink controls")
for mark in ("notations/accidental-mark", "notations/ornaments/accidental-mark"):
    note_evidence("p1-ornament-accidentals", " ".join([mark] + [f"{mark}/@{a}" for a in ("placement", "size", "parentheses", "bracket")]), "40 standard shapes, correct standalone/ornament ownership, independent size and enclosures, repeat and hidden controls")

# These are the precise source families exercised by the native point-style
# matrices, not all elements accepting print-style.
for mark in ("notations/fermata", "notations/articulations/accent", "notations/articulations/breath-mark", "notations/articulations/caesura", "notations/ornaments/turn", "notations/ornaments/mordent", "notations/ornaments/delayed-turn", "notations/accidental-mark", "notations/ornaments/accidental-mark"):
    note_evidence("p1-notehead-text", " ".join(f"{mark}/@{a}" for a in ("default-x", "default-y", "relative-x", "relative-y", "font-size")), "PointPosition/PointSize: global tenths, measured position and independent size in staff/note/rest/viewport controls; limits and physical scaling open")
    if not mark.endswith("/delayed-turn"):
        note_evidence("p1-notehead-text", f"{mark}/@color", "PointColors: independent RGB/ARGB and actual alpha; hidden and composite ink controls")
note_evidence("p1-notehead-text", "type", "OmittedType: fourteen exact written duration types, contextual omissions, dots and repeated cue; unsupported ratios diagnosed")
for run in ("notehead-text/display-text", "notehead-text/accidental-text"):
    note_evidence("p1-notehead-text", " ".join(f"{run}/@{a}" for a in ("default-x", "default-y", "relative-x", "relative-y", "halign", "valign", "justify", "font-size")), "TextPosition/TextSize: measured text paths, global tenths and alignment anchors, relative font sizing across note sizes and repeats")
note_evidence("p1-notehead-text", "notehead-text/accidental-text/@smufl", "NamedAccidental: 491 valid SMuFL glyphs, measured outlines, direct-codepoint pixel equality; invalid names diagnosed")

note_paths = {row["path"].removeprefix("/score-partwise/part/measure/note/") for row in ordered if row["path"].startswith("/score-partwise/part/measure/note/")}
assert set(HISTORICAL_NOTE_EVIDENCE) <= note_paths, sorted(set(HISTORICAL_NOTE_EVIDENCE) - note_paths)
assert not (set(HISTORICAL_NOTE_EVIDENCE) & set(NOTE_SUBSET_EVIDENCE))

# Point-direction evidence is limited to exact partwise source uses.
DIRECTION_SUBSET_EVIDENCE = {}

def direction_evidence(paths, detail):
    for path in paths.split():
        assert path not in DIRECTION_SUBSET_EVIDENCE, path
        DIRECTION_SUBSET_EVIDENCE[path] = "DirectionPoint: " + detail

direction_evidence("@id @placement voice staff offset offset/@sound", "source declaration identity, parent placement, scope and visual/playback offset with explicit-x override; repeated occurrences")
direction_evidence("direction-type/dynamics direction-type/dynamics/@color", "standard/compound actual measured glyph ink, red controls, source order")
direction_evidence("direction-type/dynamics/@placement", "direction parent placement wins over conflicting child declaration")
for token in "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split():
    direction_evidence("direction-type/dynamics/" + token, "distinct actual native glyph ink")
direction_evidence("direction-type/words direction-type/words/@color direction-type/words/@font-size direction-type/words/@default-x direction-type/words/@default-y", "text ink, color, explicit size and fixed coordinates; measured bounds")
direction_evidence("direction-type/rehearsal direction-type/rehearsal/@color direction-type/segno direction-type/segno/@color direction-type/coda direction-type/coda/@color", "default symbol or enclosure, colored native ink across staff/viewport/theme")
direction_evidence("direction-type/metronome direction-type/metronome/beat-unit direction-type/metronome/beat-unit-dot direction-type/metronome/per-minute direction-type/metronome/@parentheses direction-type/metronome/@print-object direction-type/metronome/@color", "14 beat units, simple metric modulation, lexical tempo range, parentheses and hidden ink controls")
direction_evidence("direction-type/pedal direction-type/pedal/@type direction-type/pedal/@line direction-type/pedal/@sign direction-type/pedal/@color direction-type/pedal/@number", "point symbols and direction spans; start/sostenuto/change/stop, line/sign combinations, 2/02 source numbering, separate CC66 controller, repeat visits and colored actual native ink; other combinations pending")
direction_evidence("direction-type/octave-shift direction-type/octave-shift/@type direction-type/octave-shift/@size direction-type/octave-shift/@number direction-type/octave-shift/@color", "direction spans; up/down/continue/stop, 8/15/22, 2/02 source numbering, repeated visits and six distinct native octave glyph/line images")
direction_evidence("direction-type/dashes direction-type/dashes/@type direction-type/dashes/@number direction-type/dashes/@dash-length direction-type/dashes/@space-length direction-type/dashes/@color", "direction spans; start/continue/stop, normalized source number, written dash/gap and colored native line controls")
direction_evidence("direction-type/bracket direction-type/bracket/@type direction-type/bracket/@line-type direction-type/bracket/@line-end direction-type/bracket/@end-length direction-type/bracket/@dash-length direction-type/bracket/@space-length direction-type/bracket/@color", "direction spans; start/continue/stop, four line types, five endpoint caps and explicit end/dash/gap lengths; twenty distinct native images with start/continue colors")
direction_prefix = "/score-partwise/part/measure/direction/"
direction_paths = {row["path"][len(direction_prefix):] for row in ordered if row["path"].startswith(direction_prefix)}
assert set(DIRECTION_SUBSET_EVIDENCE) <= direction_paths, sorted(set(DIRECTION_SUBSET_EVIDENCE) - direction_paths)

# P1-T2 was already accepted. Link its actual source and geometry evidence,
# distinguishing the timewise source-only controls from native partwise ink.
WEDGE_SUBSET_EVIDENCE = {
    "": "four endpoint types, original score pairing, repeated visits, native geometry and Satie pixel controls",
    "/@type": "crescendo/diminuendo/continue/stop and invalid token diagnostics; paired geometry",
    "/@number": "explicit and default numbering, document order, cross-scope conflicts and repeat pairing",
    "/@spread": "zero and explicit openings, continued interpolation, malformed values and viewport clipping",
    "/@niente": "source start/end flags and actual endpoint decoration rather than viewport-boundary decoration",
    "/@line-type": "solid/dashed/dotted written styles, continuation changes and malformed defaults; actual style controls",
    "/@dash-length": "written dashed interval and invalid default controls; no inheritance into dotted lines",
    "/@space-length": "written dashed gap and invalid default controls; no inheritance into dotted lines",
    "/@default-x": "source value and explicit measure anchor, extreme/reversed coordinates",
    "/@default-y": "source value and staff-top anchor, explicit viewport extent and display bounds",
    "/@relative-x": "source value and relative geometric endpoint displacement",
    "/@relative-y": "source value and relative vertical geometry, cross-staff and continuation controls",
    "/@color": "source RGB/ARGB, measured color and transparent/invalid default controls",
    "/@id": "raw explicit XML id, source/occurrence identity; source and expansion only",
}
wedge_prefix = "/score-partwise/part/measure/direction/direction-type/wedge"
timewise_wedge_prefix = "/score-timewise/measure/part/direction/direction-type/wedge"
assert (RESEARCH.parent / "p1-wedge/verification.md").is_file()
for prefix in (wedge_prefix, timewise_wedge_prefix):
    assert all(any(row["path"] == prefix + suffix for row in ordered) for suffix in WEDGE_SUBSET_EVIDENCE)

# Barline facts and native ink have different evidence boundaries.
BARLINE_SUBSET_EVIDENCE = {
    "": "original declaration, actual occurrence identity, boundary layout and native ink",
    "/@location": "left/middle/right source tick and native control; default-right and backup cases",
    "/@id": "raw written ID and stable original/expanded source identity",
    "/bar-style": "eleven styles, three locations, three widths and two themes; 198 actual images",
    "/bar-style/@color": "independent red and ARGB controls; explicit none leaves no ink",
    "/repeat": "written repeat identity and actual visits, joined standard boundary ink",
    "/repeat/@direction": "forward/backward source directive and matching native boundary",
    "/@segno": "named playback target at actual left/right boundary, missing and ambiguous target controls; interior navigation remains diagnosed",
    "/@coda": "named playback target at actual left/right boundary, default second visit To Coda and Fine termination",
    "/repeat/@after-jump": "explicit yes/no controls repeated traversal after a Da Capo; original written repeat unchanged",
    "/repeat/@times": "raw source and repeat expansion; independent of written ink",
    "/repeat/@winged": "all five W3C values and omitted default; 72 native images, both directions, three widths and two themes; joined/split and hidden-line geometry; repeat traversal unchanged",
    "/segno": "barline-owned source identity, repeated visits, Segno Serpent 1 actual colored native ink; ordinary and Serpent 2 glyph paths independently measured",
    "/segno/@smufl": "Serpent 1 native barline ink, all three segno glyph paths measured",
    "/segno/@color": "red native Segno ink with omitted-mark control",
    "/segno/@default-x": "1.5 staff spaces from actual left boundary, both repeated visits",
    "/segno/@default-y": "3 staff spaces above staff top, actual viewport and measured baseline",
    "/coda": "barline-owned source identity at middle barline, repeated visits, Coda Square actual native ink; regular Coda glyph measured",
    "/coda/@smufl": "Coda Square native barline ink, both coda glyph paths measured",
    "/coda/@color": "blue native Coda ink with omitted-mark control",
    "/coda/@default-x": "minus one staff space from actual middle boundary",
    "/coda/@default-y": "3.5 staff spaces above staff top, actual viewport and measured baseline",
    "/wavy-line": "barline-owned continuation joined to the unique original note wavy-line span, repeated visits and actual segmented ink",
    "/wavy-line/@type": "continue only, orphan and invalid start rejected without fabricated endpoints",
    "/wavy-line/@number": "numeric number matching, distinct parts, ambiguous overlaps and duplicate visits diagnosed",
    "/wavy-line/@smufl": "TrillSlow to TrillFast native tile change, unknown glyph diagnosed",
    "/wavy-line/@color": "red incoming and blue outgoing native ink across widths/themes/repeats",
    "/wavy-line/@default-y": "exact 35-tenths vertical coordinate at the actual barline column",
    "/fermata": "two independent barline owners at right boundary, distinct shapes, both staves, repeated visits; sixteen shape/orientation measured paths",
    "/fermata/@type": "upright square and inverted angled native ink, all sixteen shape/orientation paths",
    "/fermata/@color": "independent red and blue native fermata ink with omitted-mark control",
    "/ending": "source pairing and visits, actual full-span clipping, independent end visibility",
    "/ending/@number": "source identity, normalized comma lists and unknown number, repeated visits and abandoned jump controls",
    "/ending/@type": "start/stop/discontinue source pairing, visible body and independent terminal jog controls",
    "/ending/@print-object": "independent start/end visibility, native stop/discontinue controls across three widths and two themes; playback facts unchanged",
    "/ending/@color": "actual red line/text/start jog, blue stop jog; no extra ink at clipped edges",
    "/ending/@default-x": "explicit staff-space offset anchored to original barline; geometry controls",
    "/ending/@default-y": "explicit staff-top coordinates in native span controls",
    "/ending/@relative-x": "independent endpoint displacement from actual barline anchor",
    "/ending/@relative-y": "independent endpoint vertical displacement",
    "/ending/@end-length": "distinct start/end jog lengths; closed versus open actual ink",
    "/ending/@text-x": "label baseline offset from original start, clipped rather than relocated",
    "/ending/@text-y": "label baseline offset and actual native colored ink",
    "/ending/@system": "none/only-top/also-top split-staff geometry controls; native system-combination pixels pending",
}
METER_SUBSET_EVIDENCE = {
    "": "structured ordinary/additive/composite meter and scoped header/inline ink",
    "/beats": "ordered additive groups and separate component numerators",
    "/beat-type": "separate denominator per component; written note denominator mapping",
    "/@symbol": "normal/common/cut/single-number/note/dotted-note, canonical glyph and native comparison controls",
    "/@number": "independent lower-staff symbol and shared later restoration",
    "/@separator": "five separator forms, explicit none equals default, distinct native header/inline ink",
    "/@print-object": "hidden meter updates rhythm without ink or phantom attribute spacing; explicit yes",
    "/senza-misura": "empty means no ink; explicit X and libero text are rendered; symbol ignored",
    "/interchangeable": "independent alternate meter from primary, repeat restoration, six native relations",
    "/interchangeable/time-relation": "parentheses/bracket/equals/slash/space/hyphen distinct native ink",
    "/interchangeable/beats": "alternate numerator does not add to primary beat count",
    "/interchangeable/beat-type": "alternate denominator preserved independently",
    "/interchangeable/@symbol": "independent dotted-note alternate against numeric primary and repeat restoration; measured geometry",
    "/interchangeable/@separator": "independent vertical alternate with horizontal primary; measured geometry",
    "/@color": "RGB/ARGB visible, translucent and transparent native header/inline ink; geometry unchanged",
    "/@font-size": "numeric and seven CSS sizes scale entire measured signature; invalid size fallback",
    "/@font-family": "original family retained; explicit family affects literal senza-misura text and relation delimiters; canonical SMuFL music glyphs retained",
    "/@font-weight": "literal text bold native ink, source retained for all meter symbols",
    "/@font-style": "literal text italic native ink, source retained for all meter symbols",
    "/@id": "original ID retained through staff scope and repeated visits; source XML untouched",
    "/@default-x": "attribute column or fixed-header meter slot origin; explicit equivalent tenths native controls",
    "/@default-y": "staff top origin, independent of font or inline scaling; exact geometry controls",
    "/@relative-x": "global tenths shift; both staves and both viewport edge directions retain visible ink",
    "/@relative-y": "global tenths shift; equivalent absolute plus relative native controls",
    "/@halign": "left center right actual measured bounds, header and inline native controls",
    "/@valign": "top middle bottom baseline; literal text baseline and numeric staff center convention",
}
KEY_SUBSET_EVIDENCE = {
    "": "traditional and ordered non-traditional shared and per-staff declarations, empty reset, repeat restoration and fixed-header/inline native ink",
    "/@number": "staff-specific precedence, both staves independently, later shared restoration, explicit zero",
    "/fifths": "traditional sharp/flat/zero values, raw facts and five scoped native variants",
    "/@print-object": "visible/hidden traditional and mixed keys with fixed-header and inline native ink, hidden key still affects accidentals",
    "/cancel": "explicit old key, selective natural suffix, all 15×15 old/new keys and three locations; omitted cancellation only for zero key, repeat restoration and native pixel controls",
    "/cancel/@location": "implicit/left equivalence, right and before-barline distinct native ink, mid-measure left fallback and zero/hidden layout",
    "/key-octave": "traditional key and cancellation numbered octave overrides, actual clef coordinates, repeat restoration and displaced glyph bounds",
    "/key-octave/@number": "traditional signature 7 indices across all 10 legal octaves and 15 clefs, original indices preserved in selective cancellation",
    "/key-octave/@cancel": "separate one-time cancellation octaves with inherited fallback and explicit override, never replayed during repeat restoration",
    "/key-step": "ordered mixed pitch classes, independent staff state, repeat restoration and explicit empty reset",
    "/key-alter": "independent signed decimal alteration, inferred accidental and ambiguous duplicate step handling",
    "/key-accidental": "all 41 MusicXML accidental values retained, shared standard glyph catalog and native mixed key",
    "/key-accidental/@smufl": "named override independently of chromatic alteration, unknown glyph omitted without renumbering, native alternate glyph contrast",
    "/@font-size": "traditional and mixed key group size in fixed header and inline, measured widths and vertical ink, current cancellation style",
    "/@color": "RGB and ARGB including transparent ink, traditional and mixed native header/inline contrast",
    "/@default-x": "fixed header key-slot and inline attribute-column origins, equivalent combined offsets and spacing",
    "/@relative-x": "group translation in global tenths, measured inline horizontal extents",
    "/@default-y": "top staff line origin for first visible baseline, relative pitch positions preserved, measured ink",
    "/@relative-y": "group translation independent of glyph size, current cancellation style and measured vertical bounds",
}
key_prefix = "/score-partwise/part/measure/attributes/key"
assert all(any(row["path"] == key_prefix + suffix for row in ordered) for suffix in KEY_SUBSET_EVIDENCE)
meter_prefix = "/score-partwise/part/measure/attributes/time"
assert all(any(row["path"] == meter_prefix + suffix for row in ordered) for suffix in METER_SUBSET_EVIDENCE)
barline_prefix = "/score-partwise/part/measure/barline"
assert all(any(row["path"] == barline_prefix + suffix for row in ordered) for suffix in BARLINE_SUBSET_EVIDENCE)

for row in ordered:
    row["scope"],row["task"],row["evidence_group"] = classify(row)
    row["verification"] = "family-routed; individual rule not asserted"
    prefix = "/score-partwise/part/measure/note/"
    if row["path"].startswith(prefix):
        evidence = NOTE_SUBSET_EVIDENCE.get(row["path"][len(prefix):])
        if evidence:
            row["verification"] = "verified subset; " + evidence + "; see ../p1-notehead-text/verification.md; other combinations pending"
        else:
            historical = HISTORICAL_NOTE_EVIDENCE.get(row["path"][len(prefix):])
            if historical:
                folder, detail = historical
                row["verification"] = f"verified subset; {detail}; see ../{folder}/verification.md; other combinations pending"
    elif row["path"] == wedge_prefix or row["path"].startswith(wedge_prefix + "/"):
        detail = WEDGE_SUBSET_EVIDENCE.get(row["path"][len(wedge_prefix):])
        if detail:
            row["verification"] = f"verified subset; Wedge: {detail}; see ../p1-wedge/verification.md; other combinations pending"
    elif row["path"] == timewise_wedge_prefix or row["path"].startswith(timewise_wedge_prefix + "/"):
        detail = WEDGE_SUBSET_EVIDENCE.get(row["path"][len(timewise_wedge_prefix):])
        if detail:
            row["verification"] = "verified subset; Wedge: timewise XML/MXL UTF-8/UTF-16 source declarations and repeat expansion (not independent timewise native ink); see ../p1-wedge/verification.md; other combinations pending"
    elif row["path"] == key_prefix or row["path"].startswith(key_prefix + "/"):
        detail = KEY_SUBSET_EVIDENCE.get(row["path"][len(key_prefix):])
        if detail:
            row["verification"] = f"verified subset; WrittenKey: {detail}; see coverage-baseline.md; other combinations pending"
    elif row["path"] == meter_prefix or row["path"].startswith(meter_prefix + "/"):
        detail = METER_SUBSET_EVIDENCE.get(row["path"][len(meter_prefix):])
        if detail:
            row["verification"] = f"verified subset; WrittenMeter: {detail}; see coverage-baseline.md; other combinations pending"
    elif row["path"] == barline_prefix or row["path"].startswith(barline_prefix + "/"):
        detail = BARLINE_SUBSET_EVIDENCE.get(row["path"][len(barline_prefix):])
        if detail:
            row["verification"] = f"verified subset; BarlineStyles: {detail}; see coverage-baseline.md; other combinations pending"
    elif row["path"].startswith(direction_prefix):
        evidence = DIRECTION_SUBSET_EVIDENCE.get(row["path"][len(direction_prefix):])
        if evidence:
            row["verification"] = "verified subset; " + evidence + "; see ../p1-notehead-text/verification.md; other combinations pending"
# Preserve exact historical per-path review notes that were present in the
# reviewed index but had not been written back to this census generator.
# Equal notes share document roots and exact suffix sets; no wildcard expands
# a verified subset to sibling rules. These are historical receipts, not new
# acceptance claims. See coverage-baseline.md#current-scope-review.
REVIEWED_DOCUMENT_ROOTS = {'PW': '/score-partwise/part/measure', 'TW': '/score-timewise/measure/part', 'P': '/score-partwise', 'T': '/score-timewise'}
REVIEWED_VERIFICATION_GROUPS = [
    ('family-routed; individual rule not asserted; LyricFamily batch 79: elision and positioned include underline; combined native ink, not isolated decoration assertion; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@underline', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned 0.1 with other text attributes; combined native ink, not isolated spacing assertion; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@letter-spacing', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned 15deg with other text attributes; combined native ink, not isolated rotation assertion; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@rotation', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned RTL Arabic and source dir retained; combined native ink only, independent bidi/rotation comparison pending; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@dir', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned includes line-through; combined native ink, not isolated decoration assertion; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@line-through', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned includes overline; combined native ink, not isolated decoration assertion; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/text/@overline', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: positioned: source identifier retained on the owning fact (source-only for id; not a visual attribute); LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/@id', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: source-only assertion: ordered humming fact preserved; vocal condition not synthesized into piano text or performance; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/humming', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: source-only assertion: ordered laughing fact preserved; no synthesized text or sound; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/laughing', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: source-only assertion: retained in original component order with laughing/end-paragraph; not a score-system break; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/end-line', '.'),
    ]),
    ('family-routed; individual rule not asserted; LyricFamily batch 79: source-only assertion: retained in original component order; no fabricated paragraph glyph; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('PW TW', 'note/lyric/end-paragraph', '.'),
    ]),
    ('family-routed; individual rule not asserted; MusicTypography limited: present in combined native fixture; independent per-role numeric/CSS ink ratio not isolated', [
        ('PW', 'direction/direction-type/metronome/@font-size', '.'),
        ('TW', '', 'direction/direction-type/metronome/@font-size note/notations/ornaments/accidental-mark/@font-size note/notations/ornaments/turn/@font-size'),
    ]),
    ('family-routed; individual rule not asserted; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('TW', 'attributes/time/@default-y', '.'),
    ]),
    ('verified subset; AccidentalStyle: font-size ratio combined with symbol size; numeric/CSS and invalid controls, measured native ink; see ../p1-notehead-text/verification.md; other combinations pending; MusicTypography: measured ordinary accidental width, explicit 2.0 independent ratio, invalid style equal to default; other combinations pending', [
        ('PW', 'note/accidental/@font-size', '.'),
    ]),
    ('verified subset; ArpeggioIdentity: written source groups across voices/staves/repeats, visible versus hidden, native ink and unchanged performance for styling; see ../p1-notehead-text/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/arpeggiate', '.'),
    ]),
    ('verified subset; AttributeFamily: G/F/C supplemental octave-3 numeral text style combined sans-serif/italic/bold changes measured path, canonical music glyph unchanged; source retention; other combinations pending; TypographyInheritance batch 78: supplemental octave text in fixed and inline contexts, not the clef glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/clef/@font-family', '.'),
    ]),
    ('verified subset; AttributeFamily: absolute x plus relative offset, exact staff-space placement; G/F/C primary/additional geometry; other combinations pending', [
        ('PW', 'attributes/clef/@default-x', '.'),
    ]),
    ('verified subset; AttributeFamily: absolute y from staff top plus relative offset; musical pitch anchor unchanged; G/F/C primary/additional geometry; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/clef/@default-y', '.'),
    ]),
    ('verified subset; AttributeFamily: bold retained at repeated scoped visits; source-only for replacement music font; other combinations pending', [
        ('PW', 'attributes/key/@font-weight', '.'),
    ]),
    ('verified subset; AttributeFamily: combined supplemental numeral font style test, not individual style isolation; source retained; other combinations pending; TypographyInheritance batch 78: supplemental octave text in fixed and inline contexts, not the clef glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/clef/@font-style', '.'),
    ]),
    ('verified subset; AttributeFamily: combined supplemental numeral font weight test, not individual weight isolation; source retained; other combinations pending; TypographyInheritance batch 78: supplemental octave text in fixed and inline contexts, not the clef glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/clef/@font-weight', '.'),
    ]),
    ('verified subset; AttributeFamily: exact 37.5 and -5 tenths; G/F/C measured geometry independent of font size; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/clef/@relative-x', '.'),
    ]),
    ('verified subset; AttributeFamily: italic retained at repeated scoped visits; source-only for replacement music font; other combinations pending', [
        ('PW', 'attributes/key/@font-style', '.'),
    ]),
    ('verified subset; AttributeFamily: minor retained on selected staff while other staff retains initial key; other combinations pending', [
        ('PW', 'attributes/key/mode', '.'),
    ]),
    ('verified subset; AttributeFamily: omitted/no/yes at a measure boundary, mid-measure unaffected, exact measured side and pitch/sound unchanged; other combinations pending', [
        ('PW', 'attributes/clef/@after-barline', '.'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes', 'clef clef/@after-barline key key/@color key/@default-x key/@font-family key/@font-style key/@font-weight key/@id key/@number key/@print-object key/@relative-y key/cancel key/cancel/@location key/fifths key/key-octave key/key-octave/@number key/mode time time/@color time/@id time/@number time/@print-object time/@relative-y time/@separator time/@symbol time/beat-type time/beats time/interchangeable time/interchangeable/@separator time/interchangeable/@symbol time/interchangeable/beat-type time/interchangeable/beats time/interchangeable/time-relation'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending; MusicTypography: G/F header glyph measured size under numeric/CSS score-wide and explicit overrides; inline attribute changes in combined fixture; complete combinations pending', [
        ('TW', 'attributes/clef/@font-size', '.'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending; MusicTypography: meter measured bounds under score-wide and explicit overrides; complete meter variants pending', [
        ('TW', 'attributes/time/@font-size', '.'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending; MusicTypography: traditional key measured glyph size under score-wide and explicit overrides; complete key variants pending', [
        ('TW', 'attributes/key/@font-size', '.'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('TW', 'attributes', 'clef/@default-y clef/@relative-x key/@default-y key/@relative-x time/@relative-x'),
    ]),
    ('verified subset; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending; TypographyInheritance batch 78: supplemental octave text in fixed and inline contexts, not the clef glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('TW', 'attributes/clef', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; AttributeFamily: serif retained at repeated scoped visits; source-only for replacement music font; other combinations pending', [
        ('PW', 'attributes/key/@font-family', '.'),
    ]),
    ('verified subset; AttributeFamily: shared measured primary/additional clef layout and fixed header; G/F/C, both staves, repeat visits; selected native controls; other combinations pending', [
        ('PW', 'attributes/clef', '.'),
    ]),
    ('verified subset; AttributeFamily: written key id retained through repeated scoped visits; other combinations pending', [
        ('PW', 'attributes/key/@id', '.'),
    ]),
    ('verified subset; BarlineStyles: written repeat identity and actual visits, joined standard boundary ink; see coverage-baseline.md; other combinations pending; MusicTypography: repeat dot size follows music font scale in combined repeated fixture', [
        ('PW', 'barline/repeat', '.'),
    ]),
    ('verified subset; ClefAdditional: G/F/C and scoped native ink; four symbol sizes for visible additional clefs; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@size', '.'),
    ]),
    ('verified subset; ClefAdditional: G/F/C and scoped native ink; persistent primary vs local ordered additional declarations and repeat visits; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@additional', '.'),
    ]),
    ('verified subset; ClefAdditional: additional clef line ignored as specified; G/F/C measured default anchors with line values 1-5 and native line 1 vs 5 pixel equality; see coverage-baseline.md; primary nonstandard lines pending; AttributeFamily: primary F3/C4 pitch-step assertions, C1 retained through repeated visits; additional line ignored in earlier evidence; other combinations pending', [
        ('PW', 'attributes/clef/line', '.'),
    ]),
    ('verified subset; ClefAdditional: source and repeat expansion only, not native timewise ink; persistent primary vs local ordered additional declarations and repeat visits; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@additional', '.'),
    ]),
    ('verified subset; ClefAdditional: source and repeat expansion only, not native timewise ink; source declaration retention and repeat visits for additional clefs; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@size', '.'),
    ]),
    ('verified subset; ClefOctave: G/F/C shifts -2...2 in native repeated measures and fixed header, 57 measured clef parameter cases -9...9, 15 measured column cases; written pitch and explicit key octave change by seven steps/octave, conventional keys and sounding notes unchanged; shifts outside domain pending; see coverage-baseline.md; AttributeFamily: G/F/C supplemental octave+3 styled paths; repeated C1 +3 retained and native combined controls; other combinations pending', [
        ('PW', 'attributes/clef/clef-octave-change', '.'),
    ]),
    ('verified subset; ClefStyle: RGB, ARGB and fully transparent primary/additional clefs, fixed header and inline native ink, repeat source retention from ClefVisibility; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@color', '.'),
    ]),
    ('verified subset; ClefStyle: numeric and named sizes, G/F/C measured bounds and native F/G primary/additional fixed header and inline ink; see coverage-baseline.md; other combinations pending; MusicTypography: G/F header glyph measured size under numeric/CSS score-wide and explicit overrides; inline attribute changes in combined fixture; complete combinations pending', [
        ('PW', 'attributes/clef/@font-size', '.'),
    ]),
    ('verified subset; ClefVisibility: G/F/none: effective written pitch and hidden versus visible ink at repeated visits; other signs pending; see coverage-baseline.md; other combinations pending; AttributeFamily: G/F/C primary and additional placement; native C1 octave+3 combined controls; other combinations pending', [
        ('PW', 'attributes/clef/sign', '.'),
    ]),
    ('verified subset; ClefVisibility: default first staff and explicit staff 1/2; hidden clef with key and meter native layout; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@number', '.'),
    ]),
    ('verified subset; ClefVisibility: hidden clef source offset preserved; no visible style verification; see coverage-baseline.md; other combinations pending; AttributeFamily: exact 35 and 5 tenths; measured bounds separate from pitch anchor; combined visible ink; other combinations pending', [
        ('PW', 'attributes/clef/@relative-y', '.'),
    ]),
    ('verified subset; ClefVisibility: omitted/no; fixed header and inline suppress ink, maintain pitch and spacing; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@print-object', '.'),
    ]),
    ('verified subset; ClefVisibility: source ID preserved through parsing and repeat restoration; source-only; see coverage-baseline.md; other combinations pending', [
        ('PW', 'attributes/clef/@id', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; G/F declarations and repeated state restoration; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/sign', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; G2/F4 declarations and restoration; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/line', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; explicit +3 and repeated state restoration; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/clef-octave-change', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; hidden source RGB preserved; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@color', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; hidden source offset preserved; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@relative-y', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; omitted first staff and explicit second staff; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@number', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; omitted/no and repeated state restoration; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@print-object', '.'),
    ]),
    ('verified subset; ClefVisibility: source and repeat expansion only, not native timewise ink; source IDs across repeated visits; see coverage-baseline.md; other combinations pending; AttributeFamily: selected combined fixture; source and performed projection parity with partwise, both staves, two repeated visits and both themes; whole-group native header/inline ink parity, not independent per-attribute appearance; other combinations pending', [
        ('TW', 'attributes/clef/@id', '.'),
    ]),
    ('verified subset; CurveStyle: paired start/stop subset; raw source and hidden notation, four line types, RGB/ARGB, independent endpoint/control coordinates, both staves and repeats; default-x/id source/projection only; CurvePairing adds tested continue/let-ring, one-note ties and written identity; full curve clipping not verified; see ../p1-notehead-text/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations', 'slur tied'),
    ]),
    ('verified subset; DirectionPoint: text ink, color, explicit size and fixed coordinates; measured bounds; see ../p1-notehead-text/verification.md; other combinations pending; TypographyInheritance batch 78: boxed words, numeric point sizes and physical staff scale; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'direction/direction-type/words/@font-size', '.'),
    ]),
    ('verified subset; DotSpacing: independent size/ink; physical scaling still pending; see ../p1-notehead-text/verification.md; other combinations pending; MusicTypography: measured dot width and independent explicit 0.5 ratio vs note body; physical conversion', [
        ('PW', 'note/dot/@font-size', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; cue source value asserted; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; other size values/owner-specific combinations pending', [
        ('PW TW', '', 'attributes/level/@size barline/level/@size direction/level/@size note/level/@size note/lyric/level/@size'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; cue source value asserted; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; other size values/owner-specific combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW TW', 'note/notations/level/@size', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; cue source value asserted; metadata-only evidence', [
        ('PW TW', '', 'backup/level/@size figured-bass/figure/level/@size figured-bass/level/@size forward/level/@size harmony/level/@size'),
        ('P T', 'part-list/part-group/level/@size', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; exact #224466 source value asserted for fixture owners; not rendered footnote ink', [
        ('PW TW', '', 'attributes/footnote/@color backup/footnote/@color barline/footnote/@color direction/footnote/@color figured-bass/figure/footnote/@color figured-bass/footnote/@color forward/footnote/@color harmony/footnote/@color note/footnote/@color note/lyric/footnote/@color note/notations/footnote/@color'),
        ('P T', 'part-list/part-group/footnote/@color', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; exact en source value asserted for fixture owners; not rendered footnote ink', [
        ('PW TW', '', 'attributes/footnote/@xml:lang backup/footnote/@xml:lang barline/footnote/@xml:lang direction/footnote/@xml:lang figured-bass/figure/footnote/@xml:lang figured-bass/footnote/@xml:lang forward/footnote/@xml:lang harmony/footnote/@xml:lang note/footnote/@xml:lang note/lyric/footnote/@xml:lang note/notations/footnote/@xml:lang'),
        ('P T', 'part-list/part-group/footnote/@xml:lang', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; metadata source retention only; remaining owner-specific display and combinations pending', [
        ('PW TW', '', 'backup/level figured-bass/figure/level figured-bass/level forward/level harmony/level'),
        ('P T', 'part-list/part-group/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference fermata/articulation/ornament/fingering excluded from performance, measured marks retained; curve, tuplet, tremolo and arpeggiate reference pairing isolation', [
        ('PW TW', 'note/notations/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference fermata/articulation/ornament/fingering excluded from performance, measured marks retained; curve, tuplet, tremolo and arpeggiate reference pairing isolation; remaining owner-specific display and combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW TW', 'note/notations/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference key/meter/clef/transpose excluded from effective timelines; written attributes preserved, separate measured key column', [
        ('PW TW', 'attributes/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference key/meter/clef/transpose excluded from effective timelines; written attributes preserved, separate measured key column; remaining owner-specific display and combinations pending', [
        ('PW TW', 'attributes/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference repeats/ending do not alter visits; separate barline enclosure and scaled dots, ending ink', [
        ('PW TW', 'barline/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference repeats/ending do not alter visits; separate barline enclosure and scaled dots, ending ink; remaining owner-specific display and combinations pending', [
        ('PW TW', 'barline/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference tempo/dynamics/pedal/octave/wedge/sound omitted from effective events; direction marks and span enclosures preserved', [
        ('PW TW', 'direction/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference tempo/dynamics/pedal/octave/wedge/sound omitted from effective events; direction marks and span enclosures preserved; remaining owner-specific display and combinations pending', [
        ('PW TW', 'direction/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference written note remains visible without sounding event; note/rest enclosures and cue geometry', [
        ('PW TW', 'note/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; reference written note remains visible without sounding event; note/rest enclosures and cue geometry; remaining owner-specific display and combinations pending', [
        ('PW TW', 'note/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; source footnote record and color/language verified; publisher footnote layout pending', [
        ('PW TW', '', 'attributes/footnote backup/footnote barline/footnote direction/footnote figured-bass/figure/footnote figured-bass/footnote forward/footnote harmony/footnote note/footnote note/lyric/footnote note/notations/footnote'),
        ('P T', 'part-list/part-group/footnote', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; source reference boolean only; owner-specific display pending', [
        ('PW TW', '', 'backup/level/@reference figured-bass/figure/level/@reference figured-bass/level/@reference forward/level/@reference harmony/level/@reference'),
        ('P T', 'part-list/part-group/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; written lyric metadata and measured enclosing label preserved; no additional sounding event', [
        ('PW TW', 'note/lyric/level/@reference', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: 12 parameter cases in editorialReferenceDoesNotBecomeActiveMusic; source owner records, no/yes/omitted reference, stable child paths, part filtering; written lyric metadata and measured enclosing label preserved; no additional sounding event; remaining owner-specific display and combinations pending', [
        ('PW TW', 'note/lyric/level', '.'),
    ]),
    ('verified subset; EditorialFamily batch 81: editorialLevelRangesAreScopedAndPreserveTheirEndpoints; overlapping A/B start-stop, cross-measure scope and independent P2; inherited source flags and sounding state asserted, other owner ranges pending', [
        ('PW TW', 'note/level/@type', '.'),
    ]),
    ('verified subset; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('TW', 'note/notations', 'arpeggiate glissando non-arpeggiate ornaments/tremolo slide slur tied tuplet'),
    ]),
    ('verified subset; EngravingDefaults batch 77: Menlo in combined style; rolling and paper ink; other families and separate style combinations unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; TypographyInheritance batch 78: score-wide word font (family/style/weight, explicit-size override and physical staff-space scale); combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'defaults/word-font/@font-family', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: Menlo italic bold and numeric size 18 affect actual written text ink in rolling/paper; explicit local override; remaining text roles and font combinations unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; TypographyInheritance batch 78: score-wide word font (family/style/weight, explicit-size override and physical staff-space scale); 19 roles (including music-only controls) and mixed run/physical cases; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'defaults/word-font', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: beam distance 12 tenths combined with beam thickness, measured beam geometry and native rolling/paper ink; hyphen unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; LyricFamily batch 79: hyphen 10 tenths included; prepared interval and native connector ink asserted, but exact default-vs-explicit interval comparison pending; previous beam evidence retained; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('P T', 'defaults/appearance/distance', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: beam only; hyphen unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; LyricFamily batch 79: hyphen 10 tenths included; prepared interval and native connector ink asserted, but exact default-vs-explicit interval comparison pending; previous beam evidence retained; LyricFamily-extended-Core-green-summary.json; not independent visible-rule closure', [
        ('P T', 'defaults/appearance/distance/@type', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: bold in combined style; rolling and paper ink; independent weights and combinations unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; TypographyInheritance batch 78: score-wide word font (family/style/weight, explicit-size override and physical staff-space scale); combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'defaults/word-font/@font-weight', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: compatible quarter-rest, f-clef, c-clef, g-clef-ottava-bassa and octave-shift start/continue families; all declared named alternatives measured separately in PianoNotation; percussion unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending', [
        ('P T', 'defaults/appearance/glyph/@type', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: cue/grace/grace-cue/large four values, effective glyph scale and original note events unchanged; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending', [
        ('P T', 'defaults/appearance/note-size', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: four legal default note-size types and contextual grace distinction, actual native rolling and paper ink; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending', [
        ('P T', 'defaults/appearance/note-size/@type', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: italic combined with Menlo and bold; local normal override; separate native style combinations unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; TypographyInheritance batch 78: score-wide word font (family/style/weight, explicit-size override and physical staff-space scale); combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'defaults/word-font/@font-style', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: native rolling and paper ink differences plus shared metric assertions: staff, stem, beam, leger, light/heavy barline, bracket, dashes, enclosure, ending, octave shift, pedal, slur middle/tip, tie middle/tip, tuplet bracket, wedge; extend separately verified below; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; LyricFamily batch 79: extend line-width 1.5 tenths -> exact 0.15 staff-space measured connector; previous line-width coverage retained; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/appearance/line-width', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: native score-wide layout and ink in both document forms; tested 18 line widths, four note sizes, beam distance and compatible role glyphs; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending', [
        ('P T', 'defaults/appearance', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: numeric 18 and local 9 precedence; rolling and paper ink; remaining tokens and physical size conversion unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; TypographyInheritance batch 78: explicit local override, numeric point-to-staff-space scaling and all relative size tokens; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'defaults/word-font/@font-size', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: quarter rest, F/C/G octave clef compatible variants, octave start/continue 8/15/22 both directions, repeated occurrence and explicit symbol identity; native ink, gap and fallback; percussion unverified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending', [
        ('P T', 'defaults/appearance/glyph', '.'),
    ]),
    ('verified subset; EngravingDefaults batch 77: same 18 named line-width values, explicit 8 tenths; extend and combinations not verified; EngravingDefaults-GlyphFamily-green-summary.json, EngravingDefaults-GlyphFamily-xsd.json, EngravingDefaults-red-xsd.json; other combinations pending; LyricFamily batch 79: extend line-width 1.5 tenths -> exact 0.15 staff-space measured connector; previous line-width coverage retained; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/appearance/line-width/@type', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: 12/16pt inherited versus explicit, physical score scale; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-font/@font-size', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: 32 original fixture-form pairs compare visible/absent native rolling and paper ink and unchanged performance; prepared owner/ordinal/verse and geometry asserted; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: E550–E555 exact native outline bounds and explicit text precedence; Verovio does not render lyricsTextRepeat; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/elision/@smufl', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: Menlo default and serif verse-specific selector, explicit comparison; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-font/@font-family', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: aliases: unique number/name mapping shares verse and baseline; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@name', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: begin/middle/end/single connector geometry and optional internal elision syllabic boundaries; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/syllabic', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: en/it explicit and inherited typography equivalence, Arabic source retained in positioned combined test; complex shaping combinations pending; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@xml:lang', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: en/it inheritance equals explicit and verse scoping; language-specific shaping combinations pending; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-language', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: en/it inherited matches explicit, further language-specific differences pending; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-language/@xml:lang', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: literal text including space, empty canonical default and all six named glyphs; external syllabic boundary isolated; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/elision', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: local bold included in typography equivalence and combined positioned control; isolated weight effects not independently asserted; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@font-weight', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: lyric typography explicit/inherited equals; independent of word-font; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-font', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: melisma and positioned: connector ARGB and native blue ink; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@color', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: mixed elision run colors and native ink; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@color', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: name selector used for chorus, explicit comparison; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-language/@name', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: number selector used for first verse and chorus, explicit comparison; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-language/@number', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: number/name combined selector, aliases and inherited/explicit comparison; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-font', '@name @number'),
    ]),
    ('verified subset; LyricFamily batch 79: ordered actual measured text runs, literal spacing, independent native presentation; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned and visibility: exact global tenths from staff top; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@default-y', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: exact combined x; visibility above/right control; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@relative-x', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: exact combined y; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@relative-y', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: exact notehead-left origin plus default and relative x; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@default-x', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: exact start/stop x from notehead left; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@default-x', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: exact start/stop y from staff top; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@default-y', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: explicit relative x applied to endpoint; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@relative-x', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: positioned: explicit relative y applied to endpoint; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@relative-y', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: red/blue native ink plus inherited and explicit mixed run ARGB; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@color', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: repeated: actual expanded repeat pass, unique occurrence, written paper all verses; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@time-only', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: right alignment in visibility and left in positioned; centered syllables measured; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@justify', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: same explicit/inherited serif italic and local normal comparison; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@font-style', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: same typography comparisons at 12/16pt with score scaling; positioned 9pt combined control; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@font-size', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: typed and untyped distinct source and prepared geometry, no invented endpoints; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend/@type', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: typed start/continue/stop, legacy untyped continuation, rest boundary, orphan rejection and clipped cross-system phase; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/extend', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: typography inherited equals explicit and differs from unstyled; unrelated word font does not alter lyric ink; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/text/@font-family', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: verse-specific italic, local normal override; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('P T', 'defaults/lyric-font/@font-style', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: verses/aliases/scoped: separate lanes and source number/name identity; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@number', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: visibility and noteVisibility: explicit yes/no precedence over note-level visibility; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@print-object', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: visibility and noteVisibility: lyric-level override and note print-object fallback; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/@print-lyric', '.'),
    ]),
    ('verified subset; LyricFamily batch 79: visibility and scoped above vs below, separate baseline and native ink; LyricFamily-extended-Core-green-summary.json, LyricFamily-final-xsd.json; limited actual cases; remaining combinations pending', [
        ('PW TW', 'note/lyric/@placement', '.'),
    ]),
    ('verified subset; MeasureStyle: 1-4 measured paths with repeated visits; other combinations pending', [
        ('TW', 'attributes/measure-style/measure-repeat/@slashes', '.'),
    ]),
    ('verified subset; MeasureStyle: 14 legal note types with measured path and exact span; other combinations pending', [
        ('PW', 'attributes/measure-style', 'beat-repeat/slash-type slash/slash-type'),
    ]),
    ('verified subset; MeasureStyle: 2/5 measures, staff-owned boundaries, paper pagination, contradictory pitched content remains visible; other combinations pending', [
        ('PW', 'attributes/measure-style/multiple-rest', '.'),
    ]),
    ('verified subset; MeasureStyle: both explicitly scoped staves, omitted all-staff scope and empty lower staff; independent retained events; other combinations pending', [
        ('PW', 'attributes/measure-style/@number', '.'),
    ]),
    ('verified subset; MeasureStyle: default and 1-4 explicit counts, actual path extent; other combinations pending', [
        ('PW', 'attributes/measure-style/measure-repeat/@slashes', '.'),
    ]),
    ('verified subset; MeasureStyle: default and explicit 2/3 slashes; path and native controls; other combinations pending', [
        ('PW', 'attributes/measure-style/beat-repeat/@slashes', '.'),
    ]),
    ('verified subset; MeasureStyle: eighth in source and quarter in mapped span; other types pending; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/slash-type', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit 9/18 path dimension ratio for all 14 slash types; other sizes pending; other combinations pending; MusicTypography: beat-repeat slashes/dots width with inherited 1.2 scale and explicit medium override; other measure styles pending', [
        ('PW', 'attributes/measure-style/@font-size', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit abbreviation/rest identity retained at source and span; other combinations pending', [
        ('PW', 'attributes/measure-style/@id', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit red on source rest retained; timewise native color comparison pending; other combinations pending', [
        ('TW', 'attributes/measure-style/@color', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit staff scope retained through repeated visits; grouped repeat hides only target staff; other combinations pending', [
        ('TW', 'attributes/measure-style/@number', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit two slashes in source; default count in mapped span; other timewise geometry pending; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/@slashes', '.'),
    ]),
    ('verified subset; MeasureStyle: explicit/implicit beat grouping, repeated visit span, native control and excluded voice; other combinations pending', [
        ('PW', 'attributes/measure-style/beat-repeat', '.'),
    ]),
    ('verified subset; MeasureStyle: four abbreviation types; native visibility and unchanged performance events; repeated visits and grouped geometry; other combinations pending', [
        ('PW', 'attributes/measure-style', '.'),
    ]),
    ('verified subset; MeasureStyle: mapped mid-measure start/stop with use-stems; timewise native cases pending; other combinations pending', [
        ('TW', 'attributes/measure-style/slash', '.'),
    ]),
    ('verified subset; MeasureStyle: mapped start/stop interval; other combinations pending', [
        ('TW', 'attributes/measure-style/slash/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: named melody remains visible; explicit source token; other combinations pending', [
        ('PW', 'attributes/measure-style/slash/except-voice', '.'),
    ]),
    ('verified subset; MeasureStyle: numeric and original named voice retained; named melody remains visible; other combinations pending', [
        ('PW', 'attributes/measure-style/beat-repeat/except-voice', '.'),
    ]),
    ('verified subset; MeasureStyle: one- and two-measure groups, separate repeated occurrences and highlighter aliases; other combinations pending', [
        ('PW', 'attributes/measure-style/measure-repeat', '.'),
    ]),
    ('verified subset; MeasureStyle: one- and two-measure visited groups with measured paths and event aliases; other combinations pending', [
        ('TW', 'attributes/measure-style/measure-repeat', '.'),
    ]),
    ('verified subset; MeasureStyle: red native ink in both staves and themes; ARGB value retained; other alpha/contrast combinations pending; other combinations pending', [
        ('PW', 'attributes/measure-style/@color', '.'),
    ]),
    ('verified subset; MeasureStyle: single dotted explicit quarter resolves to dotted-quarter beat; other combinations pending', [
        ('PW', 'attributes/measure-style', 'beat-repeat/slash-dot slash/slash-dot'),
    ]),
    ('verified subset; MeasureStyle: source child retained; timewise dotted duration geometry pending; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/slash-dot', '.'),
    ]),
    ('verified subset; MeasureStyle: source children and mapped mid-measure span; timewise native comparison pending; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat', '.'),
    ]),
    ('verified subset; MeasureStyle: source declarations and actual visited spans; grouped two-measure repeat measured path; remaining native cases pending; other combinations pending', [
        ('TW', 'attributes/measure-style', '.'),
    ]),
    ('verified subset; MeasureStyle: source numeric voice and mapped excluded voice 2; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/except-voice', '.'),
    ]),
    ('verified subset; MeasureStyle: source rest font-size 14 retained; timewise size geometry pending; other combinations pending; MusicTypography: beat-repeat slashes/dots width with inherited 1.2 scale and explicit medium override; other measure styles pending', [
        ('TW', 'attributes/measure-style/@font-size', '.'),
    ]),
    ('verified subset; MeasureStyle: source rest id retained; other combinations pending', [
        ('TW', 'attributes/measure-style/@id', '.'),
    ]),
    ('verified subset; MeasureStyle: source start/stop and mapped mid-measure span; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: start/stop and mid-measure interval; other combinations pending', [
        ('PW', 'attributes/measure-style/beat-repeat/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: start/stop and repeated visits; other combinations pending', [
        ('PW', 'attributes/measure-style/measure-repeat/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: start/stop group intervals and repeated visits; other combinations pending', [
        ('TW', 'attributes/measure-style/measure-repeat/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: start/stop mid-measure span; other combinations pending', [
        ('PW', 'attributes/measure-style/slash/@type', '.'),
    ]),
    ('verified subset; MeasureStyle: stemmed and stemless native rendering, original event IDs, additive beat intervals; other combinations pending', [
        ('PW', 'attributes/measure-style/slash', '.'),
    ]),
    ('verified subset; MeasureStyle: stemmed chord/beam and stemless beat replacement, rests and highlight aliases; other combinations pending', [
        ('PW', 'attributes/measure-style/slash/@use-stems', '.'),
    ]),
    ('verified subset; MeasureStyle: true in mapped span; timewise no/native combinations pending; other combinations pending', [
        ('TW', 'attributes/measure-style/beat-repeat/@use-dots', '.'),
    ]),
    ('verified subset; MeasureStyle: true in mapped span; timewise stemless native comparison pending; other combinations pending', [
        ('TW', 'attributes/measure-style/slash/@use-stems', '.'),
    ]),
    ('verified subset; MeasureStyle: two-measure source count and mapped spans; timewise paper/native geometry pending; other combinations pending', [
        ('TW', 'attributes/measure-style/multiple-rest', '.'),
    ]),
    ('verified subset; MeasureStyle: yes in source and span; timewise no/native cases pending; other combinations pending', [
        ('TW', 'attributes/measure-style/multiple-rest/@use-symbols', '.'),
    ]),
    ('verified subset; MeasureStyle: yes/no H-bar versus grouped rests, measured geometry and paper output; other combinations pending', [
        ('PW', 'attributes/measure-style/multiple-rest/@use-symbols', '.'),
    ]),
    ('verified subset; MeasureStyle: yes/no distinct path with same event IDs; other combinations pending', [
        ('PW', 'attributes/measure-style/slash/@use-dots', '.'),
    ]),
    ('verified subset; MeasureStyle: yes/no exact path change with same event IDs; other combinations pending', [
        ('PW', 'attributes/measure-style/beat-repeat/@use-dots', '.'),
    ]),
    ('verified subset; MusicTypography: 54pt on 12.7mm/40 tenths and doubled staff size, CSS large, independent local sizes; 11 measured roles and native ink; extreme values pending', [
        ('P T', 'defaults/music-font/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: accent point ink measured ratios, score-wide and explicit sizing', [
        ('TW', 'note/notations/articulations/accent/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: cue/grace/large semantic size composed with score-wide music font scale; previous evidence retained', [
        ('TW', 'note/type/@size', '.'),
    ]),
    ('verified subset; MusicTypography: explicit head 1.5 relative size vs body 1.0 and inherited components; native ink comparison', [
        ('PW TW', 'note/notehead/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: ff point ink measured ratios, score-wide and explicit sizing; other dynamics combinations pending', [
        ('PW TW', 'direction/direction-type/dynamics/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: measured dot width and independent explicit 0.5 ratio vs note body; physical conversion', [
        ('TW', 'note/dot/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: measured ordinary accidental width, explicit 2.0 independent ratio, invalid style equal to default; other combinations pending', [
        ('TW', 'note/accidental/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: measured wave glyph size follows music font scale in combined fixture; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('TW', 'note/notations/ornaments/wavy-line', '.'),
    ]),
    ('verified subset; MusicTypography: note body/stem independent from explicit head and components, rest glyph width, physical conversion and override; other combinations pending', [
        ('PW TW', 'note/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: numeric and CSS size, explicit local override, canonical Bravura/fallback; rolling and paper ink plus unchanged performed facts; alternative font faces and weights pending', [
        ('P T', 'defaults/music-font', '.'),
    ]),
    ('verified subset; MusicTypography: ordered family list resolves supported Bravura; unsupported/generic faces explicitly fall back to canonical face with equal measured and native ink; other verified faces pending', [
        ('P T', 'defaults/music-font/@font-family', '.'),
    ]),
    ('verified subset; MusicTypography: repeat dot size follows music font scale in combined repeated fixture', [
        ('TW', 'barline/repeat', '.'),
    ]),
    ('verified subset; MusicTypography: segno point ink measured ratios, score-wide and explicit sizing', [
        ('PW TW', 'direction/direction-type/segno/@font-size', '.'),
    ]),
    ('verified subset; MusicTypography: square fermata point ink measured ratios, score-wide and explicit sizing', [
        ('TW', 'note/notations/fermata/@font-size', '.'),
    ]),
    ('verified subset; PartLabels batch 76: combined bold/red styled-name fixture; independent weight not measured; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name/@font-weight', '.'),
    ]),
    ('verified subset; PartLabels batch 76: combined red text and flat-accidental ink; independent accidental color not isolated; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/accidental-text/@color', '.'),
    ]),
    ('verified subset; PartLabels batch 76: default+relative vertical pixel displacement with unchanged staff lines; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/display-text/@default-y', '.'),
    ]),
    ('verified subset; PartLabels batch 76: explicit Keys overrides Pno. and red later-system paper ink; hidden declaration source retention; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-abbreviation-display', '.'),
    ]),
    ('verified subset; PartLabels batch 76: explicit Keys overrides Pno. in projection and colored paper ink; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-abbreviation-display/display-text', '.'),
    ]),
    ('verified subset; PartLabels batch 76: explicit first-system label vs hidden paper ink and source metadata; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name', '.'),
    ]),
    ('verified subset; PartLabels batch 76: header hidden empty declaration retained through filtering/expansion (source only); PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-abbreviation-display/@print-object', '.'),
    ]),
    ('verified subset; PartLabels batch 76: hidden display overrides visible plain name; paper equals hidden control; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/@print-object', '.'),
    ]),
    ('verified subset; PartLabels batch 76: hidden plain name equals hidden-control paper pixels; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name/@print-object', '.'),
    ]),
    ('verified subset; PartLabels batch 76: ordered flat accidental run; combined red ink; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/accidental-text', '.'),
    ]),
    ('verified subset; PartLabels batch 76: ordered preserved text and colored ink; split parts retain independent text and pixel centers; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/display-text', '.'),
    ]),
    ('verified subset; PartLabels batch 76: ordered text+accidental, hidden/empty overriding bare name; paper ink comparison; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display', '.'),
    ]),
    ('verified subset; PartLabels batch 76: red abbreviation ink with black first-system name; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-abbreviation-display/display-text/@color', '.'),
    ]),
    ('verified subset; PartLabels batch 76: red/blue label ink and independent staff centers; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/display-text/@color', '.'),
    ]),
    ('verified subset; PartLabels batch 76: relative and default+relative vertical pixel displacement with unchanged staff lines; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/display-text/@relative-y', '.'),
    ]),
    ('verified subset; PartLabels batch 76: source abbreviation retained through filtering/expansion; split-part state; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-abbreviation', '.'),
    ]),
    ('verified subset; PartLabels batch 76: source and projection preserve explicit whitespace in combined label fixture; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name-display/display-text/@xml:space', '.'),
    ]),
    ('verified subset; PartLabels batch 76: source/projection color and red styled-name ink; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('P T', 'part-list/score-part/part-name/@color', '.'),
    ]),
    ('verified subset; PartLabels batch 76: split lower-part abbreviation hidden in second-measure projection; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-abbreviation-display/@print-object', '.'),
    ]),
    ('verified subset; PointPosition/PointSize: global tenths, measured position and independent size in staff/note/rest/viewport controls; limits and physical scaling open; see ../p1-notehead-text/verification.md; other combinations pending; MusicTypography limited: present in combined native fixture; independent per-role numeric/CSS ink ratio not isolated', [
        ('PW', 'note/notations/ornaments', 'accidental-mark/@font-size turn/@font-size'),
    ]),
    ('verified subset; PointPosition/PointSize: global tenths, measured position and independent size in staff/note/rest/viewport controls; limits and physical scaling open; see ../p1-notehead-text/verification.md; other combinations pending; MusicTypography: accent point ink measured ratios, score-wide and explicit sizing', [
        ('PW', 'note/notations/articulations/accent/@font-size', '.'),
    ]),
    ('verified subset; PointPosition/PointSize: global tenths, measured position and independent size in staff/note/rest/viewport controls; limits and physical scaling open; see ../p1-notehead-text/verification.md; other combinations pending; MusicTypography: square fermata point ink measured ratios, score-wide and explicit sizing', [
        ('PW', 'note/notations/fermata/@font-size', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: 40-space width / 6-space gap geometry and native paper change', [
        ('PW TW', 'print/measure-layout', '. measure-distance'),
    ]),
    ('verified subset; PrintLayout batch 75: combined colored sized displaced numbering native ink control; independent style/offset geometry pending', [
        ('PW TW', 'print/measure-numbering', '@color @font-size @relative-y'),
    ]),
    ('verified subset; PrintLayout batch 75: combined native page/system changes; exact independent geometry and default system inheritance pending', [
        ('PW TW', 'print/system-layout', '. system-distance system-margins system-margins/left-margin system-margins/right-margin'),
    ]),
    ('verified subset; PrintLayout batch 75: combined odd/even margin and page break native control; independent parity geometry pending', [
        ('P T', 'defaults/page-layout/page-margins/@type', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: combined text/accidental native red ink and hidden name control; individual styling and positions pending', [
        ('PW TW', 'print/part-name-display', '@print-object accidental-text accidental-text/@color display-text/@color display-text/@font-weight'),
    ]),
    ('verified subset; PrintLayout batch 75: combined text/accidental native red ink and hidden name control; individual styling and positions pending; PartLabels batch 76: Grand replacement in second-measure projection; prior print layout paper fixture; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-name-display/display-text', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: combined text/accidental native red ink and hidden name control; individual styling and positions pending; PartLabels batch 76: second-measure name override retained separately from abbreviation; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-name-display', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: explicit system/page breaks, blank raster, token labels, suppressed break controls; dense/no-break conflicts and exact label glyph comparisons pending', [
        ('PW TW', 'print', '. @blank-page @new-page @new-system @page-number'),
    ]),
    ('verified subset; PrintLayout batch 75: measure/system/none frequencies and lower staff projection; visible red ink and hidden numbering controls; multiple-rest and relation combinations pending', [
        ('PW TW', 'print/measure-numbering', '. @staff'),
    ]),
    ('verified subset; PrintLayout batch 75: native combined abbreviation and system break; independent glyph/style geometry pending; PartLabels batch 76: red later-system abbreviation ink in changed fixture; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-abbreviation-display/display-text/@color', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: native combined abbreviation and system break; independent glyph/style geometry pending; PartLabels batch 76: second-system G. replacement in projection with red paper ink; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-abbreviation-display/display-text', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: native combined abbreviation and system break; independent glyph/style geometry pending; PartLabels batch 76: second-system G. replaces abbreviation; split lower part independently suppressed; PartLabels-Core-green-summary.json and PartLabels-reference.json; other combinations pending', [
        ('PW TW', 'print/part-abbreviation-display', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: native first staff shift and small-distance safety limit', [
        ('PW TW', 'print/system-layout/top-system-distance', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: native measured gap increase; modern/legacy precedence combinations pending', [
        ('PW TW', 'print/@staff-spacing', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: paper page dimensions and combined margins native controls; exact independent margin geometry and physical export pending', [
        ('P T', 'defaults/page-layout', '. page-height page-margins page-margins/bottom-margin page-margins/left-margin page-margins/right-margin page-margins/top-margin page-width'),
        ('PW TW', 'print/page-layout', '. page-height page-margins page-margins/bottom-margin page-margins/left-margin page-margins/right-margin page-margins/top-margin page-width'),
    ]),
    ('verified subset; PrintLayout batch 75: raw 400 tenths, projection 40 spaces; independent width+gap geometry and rolling invariance', [
        ('PW', '@width', '.'),
        ('T', 'measure/@width', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: raw identity, label and implicit number suppression; native numbering control', [
        ('PW', '', '@implicit @text'),
        ('T', 'measure', '@implicit @text'),
    ]),
    ('verified subset; PrintLayout batch 75: raw preserved spaces through repeat and filter; exact native whitespace rendering pending', [
        ('PW TW', 'print/part-name-display/display-text/@xml:space', '.'),
    ]),
    ('verified subset; PrintLayout batch 75: real SMuFL divider native colored ink; independent visibility and style/position combinations pending', [
        ('PW TW', 'print/system-layout/system-dividers', '. left-divider left-divider/@color left-divider/@print-object right-divider right-divider/@color right-divider/@print-object'),
    ]),
    ('verified subset; PrintLayout batch 75: second staff scope and native 192px increased gap; multi-part and further scope pending', [
        ('P T', 'defaults/staff-layout', '. @number staff-distance'),
        ('PW TW', 'print/staff-layout', '. @number staff-distance'),
    ]),
    ('verified subset; PrintLayout batch 75: source identity and scale values 7mm/40 tenths asserted; physical-size export pending', [
        ('P T', 'defaults', '. scaling scaling/millimeters scaling/tenths'),
    ]),
    ('verified subset; PrintLayout batch 75: source identity through repeat and filter; not a drawing attribute', [
        ('PW TW', 'print/@id', '.'),
    ]),
    ('verified subset; StaffDefinition: 0/1/3/6 lines, ledger rules and frame height, restore, repeated 3-line visits; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/staff-lines', '.'),
    ]),
    ('verified subset; StaffDefinition: 50/100/150% independent ink and physical staff at 75%, measured global attribute displacement; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/staff-size/@scaling', '.'),
    ]),
    ('verified subset; StaffDefinition: 75% physical staff with 100% ink, 70% cue, restoration and repeated visits; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/staff-size', '.'),
    ]),
    ('verified subset; StaffDefinition: RGB native line ink, exact source value; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail/@color', '.'),
    ]),
    ('verified subset; StaffDefinition: RGB on combined brace; source ARGB preserved; independent alpha/invalid variants pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol/@color', '.'),
    ]),
    ('verified subset; StaffDefinition: all five connector kinds, native geometry and source retention; combined written position and RGB; individual endpoint scope and extreme combinations pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol', '.'),
    ]),
    ('verified subset; StaffDefinition: combined native brace position; individual displacement pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol', '@relative-x @relative-y'),
    ]),
    ('verified subset; StaffDefinition: combined native brace with default-x and relative-x; individual displacement pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol/@default-x', '.'),
    ]),
    ('verified subset; StaffDefinition: combined native brace with default-y and relative-y; individual displacement pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol/@default-y', '.'),
    ]),
    ('verified subset; StaffDefinition: effective scope, inherit, restore, repeated visit and visible staff geometry; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details', '.'),
    ]),
    ('verified subset; StaffDefinition: explicit 1.5 tenths width in native line group; exact isolated width measurement pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail/@width', '.'),
    ]),
    ('verified subset; StaffDefinition: explicit staff 1 in combined positioned brace; source and visible combined fixture; other endpoint combinations pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol/@top-staff', '.'),
    ]),
    ('verified subset; StaffDefinition: explicit staff 2 in combined positioned brace; source and visible combined fixture; other endpoint combinations pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/part-symbol/@bottom-staff', '.'),
    ]),
    ('verified subset; StaffDefinition: explicit two staff count in ordered source tree; independent count-change controls pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staves', '.'),
    ]),
    ('verified subset; StaffDefinition: four line styles with color and hidden-line controls; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail/@line-type', '.'),
    ]),
    ('verified subset; StaffDefinition: hidden fourth line in combined native control; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail/@print-object', '.'),
    ]),
    ('verified subset; StaffDefinition: hidden retained/collapsed staff space and restore; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/@print-spacing', '.'),
    ]),
    ('verified subset; StaffDefinition: hidden/visible staff controls and note layout; preserve note events; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/@print-object', '.'),
    ]),
    ('verified subset; StaffDefinition: line 2 style and line 4 hide, combined native control; independent line positions pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail/@line', '.'),
    ]),
    ('verified subset; StaffDefinition: native solid/dashed/dotted/wavy, color, width and hidden line combined; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/line-detail', '.'),
    ]),
    ('verified subset; StaffDefinition: regular/cue/ossia/editorial/alternate source state, native size and alternate non-sounding; other combinations pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/staff-type', '.'),
    ]),
    ('verified subset; StaffDefinition: source count retained only; no visible assertion; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/instruments', '.'),
    ]),
    ('verified subset; StaffDefinition: staff 1 override, staff 2 unchanged, unnumbered source restore; further split and scope combinations pending; partwise/timewise; see coverage-baseline.md; other combinations pending', [
        ('PW TW', 'attributes/staff-details/@number', '.'),
    ]),
    ('verified subset; TypographyInheritance batch 78: actual tuplet number; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/tuplet/tuplet-actual/tuplet-number', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: boxed direction words; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'direction/direction-type/words', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: boxed words, numeric point sizes and physical staff scale; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('TW', 'direction/direction-type/words/@font-size', '.'),
    ]),
    ('verified subset; TypographyInheritance batch 78: combined mixed actual unit-size/color case with separate run and native ink; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/tuplet/tuplet-actual/tuplet-type', '@color @font-size'),
    ]),
    ('verified subset; TypographyInheritance batch 78: display text alongside accidental glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notehead-text/display-text', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: glissando text on its native line; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/glissando', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: mixed actual dot run color retained alongside native label ink; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/tuplet/tuplet-actual/tuplet-dot/@color', '.'),
    ]),
    ('verified subset; TypographyInheritance batch 78: mixed actual/normal ratio and actual number ink; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/tuplet/tuplet-actual/tuplet-number', '@color @font-size'),
    ]),
    ('verified subset; TypographyInheritance batch 78: mixed substitute group preserves separate text run geometry and red/blue ink; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/technical/fingering', '@color @font-size'),
    ]),
    ('verified subset; TypographyInheritance batch 78: multiple-rest and measure-repeat counts; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'attributes/measure-style', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: other-dynamics text, not music glyphs; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'direction/direction-type/dynamics', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: per-minute text, not the beat glyph; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'direction/direction-type/metronome', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: rehearsal text; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'direction/direction-type/rehearsal', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: senza-misura text in fixed and inline contexts, not ordinary meter glyphs; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('TW', 'attributes/time', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: single fingering and mixed substitute group; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'note/notations/technical/fingering', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: source part-name text next to accidental glyph on paper; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('P T', 'part-list/score-part/part-name-display/display-text', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: written ending text; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'barline/ending', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; TypographyInheritance batch 78: written measure number on paper; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW TW', 'print/measure-numbering', '@font-family @font-style @font-weight'),
    ]),
    ('verified subset; WrittenKey: group translation in global tenths, measured inline horizontal extents; see coverage-baseline.md; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/key/@relative-x', '.'),
    ]),
    ('verified subset; WrittenKey: top staff line origin for first visible baseline, relative pitch positions preserved, measured ink; see coverage-baseline.md; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/key/@default-y', '.'),
    ]),
    ('verified subset; WrittenKey: traditional and mixed key group size in fixed header and inline, measured widths and vertical ink, current cancellation style; see coverage-baseline.md; other combinations pending; MusicTypography: traditional key measured glyph size under score-wide and explicit overrides; complete key variants pending', [
        ('PW', 'attributes/key/@font-size', '.'),
    ]),
    ('verified subset; WrittenMeter: global tenths shift; both staves and both viewport edge directions retain visible ink; see coverage-baseline.md; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/time/@relative-x', '.'),
    ]),
    ('verified subset; WrittenMeter: literal text bold native ink, source retained for all meter symbols; see coverage-baseline.md; other combinations pending; TypographyInheritance batch 78: senza-misura text in fixed and inline contexts, not ordinary meter glyphs; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/time/@font-weight', '.'),
    ]),
    ('verified subset; WrittenMeter: literal text italic native ink, source retained for all meter symbols; see coverage-baseline.md; other combinations pending; TypographyInheritance batch 78: senza-misura text in fixed and inline contexts, not ordinary meter glyphs; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/time/@font-style', '.'),
    ]),
    ('verified subset; WrittenMeter: numeric and seven CSS sizes scale entire measured signature; invalid size fallback; see coverage-baseline.md; other combinations pending; MusicTypography: meter measured bounds under score-wide and explicit overrides; complete meter variants pending', [
        ('PW', 'attributes/time/@font-size', '.'),
    ]),
    ('verified subset; WrittenMeter: original family retained; explicit family affects literal senza-misura text and relation delimiters; canonical SMuFL music glyphs retained; see coverage-baseline.md; other combinations pending; TypographyInheritance batch 78: senza-misura text in fixed and inline contexts, not ordinary meter glyphs; combined local family/style/weight equals inherited style in the applicable native presentations; GrandStaffTypographyIntegrationTests (44 parameterized cases), GrandStaffEngravingDefaultsTests, TypographyInheritance-normalized-Core/PianoNotation-full-summary.json; limited cases only, not full rule closure', [
        ('PW', 'attributes/time/@font-family', '.'),
    ]),
    ('verified subset; WrittenMeter: staff top origin, independent of font or inline scaling; exact geometry controls; see coverage-baseline.md; other combinations pending; StaffDefinition: 50/100/150% glyph scale at 75% staff, 18 native coordinate controls, both formats', [
        ('PW', 'attributes/time/@default-y', '.'),
    ]),
    ('verified subset; cue silence, occurrence retention, full/cue/grace-cue/large and contextual defaults; mixed chord dimensions; see ../p1-cue/verification.md; other combinations pending; MusicTypography: cue/grace/large semantic size composed with score-wide music font scale; previous evidence retained', [
        ('PW', 'note/type/@size', '.'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; reference fermata/articulation/ornament/fingering excluded from performance, measured marks retained; curve, tuplet, tremolo and arpeggiate reference pairing isolation; representative combinations, not all geometry; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW TW', 'note/notations/level', '@bracket @parentheses'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; reference key/meter/clef/transpose excluded from effective timelines; written attributes preserved, separate measured key column; representative combinations, not all geometry', [
        ('PW TW', 'attributes/level', '@bracket @parentheses'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; reference repeats/ending do not alter visits; separate barline enclosure and scaled dots, ending ink; representative combinations, not all geometry', [
        ('PW TW', 'barline/level', '@bracket @parentheses'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; reference tempo/dynamics/pedal/octave/wedge/sound omitted from effective events; direction marks and span enclosures preserved; representative combinations, not all geometry', [
        ('PW TW', 'direction/level', '@bracket @parentheses'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; reference written note remains visible without sounding event; note/rest enclosures and cue geometry; representative combinations, not all geometry', [
        ('PW TW', 'note/level', '@bracket @parentheses'),
    ]),
    ('verified subset; editorialReferenceInkAndPerformanceRemainIndependent (partwise/timewise); shared measured enclosures, cue and ordinary styles, repeated visits, native raster/paper comparison with unchanged plan; written lyric metadata and measured enclosing label preserved; no additional sounding event; representative combinations, not all geometry', [
        ('PW TW', 'note/lyric/level', '@bracket @parentheses'),
    ]),
    ('verified subset; independent display ratio, actual/both/none, written duration and dots, bracket/curve controls; not playback ratio; see ../p1-tuplet/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/tuplet', '.'),
    ]),
    ('verified subset; paired endpoints, reused number, cross-staff span, isolated repeat appearances and hidden controls; see ../p1-nonarpeggio/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/non-arpeggiate', '.'),
    ]),
    ('verified subset; paired line identity, four native line styles and explicit dash/space, direction/cross-staff and color controls; see ../p1-note-lines/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/glissando', '.'),
    ]),
    ('verified subset; paired native slides, four line styles, explicit dash/space, text and cross-staff/repeat controls; see ../p1-note-lines/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/slide', '.'),
    ]),
    ('verified subset; paired start/continue/stop, 84 named glyphs and two placements, explicit vertical coordinates/color/caps, actual ink and repeat clipping; see ../p1-note-lines/verification.md; other combinations pending; MusicTypography: measured wave glyph size follows music font scale in combined fixture; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/ornaments/wavy-line', '.'),
    ]),
    ('verified subset; single/double measured and unmeasured rules, paired endpoints and repeats; 0–8 strokes, hidden, diagnostics; see ../p1-double-tremolo/verification.md; other combinations pending; EditorialSpans batch 82: 11 families; 8 editorial styles including explicit full/no, cue/grace-cue/large, active/reference and both XML forms, real measured enclosure/scale, rolling/paper output and invariant plan; hidden, cross-staff, end-only declarations and real clipped span endpoints covered by 58 parameter groups; mixed extremes and other owner-specific styles remain pending', [
        ('PW', 'note/notations/ornaments/tremolo', '.'),
    ]),
    ('verified subset; harmony: both document forms, repeated authored mark identity, declared red ink and omission control in Canvas/paper, unchanged performance; Gate3 Core Debug/Release (9f8c457c): harmonicAnnotationsReachActualRepeatedProductWithoutChangingMusic; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW TW', 'harmony', '. @color')]),
    ('verified subset; figured bass: both forms, repeated source mark identity, declared red ink and omission control in Canvas/paper, unchanged performance; Gate3 Core Debug/Release (9f8c457c): harmonicAnnotationsReachActualRepeatedProductWithoutChangingMusic; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW TW', 'figured-bass', '. @color')]),
    ('verified subset; all 33 harmony kind values in the typed SDK and neutral facts, actual partwise Canvas/paper ink versus omission; not an independent typography matrix; Gate3 Core Debug/Release (9f8c457c): harmonyEveryKindReachesNativeCanvasAndPaper; Gate2 MusicXML Debug/Release (unchanged SDK closure): harmonySDKParsesEverySchemaKindWithOriginalIdentity; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW', 'harmony', 'kind')]),
    ('verified subset; all 33 kind values in timewise SDK; native timewise dominant/compound group samples, not all 33 independently rendered in that form; Gate3 Core Debug/Release (9f8c457c): harmonicAnnotationsReachActualRepeatedProductWithoutChangingMusic, harmonyCompoundArrangementsKeepGroupsSeparatorsAndNonCAnalysis; Gate2 MusicXML Debug/Release (unchanged SDK closure): harmonySDKParsesEverySchemaKindWithOriginalIdentity; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'harmony', 'kind')]),
    ('verified subset; explicit hidden degree retained in neutral facts and exact equality to omitted degree on rolling/paper pixels in both forms; other visibility combinations pending; Gate3 Core Debug/Release (9f8c457c): harmonyDegreeVisibilityAndTextOverrideAvoidDuplicateInk; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW TW', 'harmony', 'degree/@print-object')]),
    ('verified subset; timewise horizontal/vertical/diagonal group coordinates and vertical separators; neutral numeral key fifths/mode/root value with actual native group ink, not an independent per-glyph typography comparison; Gate3 Core Debug/Release (9f8c457c): harmonyCompoundArrangementsKeepGroupsSeparatorsAndNonCAnalysis; Gate2 MusicXML Debug/Release (unchanged SDK closure): harmonySDKRetainsCompoundAnalysesAndEveryDegreeFact; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'harmony', '@arrangement numeral numeral/numeral-root numeral/numeral-key numeral/numeral-key/numeral-fifths numeral/numeral-key/numeral-mode')]),
    ('verified subset; partwise numeral key: exact measured key label, positive/negative extreme fifths and major/minor samples, visible/hidden Canvas and paper differ; neutral fifths retained; Gate3 Core Debug/Release (9f8c457c): harmonyNumeralKeyRetainsRepresentableExtremeFifths; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW', 'harmony', 'numeral/numeral-key numeral/numeral-key/@print-object numeral/numeral-key/numeral-fifths numeral/numeral-key/numeral-mode')]),
    ('verified subset; partwise root/numeral/function inversion: typed value, explicit text override and empty suppression, exact rolling and paper equivalence/difference, no performance change; Gate3 Core Debug/Release (9f8c457c): harmonyInversionUsesTheDeclaredAnalysisWithoutChangingChordQuality; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW', 'harmony', 'inversion inversion/@text')]),
    ('verified subset; partwise staff 0 stays traceable, no fallback ink, following valid staff restores native marks and exact omitted-control pixels; other invalid/scope combinations pending; Gate3 Core Debug/Release (9f8c457c): harmonyInvalidStaffRemainsTraceableAndRecoversWithoutDefaultStaffInk; Gate2 MusicXML Debug/Release (unchanged SDK closure): harmonySDKStaffDeclarationKeepsAbsenceSeparateFromInvalid; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW', 'harmony', 'staff')]),
    ('verified subset; timewise root default-x moves by two global spaces; child default-x=0 anchors to musical origin independently, exact Canvas/paper equality across parent moves at 8/24 spacing and 70% staff; Gate3 Core Debug/Release (9f8c457c): harmonicRootAndChildCoordinatesUseDistinctGlobalOrigins; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'harmony', '@default-x root/root-step/@default-x')]),
    ('verified subset; timewise harmony yes/no/invalid print-object preserved, exact presence/absence of native mark and recovery of next declaration; Gate3 Core Debug/Release (9f8c457c): harmonicVisibilityIsStrictAndNextDeclarationRecovers; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'harmony', '@print-object')]),
    ('verified subset; timewise figured bass root and figure-number default-x distinguish measure/musical origins, measured two-global-space move and pixel-equal child overrides in Canvas/paper; Gate3 Core Debug/Release (9f8c457c): harmonicRootAndChildCoordinatesUseDistinctGlobalOrigins; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'figured-bass', '@default-x figure/figure-number/@default-x')]),
    ('verified subset; both forms: fractional duration at multiple divisions binds following actual rest, separates figure positions without advancing musical events; native marks and paper ink; Gate3 Core Debug/Release (9f8c457c): figuredBassDurationAndFullMeasureRestKeepActualOwners; Gate2 MusicXML Debug/Release (unchanged SDK closure): figuredBassSDKDurationOnlyMovesFigurePositionsAcrossDivisions; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW TW', 'figured-bass', 'duration')]),
    ('verified subset; both forms: SDK start/continue/stop by row and visit, native start/stop line changes Canvas and paper without changing performance; native continue combinations remain pending; Gate3 Core Debug/Release (9f8c457c): figuredBassExtensionsReachBothNativePresentations, figuredBassExtensionFactsMatchNativeSegments; Gate2 MusicXML Debug/Release (unchanged SDK closure): figuredBassSDKPairsExtensionsByVisitRowAndEditorialState; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW TW', 'figured-bass', 'figure/extend figure/extend/@type')]),
    ('verified subset; partwise hidden figures: default and explicit yes spacing identical, no spacing removes layout mark and changes paper, all cases no red ink; no performance change; Gate3 Core Debug/Release (9f8c457c): figuredBassHiddenSpacingUsesTheDeclaredPrintContract; Gate2 MusicXML Debug/Release (unchanged SDK closure): figuredBassSDKKeepsPrintSpacingDeclarationAndLexicalState; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('PW', 'figured-bass', '@print-spacing @print-object')]),
    ('verified subset; timewise editorial middle backward-repeat source owner, exact anchor count, color and enclosure scale, no duplicate ink or changes to performance; other positions/styles not implied; Gate3 Core Debug/Release (9f8c457c): editorialReferenceInkAndPerformanceRemainIndependent; exact scope/evidence: ../p1-contract-recheck-20261215.nJ8Ius/coverage-reconciliation-20261215.json; remaining combinations pending', [('TW', 'barline', '. @location bar-style bar-style/@color repeat/@direction')]),
    ('verified subset; authored default-x and relative-x composition vs direct coordinate, exact Canvas pixel equality and retained repeat identities; independent absolute-anchor values pending; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/coda/@default-x direction/direction-type/dynamics/@default-x direction/direction-type/metronome/@default-x direction/direction-type/octave-shift/@default-x direction/direction-type/pedal/@default-x direction/direction-type/rehearsal/@default-x direction/direction-type/segno/@default-x note/notations/articulations/detached-legato/@default-x note/notations/articulations/doit/@default-x note/notations/articulations/falloff/@default-x note/notations/articulations/plop/@default-x note/notations/articulations/scoop/@default-x note/notations/articulations/soft-accent/@default-x note/notations/articulations/spiccato/@default-x note/notations/articulations/staccatissimo/@default-x note/notations/articulations/staccato/@default-x note/notations/articulations/stress/@default-x note/notations/articulations/strong-accent/@default-x note/notations/articulations/tenuto/@default-x note/notations/articulations/unstress/@default-x note/notations/ornaments/inverted-turn/@default-x note/notations/ornaments/schleifer/@default-x note/notations/ornaments/shake/@default-x note/notations/ornaments/trill-mark/@default-x note/notations/technical/fingering/@default-x')]),
    ('verified subset; authored default-x and relative-x composition vs direct coordinate, exact Canvas pixel equality and retained repeat identities; independent absolute-anchor values pending; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/coda/@default-x direction/direction-type/dynamics/@default-x direction/direction-type/metronome/@default-x direction/direction-type/octave-shift/@default-x direction/direction-type/pedal/@default-x direction/direction-type/rehearsal/@default-x direction/direction-type/segno/@default-x direction/direction-type/words/@default-x note/notations/accidental-mark/@default-x note/notations/articulations/accent/@default-x note/notations/articulations/breath-mark/@default-x note/notations/articulations/caesura/@default-x note/notations/articulations/detached-legato/@default-x note/notations/articulations/doit/@default-x note/notations/articulations/falloff/@default-x note/notations/articulations/plop/@default-x note/notations/articulations/scoop/@default-x note/notations/articulations/soft-accent/@default-x note/notations/articulations/spiccato/@default-x note/notations/articulations/staccatissimo/@default-x note/notations/articulations/staccato/@default-x note/notations/articulations/stress/@default-x note/notations/articulations/strong-accent/@default-x note/notations/articulations/tenuto/@default-x note/notations/articulations/unstress/@default-x note/notations/fermata/@default-x note/notations/ornaments/accidental-mark/@default-x note/notations/ornaments/delayed-turn/@default-x note/notations/ornaments/inverted-turn/@default-x note/notations/ornaments/mordent/@default-x note/notations/ornaments/schleifer/@default-x note/notations/ornaments/shake/@default-x note/notations/ornaments/trill-mark/@default-x note/notations/ornaments/turn/@default-x note/notations/technical/fingering/@default-x')]),
    ('verified subset; authored default-y and relative-y composition vs direct coordinate, exact Canvas pixel equality and retained repeat identities; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/accidental-mark/@default-y')]),
    ('verified subset; authored default-y and relative-y composition vs direct coordinate, exact Canvas pixel equality and retained repeat identities; default-y=0 follows physical staff top for tested non-auxiliary kinds; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesEveryDrawingBranchUsesPhysicalStaffTop; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/coda/@default-y direction/direction-type/dynamics/@default-y direction/direction-type/metronome/@default-y direction/direction-type/octave-shift/@default-y direction/direction-type/pedal/@default-y direction/direction-type/rehearsal/@default-y direction/direction-type/segno/@default-y note/notations/articulations/detached-legato/@default-y note/notations/articulations/doit/@default-y note/notations/articulations/falloff/@default-y note/notations/articulations/plop/@default-y note/notations/articulations/scoop/@default-y note/notations/articulations/soft-accent/@default-y note/notations/articulations/spiccato/@default-y note/notations/articulations/staccatissimo/@default-y note/notations/articulations/staccato/@default-y note/notations/articulations/stress/@default-y note/notations/articulations/strong-accent/@default-y note/notations/articulations/tenuto/@default-y note/notations/articulations/unstress/@default-y note/notations/ornaments/inverted-turn/@default-y note/notations/ornaments/schleifer/@default-y note/notations/ornaments/shake/@default-y note/notations/ornaments/trill-mark/@default-y note/notations/technical/fingering/@default-y')]),
    ('verified subset; authored default-y and relative-y composition vs direct coordinate, exact Canvas pixel equality and retained repeat identities; default-y=0 follows physical staff top for tested non-auxiliary kinds; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesEveryDrawingBranchUsesPhysicalStaffTop; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/coda/@default-y direction/direction-type/dynamics/@default-y direction/direction-type/metronome/@default-y direction/direction-type/octave-shift/@default-y direction/direction-type/pedal/@default-y direction/direction-type/rehearsal/@default-y direction/direction-type/segno/@default-y direction/direction-type/words/@default-y note/notations/accidental-mark/@default-y note/notations/articulations/accent/@default-y note/notations/articulations/breath-mark/@default-y note/notations/articulations/caesura/@default-y note/notations/articulations/detached-legato/@default-y note/notations/articulations/doit/@default-y note/notations/articulations/falloff/@default-y note/notations/articulations/plop/@default-y note/notations/articulations/scoop/@default-y note/notations/articulations/soft-accent/@default-y note/notations/articulations/spiccato/@default-y note/notations/articulations/staccatissimo/@default-y note/notations/articulations/staccato/@default-y note/notations/articulations/stress/@default-y note/notations/articulations/strong-accent/@default-y note/notations/articulations/tenuto/@default-y note/notations/articulations/unstress/@default-y note/notations/fermata/@default-y note/notations/ornaments/delayed-turn/@default-y note/notations/ornaments/inverted-turn/@default-y note/notations/ornaments/mordent/@default-y note/notations/ornaments/schleifer/@default-y note/notations/ornaments/shake/@default-y note/notations/ornaments/trill-mark/@default-y note/notations/ornaments/turn/@default-y note/notations/technical/fingering/@default-y')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/articulations/detached-legato/@color note/notations/articulations/falloff/@color note/notations/articulations/plop/@color note/notations/articulations/scoop/@color note/notations/articulations/soft-accent/@color note/notations/articulations/spiccato/@color note/notations/articulations/staccatissimo/@color note/notations/articulations/stress/@color note/notations/articulations/strong-accent/@color note/notations/articulations/tenuto/@color note/notations/articulations/unstress/@color note/notations/ornaments/delayed-turn/@color note/notations/ornaments/inverted-turn/@color note/notations/ornaments/schleifer/@color note/notations/ornaments/shake/@color note/notations/ornaments/trill-mark/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/coda/@color direction/direction-type/rehearsal/@color direction/direction-type/segno/@color note/notations/articulations/accent/@color note/notations/articulations/caesura/@color note/notations/articulations/detached-legato/@color note/notations/articulations/falloff/@color note/notations/articulations/plop/@color note/notations/articulations/scoop/@color note/notations/articulations/soft-accent/@color note/notations/articulations/spiccato/@color note/notations/articulations/staccatissimo/@color note/notations/articulations/stress/@color note/notations/articulations/strong-accent/@color note/notations/articulations/tenuto/@color note/notations/articulations/unstress/@color note/notations/ornaments/delayed-turn/@color note/notations/ornaments/inverted-turn/@color note/notations/ornaments/schleifer/@color note/notations/ornaments/shake/@color note/notations/ornaments/trill-mark/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for accidental; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/accidental-mark/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for auxiliary; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/accidental-mark/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for breath; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/breath-mark/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for curlew; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/fermata/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for doit; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/articulations/doit/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for doit; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/doit/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for dynamics; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/dynamics/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for mordent; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/mordent/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for octave; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/octave-shift/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for pedal; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/pedal/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for staccato; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/articulations/staccato/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for staccato; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/staccato/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for tempo; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/metronome/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for turn; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/turn/@color')]),
    ('verified subset; declared red ink present and measured on Canvas, displacement and glyph support; independent color/alpha/inheritance matrix pending; same paper measurement for words; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/words/@color')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/coda/@relative-x direction/direction-type/coda/@relative-y direction/direction-type/rehearsal/@relative-x direction/direction-type/rehearsal/@relative-y direction/direction-type/segno/@relative-x direction/direction-type/segno/@relative-y note/notations/articulations/detached-legato/@relative-x note/notations/articulations/detached-legato/@relative-y note/notations/articulations/falloff/@relative-x note/notations/articulations/falloff/@relative-y note/notations/articulations/plop/@relative-x note/notations/articulations/plop/@relative-y note/notations/articulations/scoop/@relative-x note/notations/articulations/scoop/@relative-y note/notations/articulations/soft-accent/@relative-x note/notations/articulations/soft-accent/@relative-y note/notations/articulations/spiccato/@relative-x note/notations/articulations/spiccato/@relative-y note/notations/articulations/staccatissimo/@relative-x note/notations/articulations/staccatissimo/@relative-y note/notations/articulations/stress/@relative-x note/notations/articulations/stress/@relative-y note/notations/articulations/strong-accent/@relative-x note/notations/articulations/strong-accent/@relative-y note/notations/articulations/tenuto/@relative-x note/notations/articulations/tenuto/@relative-y note/notations/articulations/unstress/@relative-x note/notations/articulations/unstress/@relative-y note/notations/ornaments/inverted-turn/@relative-x note/notations/ornaments/inverted-turn/@relative-y note/notations/ornaments/schleifer/@relative-x note/notations/ornaments/schleifer/@relative-y note/notations/ornaments/shake/@relative-x note/notations/ornaments/shake/@relative-y note/notations/ornaments/trill-mark/@relative-x note/notations/ornaments/trill-mark/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/coda/@relative-x direction/direction-type/coda/@relative-y direction/direction-type/rehearsal/@relative-x direction/direction-type/rehearsal/@relative-y direction/direction-type/segno/@relative-x direction/direction-type/segno/@relative-y note/notations/articulations/accent/@relative-x note/notations/articulations/accent/@relative-y note/notations/articulations/caesura/@relative-x note/notations/articulations/caesura/@relative-y note/notations/articulations/detached-legato/@relative-x note/notations/articulations/detached-legato/@relative-y note/notations/articulations/falloff/@relative-x note/notations/articulations/falloff/@relative-y note/notations/articulations/plop/@relative-x note/notations/articulations/plop/@relative-y note/notations/articulations/scoop/@relative-x note/notations/articulations/scoop/@relative-y note/notations/articulations/soft-accent/@relative-x note/notations/articulations/soft-accent/@relative-y note/notations/articulations/spiccato/@relative-x note/notations/articulations/spiccato/@relative-y note/notations/articulations/staccatissimo/@relative-x note/notations/articulations/staccatissimo/@relative-y note/notations/articulations/stress/@relative-x note/notations/articulations/stress/@relative-y note/notations/articulations/strong-accent/@relative-x note/notations/articulations/strong-accent/@relative-y note/notations/articulations/tenuto/@relative-x note/notations/articulations/tenuto/@relative-y note/notations/articulations/unstress/@relative-x note/notations/articulations/unstress/@relative-y note/notations/ornaments/delayed-turn/@relative-x note/notations/ornaments/delayed-turn/@relative-y note/notations/ornaments/inverted-turn/@relative-x note/notations/ornaments/inverted-turn/@relative-y note/notations/ornaments/schleifer/@relative-x note/notations/ornaments/schleifer/@relative-y note/notations/ornaments/shake/@relative-x note/notations/ornaments/shake/@relative-y note/notations/ornaments/trill-mark/@relative-x note/notations/ornaments/trill-mark/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for accidental; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/accidental-mark/@relative-x note/notations/accidental-mark/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for auxiliary; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/accidental-mark/@relative-x note/notations/ornaments/accidental-mark/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for breath; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/breath-mark/@relative-x note/notations/articulations/breath-mark/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for curlew; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/fermata/@relative-x note/notations/fermata/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for doit; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/articulations/doit/@relative-x note/notations/articulations/doit/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for doit; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/doit/@relative-x note/notations/articulations/doit/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for dynamics; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/dynamics/@relative-x direction/direction-type/dynamics/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for dynamics; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/dynamics/@relative-x direction/direction-type/dynamics/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for fingering, substitution; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/technical/fingering/@relative-x note/notations/technical/fingering/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for fingering, substitution; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/technical/fingering/@relative-x note/notations/technical/fingering/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for mordent; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/mordent/@relative-x note/notations/ornaments/mordent/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for octave; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/octave-shift/@relative-x direction/direction-type/octave-shift/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for octave; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/octave-shift/@relative-x direction/direction-type/octave-shift/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for pedal; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/pedal/@relative-x direction/direction-type/pedal/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for pedal; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/pedal/@relative-x direction/direction-type/pedal/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for staccato; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'note/notations/articulations/staccato/@relative-x note/notations/articulations/staccato/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for staccato; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/articulations/staccato/@relative-x note/notations/articulations/staccato/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for tempo; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/metronome/@relative-x direction/direction-type/metronome/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for tempo; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/metronome/@relative-x direction/direction-type/metronome/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for turn; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'note/notations/ornaments/turn/@relative-x note/notations/ornaments/turn/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for words; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('PW', '', 'direction/direction-type/words/@relative-x direction/direction-type/words/@relative-y')]),
    ('verified subset; relative 0/10 global tenths displacement of actual colored Canvas ink, both staves, three notation scales; composite coordinate equivalence on repeat visits; same paper measurement for words; Gate3 Core Debug/Release (9f8c457c): pointCoordinatesEveryDrawingBranchUsesOneGlobalDisplacement, pointCoordinatesAbsoluteAndRelativeDeclarationsComposeWithoutChangingIdentity, pointCoordinatesPaperUsesTheSameGlobalTenthsForEveryDrawingPath; exact fixture paths and local XSD validation: ../p1-contract-recheck-20261215.nJ8Ius/point-coverage/coverage-reconciliation.json; minimal test performance plan, not all combinations', [('TW', '', 'direction/direction-type/words/@relative-x direction/direction-type/words/@relative-y')]),
    ('verified subset; 20 global tenths produces two measured staff-space horizontal displacement at 70% staff, 8/16/24 spacing; actual product note owner and unchanged events; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsReuseGlobalCoordinatesAndWrittenStyles; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/@default-x')]),
    ('verified subset; authored note dynamics token/run, exact actual note owner, visible nonempty native glyph/text path and omission control on rolling and paper, all performance unchanged; this format actually rendered; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsAllLettersAndOtherRunsReachNativeInk; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/other-dynamics')]),
    ('verified subset; authored note dynamics token/run, exact actual note owner, visible nonempty native glyph/text path and omission control on rolling and paper, all performance unchanged; this format actually rendered; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsAllLettersAndOtherRunsReachNativeInk; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/other-dynamics note/notations/dynamics/other-dynamics/@smufl')]),
    ('verified subset; authored note dynamics token/run, exact actual note owner, visible nonempty native glyph/text path and omission control on rolling and paper, all performance unchanged; this format actually rendered; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsAllLettersAndOtherRunsReachNativeInk; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/ff note/notations/dynamics/ffff note/notations/dynamics/ffffff note/notations/dynamics/fp note/notations/dynamics/mf note/notations/dynamics/n note/notations/dynamics/pp note/notations/dynamics/pppp note/notations/dynamics/pppppp note/notations/dynamics/rfz note/notations/dynamics/sffz note/notations/dynamics/sfp note/notations/dynamics/sfzp')]),
    ('verified subset; authored note dynamics token/run, exact actual note owner, visible nonempty native glyph/text path and omission control on rolling and paper, all performance unchanged; this format actually rendered; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsAllLettersAndOtherRunsReachNativeInk; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/f note/notations/dynamics/fff note/notations/dynamics/fffff note/notations/dynamics/fz note/notations/dynamics/mp note/notations/dynamics/p note/notations/dynamics/pf note/notations/dynamics/ppp note/notations/dynamics/ppppp note/notations/dynamics/rf note/notations/dynamics/sf note/notations/dynamics/sfpp note/notations/dynamics/sfz')]),
    ('verified subset; authored placement above on actual sign or canonical control, matching native scroll and paper; independent placement variants pending; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/technical/fingernails/@placement note/notations/technical/half-muted/@placement note/notations/technical/open-string/@placement note/notations/technical/open/@placement note/notations/technical/other-technical/@placement note/notations/technical/snap-pizzicato/@placement note/notations/technical/stopped/@placement note/notations/technical/string/@placement')]),
    ('verified subset; authored placement above on actual sign or canonical control, matching native scroll and paper; independent placement variants pending; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/technical/fingernails/@placement note/notations/technical/half-muted/@placement note/notations/technical/open-string/@placement note/notations/technical/open/@placement note/notations/technical/other-technical/@placement note/notations/technical/snap-pizzicato/@placement note/notations/technical/stopped/@placement note/notations/technical/string/@placement')]),
    ('verified subset; authored red ink: actual scroll and paper ink present versus baseline omission, exact canonical-control pixels; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/technical/fingernails/@color note/notations/technical/half-muted/@color note/notations/technical/open-string/@color note/notations/technical/open/@color note/notations/technical/other-technical/@color note/notations/technical/snap-pizzicato/@color note/notations/technical/stopped/@color note/notations/technical/string/@color')]),
    ('verified subset; authored red ink: actual scroll and paper ink present versus baseline omission, exact canonical-control pixels; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/technical/fingernails/@color note/notations/technical/half-muted/@color note/notations/technical/open-string/@color note/notations/technical/open/@color note/notations/technical/other-technical/@color note/notations/technical/snap-pizzicato/@color note/notations/technical/stopped/@color note/notations/technical/string/@color')]),
    ('verified subset; authored run in the actually tested document form; repeated note identity/layered restoration or shared native direction ink and real paper contrast; no performance changes; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveMultipleEditorialLayersAndRestoreVisibility; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/f note/notations/dynamics/p')]),
    ('verified subset; authored run in the actually tested document form; repeated note identity/layered restoration or shared native direction ink and real paper contrast; no performance changes; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/mp note/notations/dynamics/sf')]),
    ('verified subset; conditional authored inside-piano technical notation, actual typed note owner, visible scroll and paper versus omission, exact canonical-control pixels, unchanged performance; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/technical/fingernails note/notations/technical/half-muted note/notations/technical/open note/notations/technical/open-string note/notations/technical/other-technical note/notations/technical/snap-pizzicato note/notations/technical/stopped note/notations/technical/string')]),
    ('verified subset; conditional authored inside-piano technical notation, actual typed note owner, visible scroll and paper versus omission, exact canonical-control pixels, unchanged performance; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/technical/fingernails note/notations/technical/half-muted note/notations/technical/open note/notations/technical/open-string note/notations/technical/other-technical note/notations/technical/snap-pizzicato note/notations/technical/stopped note/notations/technical/string')]),
    ('verified subset; explicit above/below placement and actual source note/staff/voice ownership; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/@placement')]),
    ('verified subset; explicit above/below placement and actual source note/staff/voice ownership; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/@placement')]),
    ('verified subset; explicit default-y=0 anchors baseline to actual owner staff top with visible typed string-number sign; unchanged performance; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalDefaultsStayOnTheDeclaredSideOfTheirActualOwner; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/technical/string/@default-y')]),
    ('verified subset; explicit neutral written style field asserted, combined decorated text raster and paper differ; independent per-field ink/other combinations pending; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsReuseGlobalCoordinatesAndWrittenStyles; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/@enclosure note/notations/dynamics/@font-size note/notations/dynamics/@font-style note/notations/dynamics/@font-weight note/notations/dynamics/@line-through note/notations/dynamics/@overline note/notations/dynamics/@underline')]),
    ('verified subset; red ink present vs omitted control and unchanged paper/performance contract; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/@color')]),
    ('verified subset; red ink present vs omitted control and unchanged paper/performance contract; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/@color')]),
    ('verified subset; selected authored canonical SMuFL name, exact actual and canonical-control scroll and paper equivalence; other names and contexts pending; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/technical/half-muted/@smufl note/notations/technical/open/@smufl note/notations/technical/other-technical/@smufl note/notations/technical/stopped/@smufl')]),
    ('verified subset; selected authored canonical SMuFL name, exact actual and canonical-control scroll and paper equivalence; other names and contexts pending; Gate5 Core Debug/Release (b2dd8d30): conditionalTechnicalOriginalStudies; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/conditional-technical-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/technical/half-muted/@smufl note/notations/technical/open/@smufl note/notations/technical/other-technical/@smufl note/notations/technical/stopped/@smufl')]),
    ('verified subset; source lexical id retained by SDK (source-only for id), actual attached owner identity on repeated visits; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics/@id')]),
    ('verified subset; source lexical id retained by SDK (source-only for id), actual attached owner identity on repeated visits; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics/@id')]),
    ('verified subset; typed written note-attached dynamics, exact note occurrence identities across repeat and no additional sound events; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('PW', '', 'note/notations/dynamics')]),
    ('verified subset; typed written note-attached dynamics, exact note occurrence identities across repeat and no additional sound events; Gate5 Core Debug/Release (b2dd8d30): noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners; unchanged SDK Gate2 Debug/Release: noteDynamicsSDKPreservesEveryLetterAndOriginalEncoding, noteDynamicsSDKKeepsLayerVisibilityRawTextAndExistingNotationIDs; exact source fixtures, paired archives, XSD and assertion boundary: ../p1-contract-recheck-20261215.nJ8Ius/note-dynamics-coverage/candidate.json; not all combinations', [('TW', '', 'note/notations/dynamics')]),
    ('verified subset; MusicXML 4.0 trill-sound is playback-only. Exact authored attributes retained on actual note or barline owner through SDK and product prepareWritten; 3 explicit bundles, absent attributes and omitted-mark controls, same visible Canvas/paper pixels for sound-only changes, both document forms; actual Debug/Release trillSoundDeclarationsPreserveSourceAndWrittenInk (26 cases each); paired 130 XSD-valid fixtures and exact evidence: ../p1-contract-recheck-20261215.nJ8Ius/trill-sound/coverage-reconciliation.json; playback interpretation not implemented/verified, no scope change', [('PW TW', 'barline/wavy-line', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/delayed-inverted-turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/delayed-turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/haydn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/inverted-mordent', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/inverted-turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/inverted-vertical-turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/mordent', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/shake', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/trill-mark', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/vertical-turn', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn'), ('PW TW', 'note/notations/ornaments/wavy-line', '@accelerate @beats @last-beat @second-beat @start-note @trill-step @two-note-turn')]),
    ('verified subset; actual local point font-size on typed source note notation, product preparation, native Canvas/paper ink, absent/xx-small/xx-large/zero controls, both staves and document forms; unchanged performance; tremolo limited to single and unmeasured buzzRoll (paired measured tremolo remains open); Debug/Release localPointFontSizeReachesNativeInk (60 cases each), 480 paired XSD-valid fixtures; exact evidence: ../p1-contract-recheck-20261215.nJ8Ius/point-font-size/coverage-reconciliation.json; other font values and attribute combinations not exhausted', [('PW', 'note/notations/articulations/detached-legato', '@font-size'), ('PW', 'note/notations/articulations/doit', '@font-size'), ('PW', 'note/notations/articulations/falloff', '@font-size'), ('PW', 'note/notations/articulations/plop', '@font-size'), ('PW', 'note/notations/articulations/scoop', '@font-size'), ('PW', 'note/notations/articulations/soft-accent', '@font-size'), ('PW', 'note/notations/articulations/spiccato', '@font-size'), ('PW', 'note/notations/articulations/staccatissimo', '@font-size'), ('PW', 'note/notations/articulations/staccato', '@font-size'), ('PW', 'note/notations/articulations/stress', '@font-size'), ('PW', 'note/notations/articulations/strong-accent', '@font-size'), ('PW', 'note/notations/articulations/tenuto', '@font-size'), ('PW', 'note/notations/articulations/unstress', '@font-size'), ('PW', 'note/notations/ornaments/delayed-inverted-turn', '@font-size'), ('PW', 'note/notations/ornaments/haydn', '@font-size'), ('PW', 'note/notations/ornaments/inverted-mordent', '@font-size'), ('PW', 'note/notations/ornaments/inverted-turn', '@font-size'), ('PW', 'note/notations/ornaments/inverted-vertical-turn', '@font-size'), ('PW', 'note/notations/ornaments/schleifer', '@font-size'), ('PW', 'note/notations/ornaments/shake', '@font-size'), ('PW', 'note/notations/ornaments/tremolo', '@font-size'), ('PW', 'note/notations/ornaments/trill-mark', '@font-size'), ('PW', 'note/notations/ornaments/vertical-turn', '@font-size'), ('TW', 'note/notations/articulations/breath-mark', '@font-size'), ('TW', 'note/notations/articulations/caesura', '@font-size'), ('TW', 'note/notations/articulations/detached-legato', '@font-size'), ('TW', 'note/notations/articulations/doit', '@font-size'), ('TW', 'note/notations/articulations/falloff', '@font-size'), ('TW', 'note/notations/articulations/plop', '@font-size'), ('TW', 'note/notations/articulations/scoop', '@font-size'), ('TW', 'note/notations/articulations/soft-accent', '@font-size'), ('TW', 'note/notations/articulations/spiccato', '@font-size'), ('TW', 'note/notations/articulations/staccatissimo', '@font-size'), ('TW', 'note/notations/articulations/staccato', '@font-size'), ('TW', 'note/notations/articulations/stress', '@font-size'), ('TW', 'note/notations/articulations/strong-accent', '@font-size'), ('TW', 'note/notations/articulations/tenuto', '@font-size'), ('TW', 'note/notations/articulations/unstress', '@font-size'), ('TW', 'note/notations/ornaments/delayed-inverted-turn', '@font-size'), ('TW', 'note/notations/ornaments/delayed-turn', '@font-size'), ('TW', 'note/notations/ornaments/haydn', '@font-size'), ('TW', 'note/notations/ornaments/inverted-mordent', '@font-size'), ('TW', 'note/notations/ornaments/inverted-turn', '@font-size'), ('TW', 'note/notations/ornaments/inverted-vertical-turn', '@font-size'), ('TW', 'note/notations/ornaments/mordent', '@font-size'), ('TW', 'note/notations/ornaments/schleifer', '@font-size'), ('TW', 'note/notations/ornaments/shake', '@font-size'), ('TW', 'note/notations/ornaments/tremolo', '@font-size'), ('TW', 'note/notations/ornaments/trill-mark', '@font-size'), ('TW', 'note/notations/ornaments/vertical-turn', '@font-size')]),
    ('verified subset; #FF0000 on its actual ornament owner, scroll and paper red ink in both staves and document forms with zero-size negative controls, Debug/Release localPointFontSizeReachesNativeInk. Other colors, alpha and inheritance not inferred. Exact evidence: ../p1-independent-review-20261216/coverage-reconciliation.json', [('PW TW', 'note/notations/ornaments/delayed-inverted-turn', '@color'), ('PW TW', 'note/notations/ornaments/haydn', '@color'), ('PW TW', 'note/notations/ornaments/inverted-mordent', '@color'), ('PW TW', 'note/notations/ornaments/inverted-vertical-turn', '@color'), ('PW TW', 'note/notations/ornaments/tremolo', '@color'), ('PW TW', 'note/notations/ornaments/vertical-turn', '@color')]),
    ('verified subset; measured single, unmeasured and same/cross-staff measured pair, native chord/endpoint coordinates in global tenths, absolute and equivalent relative controls, scroll and paper red ink, Debug/Release tremoloWrittenCoordinatesMoveNativeInk. Other positions and playback interpretation not inferred. Exact evidence: ../p1-independent-review-20261216/coverage-reconciliation.json', [('PW TW', 'note/notations/ornaments/tremolo', '@default-x @default-y @relative-x @relative-y')]),
    ('verified subset; timewise single (3 strokes), unmeasured (buzzRoll), start/stop (3 strokes), source identities mapped to native written signs/segments and scroll and paper red ink. No cross-staff playback claim. Exact evidence: ../p1-independent-review-20261216/coverage-reconciliation.json', [('TW', 'note/notations/ornaments/tremolo', '@type')]),
    ('verified subset; signed/fractional transpose, scope, optional octave doubling, implicit staff, same-tick grace and reset on repeat, partwise/timewise. Exact source and native written-pitch invariance evidence: transpose-red-20261216/verification.md. Sounding transpose and octave doubling not verified', [('PW TW', 'attributes/transpose', '. @number chromatic diatonic double double/@above octave-change')]),
    ('verified subset; source-only transpose id retained with exact element address in partwise/timewise expansion; see transpose-red-20261216/verification.md', [('PW TW', 'attributes/transpose', '@id')]),
]

def apply_reviewed_verification(ordered):
    by_path = {row['path']: row for row in ordered}
    assert len(by_path) == len(ordered), 'Review keys require unique contextual paths'
    applied = set()
    for verification, selectors in REVIEWED_VERIFICATION_GROUPS:
        for root_names, prefix, suffixes in selectors:
            for root_name in root_names.split():
                for suffix in suffixes.split():
                    path = '/'.join(part for part in (
                        REVIEWED_DOCUMENT_ROOTS[root_name], prefix, '' if suffix == '.' else suffix) if part)
                    assert path in by_path and path not in applied, path
                    by_path[path]['verification'] = verification
                    applied.add(path)
    assert len(applied) == 1508, len(applied)

apply_reviewed_verification(ordered)
out = dict(schema_revision="799e2defb2ece0ae7bafe08dcbcac25b2c631d53",
           scope_note="Contextual traversal includes both document forms. Scope/routing was reviewed on 2026-12-14 against W3C, current source and actual native probes; it is not implementation coverage or completion. Exact historical verification strings are preserved. See coverage-baseline.md#current-scope-review.",
           reachable={k: sorted(v) for k,v in referenced.items()},
           counts=dict(Counter(r["scope"] for r in ordered)), rules=ordered)
(RESEARCH/"schema-contextual-uses.json").write_text(json.dumps(out,indent=2,ensure_ascii=False)+"\n")
with (RESEARCH/"schema-contextual-uses.tsv").open("w") as f:
    columns=["path","kind","type","owner","scope","task","type_choices","evidence_group","verification"]
    writer=csv.DictWriter(f,fieldnames=columns,delimiter="\t",lineterminator="\n",extrasaction="ignore")
    writer.writeheader()
    writer.writerows(ordered)
print("Contextual rows",len(ordered),Counter(r["kind"] for r in ordered))
print("Scope routing",out["counts"])
print("Reachable definitions", {k: len(v) for k,v in referenced.items()})
for row in ordered:
    if row["scope"]=="unreviewed":
        print("unreviewed",row["path"],row["owner"],row["type"])
