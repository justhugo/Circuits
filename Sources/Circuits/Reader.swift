import CoreGraphics
import Foundation

// Read only the atoms and lists we need. KiCad stores many anonymous lists
// (layers, points, pins). Preserve source order even for repeated keys.
struct Form {
    var key = ""
    var values = [String]()
    var children = [Form]()
    func one(_ name: String) -> Form? { children.first { $0.key == name } }
    func all(_ name: String) -> [Form] { children.filter { $0.key == name } }
    func v(_ i: Int = 0) -> String { values.indices.contains(i) ? values[i] : "" }
    func s(_ name: String) -> String { one(name)?.v() ?? "" }
    func n(_ i: Int = 0, _ fallback: CGFloat = 0) -> CGFloat {
        guard let x = Double(v(i)), x.isFinite, abs(x) < 10_000_000 else { return fallback }
        return CGFloat(x)
    }
    func number(_ name: String, _ fallback: CGFloat = 0) -> CGFloat { one(name)?.n(0, fallback) ?? fallback }
    var point: CGPoint { CGPoint(x: n(), y: n(1)) }
    func p(_ name: String = "at") -> CGPoint { one(name)?.point ?? .zero }
    var angle: CGFloat { -(one("at")?.n(2) ?? 0) * .pi / 180 }
    var points: [CGPoint] { one("pts")?.all("xy").map(\.point) ?? [] }
    var fields: [String: String] {
        var f = [String: String]()
        for a in all("fp_text") { f[a.v().capitalized] = a.v(1) }
        for a in all("property") { f[a.v()] = a.v(1) }
        return f
    }
    var hidden: Bool {
        values.contains("hide") || (one("hide") != nil && s("hide") != "no") || one("effects")?.hidden == true
    }
    var width: CGFloat { one("stroke")?.number("width") ?? number("width") }

    static func read(_ url: URL) throws -> Form {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size < 160_000_000 else { throw ReadError("File is too large to preview.") }
        return try parse(Data(contentsOf: url, options: [.mappedIfSafe]))
    }
    static func parse(_ data: Data) throws -> Form {
        try data.withUnsafeBytes { raw -> Form in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = bytes.starts(with: [239, 187, 191]) ? 3 : 0
            let end = bytes.count
            var stack = [Form()]
            var count = 0
            while i < end {
                let b = bytes[i]
                i += 1
                switch b {
                case 0...32: continue
                case 59:
                    while i < end && bytes[i] != 10 { i += 1 }
                case 40:
                    count += 1
                    guard stack.count < 192, count < 3_500_000 else {
                        throw ReadError("Document is too complex to display.")
                    }
                    stack.append(Form())
                case 41:
                    guard stack.count > 1 else { throw ReadError("Unexpected closing parenthesis.") }
                    let node = stack.removeLast()
                    stack[stack.count - 1].children.append(node)
                default:
                    var word: String
                    if b == 34 {
                        var start = i
                        var result = ""
                        while i < end, bytes[i] != 34 {
                            if bytes[i] == 92, i + 1 < end {
                                result += String(decoding: bytes[start..<i], as: UTF8.self)
                                i += 1
                                switch bytes[i] {
                                case 110: result += "\n"
                                case 114: result += "\r"
                                case 116: result += "\t"
                                default: result.unicodeScalars.append(Unicode.Scalar(bytes[i]))
                                }
                                start = i + 1
                            }
                            i += 1
                        }
                        guard i < end else { throw ReadError("Unterminated string.") }
                        word = result + String(decoding: bytes[start..<i], as: UTF8.self)
                        i += 1
                    } else {
                        let start = i - 1
                        while i < end, bytes[i] > 32, bytes[i] != 40, bytes[i] != 41 { i += 1 }
                        word = String(decoding: bytes[start..<i], as: UTF8.self)
                    }
                    let k = stack.count - 1
                    if stack[k].key.isEmpty { stack[k].key = word } else { stack[k].values.append(word) }
                }
            }
            guard stack.count == 1, stack[0].key.isEmpty, stack[0].children.count == 1 else {
                throw ReadError("Incomplete or invalid KiCad document.")
            }
            return stack[0].children[0]
        }
    }
}

