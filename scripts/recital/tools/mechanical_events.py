"""Strict schema-4 mechanical-event contracts shared by the offline snapshot CLI."""
import math
import re

KINDS = ('attack-start', 'attack-end', 'release-start', 'release-end')
SOURCE_KEYS = {
    'src/scene/motion.ts', 'src/scene/handContact.ts', 'src/scene/handSelfContact.ts', 'src/scene/handSurfaces.ts', 'src/scene/expression.ts',
    'src/scene/pianoCollision.ts', 'tools/r1-assets/review-motion.ts',
    'tools/r1-assets/hand-frame-review.ts', 'tools/r1-assets/piano-surface-review.ts',
    'tools/r1-assets/glb-for-review.ts',
}


def finite(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def vector(value, count):
    return isinstance(value, list) and len(value) == count and all(map(finite, value))


def quaternion(value):
    return vector(value, 4) and abs(sum(v * v for v in value) - 1) <= 1e-5


def angular_travel(first, last):
    # Exact peak of Three's normalized lerp / slerp path, including tolerated norm error.
    a, b = sum(v * v for v in first), sum(v * v for v in last)
    dot = abs(sum(x * y for x, y in zip(first, last)))
    ax, ay, az, aw = (v/math.sqrt(a) for v in first)
    bx, by, bz, bw = (v/math.sqrt(b) for v in last)
    dx = -ax*bw + aw*bx - ay*bz + az*by
    dy = -ay*bw + aw*by - az*bx + ax*bz
    dz = -az*bw + aw*bz - ax*by + ay*bx
    dw = aw*bw + ax*bx + ay*by + az*bz
    angle = 2 * math.atan2(math.hypot(dx, dy, dz), abs(dw))
    if dot >= .9995:
        d = a + b - 2 * dot
        u = max(0, min(1, (a - dot) / d)) if d > 0 else 0
        minimum = a * (1-u)**2 + 2 * dot * u * (1-u) + b * u*u
        return 2 * math.sqrt(a*b) * math.sin(angle/2) / minimum
    theta = math.acos(dot)
    sine = math.sin(theta)
    c = (b + dot*dot*(a-2)) / (sine*sine)
    cross = dot*(1-a) / sine
    u_angle = (math.atan2(2*cross, a-c) + math.pi) / 2
    minimum = min(a, b)
    if u_angle <= theta:
        minimum = min(minimum, (a+c-math.hypot(a-c, 2*cross))/2)
    return 2*theta*math.sqrt(a*b)*math.sin(angle/2)/(sine*minimum)


def finger_bounds(number, left, first, last):
    dc, dz, db = (last[i] - first[i] for i in range(3))
    if not all(map(finite, (dc, dz, db, dc*dc+dz*dz+db*db))):
        return [math.inf]*3
    cuts = [0, 1]

    def limits(u):
        b, sign = first[2] + db*u, -1 if left else 1
        opening = .5 - .5*max(0, sign*b)
        slope = -.5*sign*db if sign*b > 0 else 0
        return (-opening if left else -.4, .4 if left else opening,
                -slope if left else 0, 0 if left else slope)

    if number == 1 and db:
        zero = -first[2]/db
        if 0 < zero < 1:
            cuts.append(zero)
    cuts.sort()
    if number == 1:
        initial = cuts[:]
        for begin, end in zip(initial, initial[1:]):
            middle = (begin+end)/2
            low, high, low_slope, high_slope = limits(middle)
            for value, slope in ((low, low_slope), (high, high_slope)):
                if dz != slope:
                    crossing = (value-slope*middle-first[1])/(dz-slope)
                    if begin+1e-12 < crossing < end-1e-12:
                        cuts.append(crossing)
    cuts = sorted(set(cuts))
    maximum = 0
    for begin, end in zip(cuts, cuts[1:]):
        middle = (begin+end)/2
        low, high, low_slope, high_slope = limits(middle)
        z = first[1]+dz*middle
        da = dz if number != 1 else low_slope if z < low else high_slope if z > high else dz
        low, high = sorted((first[2]+db*begin, first[2]+db*end))
        sines = [math.sin(low), math.sin(high)]
        # At most two extremum families are needed, even for malformed very large parameters.
        for extremum, value in ((math.pi/2, 1), (-math.pi/2, -1)):
            k = math.ceil((low-extremum)/(2*math.pi))
            if extremum+2*math.pi*k <= high:
                sines.append(value)
        squared, coupling = da*da+db*db+dc*dc, 2*da*dc
        if not finite(squared) or not finite(coupling):
            return [math.inf]*3
        maximum = max(maximum, *(math.sqrt(max(0, squared-coupling*s)) for s in sines))
    return [maximum, abs(last[3]-first[3]), abs(last[4]-first[4])]


def smooth(value):
    return value**3 * (10 + value * (-15 + 6 * value))


def depth(note, time):
    if time < note['attackStart'] or time >= note['releaseEnd']:
        return 0
    if time < note['time']:
        return smooth((time-note['attackStart'])/(note['time']-note['attackStart']))
    if time <= note['release']:
        return 1
    return 1-smooth((time-note['release'])/(note['releaseEnd']-note['release']))


def event_pairs(events):
    if not isinstance(events, list) or any(not isinstance(event, dict) or set(event) != {'kind', 'occurrenceID'}
            or event['kind'] not in KINDS or not isinstance(event['occurrenceID'], str) for event in events):
        raise ValueError('Mechanical events must name an exact kind and occurrence')
    pairs = [(event['kind'], event['occurrenceID']) for event in events]
    if len(set(pairs)) != len(pairs):
        raise ValueError('Mechanical event identities must be unique')
    return set(pairs)


def validate_performance_schema(piece):
    """Check the wire identity; musical interpretation remains owned by the native plan."""
    source = piece.get('source', {})
    if not isinstance(source, dict):
        raise ValueError('Performance source must be an object')
    version = piece.get('performanceSchemaVersion')
    fields = ('attackEventID', 'attackEventIDs', 'owners', 'handSourceEventID', 'rearmForEventID', 'physicalProvenance')
    legacy = ('writtenOnTick', 'writtenOffTick', 'writtenPitch', 'timingProvenance', 'velocityResolution')
    notes = piece.get('notes')
    if not isinstance(notes, list) or not notes or any(not isinstance(n, dict) for n in notes):
        raise ValueError('Performance must contain complete note objects')
    if version is None:
        if ('performanceSchemaVersion' in piece or 'logicalNotes' in piece
                or 'physicalKeyPlanSchemaVersion' in source or 'jointPlanning' in source
                or source.get('interpretationProfile') not in (None, 'generic-score-v1')
                or any(any(key in n for key in fields) for n in notes)):
            raise ValueError('Legacy performance cannot consume canonical physical ownership')
        return
    logical = piece.get('logicalNotes')
    if (type(version) is not int or version != 2
            or type(source.get('physicalKeyPlanSchemaVersion')) is not int
            or source['physicalKeyPlanSchemaVersion'] != 3
            or source.get('interpretationProfile') != 'r1-piano-physical-ownership-v6'
            or not isinstance(source.get('nativePlanID'), str)
            or not source['nativePlanID'].endswith('|r1-piano-physical-ownership-v6')
            or not isinstance(logical, list) or not logical):
        raise ValueError('Performance schema 2 requires the complete canonical physical plan and logical notes')
    planning = source.get('jointPlanning')
    if not isinstance(planning, dict):
        raise ValueError('Canonical performance requires explicit Core joint-planning inputs')
    search, motion = planning.get('search'), planning.get('motionLimits')
    keyboard = planning.get('keyboardSHA256')
    if (planning.get('algorithmID') != 'r1-bimanual-fingering-v1'
            or not isinstance(keyboard, str) or len(keyboard) != 64 or any(c not in '0123456789abcdef' for c in keyboard)
            or not isinstance(source.get('handAllocation'), dict)
            or source['handAllocation'].get('keyboardSHA256') != keyboard
            or not finite(planning.get('leadInSeconds')) or planning['leadInSeconds'] != piece.get('leadInSeconds')
            or planning['leadInSeconds'] < .035
            or planning.get('mechanicalTiming') != {'attackSeconds': .035, 'releaseSeconds': .045}
            or motion != {'maximumHandSpanMeters': .2}
            or not isinstance(search, dict)
            or any(type(search.get(key)) is not int for key in ('maximumStates', 'maximumStatesPerHandConfiguration',
                                                               'maximumCandidates', 'maximumTransitions'))
            or not 1 <= search['maximumStates'] <= 1024
            or not 1 <= search['maximumStatesPerHandConfiguration'] <= search['maximumStates']
            or not 1 <= search['maximumCandidates'] <= search['maximumStates']
            or not 1 <= search['maximumTransitions'] <= 50_000_000
            or not finite(search.get('changedHeuristicHandCost')) or search['changedHeuristicHandCost'] < 0
            or type(planning.get('candidateIndex')) is not int
            or not 0 <= planning['candidateIndex'] < search['maximumCandidates']):
        raise ValueError('Canonical joint-planning identity or immutable mechanical constraints differ')
    exploration = search.get('explorationOccurrenceIDs')
    if (not isinstance(exploration, list) or len(exploration) > 32
            or any(not isinstance(value, str) or not value for value in exploration)
            or len(set(exploration)) != len(exploration)
            or not set(exploration).issubset({note.get('id') for note in notes})):
        raise ValueError('Joint exploration must name existing physical occurrences')
    by_id, logical_keys = {}, {}
    for event in logical:
        required = ('id', 'sourceNoteID', 'performedNoteID', 'contributingSourceNoteIDs',
                    'contributingPerformedNoteIDs', 'purpose', 'writtenOnTick', 'writtenOffTick',
                    'performedOnTick', 'performedOffTick', 'midiNote', 'velocityResolution',
                    'staff', 'voice', 'handAssignment', 'fingerings', 'timingProvenance')
        if (not isinstance(event, dict) or not set(required).issubset(event)
                or any(not isinstance(event[k], str) or not event[k] for k in ('id', 'sourceNoteID', 'performedNoteID'))
                or event['id'] in by_id or event['purpose'] not in ('source', 'ornament', 'tremolo', 'glissando')
                or any(type(event[k]) is not int for k in ('writtenOnTick', 'writtenOffTick', 'performedOnTick',
                                                           'performedOffTick', 'midiNote', 'staff', 'voice'))
                or not 0 <= event['writtenOnTick'] <= event['writtenOffTick']
                or not 0 <= event['performedOnTick'] < event['performedOffTick']
                or not 21 <= event['midiNote'] <= 108
                or not isinstance(event['velocityResolution'], dict)
                or type(event['velocityResolution'].get('velocity')) is not int
                or not 1 <= event['velocityResolution']['velocity'] <= 127
                or not isinstance(event['handAssignment'], dict)
                or event['handAssignment'].get('hand') not in ('left', 'right', 'unknown')
                or event['handAssignment'].get('provenance') not in ('score', 'user', 'teacher', 'heuristic', 'unresolved')
                or 'confidence' in event['handAssignment'] and (not finite(event['handAssignment']['confidence'])
                    or not 0 <= event['handAssignment']['confidence'] <= 1)
                or not isinstance(event['fingerings'], list)
                or any(not isinstance(f, dict) or not isinstance(f.get('text'), str)
                    or f.get('provenance') not in ('score', 'user', 'teacher') for f in event['fingerings'])
                or not isinstance(event['timingProvenance'], list)):
            raise ValueError('Canonical logical note facts are missing, duplicated or malformed')
        for key in ('contributingSourceNoteIDs', 'contributingPerformedNoteIDs'):
            values = event[key]
            if not isinstance(values, list) or not values or any(not isinstance(v, str) or not v for v in values):
                raise ValueError('Logical note contributors must retain complete source identities')
        by_id[event['id']] = event
        logical_keys.setdefault(event['midiNote'], []).append(event)
    physical_ids = [n.get('id') for n in notes]
    if (any(not isinstance(identity, str) or not identity for identity in physical_ids)
            or len(set(physical_ids)) != len(notes) or not set(physical_ids).issubset(by_id)):
        raise ValueError('Canonical physical stroke representatives must be unique logical attacks')
    lead = piece.get('leadInSeconds')
    if not finite(lead) or lead < 0:
        raise ValueError('Canonical physical timing needs a finite nonnegative lead-in')
    keys, owned, attack_partition = {}, {}, []
    for note in notes:
        event = by_id[note['id']]
        attacks = note.get('attackEventIDs')
        expected_attacks = [owner for owner in logical_keys[event['midiNote']]
                            if owner['performedOnTick'] == event['performedOnTick']]
        if (not isinstance(attacks, list) or not attacks
                or any(not isinstance(identity, str) or not identity for identity in attacks)
                or len(set(attacks)) != len(attacks) or note['id'] not in attacks
                or set(attacks) != {owner['id'] for owner in expected_attacks}):
            raise ValueError('Canonical physical attacks must name the complete simultaneous same-key group')
        attack_partition.extend(attacks)
        velocity = max(owner['velocityResolution']['velocity'] for owner in expected_attacks)
        if event['velocityResolution']['velocity'] != velocity:
            raise ValueError('Canonical physical representative must retain the maximum source velocity')
        provenance_rows = note.get('physicalProvenance')
        if not isinstance(provenance_rows, list):
            raise ValueError('Canonical physical provenance must be present')
        if len(attacks) > 1 and not any(isinstance(provenance, dict)
                and provenance.get('kind') == 'interpretationProfile'
                and provenance.get('sourceIdentity') == note['id']
                and provenance.get('detail') ==
                    'shared-unison-attack:r1-piano-physical-ownership-v6;velocity=maximum-source'
                for provenance in provenance_rows):
            raise ValueError('Canonical shared-unison attack provenance is missing')
        values = ('time', 'release', 'nativeTime', 'nativeRelease', 'physicalRelease', 'duration', 'soundOff', 'velocity',
                  'attackStart', 'releaseEnd')
        if (note.get('attackEventID') != note['id'] or note.get('occurrenceID') != note['id']
                or note.get('sourceID') != event['sourceNoteID'] or note.get('midi') != event['midiNote']
                or note.get('staff') != event['staff'] or note.get('voice') != event['voice']
                or any(type(note.get(key)) is not int for key in ('tick', 'offTick', 'midi', 'staff', 'voice'))
                or note['tick'] != event['performedOnTick'] or not note['tick'] < note['offTick']
                or any(key in note for key in legacy) or not isinstance(note.get('physicalProvenance'), list)
                or not all(finite(note.get(key)) for key in values)
                or not 0 <= note['nativeTime'] < note['nativeRelease']
                or abs(note['time']-(note['nativeTime']+lead)) > 1e-8
                or abs(note['release']-(note['nativeRelease']+lead)) > 1e-8
                or not 0 <= note['attackStart'] < note['time'] < note['release'] < note['releaseEnd']
                or abs(note['physicalRelease']-note['release']) > 1e-8
                or abs(note['duration']-(note['release']-note['time'])) > 1e-8
                or abs(note['velocity']-velocity/127) > 1e-8
                or note['soundOff'] < note['release'] or note.get('releaseSource') != 'native-physical-key-plan'):
            raise ValueError('Canonical physical stroke differs from its logical attack or native timing')
        assignment, performed = note.get('sourceHandAssignment'), note.get('performanceHandAssignment')
        if (not isinstance(assignment, dict) or assignment.get('hand') not in ('left', 'right')
                or assignment.get('provenance') not in ('score', 'user', 'teacher', 'heuristic', 'unresolved')
                or 'confidence' in assignment and (not finite(assignment['confidence']) or not 0 <= assignment['confidence'] <= 1)
                or note.get('hand') not in ('left', 'right')
                or performed != (assignment if assignment['hand'] == note['hand']
                                 else {'hand': note['hand'], 'provenance': 'heuristic'})
                or assignment['provenance'] in ('score', 'user', 'teacher') and assignment['hand'] != note['hand']
                or note.get('handAssignmentReason') != 'native-joint-hand-fingering'
                or type(note.get('finger')) is not int or not 1 <= note['finger'] <= 5
                or not any(isinstance(row, dict) and row.get('kind') == 'interpretationProfile'
                    and row.get('sourceIdentity') == note['id']
                    and row.get('detail') == 'joint-hand-fingering:' + planning['algorithmID']
                    for row in provenance_rows)):
            raise ValueError('Canonical physical hand ownership cannot be changed outside the native plan')
        expected = {owner['id']: (max(note['tick'], owner['performedOnTick']), min(note['offTick'], owner['performedOffTick']))
                    for owner in logical_keys[note['midi']]
                    if max(note['tick'], owner['performedOnTick']) < min(note['offTick'], owner['performedOffTick'])}
        owners = note.get('owners')
        if (not isinstance(owners, list) or not owners or any(not isinstance(o, dict)
                or set(o) != {'noteEventID', 'startTick', 'endTick'}
                or not isinstance(o['noteEventID'], str) or type(o['startTick']) is not int
                or type(o['endTick']) is not int for o in owners)):
            raise ValueError('Canonical physical owners must name exact logical intervals')
        actual = {o['noteEventID']: (o['startTick'], o['endTick']) for o in owners}
        hand_source = note.get('handSourceEventID')
        if (len(actual) != len(owners) or actual != expected or max(o['endTick'] for o in owners) != note['offTick']
                or not isinstance(hand_source, str) or hand_source not in actual
                or not actual[hand_source][0] <= note['tick'] < actual[hand_source][1]):
            raise ValueError('Canonical physical owner intersections or active hand source differ')
        manual = []
        for owner in owners:
            logical_owner = by_id[owner['noteEventID']]
            hard = logical_owner['handAssignment']
            if hard.get('provenance') in ('score', 'user', 'teacher') and hard.get('hand') not in ('unknown', note['hand']):
                raise ValueError('Core performance cannot change a hard logical owner hand')
            for fingering in logical_owner['fingerings']:
                if not isinstance(fingering, dict) or not isinstance(fingering.get('text'), str):
                    raise ValueError('Logical source fingering is malformed')
                if not fingering['text']:
                    continue
                manual.append(fingering)
                if (not re.fullmatch(r'[+-]?[0-9]+', fingering['text'])
                        or int(fingering['text']) != note['finger']
                        or fingering.get('hand') not in ({'unspecified': {}}, {note['hand']: {}})
                        or fingering.get('substitution') not in ({'unspecified': {}}, {'disabled': {}})
                        or fingering.get('alternate') not in ({'unspecified': {}}, {'disabled': {}})):
                    raise ValueError('Core performance cannot change a hard logical source fingering')
            owned.setdefault(owner['noteEventID'], []).append((note, owner))
        if note.get('fingeringSource') != ('score' if manual else 'planned'):
            raise ValueError('Selected performance fingering must retain its separate source identity')
        keys.setdefault(note['midi'], []).append(note)
    timing = planning['mechanicalTiming']
    rearm_duration = timing['attackSeconds'] + timing['releaseSeconds']
    for members in keys.values():
        ordered = sorted(members, key=lambda note: (note['time'], note['id']))
        for index, note in enumerate(ordered):
            attack_start, release_end = note['time'] - timing['attackSeconds'], note['release'] + timing['releaseSeconds']
            if index:
                previous = ordered[index-1]
                gap = note['time'] - previous['release']
                if gap <= 0:
                    raise ValueError('Canonical same-key strokes need a positive native rearm interval')
                if gap < rearm_duration:
                    attack_start = max(attack_start, previous['release'] + gap * timing['releaseSeconds'] / rearm_duration)
            if index+1 < len(ordered):
                gap = ordered[index+1]['time'] - note['release']
                if gap <= 0:
                    raise ValueError('Canonical same-key strokes need a positive native rearm interval')
                if gap < rearm_duration:
                    release_end = min(release_end, note['release'] + gap * timing['releaseSeconds'] / rearm_duration)
            if abs(note['attackStart']-attack_start) > 1e-8 or abs(note['releaseEnd']-release_end) > 1e-8:
                raise ValueError('Canonical physical gates differ from the native mechanical timeline')
    expected_events({note['id']: note for note in notes})
    if len(attack_partition) != len(by_id) or set(attack_partition) != set(by_id):
        raise ValueError('Canonical physical attack groups must partition every logical attack exactly once')
    for members in keys.values():
        ordered = sorted(members, key=lambda n: (n['tick'], n['id']))
        for index, note in enumerate(ordered):
            following = ordered[index+1] if index+1 < len(ordered) else None
            if following and note['offTick'] >= following['tick']:
                raise ValueError('Canonical same-key strokes need a positive native rearm interval')
            if 'rearmForEventID' in note and (following is None or note['rearmForEventID'] != following['id']):
                raise ValueError('Canonical rearm must name the immediately following same-key attack')
    for event in logical:
        spans = sorted(owned.get(event['id'], []), key=lambda pair: pair[1]['startTick'])
        if (not spans or spans[0][1]['startTick'] != event['performedOnTick']
                or spans[-1][1]['endTick'] != event['performedOffTick']):
            raise ValueError('Canonical logical owner endpoints are incomplete')
        for (before, first), (after, second) in zip(spans, spans[1:]):
            if (first['endTick'] > second['startTick'] or first['endTick'] < second['startTick']
                    and before.get('rearmForEventID') != after['id']):
                raise ValueError('Canonical logical ownership has an unexplained gap or overlap')


def expected_events(notes):
    for note in notes.values():
        if (note.get('occurrenceID') != note.get('id') or note.get('hand') not in ('left', 'right')
                or type(note.get('finger')) is not int or not 1 <= note['finger'] <= 5
                or type(note.get('midi')) is not int or not 21 <= note['midi'] <= 108
                or not all(finite(note.get(key)) for key in ('attackStart', 'time', 'release', 'releaseEnd'))
                or not 0 <= note['attackStart'] < note['time'] < note['release'] < note['releaseEnd']):
            raise ValueError('Schema 4 requires explicit positive per-note mechanical gates and resolved fingers')
    resources = {}
    for note in notes.values():
        for resource in (('key', note['midi']), ('finger', note['hand'], note['finger'])):
            resources.setdefault(resource, []).append(note)
    for resource, members in resources.items():
        ordered = sorted(members, key=lambda n: (n['attackStart'], n['id']))
        for before, after in zip(ordered, ordered[1:]):
            if before['releaseEnd'] > after['attackStart']:
                raise ValueError('Mechanical finger/key occupancy overlaps')
            if (resource[0] == 'finger' and before['releaseEnd'] == after['attackStart']
                    and before['midi'] != after['midi']):
                raise ValueError('A finger cannot relocate to another key in zero time')
    result = {}
    for hand in ('left', 'right'):
        events = {}
        hand_notes = [note for note in notes.values() if note['hand'] == hand]
        for note in hand_notes:
            for kind, key in zip(KINDS, ('attackStart', 'time', 'release', 'releaseEnd')):
                events.setdefault(note[key], []).append({'kind': kind, 'occurrenceID': note['id']})
        if not events:
            events[0] = []
        result[hand], occupied = {}, set()
        for time, items in sorted(events.items()):
            releasing = {event['occurrenceID'] for event in items if event['kind'] == 'release-end'}
            occupied.difference_update(releasing)
            occupied.update(event['occurrenceID'] for event in items if event['kind'] == 'attack-start')
            if len(occupied) > 5:
                raise ValueError('Mechanical occupancy exceeds five fingers')
            result[hand][time] = {
                'time': time,
                'events': sorted(items, key=lambda e: (e['occurrenceID'], KINDS.index(e['kind']))),
                'occupiedIDs': sorted(occupied), 'contactIDs': sorted(occupied | releasing),
            }
    return result


def unique_ids(value, expected, label):
    if not isinstance(value, list) or any(not isinstance(v, str) for v in value) or len(set(value)) != len(value) or set(value) != set(expected):
        raise ValueError('Mechanical event has incomplete or duplicated ' + label)


def validate_tracks(report, notes, contract):
    if not SOURCE_KEYS.issubset(report['hashes']):
        raise ValueError('Mechanical evidence must identify the actual solver and surface-review sources')
    validation = report.get('endpointValidation', {})
    limits = {'capGap': .5, 'targetSurface': .5, 'penetration': .5, 'wrist': .05}
    if (validation.get('motionContract') != contract or validation.get('kind') != 'actual-glb-mechanical-events'
            or validation.get('scope') != 'paired-planned-wrists' or validation.get('thresholdsMM') != limits):
        raise ValueError('Schema 4 requires the actual paired GLB mechanical-event surface contract')
    if type(validation.get('failureCount')) is not int or validation['failureCount'] != 0:
        raise ValueError('Mechanical event validation reports unresolved failures')
    for name in ('eventMotionFailures',):
        if type(validation.get(name)) is not list or validation[name]:
            raise ValueError('Mechanical event validation requires an empty failure list: ' + name)
    expected = expected_events(notes)
    tracks = report.get('wristTracks', [])
    if len(tracks) != 2 or {track.get('hand') for track in tracks} != {'left', 'right'}:
        raise ValueError('Schema 4 requires one complete track for each hand')
    recorded = {}
    for track in tracks:
        hand, samples = track['hand'], track.get('samples')
        if not isinstance(samples, list) or len(samples) != len(expected[hand]):
            raise ValueError('Mechanical tracks must contain every independent attack and release event')
        previous = -math.inf
        for sample in samples:
            time = sample.get('time')
            if not finite(time) or time <= previous or time not in expected[hand]:
                raise ValueError('Mechanical sample times must be exact and increasing')
            recorded[(hand, time)] = sample
            previous = time
    rows = validation.get('rows')
    if not isinstance(rows, list) or len(rows) != len(recorded):
        raise ValueError('Actual surface rows must cover every event of both hands')
    seen, result = set(), {'left': [], 'right': []}
    for row in rows:
        key = (row.get('hand'), row.get('time'))
        if not finite(row.get('time')) or key not in recorded or key in seen:
            raise ValueError('Unknown or duplicated actual mechanical event')
        seen.add(key)
        hand, time = key
        event, sample = expected[hand][time], recorded[key]
        for value in (row, sample):
            if event_pairs(value.get('events')) != event_pairs(event['events']):
                raise ValueError('Mechanical event identities differ from the exact input')
            unique_ids(value.get('occupiedIDs'), event['occupiedIDs'], 'occupiedIDs')
            unique_ids(value.get('contactIDs'), event['contactIDs'], 'contactIDs')
        contacts = row.get('contacts')
        if not isinstance(contacts, list) or len(contacts) != len(event['contactIDs']):
            raise ValueError('Actual surface evidence must include every held and release-end contact')
        unique_ids([contact.get('id') for contact in contacts], event['contactIDs'], 'surface contacts')
        compact = []
        by_finger = {}
        for contact in contacts:
            note = notes[contact['id']]
            value = depth(note, time)
            if (type(contact.get('midi')) is not int or type(contact.get('finger')) is not int
                    or contact['midi'] != note['midi'] or contact['finger'] != note['finger']
                    or not finite(contact.get('depth')) or not 0 <= contact['depth'] <= 1
                    or abs(contact['depth']-value) > 1e-8):
                raise ValueError('Mechanical contact MIDI/finger/depth differs from the actual key gate')
            gap, surface = contact.get('capGapMM'), contact.get('targetSurfaceMM')
            if not finite(gap) or abs(gap) > limits['capGap'] or not finite(surface) or not 0 <= surface <= limits['targetSurface']:
                raise ValueError('Mechanical event lacks a valid actual volar surface contact')
            compact.append({'id': note['id'], 'midi': note['midi'], 'finger': note['finger'], 'depth': contact['depth']})
            by_finger.setdefault(note['finger'], []).append(note)
        pairs = event_pairs(event['events'])
        for members in by_finger.values():
            if len(members) <= 1:
                continue
            if (len(members) != 2 or len({n['midi'] for n in members}) != 1
                    or any(depth(n, time) != 0 for n in members)
                    or sum(('release-end', n['id']) in pairs for n in members) != 1
                    or sum(('attack-start', n['id']) in pairs for n in members) != 1):
                raise ValueError('Only a same-finger same-key zero-depth boundary may share a geometric witness')
        for name, limit in (('wristResidualMM', limits['wrist']),
                            ('maxPositivePenetrationMM', limits['penetration']),
                            ('maxSurfaceWitnessDepthMM', limits['penetration'])):
            if not finite(row.get(name)) or not 0 <= row[name] <= limit:
                raise ValueError('Mechanical event exceeds the actual GLB limit: ' + name)
        for name in ('unresolvedSurfaceTriangles', 'fingerIntersectionPairs'):
            if type(row.get(name)) is not int or row[name] != 0:
                raise ValueError('Mechanical event has unresolved surface geometry: ' + name)
        position, rotation = row.get('actualWrist'), row.get('actualRotation')
        parameters = row.get('fingerParameters')
        if not vector(position, 3) or not quaternion(rotation) or not vector(parameters, 25):
            raise ValueError('Actual mechanical wrist and finger parameters must be finite and complete')
        if (not vector(sample.get('position'), 3) or not quaternion(sample.get('rotation'))
                or not vector(sample.get('fingerParameters'), 25)
                or any(abs(a-b) > 1e-8 for a, b in zip(position, sample['position']))
                or min(max(abs(a-b) for a, b in zip(rotation, sample['rotation'])),
                       max(abs(a+b) for a, b in zip(rotation, sample['rotation']))) > 1e-8
                or any(abs(a-b) > 1e-8 for a, b in zip(parameters, sample['fingerParameters']))):
            raise ValueError('Mechanical track differs from the actual GLB event pose')
        sample_contacts = sample.get('contacts')
        if not isinstance(sample_contacts, list) or len(sample_contacts) != len(compact):
            raise ValueError('Mechanical track contact depths are missing')
        by_id = {contact['id']: contact for contact in compact}
        unique_ids([contact.get('id') for contact in sample_contacts], event['contactIDs'], 'track contacts')
        for contact in sample_contacts:
            actual = by_id[contact['id']]
            if any(type(contact.get(name)) is not int or contact[name] != actual[name] for name in ('midi', 'finger')) or not finite(contact.get('depth')) or abs(contact['depth']-actual['depth']) > 1e-8:
                raise ValueError('Mechanical track contact depth differs from its actual surface row')
        result[hand].append({**event, 'position': position, 'rotation': rotation,
                             'fingerParameters': parameters, 'contacts': sorted(compact, key=lambda c: c['id'])})
    output = []
    for hand in ('left', 'right'):
        samples = sorted(result[hand], key=lambda s: s['time'])
        for before, after in zip(samples, samples[1:]):
            dt = after['time']-before['time']
            delta = [b-a for a, b in zip(before['position'], after['position'])]
            distance = math.dist(before['position'], after['position'])
            lift = min(.028, .15*distance) if not before['occupiedIDs'] else 0
            linear = math.hypot(delta[0], delta[2], abs(delta[1])+math.pi*lift)
            angular = angular_travel(before['rotation'], after['rotation'])
            fingers = max(value for i in range(5) for value in finger_bounds(i+1, hand == 'left',
                before['fingerParameters'][i*5:i*5+5], after['fingerParameters'][i*5:i*5+5]))
            scale = contract['quinticPeakFactor']*contract['maximumPlaybackRate']/dt
            if (not all(map(finite, (linear, angular, fingers))) or linear*scale > contract['maximumLinearMetersPerSecond']+1e-8
                    or angular*scale > contract['maximumAngularRadiansPerSecond']+1e-8
                    or fingers*scale > contract['maximumFingerAngularRadiansPerSecond']+1e-8):
                raise ValueError('Measured mechanical event segment exceeds wrist/finger wall-speed limits')
        output.append({'hand': hand, 'samples': samples})
    return output
