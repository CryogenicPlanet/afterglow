import simd

/// Four light colours from album art: deep tail, mid tone, pale hot spot, head.
/// Returns nil for art with no real colour in it (black and white covers).
public func albumColors(rgba: [UInt8]) -> [SIMD3<Float>]? {
    let bucketCount = 24
    var weights = [Float](repeating: 0, count: bucketCount)
    var sums = [SIMD3<Float>](repeating: .zero, count: bucketCount)
    let pixelCount = rgba.count / 4
    guard pixelCount > 0 else { return nil }

    for pixel in 0..<pixelCount {
        let color = SIMD3(Float(rgba[pixel * 4]), Float(rgba[pixel * 4 + 1]), Float(rgba[pixel * 4 + 2])) / 255
        let value = color.max()
        let chroma = value - color.min()
        guard value > 0.12, chroma / value > 0.18 else { continue }
        let bucket = min(bucketCount - 1, Int(hue(color) * Float(bucketCount)))
        // Vivid pixels count for more than large dull areas.
        let weight = chroma * chroma
        weights[bucket] += weight
        sums[bucket] += color * weight
    }
    guard weights.reduce(0, +) / Float(pixelCount) > 0.0015 else { return nil }

    // Strongest hues first, each at least 45 degrees from the ones already taken.
    var picks: [Int] = []
    let strongest = weights.max() ?? 0
    for bucket in weights.indices.sorted(by: { weights[$0] > weights[$1] })
    where picks.count < 3 && weights[bucket] > strongest * 0.06 {
        let isDistinct = picks.allSatisfy { pick in
            let gap = abs(pick - bucket)
            return min(gap, bucketCount - gap) >= 3
        }
        if isDistinct { picks.append(bucket) }
    }
    let colors = picks.map { asLight(sums[$0] / weights[$0]) }
    guard let main = colors.first else { return nil }
    let second = colors.count > 1 ? colors[1] : simd_mix(main, SIMD3(repeating: 1), SIMD3(repeating: 0.3))
    let third = colors.count > 2 ? colors[2] : main
    return [main, second, simd_mix(main, SIMD3(repeating: 1), SIMD3(repeating: 0.78)), third]
}

/// Full brightness and at least 75% saturation: dull ink colours make a muddy light.
private func asLight(_ color: SIMD3<Float>) -> SIMD3<Float> {
    let bright = color / max(color.max(), 0.001)
    let low = bright.min()
    guard low > 0.25 else { return bright }
    return 1 - (1 - bright) * (0.75 / (1 - low))
}

private func hue(_ c: SIMD3<Float>) -> Float {
    let value = c.max(), chroma = value - c.min()
    guard chroma > 0 else { return 0 }
    let sector: Float = if value == c.x { (c.y - c.z) / chroma }
    else if value == c.y { 2 + (c.z - c.x) / chroma }
    else { 4 + (c.x - c.y) / chroma }
    return (sector < 0 ? sector + 6 : sector) / 6
}
