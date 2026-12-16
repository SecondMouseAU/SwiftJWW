import Foundation
import SwiftDXF
import Testing

@testable import SwiftJWW

@Suite("DXF writer: line types")
struct DXFWriterLineTypeTests {
    typealias Builder = SwiftJWWTests.Builder

    let helper = DXFWriterTests()

    /// A horizontal line at height `y` with the line type `number`.
    func line(_ number: Int, y: Double = 0, group: Int = 0) -> JWW.Element {
        element(helper.line(0, y, 10, y), number, group: group)
    }

    func element(_ entity: JWW.Entity, _ number: Int, group: Int = 0) -> JWW.Element {
        JWW.Element(entity: entity, attributes: .init(layerGroup: group, lineType: number))
    }

    /// The group 6 of each entity, in file order.
    func written(_ drawing: JWW.Drawing, _ options: DXFWriter.Options = .init()) throws -> [String]
    {
        try ReferenceDXF(text: DXFWriter.string(drawing, options: options)).entities.map(\.lineType)
    }

    /// The records of the `LTYPE` table after `ByBlock`, `ByLayer` and `Continuous`.
    func usedRecords(_ dxf: String) throws -> [ReferenceDXF.Entity] {
        let records = try ReferenceDXF(text: dxf).tableRecords.filter { $0.type == "LTYPE" }
        #expect(records.prefix(3).map { $0.text(2) } == ["ByBlock", "ByLayer", "Continuous"])
        return Array(records.dropFirst(3))
    }

    // MARK: centre, dashed and solid

