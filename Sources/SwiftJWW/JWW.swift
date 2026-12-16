import Foundation

/// A native-Swift reader for **JWW**, the native drawing format of **Jw_cad**, the free 2D CAD
/// program widely used in Japan.
///
/// JWW is an MFC `CArchive`-serialized binary file: an 8-byte `JwwData.` magic, a version, a large
/// fixed (version-gated) document header, then an MFC object array of drawing entities.
/// `SwiftJWW` reads the geometry (lines, arcs/circles/ellipses, points, and text) into a neutral
/// ``Drawing``. It is a clean-room port of the documented JWW byte layout (LibreCAD's `jwwlib`
/// reverse-engineering, plus the published `jwdatafmt` spec). ``Drawing/elements`` adds the layer
/// group, line type and colour of each object, ``Element/dimension`` reads a dimension as one
/// object, ``Drawing/layerGroups`` carries the scale of each layer group, and
/// ``Drawing/expandingBlocks(maxDepth:)`` expands block inserts.
///
/// ```swift
/// let dwg = try JWW.read(contentsOf: url)
/// print(dwg.entities.count, dwg.bounds as Any)
/// ```
public enum JWW {

    // MARK: Model

    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// A drawing entity.
    ///
    /// Coordinates are in the drawing's own units (mm in real-world scale).
    public indirect enum Entity: Sendable {
        case line(a: Point, b: Point, layer: Int, color: Int)
        /// `start`/`sweep` in radians (CCW). `tilt` rotates the axis; `ratio` is the minor/major axis
        /// ratio (1 = circle). `full` marks a closed circle/ellipse.
        case arc(
            center: Point, radius: Double, start: Double, sweep: Double, tilt: Double,
            ratio: Double, full: Bool, layer: Int, color: Int)
        case point(at: Point, layer: Int, color: Int)
        /// `string` is decoded to Unicode at read time from the file's CP932 (Shift-JIS) bytes.
        case text(
            at: Point, height: Double, width: Double, angleRad: Double, string: String, layer: Int,
            color: Int)
        /// A block insertion: places block definition `def` (by number, see ``Drawing/blocks``) at
        /// `at`, scaled and rotated.
        case insert(
            def: Int, at: Point, scaleX: Double, scaleY: Double, rotationRad: Double, layer: Int,
            color: Int)
        /// A dimension, decomposed into its parts, in this order: the dimension line, the value
        /// text, two witness lines and two arrow points. A file of version 4.20 or later adds two
        /// measured points, which are reference points and not drawn. A file older than 4.20 holds
        /// only the dimension line and the text.
        case dimension(parts: [Entity], layer: Int)
    }

    /// A block definition: a named group of entities, referenced by ``Entity/insert(def:...)``.
    public struct BlockDef: Sendable {
        public var number: Int
        public var name: String
        public var entities: [Entity]
        /// The members with their attributes, in file order.
        public var elements: [Element]
        /// The number of solid fills among the members, which the reader skips, as at the top level.
        ///
        /// Each insert of this block places them again, including an insert inside another block;
        /// ``BlockExpansion/solidCount`` adds them up for the whole drawing.
        ///
        /// No entity stands for a fill, so a block built by hand holds the count it was given.
        public var solidCount: Int

        /// A block of `entities`, whose ``elements`` take each entity's layer and colour, in layer
        /// group 0.
        public init(number: Int, name: String, entities: [Entity], solidCount: Int = 0) {
            self.number = number
            self.name = name
            self.entities = entities
            self.elements = entities.map { Element(entity: $0) }
            self.solidCount = solidCount
        }

        /// A block of `elements`, whose ``entities`` are their geometry.
        public init(number: Int, name: String, elements: [Element], solidCount: Int = 0) {
            self.number = number
            self.name = name
            self.entities = elements.map(\.entity)
            self.elements = elements
            self.solidCount = solidCount
        }
    }

    /// A drawing, as ``JWW/read(contentsOf:)`` returns it or as built by hand.
    ///
    /// ```swift
    /// let line = JWW.Entity.line(a: .init(x: 0, y: 0), b: .init(x: 10, y: 5), layer: 0, color: 1)
    /// let dwg = JWW.Drawing(version: 700, entities: [line], counts: .init(line: 1))
    /// let dxf = DXFWriter.string(dwg)
    /// ```
    public struct Drawing: Sendable {
        public var version: Int
        /// The geometry of ``elements``, kept for source compatibility.
        public var entities: [Entity]
        /// The top-level objects with their attributes, in file order.
        public var elements: [Element]
        /// Block definitions keyed by number, referenced by `.insert` entities.
        public var blocks: [Int: BlockDef] = [:]
        /// Counts of the top-level objects by JWW class, for verification against reference tools.
        ///
        /// Block members are not counted; a block's solid fills are in ``BlockDef/solidCount``.
        ///
        /// A drawing built by hand holds the counts it was given, which are not checked against its
        /// entities.
        public var counts: Counts
        /// The 16 layer groups with their scales and names, empty for a drawing not read from a file.
        public var layerGroups: [LayerGroup] = []
        /// The SXF line types the file's header names, in number order, empty for a file older than
        /// version 4.20 and for a drawing built without them.
        ///
        /// A drawing made from another's elements takes these from it too, or ``DXFWriter`` writes
        /// their line types as solid.
        public var sxfLineTypes: [SXFLineType] = []
        /// The strings of the file that hold bytes CP932 does not decode, in the order they were
        /// read, empty when every string decoded.
        ///
        /// Each is a name or a text that the drawing holds with `U+FFFD` in it. A drawing not read
        /// from a file has none.
        public var undecodedStrings: [UndecodedString] = []