struct ReadError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
extension URL {
    var stem: String { deletingPathExtension().lastPathComponent }
    var parent: URL { deletingLastPathComponent() }
}
extension CGPoint {
    init(_ x: CGFloat, _ y: CGFloat) { self.init(x: x, y: y) }
    static func + (a: Self, b: Self) -> Self { Self(a.x + b.x, a.y + b.y) }
    static func - (a: Self, b: Self) -> Self { Self(a.x - b.x, a.y - b.y) }
    static func * (a: Self, f: CGFloat) -> Self { Self(a.x * f, a.y * f) }
    var length: CGFloat { hypot(x, y) }
    func rotated(_ a: CGFloat) -> Self { Self(x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)) }
    func distance(_ a: Self, _ b: Self) -> CGFloat {
        let u = b - a
        let p = self - a
        let t = min(1, max(0, (p.x * u.x + p.y * u.y) / max(1e-14, u.x * u.x + u.y * u.y)))
        return (p - u * t).length
    }
    func box(_ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h) }
}
extension CGRect {
    var center: CGPoint { CGPoint(midX, midY) }
    var corners: [CGPoint] { [CGPoint(minX, minY), CGPoint(maxX, minY), CGPoint(maxX, maxY), CGPoint(minX, maxY)] }
    func padded(_ d: CGFloat) -> Self { insetBy(dx: -d, dy: -d) }
    static func enclosing(_ points: [CGPoint]) -> Self {
        points.reduce(.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}
extension String {
    var displayName: String {
        guard contains("{") else { return self }
        return replacingOccurrences(of: "{slash}", with: "/").replacingOccurrences(of: "{backslash}", with: "\\")
    }
    var connected: Bool { !isEmpty && !hasPrefix("unconnected-") }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func or(_ fallback: String) -> String { isEmpty ? fallback : self }
    func before(_ other: String) -> Bool { localizedStandardCompare(other) == .orderedAscending }
}
extension CGFloat {
    var nice: String { Double(self).formatted(.number.precision(.fractionLength(0...3))) }
}

// Angles are in radians in the canvas coordinate system (positive y down).
func arcPoints(_ a: CGPoint, _ m: CGPoint, _ b: CGPoint) -> [CGPoint] {
    let u = m - a
    let v = b - a
    let det = 2 * (u.x * v.y - u.y * v.x)
    guard abs(det) > 1e-10 else { return [a, m, b] }
    let center =
        a
        + CGPoint(
            (v.y * u.length * u.length - u.y * v.length * v.length) / det,
            (u.x * v.length * v.length - v.x * u.length * u.length) / det)
    let start = atan2(a.y - center.y, a.x - center.x)
    var delta = atan2(b.y - center.y, b.x - center.x) - start
    if det > 0 && delta < 0 { delta += 2 * .pi }
    if det < 0 && delta > 0 { delta -= 2 * .pi }
    let steps = max(8, Int(abs(delta) * 28))
    return (0...steps).map { center + (a - center).rotated(delta * CGFloat($0) / CGFloat(steps)) }
}

struct Figure {
    var points: [CGPoint]
    var width: CGFloat
    var filled: Bool
    var closed: Bool
    var layer: String
    init?(_ node: Form, map: (CGPoint) -> CGPoint = { $0 }) {
        let a = node.p("start")
        let b = node.p("end")
        layer = node.s("layer")
        width = node.width
        closed = false
        filled =
            ["solid", "yes"].contains(node.s("fill"))
            || ["outline", "background", "color"].contains(node.one("fill")?.s("type") ?? "")
        var path: [CGPoint]
        switch node.key.components(separatedBy: "_").last {
        case "rect", "rectangle":
            path = CGRect.enclosing([a, b]).corners
            closed = true
        case "circle":
            let c = node.p("center")
            let r = node.number("radius", (b - c).length)
            path = (0..<100).map { c + CGPoint(r, 0).rotated(CGFloat($0) * .pi / 50) }
            closed = true
        case "line": path = [a, b]
        case "arc":
            if let mid = node.one("mid") {
                path = arcPoints(a, mid.point, b)
            } else {
                let angle = node.number("angle") * .pi / 180
                path = (0...80).map { a + (b - a).rotated(angle * CGFloat($0) / 80) }
            }
        case "poly", "polygon", "polyline", "curve", "bezier":
            path = node.points
            closed = node.key.hasSuffix("poly") || filled || path.first == path.last
            if node.key.hasSuffix("curve") || node.key == "bezier", path.count == 4 {
                let q = path
                path = (0...48).map { i in
                    let t = CGFloat(i) / 48
                    let s = 1 - t
                    let left = q[0] * (s * s * s) + q[1] * (3 * s * s * t)
                    let right = q[2] * (3 * t * t * s) + q[3] * (t * t * t)
                    return left + right
                }
            }
        default: return nil
        }
        guard path.count >= 2 else { return nil }
        points = path.map(map)
    }
}
