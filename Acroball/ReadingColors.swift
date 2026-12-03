import CoreGraphics
import Foundation

enum ReaderAppearance: String, CaseIterable, Identifiable {
    case system, light, dark, sepia
    var id: Self { self }
    var label: String { rawValue.capitalized }
}

struct FileDisplay: Codable, Equatable {
    var brightness = 0
    var contrast = 100
    var originalColors = false

    var bounded: Self {
        Self(brightness: min(25, max(-25, brightness)), contrast: min(135, max(65, contrast)), originalColors: originalColors)
    }
}

struct PagePalette: Equatable {
    var mode: ReaderAppearance
    var adjustments: FileDisplay
    static let neutral = Self(mode: .light, adjustments: FileDisplay())
    var recolors: Bool { !adjustments.originalColors && (mode == .dark || mode == .sepia) }
    var isIdentity: Bool { !recolors && adjustments.brightness == 0 && adjustments.contrast == 100 }
}

/// All components are encoded sRGB. Relative luminance for accessibility is measured separately.
struct ColorMapping {
    let palette: PagePalette
    let plain: [UInt8]
    // One entry per gray level. Text, grayscale scans, and paper take this inexpensive path.
    let neutrals: [SIMD3<UInt8>]
    let base: [SIMD3<Float>]

    init(_ palette: PagePalette) {
        self.palette = palette
        let settings = palette.adjustments.bounded
        let plain = (0...255).map { i in
            let v = (Double(i) - 127.5) * Double(settings.contrast) / 100 + 127.5 + Double(settings.brightness) * 2.55
            return UInt8(clamping: Int(v.rounded()))
        }
        self.plain = plain
        let ink: SIMD3<Float> = palette.mode == .dark ? SIMD3(230, 229, 224) : SIMD3(65, 50, 37)
        let paper: SIMD3<Float> = palette.mode == .dark ? SIMD3(32, 34, 38) : SIMD3(242, 229, 207)
        let base = (0...255).map { ink + (paper - ink) * (Float($0) / 255) }
        self.base = base
        neutrals = base.map { SIMD3(plain[Int($0.x.rounded())], plain[Int($0.y.rounded())], plain[Int($0.z.rounded())]) }
    }

    func color(_ r: UInt8, _ g: UInt8, _ b: UInt8, preserve: Bool) -> SIMD3<UInt8> {
        if preserve || !palette.recolors { return SIMD3(plain[Int(r)], plain[Int(g)], plain[Int(b)]) }
        if r == g && g == b { return neutrals[Int(r)] }
        let y = (54 * Int(r) + 183 * Int(g) + 19 * Int(b) + 128) >> 8
        let tone = base[y]
        // Carry the source hue into the new luminance range without flipping red to cyan.
        let chroma = SIMD3(Float(r), Float(g), Float(b)) - Float(y)
        var gain: Float = 1
        for axis in 0..<3 {
            let c = chroma[axis]
            if c > 0 { gain = min(gain, (255 - tone[axis]) / c) }
            if c < 0 { gain = min(gain, -tone[axis] / c) }
        }
        let out = tone + chroma * gain
        return SIMD3(plain[Int(UInt8(clamping: Int(out.x.rounded())))],
                     plain[Int(UInt8(clamping: Int(out.y.rounded())))],
                     plain[Int(UInt8(clamping: Int(out.z.rounded())))])
    }
}