        /// A drawing of `entities`, whose ``elements`` take each entity's layer and colour, in layer
        /// group 0.
        public init(
            version: Int, entities: [Entity], blocks: [Int: BlockDef] = [:], counts: Counts,
            layerGroups: [LayerGroup] = [], sxfLineTypes: [SXFLineType] = []
        ) {
            self.version = version
            self.entities = entities
            self.elements = entities.map { Element(entity: $0) }
            self.blocks = blocks
            self.counts = counts
            self.layerGroups = layerGroups
            self.sxfLineTypes = sxfLineTypes
        }

        /// A drawing of `elements`, whose ``entities`` are their geometry.
        public init(
            version: Int, elements: [Element], blocks: [Int: BlockDef] = [:], counts: Counts,
            layerGroups: [LayerGroup] = [], sxfLineTypes: [SXFLineType] = []
        ) {
            self.version = version
            self.entities = elements.map(\.entity)
            self.elements = elements
            self.blocks = blocks
            self.counts = counts
            self.layerGroups = layerGroups
            self.sxfLineTypes = sxfLineTypes
        }

        /// The scale denominator of a layer group, nil when the group is out of range or unknown.
        ///
        /// A drawn length times this is the full-size length: 80 means 1:80.
        public func scale(ofLayerGroup group: Int) -> Double? {
            layerGroups.indices.contains(group) ? layerGroups[group].scale : nil
        }

        /// The number of solid fills the reader skipped: the top-level ones and those in each block
        /// definition, each counted once however often its block is inserted.
        public var skippedSolidCount: Int {
            counts.solid + blocks.values.reduce(0) { $0 + $1.solidCount }
        }

        public struct Counts: Sendable, Equatable {
            public var line = 0, arc = 0, point = 0, text = 0, solid = 0, block = 0, dim = 0

            public init(
                line: Int = 0, arc: Int = 0, point: Int = 0, text: Int = 0, solid: Int = 0,
                block: Int = 0, dim: Int = 0
            ) {
                self.line = line
                self.arc = arc
                self.point = point
                self.text = text
                self.solid = solid
                self.block = block
                self.dim = dim
            }
        }

        public var bounds: (min: Point, max: Point)? {
            var lo = Point(x: .greatestFiniteMagnitude, y: .greatestFiniteMagnitude)
            var hi = Point(x: -.greatestFiniteMagnitude, y: -.greatestFiniteMagnitude)
            var any = false
            func acc(_ p: Point) {
                any = true
                lo.x = min(lo.x, p.x)
                lo.y = min(lo.y, p.y)
                hi.x = max(hi.x, p.x)
                hi.y = max(hi.y, p.y)
            }
            func visit(_ e: Entity) {
                switch e {
                case .line(let a, let b, _, _):
                    acc(a)
                    acc(b)
                case .arc(let c, let r, _, _, _, _, _, _, _):
                    acc(Point(x: c.x - r, y: c.y - r))
                    acc(Point(x: c.x + r, y: c.y + r))
                case .point(let p, _, _): acc(p)
                case .text(let p, _, _, _, _, _, _): acc(p)
                case .insert(_, let p, _, _, _, _, _): acc(p)
                case .dimension(let parts, _): parts.forEach(visit)
                }
            }
            entities.forEach(visit)
            return any ? (lo, hi) : nil
        }
    }

    public enum Error: Swift.Error, Equatable, Sendable {
        case empty
        case truncated
        case badMagic
        case unsupportedVersion(Int)
        case unknownClass(String)
    }

    // MARK: Entry points

    public static func read(contentsOf url: URL) throws -> Drawing {
        try read(data: try Data(contentsOf: url))
    }

    public static func read(data: Data) throws -> Drawing {
        guard !data.isEmpty else { throw Error.empty }
        var r = Reader(data)
        return try r.parse()
    }

    /// Decode JWW/CP932 (Shift-JIS) text bytes to a Swift String.
    ///
    /// Uses the system CoreFoundation Windows-31J table on Apple platforms, then `.shiftJIS`. A
    /// string that does not decode whole is decoded a character at a time, with `U+FFFD` for each
    /// byte that is part of no character, so one bad byte does not cost the rest. CP932 via
    /// CoreFoundation is reliable on Apple platforms; on Linux it may be unavailable.
    public static func decodeCP932(_ bytes: [UInt8]) -> String {
        if let whole = decodeWholeCP932(bytes) { return whole }
        var out = ""
        var i = 0
        while i < bytes.count {
            if bytes[i] < 0x80 {
                out.unicodeScalars.append(Unicode.Scalar(bytes[i]))
                i += 1
                continue
            }
            // A lead byte of a two-byte character is never decoded on its own.
            let isLead = (0x81...0x9F).contains(bytes[i]) || (0xE0...0xFC).contains(bytes[i])
            let width = isLead ? 2 : 1
            if i + width <= bytes.count, let one = decodeWholeCP932(Array(bytes[i..<i + width])) {
                out += one
                i += width
            } else {
                out += "\u{FFFD}"
                i += 1
            }
        }
        return out
    }

    /// The string the bytes are in CP932, nil when any of them does not decode.
    static func decodeWholeCP932(_ bytes: [UInt8]) -> String? {
        let data = Data(bytes)
        #if canImport(CoreFoundation)
            let cp932 = String.Encoding(
                rawValue: CFStringConvertEncodingToNSStringEncoding(
                    CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
            if let s = String(data: data, encoding: cp932) { return s }
        #endif
        return String(data: data, encoding: .shiftJIS)
    }

    /// Sniff: a JWW file begins with the ASCII bytes `"JwwData."`.
    public static func looksLikeJWW(_ data: Data) -> Bool {
        let magic: [UInt8] = Array("JwwData.".utf8)
        guard data.count >= magic.count else { return false }
        return Array(data.prefix(magic.count)) == magic
    }
}
