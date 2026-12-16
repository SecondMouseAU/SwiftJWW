import Foundation
import Testing

@testable import SwiftJWW

@Suite("DXF writer: the structure R2000 asks of a file")
struct DXFWriterStructureTests {
    let header = DXFWriterHeaderTests()
    let helper = DXFWriterTests()

    static let options: [DXFWriter.Options] = [
        .init(), .init(fullSize: true), .init(recoversDimensions: true),
        .init(fullSize: true, recoversDimensions: true),
    ]

    /// A block with a dimension record, an insert of it, and a dimension record of the drawing.
    var nested: JWW.Drawing {
        let inner = JWW.BlockDef(
            number: 1, name: "inner", elements: [.init(entity: helper.line(0, 0, 3, 3))])
        let outer = JWW.BlockDef(
            number: 2, name: "outer",
            elements: [
                .init(
                    entity: .insert(
                        def: 1, at: .init(x: 1, y: 1), scaleX: 1, scaleY: 1, rotationRad: 0,
                        layer: 0, color: 1)),
                helper.record(length: 10, label: "500"),
            ])
        let insert = JWW.Element(
            entity: .insert(
                def: 2, at: .init(x: 5, y: 5), scaleX: 2, scaleY: 2, rotationRad: 0.5, layer: 0,
                color: 1))
        return helper.drawing(
            [insert, helper.record(length: 20, label: "1,000")], blocks: [1: inner, 2: outer])
    }

    /// The drawings the structure is checked on, each with a name for the failure message.
    var drawings: [(name: String, drawing: JWW.Drawing)] {
        let recovered: JWW.Drawing = DimensionTests().drawing(DXFWriterRecoveryTests().sample)
        let bare = JWW.Drawing(version: 700, entities: [helper.line(0, 0, 1, 1)], counts: .init())
        return [
            (name: "empty", drawing: helper.drawing([])),
            (name: "bare entities", drawing: bare),
            (name: "one of each kind", drawing: header.mixed),
            (name: "named layer", drawing: header.named),
            (
                name: "every line type",
                drawing: helper.drawing(
                    DXFLineTypes.standard.keys.sorted().map {
                        DXFWriterLineTypeTests().line($0)
                    })
            ),
            (name: "loose dimension", drawing: recovered),
            (name: "blocks inside blocks", drawing: nested),
        ]
    }

    func raw(_ drawing: JWW.Drawing, _ options: DXFWriter.Options = .init()) throws -> RawDXF {
        try RawDXF(text: DXFWriter.string(drawing, options: options))
    }

    // MARK: the writer's output holds

    @Test("every drawing, with every option, has the structure R2000 asks of a file")
    func structureHolds() throws {
        for (name, drawing) in drawings {
            for option in Self.options {
                let check = DXFStructureCheck(try raw(drawing, option))
                #expect(check.violations.isEmpty, "\(name) with \(option): \(check.violations)")
            }
        }
    }

    @Test("a drawing with nothing in it still has the model space, paper space and layouts")
    func emptyDrawing() throws {
        let dxf = try raw(helper.drawing([]))
        #expect(dxf.records(in: "ENTITIES").isEmpty)
        let names = dxf.records(in: "BLOCKS").filter { $0.type == "BLOCK" }.compactMap(\.name)
        #expect(names == ["*Model_Space", "*Paper_Space"])
        #expect(dxf.records(in: "OBJECTS").filter { $0.type == "LAYOUT" }.count == 2)
    }

    @Test("the section order is header, classes, tables, blocks, entities, objects")
    func sectionOrder() throws {
        let dxf = try raw(header.mixed)
        #expect(dxf.sections == ["HEADER", "CLASSES", "TABLES", "BLOCKS", "ENTITIES", "OBJECTS"])
        #expect(dxf.comments == ["SwiftJWW"])
    }