    @Test("a centre line, a dashed line and a solid line name different line types")
    func centreDashedSolid() throws {
        let dwg = helper.drawing([line(5), line(2, y: 1), line(1, y: 2)])
        #expect(try written(dwg) == ["CENTER1", "DASHED1", "Continuous"])
        // As a consumer reads them, each with its pattern in the table.
        let read = try DXF.read(text: DXFWriter.string(dwg))
        #expect(
            read.entities.indices.map { read.effectiveLineType(ofEntityAt: $0) }
                == ["CENTER1", "DASHED1", "Continuous"])
        #expect(read.lineType(named: "CENTER1")?.pattern == [6.25, -1.25, 1.25, -1.25])
        #expect(read.lineType(named: "CENTER1")?.patternLength == 10)
        #expect(read.lineType(named: "DASHED1")?.pattern == [1.25, -1.25])
        #expect(read.lineType(named: "Continuous")?.isContinuous == true)
        #expect(read.warnings.isEmpty, "\(read.warnings)")
    }

    /// Jw_cad's own line types as its DXF export names and draws them.
    static let exported: [(Int, String, [Double])] = [
        (1, "Continuous", []), (2, "DASHED1", [1.25, -1.25]), (3, "DASHED2", [2.5, -2.5]),
        (4, "DASHED3", [3.75, -1.25]), (5, "CENTER1", [6.25, -1.25, 1.25, -1.25]),
        (6, "CENTER2", [12.5, -2.5, 2.5, -2.5]),
        (7, "PHANTOM1", [3.25, -1.25, 1.25, -1.25, 1.25, -1.25]),
        (8, "PHANTOM2", [10, -2.5, 1.25, -2.5, 1.25, -2.5]), (9, "DOT", [0.625, -1.875]),
        (11, "RAND1", [1, -2, 3, -4]), (12, "RAND2", [2, -3, 4, -5]),
        (13, "RAND3", [3, -4, 5, -6]), (14, "RAND4", [4, -5, 6, -7]),
        (15, "RAND5", [5, -6, 7, -8]), (16, "LONG1", [32.5, -2.5, 2.5, -2.5]),
        (17, "LONG2", [30, -2.5, 1.25, -2.5, 1.25, -2.5]), (18, "LONG3", [37.5, -2.5]),
        (19, "LONG4", [75, -5]),
    ]

    @Test(
        "each of Jw_cad's numbers has the name and pattern of its DXF export",
        arguments: exported)
    func standardTypes(number: Int, name: String, pattern: [Double]) throws {
        let text = DXFWriter.string(helper.drawing([line(number)]))
        #expect(try ReferenceDXF(text: text).entities.map(\.lineType) == [name])
        let record = try #require(
            try ReferenceDXF(text: text).tableRecords.first {
                $0.type == "LTYPE" && $0.text(2) == name
            })
        #expect((record.groups[49] ?? []).compactMap(Double.init) == pattern)
    }

    @Test(
        "a number that is no line type is written as solid",
        arguments: [0, 10, 20, 30, 63, 100, 255])
    func otherNumbers(number: Int) throws {
        let text = DXFWriter.string(helper.drawing([line(number)]))
        #expect(try ReferenceDXF(text: text).entities.map(\.lineType) == ["Continuous"])
        #expect(try usedRecords(text).isEmpty)
    }

    @Test("every kind of entity names its element's line type")
    func everyKind() throws {
        let at = JWW.Point(x: 1, y: 2)
        func arc(ratio: Double, full: Bool) -> JWW.Entity {
            .arc(
                center: at, radius: 3, start: 0, sweep: .pi, tilt: 0, ratio: ratio, full: full,
                layer: 0, color: 1)
        }
        let member = line(3)
        let dwg = helper.drawing(
            [
                line(2), element(arc(ratio: 1, full: false), 5),
                element(arc(ratio: 1, full: true), 6), element(arc(ratio: 0.5, full: true), 7),
                element(helper.dot(1, 2), 9), element(helper.text("A", 1, 2), 3),
                element(
                    .insert(
                        def: 7, at: at, scaleX: 1, scaleY: 1, rotationRad: 0, layer: 0, color: 1),
                    4),
            ], blocks: [7: .init(number: 7, name: "b", elements: [member])])
        let dxf = try ReferenceDXF(text: DXFWriter.string(dwg))
        #expect(
            dxf.entities.map(\.type)
                == ["LINE", "ARC", "CIRCLE", "ELLIPSE", "POINT", "TEXT", "INSERT"])
        #expect(
            dxf.entities.map(\.lineType)
                == ["DASHED1", "CENTER1", "CENTER2", "PHANTOM1", "DOT", "DASHED2", "DASHED3"])
        #expect(dxf.blocks["BLK7"]?.map(\.lineType) == ["DASHED2"])
    }

    // MARK: the table

    @Test("the table has one record for each line type used, in number order, with its pattern")
    func table() throws {
        let dwg = helper.drawing([line(9), line(5, y: 1), line(5, y: 2), line(1, y: 3)])
        let text = DXFWriter.string(dwg)
        let records = try usedRecords(text)
        #expect(records.map { $0.text(2) } == ["CENTER1", "DOT"])
        let centre = try #require(records.first)
        #expect(centre.number(73) == 4 && centre.number(40) == 10)
        #expect(centre.groups[49]?.compactMap(Double.init) == [6.25, -1.25, 1.25, -1.25])
        // Each element is a plain dash or gap.
        #expect(centre.groups[74] == ["0", "0", "0", "0"])
        let dxf = try ReferenceDXF(text: text)
        let header = try #require(dxf.tableRecords.first { $0.text(2) == "LTYPE" })
        #expect(header.number(70) == 5)
    }

    @Test("a line type used only in a block is in the table")
    func tableForBlocks() throws {
        let dwg = helper.drawing(
            [], blocks: [1: .init(number: 1, name: "b", elements: [line(7)])])
        #expect(try usedRecords(DXFWriter.string(dwg)).map { $0.text(2) } == ["PHANTOM1"])
    }

    @Test("every pattern's length is the sum of its dashes and gaps")
    func patternLengths() throws {
        let dwg = helper.drawing(DXFLineTypes.standard.keys.sorted().map { line($0) })
        let records = try usedRecords(DXFWriter.string(dwg))
        #expect(records.count == DXFLineTypes.standard.count)
        for record in records {
            let pattern = try #require(record.groups[49]).compactMap(Double.init)
            #expect(record.number(73) == Double(pattern.count), "\(record.text(2) ?? "")")
            #expect(record.number(40) == pattern.reduce(0) { $0 + abs($1) })
        }
    }

    // MARK: the pattern scale

    @Test("at full size the patterns take the write-target layer group's scale")
    func patternScale() throws {
        // Group 0 is the write target of the builder's header.
        var dwg = helper.drawing([line(5)], scales: [0: 80])
        dwg.layerGroups[0].state = 3
        func scale(_ drawing: JWW.Drawing, _ options: DXFWriter.Options) throws -> String? {
            try ReferenceDXF(text: DXFWriter.string(drawing, options: options))
                .header["$LTSCALE"]?[40]
        }
        #expect(try scale(dwg, .init(fullSize: true)) == "80.000000")
        #expect(try scale(dwg, .init()) == nil)
        // A drawing of solid lines has no pattern to scale.
        dwg.elements = [line(1)]
        #expect(try scale(dwg, .init(fullSize: true)) == nil)
        // Without a write-target group none is chosen.
        dwg.elements = [line(5)]
        dwg.layerGroups[0].state = 2
        #expect(try scale(dwg, .init(fullSize: true)) == nil)
    }

    // MARK: SXF line types, named by the file's header

    /// CP932 bytes of "1点鎖線A" and "2点鎖線A".
    static let chain: [UInt8] = [0x31, 0x93, 0x5F, 0x8D, 0xBD, 0x90, 0xFC, 0x41]
    static let doubleChain: [UInt8] = [0x32, 0x93, 0x5F, 0x8D, 0xBD, 0x90, 0xFC, 0x41]

    /// A JWW of one line for each of `numbers`, with SXF line type `slots` in its header.
    func file(_ numbers: [Int], slots: [Int: (name: [UInt8], segments: [Double])]) throws
        -> JWW.Drawing
    {
        var b = Builder()
        b.header(sxfLineTypes: slots)
        b.u16(numbers.count)
        for (i, number) in numbers.enumerated() {
            if i == 0 { b.classTag("CDataSen") } else { b.u16(0x8001) }
            b.senFields(0, Double(i), 10, Double(i), penStyle: number)
        }
        return try JWW.read(data: b.d)
    }

    static let slots: [Int: (name: [UInt8], segments: [Double])] = [
        1: (Array("continuous".utf8), []),
        3: (Array("dashed spaced".utf8), [6, 6]),
        16: (Array("undefined".utf8), []),
        17: (chain, [400, 56, 40, 56]),
        18: (doubleChain, [240, 56, 40, 56, 40, 56]),
        19: (doubleChain, []),
        20: ([], [3, 1]),
        21: (chain, [400, 56, 40, 56]),
        22: (Array("DASHED1".utf8), [9, 1]),
        23: (Array("ByLayer".utf8), []),
        24: (Array("a/b:c".utf8), [2, 1]),
    ]

    @Test("the header's SXF line types are read with their numbers, names and segments")
    func sxfRead() throws {
        let types = try file([], slots: Self.slots).sxfLineTypes
        #expect(types.map(\.number) == [31, 33, 46, 47, 48, 49, 50, 51, 52, 53, 54])
        #expect(types[1] == .init(number: 33, name: "dashed spaced", segments: [6, 6]))
        #expect(types[3] == .init(number: 47, name: "1点鎖線A", segments: [400, 56, 40, 56]))
        #expect(types[6] == .init(number: 50, name: "", segments: [3, 1]))
        #expect(try file([], slots: [:]).sxfLineTypes.isEmpty)
    }

    @Test("an SXF line type takes the header's name, as Jw_cad's export writes it")
    func sxfNames() throws {
        let numbers = [31, 33, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55]
        let dwg = try file(numbers, slots: Self.slots)
        let chain = "1点鎖線A"
        let double = "2点鎖線A"
        #expect(
            try written(dwg) == [
                "Continuous", "dashed_spaced", "undefined", chain, double,
                // A name an earlier record has takes the slot of the header's table, as in Jw_cad's
                // export: line type 49 is slot 19. A pattern with no name takes the number.
                "\(double)_19", "JWW50", "\(chain)_21", "DASHED1_22", "ByLayer_23", "a_b_c",
                // A number the header does not define.
                "Continuous",
            ])
    }

    @Test("a name that is taken with its slot takes the slot again")
    func sxfRepeatedSuffix() throws {
        let slots: [Int: (name: [UInt8], segments: [Double])] = [
            17: (Array("a_19".utf8), [1, 1]), 18: (Array("a".utf8), [2, 1]),
            19: (Array("A".utf8), [3, 1]),
        ]
        let dwg = try file([47, 48, 49], slots: slots)
        #expect(try written(dwg) == ["a_19", "a", "A_19_19"])
    }

    @Test("SXF records hold the header's lengths, a dash and a gap by turns")
    func sxfTable() throws {
        let dwg = try file([47, 46], slots: Self.slots)
        let records = try usedRecords(DXFWriter.string(dwg))
        let chain = "1点鎖線A"
        #expect(records.map { $0.text(2) } == ["undefined", chain])
        #expect(records.last?.groups[49]?.compactMap(Double.init) == [400, -56, 40, -56])
        #expect(records.last?.number(40) == 552)
        #expect(records.first?.number(73) == 0)
    }

    @Test("every name an SXF drawing writes is in its table, and the structure holds")
    func sxfStructure() throws {
        let dwg = try file([31, 33, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55], slots: Self.slots)
        let text = DXFWriter.string(dwg)
        #expect(DXFStructureCheck(try RawDXF(text: text)).violations == [])
        let read = try DXF.read(text: text)
        for index in read.entities.indices {
            let name = try #require(read.lineTypeName(ofEntityAt: index))
            #expect(read.lineType(named: name) != nil, "\(name)")
        }
    }

    // MARK: Japanese names, as they are

    @Test("SwiftDXF reads each name as the header has it, from the table and from the entities")
    func japaneseNames() throws {
        let slots: [Int: (name: [UInt8], segments: [Double])] = [
            17: (Self.chain, [400, 56, 40, 56]), 18: (Self.chain, [240, 56]),
            19: (Self.chain + [0x20] + Self.chain, [3, 1]), 20: (Array("a b/c".utf8), [2, 1]),
        ]
        let dwg = try file([47, 48, 49, 50], slots: slots)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DXFWriterLineTypeTests-\(UUID().uuidString).dxf")
        defer { try? FileManager.default.removeItem(at: url) }
        try DXFWriter.write(dwg, to: url)
        // The bytes of the file are the string's in UTF-8, with nothing escaped.
        #expect(try Data(contentsOf: url) == Data(DXFWriter.string(dwg).utf8))
        #expect(!DXFWriter.string(dwg).contains("\\U+"))
        let read = try DXF.read(contentsOf: url)
        let names = ["1点鎖線A", "1点鎖線A_18", "1点鎖線A_1点鎖線A", "a_b_c"]
        #expect(read.entities.indices.map { read.lineTypeName(ofEntityAt: $0) } == names)
        // The record's name may be changed to be a symbol name. Its description is not.
        #expect(
            names.map { read.lineType(named: $0)?.description }
                == ["1点鎖線A", "1点鎖線A", "1点鎖線A 1点鎖線A", "a b/c"])
        #expect(read.warnings.isEmpty, "\(read.warnings)")
    }

    @Test("a full-width space at either end of a name is kept from a reader's trimming")
    func edgeSpaces() throws {
        var dwg = try file([47, 48, 49], slots: [:])
        dwg.sxfLineTypes = [
            .init(number: 47, name: "\u{3000}線\u{3000}種\u{3000}", segments: [1, 1]),
            .init(number: 48, name: "線\u{3000}種", segments: [2, 1]),
            .init(number: 49, name: "\u{3000}", segments: [3, 1]),
        ]
        let read = try DXF.read(text: DXFWriter.string(dwg))
        #expect(
            read.entities.indices.map { read.lineTypeName(ofEntityAt: $0) }
                == ["_線\u{3000}種_", "線\u{3000}種", "_"])
    }

    @Test("a line break in a name, which no value can hold, is a space")
    func lineBreakInName() throws {
        var dwg = try file([47], slots: [:])
        dwg.sxfLineTypes = [.init(number: 47, name: "a\r\nb\u{2028}c", segments: [1, 1])]
        let text = DXFWriter.string(dwg)
        #expect(DXFStructureCheck(try RawDXF(text: text)).violations == [])
        let read = try DXF.read(text: text)
        #expect(read.lineTypeName(ofEntityAt: 0) == "a__b_c")
        #expect(read.lineType(named: "a__b_c")?.description == "a  b c")
    }

    // MARK: dimensions and blocks

    /// A dimension record from a file, whose parts have line types of their own.
    func record() throws -> JWW.Drawing {
        var b = Builder()
        b.header()
        b.u16(1)
        b.classTag("CDataSunpou")
        b.base(penStyle: 9, layer: 3)
        b.senFields(0, 0, 10, 0, penStyle: 2)
        b.mojiFields("100", penStyle: 3)
        b.u16(0)
        b.senFields(0, 0, 0, 1, penStyle: 5)
        b.senFields(10, 0, 10, 1, penStyle: 6)
        for number in [7, 8, 1, 1] { b.tenFields(0, 0, penStyle: number) }
        return try JWW.read(data: b.d)
    }

    @Test("a DIMENSION takes the record's line type and each part of its block its own")
    func dimensionRecord() throws {
        let dxf = try ReferenceDXF(text: DXFWriter.string(try record()))
        let dimension = try #require(dxf.entities.first)
        #expect(dimension.type == "DIMENSION" && dimension.lineType == "DOT")
        let name = try #require(dimension.text(2))
        #expect(
            dxf.blocks[name]?.map(\.lineType)
                == ["DASHED1", "DASHED2", "CENTER1", "CENTER2", "PHANTOM1", "PHANTOM2"])
    }

    @Test("the parts keep their line types through a block and its expansion")
    func dimensionInBlock() throws {
        var dwg = try record()
        let member = try #require(dwg.elements.first)
        dwg.blocks = [1: .init(number: 1, name: "b", elements: [member])]
        dwg.elements = [
            .init(
                entity: .insert(
                    def: 1, at: .init(x: 5, y: 5), scaleX: 2, scaleY: 2, rotationRad: 0, layer: 0,
                    color: 1))
        ]
        var expanded = dwg
        expanded.elements = dwg.expandingBlocks().elements
        let dxf = try ReferenceDXF(text: DXFWriter.string(expanded))
        // The block definition and the expanded drawing each write the dimension.
        for name in ["*D1", "*D2"] {
            #expect(
                dxf.blocks[name]?.map(\.lineType)
                    == ["DASHED1", "DASHED2", "CENTER1", "CENTER2", "PHANTOM1", "PHANTOM2"],
                "\(name)")
        }
    }

    @Test("a record older than 4.20, written as its parts, keeps their line types")
    func oldRecord() throws {
        let parts = [helper.line(0, 0, 4, 0), helper.text("R5", 2, 1)]
        var element = JWW.Element(
            entity: .dimension(parts: parts, layer: 0), attributes: .init(lineType: 9))
        #expect(try written(helper.drawing([element])) == ["DOT", "DOT"])
        element.partLineTypes = [2, 5]
        #expect(try written(helper.drawing([element])) == ["DASHED1", "CENTER1"])
        // Line types kept for another number of parts are not handed out by position.
        element.partLineTypes = [2]
        #expect(try written(helper.drawing([element])) == ["DOT", "DOT"])
    }

    @Test("a rebuilt dimension keeps each piece's line type and takes its dimension line's")
    func rebuiltDimension() throws {
        var dwg = DimensionTests().drawing(DXFWriterRecoveryTests().sample)
        let options = DXFWriter.Options(recoversDimensions: true)
        let found = try #require(dwg.recoveringDimensions().dimensions.first)
        let numbers: [JWW.RecoveredDimension.Role: Int] = [
            .valueText: 3, .dimensionLine: 2, .extensionLine: 5, .arrowPoint: 100,
        ]
        for piece in found.pieces {
            dwg.elements[piece.index].attributes.lineType = try #require(numbers[piece.role])
        }
        let output = DXFWriter.output(dwg, options: options)
        let dxf = try ReferenceDXF(text: output.text)
        let handle = try #require(output.report.recoveredDimensions.first)
        let dimension = try #require(dxf.entities.first { $0.text(5) == handle })
        #expect(dimension.lineType == "DASHED1")
        let names: [JWW.RecoveredDimension.Role: String] = [
            .valueText: "DASHED2", .dimensionLine: "DASHED1", .extensionLine: "CENTER1",
            .arrowPoint: "Continuous",
        ]
        let blockName = try #require(dimension.text(2))
        let block = try #require(dxf.blocks[blockName])
        #expect(block.map(\.lineType) == found.pieces.map { names[$0.role] })
    }
}
