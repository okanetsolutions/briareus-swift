// How well one colour reads on another, for the colours the server sends rather than the tokens: a GitHub label's can all
// but vanish on the surface it is drawn on. Colours are 0xRRGGBB, as the tokens have them.
import Foundation

/// WCAG relative luminance, 0...1.
private func luminance(_ color: UInt32) -> Double {
    func linear(_ shift: UInt32) -> Double {
        let v = Double((color >> shift) & 0xFF) / 255
        return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
}

/// The WCAG contrast ratio between two colours, 1...21.
func contrastRatio(_ a: UInt32, _ b: UInt32) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

/// `share` of `color` over `other`, channel by channel.
private func mix(_ color: UInt32, _ share: Double, over other: UInt32) -> UInt32 {
    [16, 8, 0].reduce(0) { out, shift in
        let a = Double((color >> UInt32(shift)) & 0xFF), b = Double((other >> UInt32(shift)) & 0xFF)
        return out | UInt32((a * share + b * (1 - share)).rounded()) << UInt32(shift)
    }
}

/// `color`, mixed toward `ink` only as far as it takes to stand out on `background` (3:1), so it keeps its hue where it
/// already reads.
func readableColor(_ color: UInt32, on background: UInt32, ink: UInt32) -> UInt32 {
    (0...10).lazy.map { mix(ink, Double($0) / 10, over: color) }.first { contrastRatio($0, background) >= 3 } ?? ink
}
