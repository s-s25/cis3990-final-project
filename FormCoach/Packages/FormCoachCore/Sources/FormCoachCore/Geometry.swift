import Foundation

public struct Point3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    static func - (a: Point3, b: Point3) -> Point3 {
        Point3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
    }

    static func * (a: Point3, scale: Double) -> Point3 {
        Point3(x: a.x * scale, y: a.y * scale, z: a.z * scale)
    }

    func dot(_ other: Point3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    func cross(_ other: Point3) -> Point3 {
        Point3(
            x: y * other.z - z * other.y,
            y: z * other.x - x * other.z,
            z: x * other.y - y * other.x
        )
    }

    var length: Double {
        dot(self).squareRoot()
    }

    /// Nil for a zero-length vector.
    var normalized: Point3? {
        let length = length
        return length > 1e-9 ? self * (1 / length) : nil
    }

    static func midpoint(_ a: Point3, _ b: Point3) -> Point3 {
        Point3(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, z: (a.z + b.z) / 2)
    }
}

public enum Geometry {
    /// The angle at `b` in degrees, or nil when a limb has zero length.
    public static func angle(_ a: Point3, at b: Point3, _ c: Point3) -> Double? {
        let u = a - b
        let v = c - b
        let denominator = u.length * v.length
        guard denominator > 1e-9 else { return nil }
        let cosine = max(-1, min(1, u.dot(v) / denominator))
        return acos(cosine) * 180 / .pi
    }

    public static func distance(_ a: Point3, _ b: Point3) -> Double {
        (a - b).length
    }
}
