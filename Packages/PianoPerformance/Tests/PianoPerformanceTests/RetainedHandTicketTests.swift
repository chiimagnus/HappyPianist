import CryptoKit
import Foundation
import MusicCore
import PianoPerformance
import ScorePerformance
import Testing

func handTicketGeometry() throws -> (Data, String) {
    let keys: [[String: Any]] = (21...108).map { midi in
        let x = Double(midi - 60) * 0.014
        return ["midi":midi,"black":[1,3,6,8,10].contains(midi % 12),"x":x,"width":0.009,
                "pivot":[x,0,0],"rotationAxis":[1,0,0]]
    }
    let bytes = try JSONSerialization.data(withJSONObject:[
        "version":1, "units":"metres","upAxis":"Y","pianistDirection":"+Z","keys":keys],options:[.sortedKeys])
    return (bytes,SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined())
}

@Test
func retainedHandTicketRejectsAllExplicitCoOwners() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let (bytes,hash) = try handTicketGeometry()
    for provenance in [ScoreHandAssignmentProvenance.heuristic,.score,.user,.teacher] {
        let source = handTicketUnison(provenance)
        let cfg = PianoPerformancePlanningConfiguration(keyboardSHA256:hash)
        let req = try PianoPerformancePlanningRequest(configuration:cfg,keyboardGeometryBytes:bytes)
        let basis = try Owner.prepare(source,request:req)
        let original = try #require(basis.physicalKeyPlan?.strokes.first)
        let scope = [original.id.description]
        #expect(original.owners.count == 2)
        if provenance == .heuristic {
            let chosen = try Owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:scope)
            #expect(Set(chosen.compactMap{$0.physicalKeyPlan?.strokes.first?.handAssignment.hand}) == [.left,.right])
            for plan in chosen {
                #expect(plan.physicalKeyPlan?.strokes.first?.owners == original.owners)
                let c = try #require(plan.physicalKeyPlan?.planning?.configuration)
                #expect(try Owner.prepare(source,request:.init(configuration:c,keyboardGeometryBytes:bytes)) == plan)
            }
            #expect(throws: PianoPerformancePlanningFailure.self) {
                let unknown = original.owners[1].noteEventID.description
                _ = try Owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:[unknown])
            }
        } else {
            #expect(throws: PianoPerformancePlanningFailure.self) {
                _ = try Owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:scope)
            }
        }
    }
}
@Test
func retainedHandTicketRejectsIncompleteOrNonCanonicalVersionedMetadata() throws {
    let (bytes, hash) = try handTicketGeometry()
    let source = handTicketUnison(.heuristic)
    let owner = PianoPerformancePlanPreparation.self
    let v2 = PianoPerformancePlanningConfiguration(keyboardSHA256:hash)
    let basis = try owner.prepare(source,request:.init(configuration:v2,keyboardGeometryBytes:bytes))
    let id = try #require(basis.physicalKeyPlan?.strokes.first?.id.description)
    let plans = try owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:[id])
    let chosen = try #require(plans.first?.physicalKeyPlan?.planning?.configuration)
    let data = try JSONEncoder().encode(chosen)
    let json = try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
    for keys in [[""], [], ["z","a"], [id,id], ["never-authorized-occurrence"]] {
        var t = json
        var search = try #require(t["search"] as? [String:Any])
        search["explorationOccurrenceIDs"] = keys
        t["search"] = search
        let bad = try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self,
                             from:JSONSerialization.data(withJSONObject:t))
        #expect(throws:PianoPerformancePlanningFailure.self) {
            _ = try owner.prepare(source,request:.init(configuration: bad,keyboardGeometryBytes:bytes))
        }
    }
    var missing = json
    missing["retaining"] = nil
    let c = try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self,
                 from:JSONSerialization.data(withJSONObject:missing))
    #expect(!c.isValid)
    #expect(throws:PianoPerformancePlanningFailure.self) {
        _ = try owner.prepare(source,request:.init(configuration:c,keyboardGeometryBytes:bytes))
    }
}

private func handTicketUnison(_ laterProvenance: ScoreHandAssignmentProvenance) -> ScorePerformancePlan {
    let profile = ScorePhysicalKeyPlan.r1PhysicalOwnershipID
    let notes: [ScorePerformanceNoteEvent] = (0...1).map { i in
        let sid = ScoreSourceNoteID(partID:"P1",sourceMeasureIndex:0,sourceMeasureNumberToken:"1",
            staff:1,voice:i+1,sourceOrdinal:i)
        let occ = ScoreNoteOccurrenceID(sourceID:sid,occurrenceIndex:0)
        let end = 480 * (i+1)
        return .init(id:.init(performedNoteID:occ,generatedOrdinal:nil),sourceNoteID:sid,
            performedNoteID:occ,contributingSourceNoteIDs:[sid],contributingPerformedNoteIDs:[occ],
            purpose:.source,writtenOnTick:0,writtenOffTick:end,performedOnTick:0,performedOffTick:end,
            writtenPitch:nil,midiNote:65,velocityResolution:.init(baseVelocity:80,curveVelocity:nil,articulationDelta:0,
                unclampedVelocity:80,velocity:80,usesGenericDynamicBaseline:false),staff:1,voice:i+1,
            handAssignment:.init(hand:.right,provenance:i==0 ? .heuristic : laterProvenance),
            fingerings:[],timingProvenance:[])
    }
    let first = notes[0], ids = notes.map(\.id)
    let stroke = ScorePhysicalKeyStroke(id:first.id,attackEventIDs:ids,midiNote:65,velocity:80,
        onTick:0,physicalReleaseTick:960,
        owners:notes.map { .init(noteEventID:$0.id,startTick:0,endTick:$0.performedOffTick) },
        handAssignment:first.handAssignment,handSourceEventID:first.id,fingerings:[],rearmForEventID:nil,
        provenance:[
            .init(kind:.interpretationProfile,sourceIdentity:first.id.description,
                  detail:"physical-key-stroke:"+profile),
            .init(kind:.interpretationProfile,sourceIdentity:first.id.description,
                  detail:"shared-unison-attack:\(profile);velocity=maximum-source")])
    return .init(id:.init(rawValue:"unison-with-longer-owner|"+profile),sourceScoreIdentity:.init(
            songID:UUID(uuidString:"00000000-0000-0000-0000-000000000001")!,scoreRevision:"unison-only",logicalInstrumentID:"piano"),
        order:.init(requested:.written,applied:.written),resolution:.init(ticksPerQuarter:480),
        noteEvents:notes,tempoEvents:[],controllerEvents:[],annotations:[],approximations:[],
        physicalKeyPlan:.init(interpretationProfileID:profile,strokes:[stroke]))
}
