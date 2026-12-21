import CoreGraphics
import Foundation

struct PackageHeight {
    var mm: CGFloat
    var source: String
    static func number(_ s: String) -> CGFloat? {
        guard let v = Double(s.lowercased().replacingOccurrences(of: "mm", with: "").trimmed),
            v.isFinite, v > 0, v < 500
        else { return nil }
        return CGFloat(v)
    }
    static func read(_ f: [String: String]) -> Self? {
        for (key, value) in f
        where ["height", "height (mm)", "height_mm", "component height", "package height", "height mm"].contains(
            key.lowercased())
        {
            if let mm = number(value) { return Self(mm: mm, source: "Footprint") }
        }
        return nil
    }
    // A package envelope is useful only if its X/Y agrees with this footprint.
    static func fromBOM(_ dims: [CGFloat]?, body: CGRect) -> Self? {
        guard let dims, dims.count == 3 else { return nil }
        let nominal = [body.width, body.height].sorted()
        let declared = dims.prefix(2).sorted()
        guard zip(nominal, declared).allSatisfy({ abs($0 - $1) < max(0.12, $0 * 0.03) }) else { return nil }
        return Self(mm: dims[2], source: "BOM")
    }
    static func dimensions(in folder: URL) -> [String: [CGFloat]] {
        let file = folder.appendingPathComponent("BOM.csv")
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
            info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) < 4_000_000,
            let data = try? String(contentsOf: file, encoding: .utf8)
        else { return [:] }
        func cells(_ row: Substring) -> [String] {
            var cells = [""]
            var quoted = false
            for c in row {
                if c == "\"" {
                    quoted.toggle()
                } else if c == "," && !quoted {
                    cells.append("")
                } else {
                    cells[cells.count - 1].append(c)
                }
            }
            return cells.map { $0.trimmed }
        }
        let lines = data.split(whereSeparator: \.isNewline)
        guard let header = lines.first else { return [:] }
        let keys = cells(header).map { $0.lowercased() }
        guard let ref = keys.firstIndex(where: { ["reference", "ref", "designator"].contains($0) }),
            let pkg = keys.firstIndex(where: {
                ["package study", "dimensions (mm)", "body dimensions (mm)"].contains($0)
            })
        else { return [:] }
        var result = [String: [CGFloat]]()
        for line in lines.dropFirst() {
            let fields = cells(line)
            guard fields.count == keys.count else { continue }
            let dims = fields[pkg].lowercased().replacingOccurrences(of: "×", with: "x").components(separatedBy: "x")
                .compactMap(number)
            if dims.count == 3 { result[fields[ref]] = dims }
        }
        return result
    }
}

extension Part {
    var mountSign: CGFloat { layer == "B.Cu" ? -1 : 1 }
    var extrusion: CGFloat { mountSign * height.mm }
    var hasBody: Bool {
        !dnp && !pads.isEmpty && !ref.hasPrefix("TP") && !ref.hasPrefix("MH") && !value.lowercased().hasSuffix(" pads")
            && !footprint.lowercased().contains("mountinghole") && !footprint.lowercased().contains("testpoint")
    }
    var estimate: CGFloat {
        let minor = min(body.width, body.height)
        let major = max(body.width, body.height)
        let desc = (footprint + " " + value).lowercased()
        if ref.hasPrefix("R"), pads.count == 2 { return min(0.75, max(0.24, minor * 0.42)) }
        if ref.hasPrefix("C"), pads.count == 2 { return min(8, max(0.34, minor * 0.76)) }
        if ref.hasPrefix("FB") { return max(0.35, min(2.4, minor * 0.82)) }
        if desc.contains("rj45") || desc.contains("8p8c") { return 12 }
        if ref.hasPrefix("J") { return max(1.3, min(minor * 0.72, 11)) }
        if ref.hasPrefix("TVS") || ref.hasPrefix("D") || ref.hasPrefix("BR") {
            return max(0.45, min(2.4, minor * 0.66))
        }
        if ref.hasPrefix("T") || ref.hasPrefix("L") { return max(0.6, min(minor * 0.76, 9)) }
        if ref.hasPrefix("U") { return min(2.5, max(0.8, major * 0.16)) }
        return max(0.35, min(3.5, minor * 0.6))
    }
    var height: PackageHeight {
        declaredHeight ?? PackageHeight(mm: estimate, source: "Estimated")
    }
    func contour(_ rect: CGRect) -> [CGPoint] {
        if roundBody {
            return (0..<36).map { i in
                let a = CGFloat(i) * CGFloat.pi / 18
                let p = rect.center + CGPoint(rect.width * cos(a) / 2, rect.height * sin(a) / 2)
                return origin + p.rotated(angle)
            }
        }
        return rect.corners.map { origin + $0.rotated(angle) }
    }
}