    @Test("an entity in model space is owned by the *Model_Space block record")
    func modelSpaceOwner() throws {
        let dxf = try raw(header.mixed)
        let table = dxf.records(in: "TABLES").filter { $0.type == "BLOCK_RECORD" }
        let model = try #require(table.first { $0.name == "*Model_Space" }?.handle)
        let owners = Set(dxf.records(in: "ENTITIES").compactMap(\.owner))
        #expect(owners == [model])
    }

    @Test("a member of a block, and its BLOCK and ENDBLK, are owned by the block's record")
    func blockOwner() throws {
        let dxf = try raw(nested)
        let table = dxf.records(in: "TABLES").filter { $0.type == "BLOCK_RECORD" }
        var owner: String?
        var checked = 0
        for record in dxf.records(in: "BLOCKS") {
            if record.type == "BLOCK" {
                owner = table.first { $0.name == record.name }?.handle
                #expect(owner != nil, "\(record.name ?? "")")
            }
            #expect(record.owner == owner, "\(record.type) in \(owner ?? "no block")")
            checked += 1
        }
        // A BLOCK and an ENDBLK for each of *Model_Space, *Paper_Space, BLK1, BLK2 and two dimension
        // blocks (12), and the members: BLK1's line, BLK2's insert and dimension, and six pieces
        // in each dimension block (15).
        #expect(checked == 27)
        let names = Set(table.compactMap(\.name))
        #expect(names == ["*Model_Space", "*Paper_Space", "BLK1", "BLK2", "*D1", "*D2"])
    }

    @Test("a table record is owned by its table, whose own owner is 0")
    func tableOwner() throws {
        let dxf = try raw(header.named)
        var table: RawDXF.Record?
        for record in dxf.records(in: "TABLES") {
            if record.type == "TABLE" {
                table = record
                #expect(record.owner == "0")
            } else if record.type != "ENDTAB" {
                #expect(record.owner == table?.handle, "\(record.type) \(record.name ?? "")")
            }
        }
    }

    @Test("the handles are hexadecimal, unique, and the seed is the one after the last")
    func handlesAndSeed() throws {
        let dxf = try raw(nested, .init(recoversDimensions: true))
        let handles = dxf.records.filter { $0.type != "CLASS" && $0.type != "ENDTAB" }
            .compactMap(\.handle)
        let numbers = handles.compactMap { Int($0, radix: 16) }
        #expect(numbers.count == handles.count)
        #expect(Set(numbers).count == numbers.count)
        let seed = Int(dxf.variable("$HANDSEED", 5) ?? "", radix: 16)
        #expect(seed == (numbers.max() ?? 0) + 1)
        #expect(handles.allSatisfy { $0 == $0.uppercased() })
    }

