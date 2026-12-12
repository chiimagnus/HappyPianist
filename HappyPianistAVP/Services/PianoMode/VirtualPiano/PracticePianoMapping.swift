import Foundation
import simd

/// Convert the authored key surfaces to the practice frame: A0 front edge, Y up, +Z toward the player.
/// Geometry identity is independent of where the user places the Volume.
struct PracticePianoMapping {
    private let pianoFromKeyboard: simd_float4x4
    private(set) var keyboard: PianoKeyboardGeometry

    init(geometry: RecitalPianoGeometry) throws {
        guard let a0 = geometry.keys.first, a0.midi == 21, geometry.keys.count == PianoKeyboardTopology.keyCount else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let origin = SIMD3(a0.x, a0.top, a0.front)
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(origin, 1)
        pianoFromKeyboard = transform
        let keys = try geometry.keys.map { key -> PianoKeyGeometry in
            guard key.pivot.count == 3, key.top > key.pivot[1] else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            let size = SIMD3(key.width, key.top - key.pivot[1], key.front - key.back)
            let surface = SIMD3(key.x, key.top, (key.front + key.back) / 2) - origin
            let center = surface - SIMD3(0, size.y / 2, 0)
            return PianoKeyGeometry(
                midiNote: key.midi, kind: key.black ? .black : .white,
                localCenter: center, localSize: size, surfaceLocalY: surface.y,
                hitCenterLocal: center, hitSizeLocal: size, beamFootprintCenterLocal: surface,
                beamFootprintSizeLocal: SIMD2(size.x, size.z)
            )
        }
        keyboard = PianoKeyboardGeometry(frame: KeyboardFrame(worldFromKeyboard: transform), keys: keys)
    }

    mutating func located(in worldFromPiano: simd_float4x4?) -> PianoKeyboardGeometry? {
        guard let worldFromPiano else { return nil }
        let determinant = simd_determinant(worldFromPiano)
        guard determinant.isFinite, determinant > 0,
              (0..<4).allSatisfy({ column in (0..<4).allSatisfy { worldFromPiano[column][$0].isFinite } })
        else { return nil }
        let transform = worldFromPiano * pianoFromKeyboard
        let previous = keyboard.frame.worldFromKeyboard
        // Ignore only sub-millimetre numerical variation, not cumulative movement.
        if (0..<4).contains(where: { simd_distance(transform[$0], previous[$0]) > 0.0001 }) {
            keyboard.frame = KeyboardFrame(worldFromKeyboard: transform)
        }
        return keyboard
    }
}
