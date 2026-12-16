import Foundation

/// The DXF line type that each JWW line type number of one drawing is written as.
///
/// `docs/index.md` ("Line types") says where each name and pattern comes from, and which are not
/// verified against Jw_cad's own DXF export.
struct DXFLineTypes {
    /// What a record of the `LTYPE` table holds.
    struct LineType: Equatable {
        var name: String
        /// For an SXF line type the header's name as it was decoded, which ``name`` may not be, and
        /// for any other a few words of the writer's.
        var description: String
        /// Dash (positive) and gap (negative) lengths in millimetres of paper, empty when solid.
        var pattern: [Double]
    }

    /// The solid line, which every number that has no line type of its own is written as.
    static let continuous = LineType(name: "Continuous", description: "Solid line", pattern: [])

    /// Jw_cad's own types, 2 to 9 (broken lines), 11 to 15 (random) and 16 to 19 (long), with the
    /// names and patterns of its DXF export.
    static let standard: [Int: LineType] = [
        2: LineType(name: "DASHED1", description: "Dashed 1", pattern: [1.25, -1.25]),
        3: LineType(name: "DASHED2", description: "Dashed 2", pattern: [2.5, -2.5]),
        4: LineType(name: "DASHED3", description: "Dashed 3", pattern: [3.75, -1.25]),
        5: LineType(name: "CENTER1", description: "Center 1", pattern: [6.25, -1.25, 1.25, -1.25]),
        6: LineType(name: "CENTER2", description: "Center 2", pattern: [12.5, -2.5, 2.5, -2.5]),
        7: LineType(
            name: "PHANTOM1", description: "Phantom 1",
            pattern: [3.25, -1.25, 1.25, -1.25, 1.25, -1.25]),
        8: LineType(
            name: "PHANTOM2", description: "Phantom 2",
            pattern: [10, -2.5, 1.25, -2.5, 1.25, -2.5]),
        9: LineType(name: "DOT", description: "Dot", pattern: [0.625, -1.875]),
        11: LineType(name: "RAND1", description: "Random 1", pattern: [1, -2, 3, -4]),
        12: LineType(name: "RAND2", description: "Random 2", pattern: [2, -3, 4, -5]),
        13: LineType(name: "RAND3", description: "Random 3", pattern: [3, -4, 5, -6]),
        14: LineType(name: "RAND4", description: "Random 4", pattern: [4, -5, 6, -7]),
        15: LineType(name: "RAND5", description: "Random 5", pattern: [5, -6, 7, -8]),
        16: LineType(name: "LONG1", description: "Long 1", pattern: [32.5, -2.5, 2.5, -2.5]),
        17: LineType(
            name: "LONG2", description: "Long 2", pattern: [30, -2.5, 1.25, -2.5, 1.25, -2.5]),
        18: LineType(name: "LONG3", description: "Long 3", pattern: [37.5, -2.5]),
        19: LineType(name: "LONG4", description: "Long 4", pattern: [75, -5]),
    ]

    /// The line type numbers whose names and patterns the drawing's own header gives.
    static let sxfNumbers = 31...62

    /// The line type of each number that has one.
    private var types: [Int: LineType]

    init(_ drawing: JWW.Drawing) {
        types = DXFLineTypes.standard
        // The names the export's table already has, which compare without regard to case.
        var taken = Set(
            ["ByBlock", "ByLayer", "Continuous", "DUMMY", "LONG5"].map { $0.lowercased() })
        taken.formUnion(types.values.map { $0.name.lowercased() })
        for defined in drawing.sxfLineTypes.sorted(by: { $0.number < $1.number })
        where DXFLineTypes.sxfNumbers.contains(defined.number) {
            let pattern = defined.segments.enumerated().map {
                $0.offset.isMultiple(of: 2) ? abs($0.element) : -abs($0.element)
            }
            var name = DXFLineTypes.symbolName(defined.name)
            if name.isEmpty {
                guard !pattern.isEmpty else { continue }
                name = "JWW\(defined.number)"
            }
            if pattern.isEmpty, name.lowercased() == "continuous" { continue }
            // As the export does, a name an earlier record has takes "_" and the header's slot.
            while taken.contains(name.lowercased()) { name += "_\(defined.number - 30)" }
            taken.insert(name.lowercased())
            types[defined.number] = LineType(
                name: name, description: defined.name, pattern: pattern)
        }
    }

    /// The line type of a number: ``continuous`` for 1, the solid line, and for a number that is
    /// not a line type, such as the 100 of an arrow point.
    subscript(number: Int) -> LineType { types[number] ?? DXFLineTypes.continuous }

    /// A header's name as a DXF symbol name, with `_` for a space, as Jw_cad's export writes it,
    /// and for the characters a symbol name cannot hold.
    ///
    /// A space of another kind, such as the full-width one, is `_` only at either end, where a
    /// reader would trim it and could take two names for one.
    static func symbolName(_ name: String) -> String {
        let refused = Set("<>/\\\":;?*|,=` ".unicodeScalars)
        var out = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            let held =
                !refused.contains(scalar) && scalar.value >= 0x20
                && !DXFWriter.lineBreaks.contains(scalar)
            out.append(held ? scalar : "_")
        }
        func isSpace(_ scalar: Unicode.Scalar) -> Bool {
            scalar.properties.generalCategory == .spaceSeparator
        }
        var scalars = Array(out)
        for i in scalars.indices {
            guard isSpace(scalars[i]) else { break }
            scalars[i] = "_"
        }
        for i in scalars.indices.reversed() {
            guard isSpace(scalars[i]) else { break }
            scalars[i] = "_"
        }
        return String(String.UnicodeScalarView(scalars))
    }
}
