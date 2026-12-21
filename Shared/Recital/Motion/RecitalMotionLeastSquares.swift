import simd

struct RecitalMotionLeastSquares<Axes: SIMD> where Axes.Scalar == Double {
    let scales: Axes
    private var normal = [Double](repeating: 0, count: Axes.scalarCount * Axes.scalarCount)
    private var rhs = Axes.zero

    init(scales: Axes) {
        self.scales = scales
    }

    mutating func reset(toward difference: Axes) {
        let count = Axes.scalarCount
        for index in normal.indices {
            normal[index] = 0
        }
        for axis in 0 ..< count {
            normal[axis * (count + 1)] = 1
        }
        rhs = difference / scales
    }

    mutating func add(_ gradient: Axes, _ residual: Double, _ tolerance: Double) {
        let count = Axes.scalarCount
        let weight = 1 / tolerance
        let row = gradient * scales * weight
        for axis in 0 ..< count {
            for column in 0 ... axis {
                normal[axis * count + column] += row[axis] * row[column]
            }
            rhs[axis] += row[axis] * (residual * weight)
        }
    }

    func step(at angles: Axes, lower: Axes, upper: Axes) -> Axes {
        let count = Axes.scalarCount
        var system = normal
        var observations = rhs
        var result = Axes.zero
        for pass in 0 ..< 4 {
            var triangle = system
            var projection = observations
            for axis in (1 ..< count).reversed() {
                let row = axis * count
                let inverse = 1 / triangle[row + axis]
                for column in 0 ..< axis {
                    let factor = triangle[row + column] * inverse
                    for entry in 0 ... column {
                        triangle[column * count + entry] -= triangle[row + entry] * factor
                    }
                    projection[column] -= factor * projection[axis]
                }
            }
            for axis in 0 ..< count {
                var residual = projection[axis]
                for column in 0 ..< axis {
                    residual -= triangle[axis * count + column] * result[column]
                }
                result[axis] = residual / triangle[axis * (count + 1)]
            }
            if pass == 3 { break }
            var capped = false
            for axis in 0 ..< count where system[axis * (count + 1)] > 1 {
                let target = angles[axis] + result[axis] * scales[axis]
                let bound = min(upper[axis], max(lower[axis], target))
                if target == bound { continue }
                let fixed = (bound - angles[axis]) / scales[axis]
                for other in 0 ..< count {
                    let entry = max(other, axis) * count + min(other, axis)
                    observations[other] -= system[entry] * fixed
                    system[entry] = 0
                }
                system[axis * (count + 1)] = 1
                observations[axis] = fixed
                capped = true
            }
            if !capped { break }
        }
        return result * scales
    }
}