    @Test("the subclass markers of each record kind are these, in this order")
    func markersInOrder() throws {
        let dxf = try raw(header.mixed)
        func markers(_ type: String) -> [String]? {
            dxf.records.first { $0.type == type }?.markers
        }
        #expect(markers("LINE") == ["AcDbEntity", "AcDbLine"])
        #expect(markers("CIRCLE") == ["AcDbEntity", "AcDbCircle"])
        #expect(markers("ARC") == ["AcDbEntity", "AcDbCircle", "AcDbArc"])
        #expect(markers("ELLIPSE") == ["AcDbEntity", "AcDbEllipse"])
        #expect(markers("POINT") == ["AcDbEntity", "AcDbPoint"])
        #expect(markers("TEXT") == ["AcDbEntity", "AcDbText", "AcDbText"])
        #expect(markers("INSERT") == ["AcDbEntity", "AcDbBlockReference"])
        #expect(
            markers("DIMENSION")
                == ["AcDbEntity", "AcDbDimension", "AcDbAlignedDimension", "AcDbRotatedDimension"])
        #expect(markers("BLOCK") == ["AcDbEntity", "AcDbBlockBegin"])
        #expect(markers("ENDBLK") == ["AcDbEntity", "AcDbBlockEnd"])
        #expect(markers("LTYPE") == ["AcDbSymbolTableRecord", "AcDbLinetypeTableRecord"])
        #expect(markers("LAYER") == ["AcDbSymbolTableRecord", "AcDbLayerTableRecord"])
        #expect(markers("APPID") == ["AcDbSymbolTableRecord", "AcDbRegAppTableRecord"])
        #expect(markers("BLOCK_RECORD") == ["AcDbSymbolTableRecord", "AcDbBlockTableRecord"])
        #expect(markers("LAYOUT") == ["AcDbPlotSettings", "AcDbLayout"])
        let tables = dxf.records.filter { $0.type == "TABLE" }
        #expect(tables.count == 9)
        for table in tables {
            let expected =
                table.name == "DIMSTYLE"
                ? ["AcDbSymbolTable", "AcDbDimStyleTable"] : ["AcDbSymbolTable"]
            #expect(table.markers == expected, "\(table.name ?? "")")
        }
    }

    @Test("the groups of a subclass come after its marker: an ARC's angles after AcDbArc")
    func arcAnglesAfterTheirMarker() throws {
        let dxf = try raw(header.mixed)
        let arc = try #require(dxf.records.first { $0.type == "ARC" })
        let codes = arc.groups.map(\.code)
        let marker = try #require(codes.lastIndex(of: 100))
        #expect(arc.groups[marker].value == "AcDbArc")
        #expect(codes[(marker + 1)...] == [50, 51])
        // The second marker of a TEXT closes the record.
        let text = try #require(dxf.records.first { $0.type == "TEXT" })
        #expect(text.groups.last == RawDXF.Group(code: 100, value: "AcDbText"))
    }

    @Test("a DIMENSION is type 32, names the Standard style and the block it draws")
    func dimensionGroups() throws {
        let dxf = try raw(helper.drawing([helper.record(length: 10, label: "500")]))
        let dimension = try #require(dxf.records(in: "ENTITIES").first)
        #expect(dimension.type == "DIMENSION")
        #expect(dimension.first(70) == "32")
        #expect(dimension.first(3) == "Standard")
        #expect(dimension.first(2) == "*D1")
        let block = try #require(dxf.records(in: "BLOCKS").first { $0.name == "*D1" })
        #expect(block.first(70) == "1")
    }

    @Test("the linetype table has ByBlock, ByLayer and Continuous, which the layers use")
    func linetypes() throws {
        let dxf = try raw(header.named)
        let names = dxf.records(in: "TABLES").filter { $0.type == "LTYPE" }.compactMap(\.name)
        #expect(names == ["ByBlock", "ByLayer", "Continuous"])
        let layers = dxf.records(in: "TABLES").filter { $0.type == "LAYER" }
        #expect(layers.allSatisfy { $0.first(6) == "Continuous" })
    }

    @Test("the root dictionary lists ACAD_GROUP and ACAD_LAYOUT, which lists both layouts")
    func objects() throws {
        let dxf = try raw(header.mixed)
        let objects = dxf.records(in: "OBJECTS")
        #expect(
            objects.map(\.type) == ["DICTIONARY", "DICTIONARY", "DICTIONARY", "LAYOUT", "LAYOUT"])
        let root = try #require(objects.first)
        #expect(root.values(3) == ["ACAD_GROUP", "ACAD_LAYOUT"])
        let layouts = try #require(objects.first { $0.handle == root.values(350).last })
        #expect(layouts.values(3) == ["Model", "Layout1"])
        let group = try #require(objects.first { $0.handle == root.values(350).first })
        #expect(group.values(3).isEmpty)
        let classes = dxf.records(in: "CLASSES")
        #expect(classes.map { $0.first(1) } == ["LAYOUT"])
    }

    // MARK: the checker finds what is wrong

    /// A good file for the tests to break: a line, an insert of a block with a dimension in it,
    /// a dimension of the drawing, and the blocks they need.
    func good() throws -> RawDXF {
        var elements: [JWW.Element] = [.init(entity: helper.line(0, 0, 9, 9))]
        elements += nested.elements
        let broken = helper.drawing(elements, blocks: nested.blocks)
        return try raw(broken)
    }

    func mutate(_ change: (inout RawDXF) -> Void) throws -> [String] {
        var dxf = try good()
        change(&dxf)
        return DXFStructureCheck(dxf).violations
    }

    func index(of type: String, section: String, in dxf: RawDXF, name: String? = nil) -> Int {
        dxf.records.firstIndex {
            $0.type == type && $0.section == section && (name == nil || $0.name == name)
        } ?? 0
    }

    @Test("the checker accepts the good file the mutations start from")
    func goodFile() throws {
        #expect(try mutate { _ in }.isEmpty)
    }

    @Test("an owner that names no record is found")
    func badOwner() throws {
        let found = try mutate { dxf in
            let i = index(of: "LINE", section: "ENTITIES", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 330 ? .init(code: 330, value: "FFFF") : $0
            }
        }
        #expect(found.contains { $0.contains("not owned by *Model_Space") })
    }

    @Test("a block with no block record is found")
    func missingBlockRecord() throws {
        let found = try mutate { dxf in
            dxf.records.removeAll { $0.type == "BLOCK_RECORD" && $0.name == "BLK1" }
        }
        #expect(found.contains { $0.contains("block records") })
    }

    @Test("a repeated handle is found")
    func repeatedHandle() throws {
        let found = try mutate { dxf in
            let a = index(of: "LINE", section: "ENTITIES", in: dxf)
            let b = index(of: "INSERT", section: "ENTITIES", in: dxf)
            let handle = dxf.records[a].handle ?? ""
            dxf.records[b].groups = dxf.records[b].groups.map {
                $0.code == 5 ? .init(code: 5, value: handle) : $0
            }
        }
        #expect(found.contains { $0.hasPrefix("handle ") })
    }

    @Test("a record with no handle is found")
    func missingHandle() throws {
        let found = try mutate { dxf in
            let i = index(of: "LAYER", section: "TABLES", in: dxf)
            dxf.records[i].groups.removeAll { $0.code == 5 }
        }
        #expect(found.contains { $0.contains("has no handle") })
    }

    @Test("a seed at or below the highest handle is found")
    func lowSeed() throws {
        let found = try mutate { dxf in
            dxf.header = dxf.header.map {
                $0.name == "$HANDSEED" ? (name: $0.name, groups: [.init(code: 5, value: "1")]) : $0
            }
        }
        #expect(found.contains { $0.contains("$HANDSEED") })
    }

    @Test("a missing or misplaced subclass marker is found")
    func badMarkers() throws {
        let missing = try mutate { dxf in
            let i = index(of: "LINE", section: "ENTITIES", in: dxf)
            dxf.records[i].groups.removeAll { $0.code == 100 && $0.value == "AcDbLine" }
        }
        #expect(missing.contains { $0.contains("has markers") })
        let swapped = try mutate { dxf in
            let i = index(of: "LINE", section: "ENTITIES", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 100 ? .init(code: 100, value: "AcDbCircle") : $0
            }
        }
        #expect(swapped.contains { $0.contains("has markers") })
    }

    @Test("a table count that is not the number of its records is found")
    func badTableCount() throws {
        let found = try mutate { dxf in
            let i = index(of: "TABLE", section: "TABLES", in: dxf, name: "LAYER")
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 70 ? .init(code: 70, value: "99") : $0
            }
        }
        #expect(found.contains { $0.contains("the LAYER table says 99") })
    }

    @Test("a missing required table record is found")
    func missingStandardStyle() throws {
        let found = try mutate { dxf in
            dxf.records.removeAll { $0.type == "STYLE" }
        }
        #expect(found.contains { $0.contains("no Standard") })
    }

    @Test("an INSERT of a block that does not exist is found")
    func insertOfNothing() throws {
        let found = try mutate { dxf in
            let i = index(of: "INSERT", section: "ENTITIES", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 2 ? .init(code: 2, value: "NOPE") : $0
            }
        }
        #expect(found.contains { $0.contains("an INSERT of NOPE") })
    }

    @Test("a DIMENSION without bit 32 or naming a style that is not there is found")
    func badDimension() throws {
        let bit = try mutate { dxf in
            let i = index(of: "DIMENSION", section: "ENTITIES", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 70 ? .init(code: 70, value: "0") : $0
            }
        }
        #expect(bit.contains { $0.contains("lacks bit 32") })
        let style = try mutate { dxf in
            let i = index(of: "DIMENSION", section: "ENTITIES", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.map {
                $0.code == 3 ? .init(code: 3, value: "ISO-25") : $0
            }
        }
        #expect(style.contains { $0.contains("names style ISO-25") })
    }

    @Test("a root dictionary without ACAD_GROUP, and a layout with no block record, are found")
    func badObjects() throws {
        let group = try mutate { dxf in
            let i = index(of: "DICTIONARY", section: "OBJECTS", in: dxf)
            dxf.records[i].groups = dxf.records[i].groups.filter { $0.value != "ACAD_GROUP" }
        }
        #expect(group.contains { $0.contains("no ACAD_GROUP") })
        let layout = try mutate { dxf in
            let i = index(of: "LAYOUT", section: "OBJECTS", in: dxf)
            // The last 330 is the block record the layout shows; the first is its owner.
            if let last = dxf.records[i].groups.lastIndex(where: { $0.code == 330 }) {
                dxf.records[i].groups[last].value = "FFFF"
            }
        }
        #expect(layout.contains { $0.contains("shows block record FFFF") })
    }

    @Test("an R12 header variable, and a header that is not R2000, are found")
    func badHeader() throws {
        let found = try mutate { dxf in
            dxf.header.append((name: "$HANDLING", groups: [.init(code: 70, value: "1")]))
            dxf.header = dxf.header.map {
                $0.name == "$ACADVER"
                    ? (name: $0.name, groups: [.init(code: 1, value: "AC1009")]) : $0
            }
        }
        #expect(found.contains { $0.contains("$HANDLING") })
        #expect(found.contains { $0.contains("AC1015") })
    }

    /// Sets the first group `code` of the first record `type` of `section` to `value`.
    func set(
        _ dxf: inout RawDXF, _ type: String, in section: String, name: String? = nil, code: Int,
        to value: String
    ) {
        let record = index(of: type, section: section, in: dxf, name: name)
        if let group = dxf.records[record].groups.firstIndex(where: { $0.code == code }) {
            dxf.records[record].groups[group].value = value
        }
    }

    @Test("a block member, a BLOCK and an ENDBLK owned by another record are found")
    func badBlockOwners() throws {
        let member = try mutate {
            set(&$0, "LINE", in: "BLOCKS", code: 330, to: "FFFF")
        }
        #expect(member.contains { $0.contains("LINE") && $0.contains("in BLK1 is owned by") })
        let begin = try mutate {
            set(&$0, "BLOCK", in: "BLOCKS", name: "BLK1", code: 330, to: "FFFF")
        }
        #expect(begin.contains { $0.contains("BLOCK BLK1 is not owned by its block record") })
        let end = try mutate {
            set(&$0, "ENDBLK", in: "BLOCKS", code: 330, to: "FFFF")
        }
        #expect(end.contains { $0.contains("the ENDBLK of") })
    }

    @Test("a table record, and a table, with the wrong owner are found")
    func badTableOwners() throws {
        let record = try mutate { set(&$0, "LAYER", in: "TABLES", code: 330, to: "FFFF") }
        #expect(record.contains { $0.contains("is not owned by its table") })
        let table = try mutate {
            set(&$0, "TABLE", in: "TABLES", name: "LAYER", code: 330, to: "FFFF")
        }
        #expect(table.contains { $0.contains("the LAYER table is owned by FFFF") })
    }

    @Test("a layout with the wrong owner, or one its block record does not name, is found")
    func badLayoutLinks() throws {
        let owner = try mutate { set(&$0, "LAYOUT", in: "OBJECTS", code: 330, to: "FFFF") }
        #expect(owner.contains { $0.contains("is not owned by ACAD_LAYOUT") })
        // The block record of model space names the layout of paper space instead.
        let paper = try good().records(in: "OBJECTS").filter { $0.type == "LAYOUT" }.last?.handle
        let link = try mutate {
            set(
                &$0, "BLOCK_RECORD", in: "TABLES", name: "*Model_Space", code: 340,
                to: paper ?? "")
        }
        #expect(link.contains { $0.contains("does not name it") })
    }

    @Test("a layer or a linetype that the tables do not have is found")
    func unknownLayerAndLinetype() throws {
        let layer = try mutate { set(&$0, "LINE", in: "ENTITIES", code: 8, to: "NOPE") }
        #expect(layer.contains { $0.contains("is on layer NOPE, not in LAYER") })
        let named = try mutate { set(&$0, "LAYER", in: "TABLES", name: "0-0", code: 6, to: "Nope") }
        #expect(named.contains { $0.contains("names linetype Nope, which is not in LTYPE") })
        let entity = try mutate { set(&$0, "LINE", in: "ENTITIES", code: 6, to: "Nope") }
        #expect(entity.contains { $0.contains("has linetype Nope, not in LTYPE") })
    }

    @Test("a dictionary entry that names no object is found")
    func dictionaryEntryOfNothing() throws {
        let found = try mutate {
            let i = index(of: "DICTIONARY", section: "OBJECTS", in: $0)
            if let group = $0.records[i].groups.firstIndex(where: { $0.code == 350 }) {
                $0.records[i].groups[group].value = "FFFF"
            }
        }
        #expect(found.contains { $0.contains("names a missing object") })
    }

    @Test("tables out of order, and a table that is not closed, are found")
    func tableOrderAndEnd() throws {
        let order = try mutate { dxf in
            let view = index(of: "TABLE", section: "TABLES", in: dxf, name: "VIEW")
            let ucs = index(of: "TABLE", section: "TABLES", in: dxf, name: "UCS")
            dxf.records[view].groups[0].value = "UCS"
            dxf.records[ucs].groups[0].value = "VIEW"
        }
        #expect(order.contains { $0.contains("tables are") })
        let end = try mutate { dxf in
            if let i = dxf.records.lastIndex(where: { $0.type == "ENDTAB" }) {
                dxf.records.remove(at: i)
            }
        }
        #expect(end.contains { $0.contains("ENDTAB") })
    }

    @Test("a record of a kind the check has no markers for is found")
    func unknownKind() throws {
        let found = try mutate { dxf in
            let i = index(of: "LINE", section: "ENTITIES", in: dxf)
            dxf.records[i].type = "SPLINE"
        }
        #expect(found.contains { $0.contains("no markers are known for") })
    }

    @Test("text that is not a DXF is refused, not read as a shorter file")
    func malformed() {
        #expect(throws: RawDXF.MalformedError.self) { try RawDXF(text: "0\nSECTION\n2\nHEADER\n") }
        #expect(throws: RawDXF.MalformedError.self) { try RawDXF(text: "x\ny\n") }
        #expect(throws: RawDXF.MalformedError.self) { try RawDXF(text: "0\nEOF") }
    }

    // MARK: real drawings

    @Test(
        "each real drawing, written every way, has the structure R2000 asks of a file",
        .enabled(if: !Fixtures.drawings.isEmpty), arguments: Fixtures.drawings)
    func realDrawings(_ url: URL) throws {
        let name = url.deletingPathExtension().lastPathComponent
        let drawing = try JWW.read(contentsOf: url)
        for option in Self.options {
            let check = DXFStructureCheck(try raw(drawing, option))
            #expect(
                check.violations.isEmpty, "\(name) with \(option): \(check.violations.prefix(5))")
        }
    }
}
