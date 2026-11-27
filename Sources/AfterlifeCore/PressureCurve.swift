import Foundation

/// Maps raw pen pressure to the pressure apps receive.
public enum PressureCurve {
    /// - Parameters:
    ///   - normalized: raw pressure divided by the tablet's maximum, 0...1.
    ///   - feel: -1 (soft: light touches give strong output) ... 0 (linear) ... +1 (firm).
    /// - Returns: pressure 0...1.
    public static func apply(_ normalized: Double, feel: Double) -> Double {
        let x = min(max(normalized, 0), 1)
        let f = min(max(feel, -1), 1)
        return pow(x, pow(2.5, f))
    }
}
