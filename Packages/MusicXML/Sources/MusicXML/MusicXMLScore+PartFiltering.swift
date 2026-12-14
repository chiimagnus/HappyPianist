import Foundation


extension MusicXMLScore {
    public func filtering(toPartIDs partIDs: Set<String>) -> MusicXMLScore {
        MusicXMLScore(
            ticksPerQuarter: ticksPerQuarter,
            timeDeclarations: timeDeclarations.filter { partIDs.contains($0.partID) },
            source: source,
            scoreVersion: scoreVersion,
            workTitle: workTitle,
            movementTitle: movementTitle,
            composers: composers,
            partMetadata: partMetadata.filter { partIDs.contains($0.partID) },
            partGroupDeclarations: partGroupDeclarations,
            partGroups: partGroups,
            notes: notes.filter { partIDs.contains($0.partID) },
            tempoEvents: tempoEvents.filter { partIDs.contains($0.scope.partID) },
            soundDirectives: soundDirectives.filter { partIDs.contains($0.partID) },
            pedalEvents: pedalEvents.filter { partIDs.contains($0.partID) },
            dynamicEvents: dynamicEvents.filter { partIDs.contains($0.scope.partID) },
            wedgeEvents: wedgeEvents.filter { partIDs.contains($0.scope.partID) },
            fermataEvents: fermataEvents.filter { partIDs.contains($0.scope.partID) },
            timeSignatureEvents: timeSignatureEvents.filter { partIDs.contains($0.scope.partID) },
            keySignatureEvents: keySignatureEvents.filter { partIDs.contains($0.scope.partID) },
            clefEvents: clefEvents.filter { partIDs.contains($0.scope.partID) },
            transposeEvents: transposeEvents.filter { partIDs.contains($0.scope.partID) },
            octaveShiftEvents: octaveShiftEvents.filter { partIDs.contains($0.scope.partID) },
            wordsEvents: wordsEvents.filter { partIDs.contains($0.scope.partID) },
            writtenDirections: writtenDirections.filter { partIDs.contains($0.scope.partID) },
            harmonicNotations: harmonicNotations.filter { partIDs.contains($0.sourceMeasureID.partID) },
            writtenBarlines: writtenBarlines.filter { partIDs.contains($0.sourceMeasureID.partID) },
            writtenAttributes: writtenAttributes.filter { partIDs.contains($0.sourceMeasureID.partID) },
            layoutDefaults: layoutDefaults,
            measureLayouts: measureLayouts.filter { partIDs.contains($0.key.partID) },
            partNames: partNames.filter { partIDs.contains($0.partID) },
            sourceDefaults: sourceDefaults,
            sourceMeasureAttributes: sourceMeasureAttributes.filter { partIDs.contains($0.key.partID) },
            measures: measures.filter { partIDs.contains($0.partID) },
            repeatDirectives: repeatDirectives.filter { partIDs.contains($0.partID) },
            endingDirectives: endingDirectives.filter { partIDs.contains($0.partID) },
            editorialRecords: editorialRecords.filter { $0.sourceMeasureID.map { partIDs.contains($0.partID) } ?? true },
            referenceAttributes: referenceAttributes.filter { partIDs.contains($0.sourceMeasureID.partID) },
            referenceWedgeEvents: referenceWedgeEvents.filter { partIDs.contains($0.scope.partID) },
            referenceFermataEvents: referenceFermataEvents.filter { partIDs.contains($0.scope.partID) }
        )
    }
}
