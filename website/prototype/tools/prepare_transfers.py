#!/usr/bin/env python3
"""Snapshot measured mechanical event geometry for one exact performance input."""
from pathlib import Path
import argparse
import hashlib
import json
import math
import tempfile
from mechanical_events import SOURCE_KEYS, validate_performance_schema, validate_tracks as validate_mechanical_tracks

ROOT = Path(__file__).resolve().parents[1]
PRODUCTION = ROOT / 'src/data/satie-gymnopedie-1.json'
DEFAULT_OUTPUT = ROOT / 'scores/satie-gymnopedie-1.wrist-transfers.json'
MOTION_CONTRACT = {
    'kind': 'wrist-quintic/v2',
    'maximumPlaybackRate': 1.25,
    'maximumLinearMetersPerSecond': 2.5,
    'maximumAngularRadiansPerSecond': 6,
    'commonWristRotationToleranceRadians': 1e-4,
    'commonWristPositionToleranceMeters': .00005,
    'quinticPeakFactor': 1.875,
}
MECHANICAL_CONTRACT = {**MOTION_CONTRACT, 'kind': 'wrist-quintic/v3',
                       'maximumFingerAngularRadiansPerSecond': 12}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def finite(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def same_file(a, b):
    return a.resolve() == b.resolve() or (a.exists() and b.exists() and a.samefile(b))


def quaternion_angle(a, b):
    denominator = math.sqrt(sum(v * v for v in a) * sum(v * v for v in b))
    return 2 * math.acos(min(1, abs(sum(x * y for x, y in zip(a, b))) / denominator))


def validate_wrist_phases(report, notes):
    if any(note.get('attackStart') is not None or note.get('releaseEnd') is not None for note in notes.values()):
        raise ValueError('Explicit mechanical gates require schema 4 event evidence, not legacy wrist phases')
    required_sources = {
        'src/scene/motion.ts', 'src/scene/handContact.ts', 'src/scene/expression.ts',
        'src/scene/pianoCollision.ts', 'tools/r1-assets/review-motion.ts',
        'tools/r1-assets/hand-frame-review.ts', 'tools/r1-assets/piano-surface-review.ts',
        'tools/r1-assets/glb-for-review.ts',
    }
    if not required_sources.issubset(report['hashes']):
        raise ValueError('Endpoint evidence must identify the actual solver and surface-review sources')
    validation = report.get('endpointValidation', {})
    if validation.get('motionContract') != MOTION_CONTRACT:
        raise ValueError('Regenerate both wrist phases with the current wall-speed motion contract')
    limits = {'capGap': .5, 'targetSurface': .5, 'penetration': .5, 'wrist': .05}
    if validation.get('kind') != 'actual-glb-up-down' or validation.get('scope') != 'paired-planned-wrists':
        raise ValueError('Endpoints require actual paired GLB up/down surface validation')
    if validation.get('thresholdsMM') != limits:
        raise ValueError('Endpoint validation thresholds differ from the shared surface contract')
    if type(validation.get('failureCount')) is not int or validation['failureCount'] != 0:
        raise ValueError('Endpoint validation reports unresolved failures')
    for name in ('strokeMotionFailures', 'releaseEndpointFailures'):
        if type(validation.get(name)) is not list or validation[name]:
            raise ValueError('Endpoint validation requires an empty failure list: ' + name)
    if any(type(note.get('finger')) is not int or not 1 <= note['finger'] <= 5 for note in notes.values()):
        raise ValueError('Endpoint input has unresolved fingers')
    onsets = {}
    for note in notes.values():
        onsets.setdefault((note['hand'], note['time']), set()).add(note['id'])
    tracks = {(track['hand'], pose['time']): pose
              for track in report['wristTracks'] for pose in track['poses']}
    if set(tracks) != set(onsets):
        raise ValueError('Endpoint wrist tracks must identify every actual onset')
    seen, phases = set(), {}
    for row in validation.get('rows', []):
        hand, onset, phase = row.get('hand'), row.get('onset'), row.get('phase')
        if hand not in ('left', 'right') or not finite(onset) or type(phase) is not int or phase not in (0, 1):
            raise ValueError('Invalid endpoint hand/onset/phase')
        key = (hand, onset)
        identity = (hand, onset, phase)
        if key not in onsets or identity in seen:
            raise ValueError('Unknown or duplicated endpoint phase')
        seen.add(identity)
        phases[identity] = row
        ids = row.get('occurrenceIDs', [])
        if len(ids) != len(set(ids)) or set(ids) != onsets[key]:
            raise ValueError('Endpoint new occurrences disagree with the exact performance')
        if not finite(row.get('time')) or abs(row['time'] - (onset - .035 + .035 * phase)) > 1e-8:
            raise ValueError('Endpoint phase time differs from the mechanical gate')
        active = {note['id']: note for note in notes.values() if note['hand'] == hand
                  and note['time'] <= onset + 1e-8 and note['time'] - .035 <= row['time'] + 1e-8
                  and note['release'] + .045 >= row['time'] - 1e-8}
        contact_ids = row.get('contactIDs', [])
        contacts = row.get('contacts', [])
        if len(contact_ids) != len(set(contact_ids)) or set(contact_ids) != set(active):
            raise ValueError('Endpoint held/new contact identities are incomplete')
        if len(contacts) != len(active) or {contact.get('id') for contact in contacts} != set(active):
            raise ValueError('Endpoint surface contacts do not cover all held/new notes')
        if len({note['finger'] for note in active.values()}) != len(active) or len({note['midi'] for note in active.values()}) != len(active):
            raise ValueError('Endpoint contacts require distinct occupied fingers and keys')
        if any(note['time'] < onset - 1e-8 for note in active.values()):
            raise ValueError('Overlapping mechanical contacts require a constrained stroke; wrist-quintic/v2 cannot promote this input')
        for contact in contacts:
            note = active[contact['id']]
            gap, surface = contact.get('capGapMM'), contact.get('targetSurfaceMM')
            if contact.get('midi') != note['midi'] or contact.get('finger') != note['finger']:
                raise ValueError('Endpoint contact MIDI/finger differs from measured notes')
            if not finite(gap) or abs(gap) > limits['capGap']:
                raise ValueError('Endpoint lacks a valid finite-cap volar contact')
            if not finite(surface) or not 0 <= surface <= limits['targetSurface']:
                raise ValueError('Endpoint target does not fit the actual skin surface')
        for name, limit in (('wristResidualMM', limits['wrist']),
                            ('maxPositivePenetrationMM', limits['penetration']),
                            ('maxSurfaceWitnessDepthMM', limits['penetration'])):
            if not finite(row.get(name)) or not 0 <= row[name] <= limit:
                raise ValueError('Endpoint exceeds the actual GLB limit: ' + name)
        for name in ('unresolvedSurfaceTriangles', 'fingerIntersectionPairs'):
            if type(row.get(name)) is not int or row[name] != 0:
                raise ValueError('Endpoint has unresolved surface geometry: ' + name)
        position, rotation = row.get('actualWrist', []), row.get('actualRotation', [])
        if len(position) != 3 or not all(map(finite, position)) or len(rotation) != 4 or not all(map(finite, rotation)):
            raise ValueError('Endpoint actual wrist pose must be finite')
        if abs(sum(value * value for value in rotation) - 1) > 1e-5:
            raise ValueError('Endpoint actual wrist quaternion is not normalized')
        if phase == 1:
            pose, recorded_rotation = tracks[key], tracks[key].get('rotation', [])
            if any(abs(a - b) > 1e-8 for a, b in zip(position, pose['position'])):
                raise ValueError('Onset wrist position is not its actual GLB down endpoint')
            if len(recorded_rotation) != 4 or not all(map(finite, recorded_rotation)):
                raise ValueError('Endpoint track is missing its actual wrist rotation')
            if abs(sum(value * value for value in recorded_rotation) - 1) > 1e-5 or abs(
                    abs(sum(a * b for a, b in zip(rotation, recorded_rotation))) - 1) > 1e-8:
                raise ValueError('Onset wrist rotation is not its actual GLB down endpoint')
    if seen != {(hand, time, phase) for hand, time in onsets for phase in (0, 1)}:
        raise ValueError('Endpoint evidence must cover both phases of every onset')
    result = {}
    for hand, onset in onsets:
        up, down = phases[(hand, onset, 0)], phases[(hand, onset, 1)]
        distance = math.dist(up['actualWrist'], down['actualWrist'])
        angle = quaternion_angle(up['actualRotation'], down['actualRotation'])
        # Attack and reverse release have no lift; evaluate the actual 3D norm and SO(3) short arc.
        for duration in (.035, .045):
            peak_scale = MOTION_CONTRACT['quinticPeakFactor'] * MOTION_CONTRACT['maximumPlaybackRate'] / duration
            if (peak_scale * distance > MOTION_CONTRACT['maximumLinearMetersPerSecond'] + 1e-8
                    or peak_scale * angle > MOTION_CONTRACT['maximumAngularRadiansPerSecond'] + 1e-8):
                raise ValueError('Measured wrist stroke exceeds the shared wall-speed limits')
        result[(hand, onset)] = {
            'position': down['actualWrist'], 'rotation': down['actualRotation'],
            'upPosition': up['actualWrist'], 'upRotation': up['actualRotation'],
            'upContactOccurrenceIDs': sorted(up['contactIDs']),
            'contactOccurrenceIDs': sorted(down['contactIDs']),
        }
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('--piece-file', type=Path, default=PRODUCTION)
    parser.add_argument('--clip-file', type=Path,
                        help='Materialized clip matching the report; defaults to the current production clip')
    parser.add_argument('--endpoint-file', type=Path,
                        help='Exact saved endpoint parameters consumed by an endpoints report; not a runtime clip')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    piece_path, report_path = args.piece_file.resolve(), args.report.resolve()
    candidate = not same_file(piece_path, PRODUCTION)
    if candidate and args.output is None:
        raise ValueError('Candidate evidence requires an explicit --output; production constraints stay unchanged')
    output = (args.output or DEFAULT_OUTPUT).resolve()
    if candidate and (same_file(output, DEFAULT_OUTPUT) or output.exists()):
        raise ValueError('Use a new candidate output path, outside the production constraints')
    report_bytes, piece_bytes = report_path.read_bytes(), piece_path.read_bytes()
    report, piece = json.loads(report_bytes), json.loads(piece_bytes)
    if report['changedDuringRun']:
        raise ValueError('Motion evidence changed during measurement')
    source = report.get('performanceSource')
    if not source or not Path(source['path']).is_absolute() or source['sha256'] != digest(piece_bytes):
        raise ValueError('Motion report must hash the exact --piece-file bytes; recorded paths are provenance only')
    if report.get('scoreNotes') != len(piece['notes']):
        raise ValueError('Diagnostic excerpts do not cover the complete performance')

    # Resolve captured logical inputs in this checkout. Original absolute paths are provenance,
    # never file dependencies: callers supply the exact performance and optional clip bytes.
    input_paths = report.get('inputPaths')
    if not input_paths or set(input_paths) != set(report['hashes']):
        raise ValueError('Motion report must include the actual path for every captured hash')
    performance_keys = {key for key, path in input_paths.items() if path == source['path']}
    if not performance_keys:
        raise ValueError('Measured performance identity is absent from the captured input mapping')
    protected_keys = SOURCE_KEYS | {'public/assets/r1/performer.glb', 'public/assets/r1/performer-rig.json',
                                   'public/assets/r1/piano.glb', 'public/assets/r1/piano-geometry.json'}
    if performance_keys & protected_keys:
        raise ValueError('Performance identity must not replace a captured solver or asset identity')
    snapshots = {}
    clip_key = 'public/assets/r1/recital-motion.json'
    evidence_kind = report.get('kind')
    if evidence_kind == 'endpoints':
        if args.clip_file is not None or clip_key in report['hashes']:
            raise ValueError('Endpoint evidence must not masquerade as a runtime clip')
        endpoint_source = report.get('endpointSource')
        if args.endpoint_file is None or not endpoint_source or not Path(endpoint_source['path']).is_absolute():
            raise ValueError('Endpoint evidence requires explicit --endpoint-file bytes and source identity')
        endpoint_path = args.endpoint_file.resolve()
        endpoint_bytes = endpoint_path.read_bytes()
        if digest(endpoint_bytes) != endpoint_source.get('sha256'):
            raise ValueError('Endpoint source bytes do not match the measured report')
        snapshots[endpoint_path] = endpoint_bytes
    elif evidence_kind in (None, 'motion') and clip_key in report['hashes']:
        if args.endpoint_file is not None:
            raise ValueError('A rendered-clip report cannot consume endpoint parameters')
        evidence_kind = 'rendered-clip'
    else:
        raise ValueError('Evidence must identify measured endpoints or a captured runtime clip')
    if args.clip_file is not None and clip_key not in report['hashes']:
        raise ValueError('An explicit clip must be part of the measured snapshot')
    for key, expected_hash in report['hashes'].items():
        if not Path(input_paths[key]).is_absolute():
            raise ValueError(f'Motion snapshot provenance path is not absolute: {key}')
        if key in performance_keys:
            path = piece_path
        elif key == clip_key:
            path = (args.clip_file or ROOT / key).resolve()
        else:
            logical = Path(key)
            if logical.is_absolute() or '..' in logical.parts:
                raise ValueError(f'Unsupported captured input identity: {key}')
            path = (ROOT / logical).resolve()
            if not path.is_relative_to(ROOT.resolve()):
                raise ValueError(f'Captured input escapes the current checkout: {key}')
        data = path.read_bytes()
        if digest(data) != expected_hash:
            raise ValueError(f'Stale motion evidence: {key}')
        snapshots[path] = data
    if piece_path not in snapshots or snapshots[piece_path] != piece_bytes:
        raise ValueError('Performance input was not part of the measured snapshot')
    for key in ('public/assets/r1/performer.glb', 'public/assets/r1/performer-rig.json',
                'public/assets/r1/piano.glb', 'public/assets/r1/piano-geometry.json'):
        if digest((ROOT / key).read_bytes()) != report['hashes'].get(key):
            raise ValueError(f'Motion evidence uses a different current asset: {key}')
    if any(same_file(output, path) for path in [report_path, piece_path, PRODUCTION, *snapshots]):
        raise ValueError('Output must not replace an input or a production performance')

    validate_performance_schema(piece)
    notes = {note['id']: note for note in piece['notes']}
    if not notes or len(notes) != len(piece['notes']):
        raise ValueError('Performance occurrences must be unique and nonempty')
    if any(note['hand'] not in ('left', 'right') or not finite(note['time']) for note in notes.values()):
        raise ValueError('Performance hand/time is unresolved')
    validation_kind = report.get('endpointValidation', {}).get('kind')
    if validation_kind == 'actual-runtime-mechanical-events':
        raise ValueError('Runtime frame geometry is full-motion evidence, not a quintic mechanical planning input')
    mechanical = validation_kind == 'actual-glb-mechanical-events'
    if mechanical:
        if evidence_kind != 'endpoints':
            raise ValueError('Schema 4 planning requires actual independent endpoint event evidence')
        lead = piece.get('leadInSeconds')
        if not finite(lead) or lead < 0 or any(not finite(note.get('nativeRelease'))
                or not finite(note.get('release')) or abs(note['release']-(note['nativeRelease']+lead)) > 1e-8
                for note in notes.values()):
            raise ValueError('Schema 4 requires the unique native plan release; exporter-only physical shortening cannot be promoted')
        tracks = validate_mechanical_tracks(report, notes, MECHANICAL_CONTRACT)
        seen = set(notes)
    else:
        if piece.get('performanceSchemaVersion') == 2:
            raise ValueError('Canonical physical ownership requires schema 4 independent mechanical events')
        seen, seen_hands, tracks = set(), set(), []
        for track in report['wristTracks']:
            hand = track['hand']
            if hand not in ('left', 'right') or hand in seen_hands:
                raise ValueError('Wrist tracks must identify each hand once')
            seen_hands.add(hand)
            poses, previous_time = [], -math.inf
            for pose in track['poses']:
                time, position, ids = pose['time'], pose['position'], pose['occurrenceIDs']
                if not finite(time) or time <= previous_time or len(position) != 3 or not all(map(finite, position)):
                    raise ValueError('Wrist poses must have finite positions and strictly increasing times')
                if not ids or len(set(ids)) != len(ids):
                    raise ValueError('Each onset pose must name unique new occurrences')
                for occurrence in ids:
                    note = notes.get(occurrence)
                    if note is None or occurrence in seen or note['hand'] != hand or abs(note['time'] - time) > 1e-8:
                        raise ValueError(f'Mismatched motion occurrence: {occurrence}')
                    seen.add(occurrence)
                poses.append({'sourceTime': time, 'position': position, 'occurrenceIDs': ids})
                previous_time = time
            tracks.append({'hand': hand, 'poses': poses})
        if seen != set(notes):
            raise ValueError('Motion evidence does not cover the complete performance')
        phases = validate_wrist_phases(report, notes)
        for track in tracks:
            for pose in track['poses']:
                pose.update(phases[(track['hand'], pose['sourceTime'])])
    result = {
        'schemaVersion': 4 if mechanical else 3, 'evidenceKind': evidence_kind,
        'motionContract': MECHANICAL_CONTRACT if mechanical else MOTION_CONTRACT,
        'performanceSource': {'path': str(piece_path), 'sha256': digest(piece_bytes)},
        'sourceReportSHA256': digest(report_bytes),
        **({'endpointSource': {'path': str(endpoint_path), 'sha256': digest(endpoint_bytes)}}
           if evidence_kind == 'endpoints' else {}),
        'hashes': report['hashes'], 'inputPaths': input_paths, 'tracks': tracks,
        'scope': ('Measured independent attack/release event poses, actual contact depths and quintic wrist/finger derivative bounds. Full runtime and performance acceptance remain separate.' if mechanical else
                  'Measured legacy up/down wrist endpoints. Asynchronous releases and continuous motion remain unsupported by this contract.'),
    }
    if report_path.read_bytes() != report_bytes or any(path.read_bytes() != data for path, data in snapshots.items()):
        raise ValueError('An input changed while preparing constraints')
    # Keep historical experiment evidence; only the established production output can be replaced.
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=output.parent, delete=False) as file:
            temporary = Path(file.name)
            file.write(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True) + '\n')
        temporary.replace(output)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)
    print(json.dumps({'output': str(output), 'notes': len(seen),
                      'performanceSHA256': result['performanceSource']['sha256'],
                      'sha256': digest(output.read_bytes())}, indent=2))


if __name__ == '__main__':
    main()
