import AppKit
import Foundation

// Run this development tool once to regenerate the bundled seamless pigment map.
@main
enum GenerateAppearanceLabPigment {
    static func main() throws {
        guard CommandLine.arguments.count == 2, let image = PaintedPigmentMap.image else {
            fatalError("Supply the output PNG path")
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Generated 768 × 768 seamless pigment map")
    }
}

private enum PaintedPigmentMap {
    static let image: CGImage? = {
        let side = 768
        let scales: [(cells: Int, weight: Double)] = [(11, 0.25), (29, 0.36), (67, 0.29), (157, 0.10)]
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                var pigment = 0.0
                for (index, scale) in scales.enumerated() {
                    pigment += noise(Double(x) / Double(side) * Double(scale.cells),
                                     Double(y) / Double(side) * Double(scale.cells),
                                     period: scale.cells, seed: UInt64(index + 1)) * scale.weight
                }
                // Soft density changes with gentle concentration in the midtones.
                let density = min(abs(pigment) * 1.3, 0.70)
                let alpha = UInt8(density * 255)
                let offset = (y * side + x) * 4
                let channel: UInt8 = pigment > 0 ? alpha : 0
                pixels[offset] = channel
                pixels[offset + 1] = channel
                pixels[offset + 2] = channel
                pixels[offset + 3] = alpha
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()

    private static func noise(_ x: Double, _ y: Double, period: Int, seed: UInt64) -> Double {
        let ix = Int(x), iy = Int(y)
        let fx = x - Double(ix), fy = y - Double(iy)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let a = lattice(ix, iy, period: period, seed: seed)
        let b = lattice(ix + 1, iy, period: period, seed: seed)
        let c = lattice(ix, iy + 1, period: period, seed: seed)
        let d = lattice(ix + 1, iy + 1, period: period, seed: seed)
        return (a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy
    }

    private static func lattice(_ x: Int, _ y: Int, period: Int, seed: UInt64) -> Double {
        var value = UInt64(x % period) &* 0x9E3779B185EBCA87
        value ^= UInt64(y % period) &* 0xC2B2AE3D27D4EB4F
        value ^= seed &* 0x165667B19E3779F9
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        return Double(value >> 11) / Double(UInt64.max >> 11) * 2 - 1
    }
}

