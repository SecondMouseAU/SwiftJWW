import Foundation

/// What R2007 asks of the structure of a DXF, checked on its raw group codes.
///
/// The invariants are those of Autodesk's DXF reference for R2000 and of `ezdxf`'s notes on the
/// file structure (`DXF Internals`): every record has a unique handle; every owner (group 330)
/// names a record of the right kind; every block has a block record; the tables, the `OBJECTS`
/// section and the subclass markers are there, in order. Nothing here is AutoCAD itself, which was
/// not run; it is what the documents above say AutoCAD reads.
struct DXFStructureCheck {
    typealias Block = (begin: RawDXF.Record, end: RawDXF.Record?, members: [RawDXF.Record])

    let dxf: RawDXF
    /// What is wrong, one line each; empty when the structure holds.
    private(set) var violations: [String] = []
    private let tables: [String: (header: RawDXF.Record, records: [RawDXF.Record])]
    private let blockList: [Block]
    private let entityList: [RawDXF.Record]

    /// The tables of R2007 in the order they are written.
    static let tableOrder = [
        "VPORT", "LTYPE", "LAYER", "STYLE", "VIEW", "UCS", "APPID", "DIMSTYLE", "BLOCK_RECORD",
    ]

    /// The sections in the order they are written.
    static let sectionOrder = ["HEADER", "CLASSES", "TABLES", "BLOCKS", "ENTITIES", "OBJECTS"]

    /// The names each table must hold, compared without regard to case as AutoCAD does.
    static let requiredNames: [String: [String]] = [
        "LTYPE": ["ByBlock", "ByLayer", "Continuous"], "LAYER": ["0"], "STYLE": ["Standard"],
        "APPID": ["ACAD"], "DIMSTYLE": ["Standard"],
        "BLOCK_RECORD": ["*Model_Space", "*Paper_Space"],
    ]

    /// The subclass markers (group 100) of each kind of record, in order.
    static let markers: [String: [String]] = [
        "LINE": ["AcDbEntity", "AcDbLine"],
        "CIRCLE": ["AcDbEntity", "AcDbCircle"],
        "ARC": ["AcDbEntity", "AcDbCircle", "AcDbArc"],
        "ELLIPSE": ["AcDbEntity", "AcDbEllipse"],
        "POINT": ["AcDbEntity", "AcDbPoint"],
        "TEXT": ["AcDbEntity", "AcDbText", "AcDbText"],
        "INSERT": ["AcDbEntity", "AcDbBlockReference"],
        "DIMENSION": [
            "AcDbEntity", "AcDbDimension", "AcDbAlignedDimension", "AcDbRotatedDimension",
        ],
        "BLOCK": ["AcDbEntity", "AcDbBlockBegin"],
        "ENDBLK": ["AcDbEntity", "AcDbBlockEnd"],
        "TABLE": ["AcDbSymbolTable"],
        "LTYPE": ["AcDbSymbolTableRecord", "AcDbLinetypeTableRecord"],
        "LAYER": ["AcDbSymbolTableRecord", "AcDbLayerTableRecord"],
        "STYLE": ["AcDbSymbolTableRecord", "AcDbTextStyleTableRecord"],
        "APPID": ["AcDbSymbolTableRecord", "AcDbRegAppTableRecord"],
        "DIMSTYLE": ["AcDbSymbolTableRecord", "AcDbDimStyleTableRecord"],
        "BLOCK_RECORD": ["AcDbSymbolTableRecord", "AcDbBlockTableRecord"],
        "DICTIONARY": ["AcDbDictionary"],
        "LAYOUT": ["AcDbPlotSettings", "AcDbLayout"],
    ]

    /// The groups each subclass of an entity holds, which come after its marker and before the next.
    static let groupsAfterMarker: [String: [String: [Int]]] = [
        "LINE": ["AcDbLine": [10, 20, 30, 11, 21, 31]],
        "CIRCLE": ["AcDbCircle": [10, 20, 30, 40]],
        "ARC": ["AcDbCircle": [10, 20, 30, 40], "AcDbArc": [50, 51]],
        "ELLIPSE": ["AcDbEllipse": [10, 20, 30, 11, 21, 31, 40, 41, 42]],
        "POINT": ["AcDbPoint": [10, 20, 30]],
        "TEXT": ["AcDbText": [10, 20, 30, 40, 1]],
        "INSERT": ["AcDbBlockReference": [2, 10, 20, 30]],
        "DIMENSION": [
            "AcDbDimension": [2, 3, 10, 20, 30, 11, 21, 31, 70, 1],
            "AcDbAlignedDimension": [13, 23, 33, 14, 24, 34, 50],
        ],
        "BLOCK": ["AcDbBlockBegin": [2, 70, 10, 20, 30, 3]],
    ]

    init(_ dxf: RawDXF) {
        self.dxf = dxf
        tables = DXFStructureCheck.tables(of: dxf)
        blockList = DXFStructureCheck.blocks(of: dxf)
        entityList = dxf.records(in: "ENTITIES")
        checkSections()
        checkHeader()
        checkHandles()
        checkMarkers()
        checkTables()
        checkBlocks()
        checkEntities()
        checkObjects()
    }

    private mutating func fail(_ message: String) { violations.append(message) }

    private static func number(_ handle: String?) -> Int? {
        handle.flatMap { Int($0.trimmingCharacters(in: .whitespaces), radix: 16) }
    }

    /// The label of a record in a message: its type, name and handle.
    private static func label(_ record: RawDXF.Record) -> String {
        "\(record.section) \(record.type) \(record.name ?? "") \(record.handle ?? "(no handle)")"
    }

    // MARK: sections and header

    private mutating func checkSections() {
        if dxf.sections != DXFStructureCheck.sectionOrder {
            fail("sections are \(dxf.sections), not \(DXFStructureCheck.sectionOrder)")
        }
    }

    private mutating func checkHeader() {
        if dxf.variable("$ACADVER", 1) != "AC1021" { fail("$ACADVER is not AC1021") }
        if dxf.variable("$INSUNITS", 70) != "4" { fail("$INSUNITS is not 4") }
        if dxf.variable("$MEASUREMENT", 70) != "1" { fail("$MEASUREMENT is not 1") }
        if dxf.variable("$HANDLING", 70) != nil { fail("$HANDLING is an R12 variable") }
        guard let seed = DXFStructureCheck.number(dxf.variable("$HANDSEED", 5)) else {
            fail("$HANDSEED is missing or not hexadecimal")
            return
        }
        let highest = dxf.records.compactMap { DXFStructureCheck.number($0.handle) }.max() ?? 0
        if seed <= highest { fail("$HANDSEED \(seed) is not above the highest handle \(highest)") }
    }

    // MARK: handles and markers

    /// The records that do not carry a handle: a `CLASS` is not an object of the drawing.
    private static let noHandle: Set<String> = ["CLASS", "ENDTAB"]

    private mutating func checkHandles() {
        var seen: [Int: RawDXF.Record] = [:]
        for record in dxf.records where !DXFStructureCheck.noHandle.contains(record.type) {
            guard let text = record.handle, let value = DXFStructureCheck.number(text) else {
                fail("\(DXFStructureCheck.label(record)) has no handle")
                continue
            }
            if value == 0 { fail("\(DXFStructureCheck.label(record)) has handle 0") }
            if let other = seen[value] {
                fail(
                    "handle \(text) is on \(DXFStructureCheck.label(other)) and "
                        + "\(DXFStructureCheck.label(record))")
            }
            seen[value] = record
            if record.type == "DIMSTYLE", record.first(5) != nil {
                fail("a DIMSTYLE keeps its handle in 105, not 5")
            }
        }
    }

    private mutating func checkMarkers() {
        for record in dxf.records where record.type != "CLASS" && record.type != "ENDTAB" {
            guard let expected = DXFStructureCheck.markers[record.type] else {
                fail("no markers are known for \(DXFStructureCheck.label(record))")
                continue
            }
            var wanted = expected
            if record.type == "TABLE", record.name == "DIMSTYLE" {
                wanted.append("AcDbDimStyleTable")
            }
            if record.markers != wanted {
                fail("\(DXFStructureCheck.label(record)) has markers \(record.markers)")
            }
            // The type, handle and owner come before the first marker, in that order.
            let before = record.groups.prefix { $0.code != 100 }.map(\.code)
            let head = record.type == "DIMSTYLE" ? [105, 330] : [5, 330]
            if record.type == "TABLE" {
                if before != [2, 5, 330] {
                    fail("\(DXFStructureCheck.label(record)) starts with groups \(before)")
                }
            } else if before != head {
                fail("\(DXFStructureCheck.label(record)) starts with groups \(before)")
            }
            // The groups of each entity subclass follow its marker.
            guard let after = DXFStructureCheck.groupsAfterMarker[record.type] else { continue }
            var markerIndex = -1
            var present: [[Int]] = []
            for group in record.groups {
                if group.code == 100 {
                    markerIndex += 1
                    present.append([])
                } else if markerIndex >= 0 {
                    present[markerIndex].append(group.code)
                }
            }
            for (index, marker) in record.markers.enumerated() {
                guard let codes = after[marker], present.indices.contains(index) else { continue }
                // A TEXT holds its groups in the first AcDbText and none in the second.
                let missing = codes.filter { !present[index].contains($0) }
                if !missing.isEmpty, !(record.type == "TEXT" && index == 2) {
                    fail(
                        "\(DXFStructureCheck.label(record)) lacks groups \(missing) after "
                            + "\(marker)")
                }
            }
        }
    }

    // MARK: tables

    /// The tables of the `TABLES` section by name: each header with the records that follow it.
    private static func tables(of dxf: RawDXF)
        -> [String: (header: RawDXF.Record, records: [RawDXF.Record])]
    {
        var found: [String: (header: RawDXF.Record, records: [RawDXF.Record])] = [:]
        var current: String?
        for record in dxf.records(in: "TABLES") {
            switch record.type {
            case "TABLE":
                current = record.name
                if let name = current { found[name] = (header: record, records: []) }
            case "ENDTAB": current = nil
            default: if let name = current { found[name]?.records.append(record) }
            }
        }
        return found
    }

    private func table(_ name: String) -> (header: RawDXF.Record, records: [RawDXF.Record])? {
        tables[name]
    }

    private mutating func checkTables() {
        let order = dxf.records(in: "TABLES").filter { $0.type == "TABLE" }.compactMap(\.name)
        if order != DXFStructureCheck.tableOrder {
            fail("tables are \(order), not \(DXFStructureCheck.tableOrder)")
        }
        let ends = dxf.records(in: "TABLES").filter { $0.type == "ENDTAB" }.count
        if ends != order.count { fail("\(order.count) tables and \(ends) ENDTAB") }
        for name in DXFStructureCheck.tableOrder {
            guard let (header, records) = table(name) else {
                fail("no \(name) table")
                continue
            }
            if header.owner != "0" {
                fail("the \(name) table is owned by \(header.owner ?? "nothing")")
            }
            if header.number(70) != Double(records.count) {
                fail(
                    "the \(name) table says \(header.first(70) ?? "?") records, has \(records.count)"
                )
            }
            for record in records {
                if record.type != name { fail("a \(record.type) in the \(name) table") }
                if record.owner != header.handle {
                    fail("\(DXFStructureCheck.label(record)) is not owned by its table")
                }
            }
            let names = records.compactMap { $0.name?.lowercased() }
            if Set(names).count != names.count { fail("the \(name) table repeats a name") }
            for required in DXFStructureCheck.requiredNames[name] ?? []
            where !names.contains(required.lowercased()) {
                fail("the \(name) table has no \(required)")
            }
        }
        // A layer names a linetype the LTYPE table has, and the layer table has layer 0.
        let linetypes = Set((table("LTYPE")?.records ?? []).compactMap { $0.name?.lowercased() })
        for layer in table("LAYER")?.records ?? [] {
            if let name = layer.first(6), !linetypes.contains(name.lowercased()) {
                fail("layer \(layer.name ?? "") names linetype \(name), which is not in LTYPE")
            }
        }
        // Applications named in extended data are registered.
        let applications = Set((table("APPID")?.records ?? []).compactMap { $0.name?.lowercased() })
        for record in dxf.records(in: "TABLES") {
            for name in record.values(1001) where !applications.contains(name.lowercased()) {
                fail(
                    "\(DXFStructureCheck.label(record)) has extended data of \(name), not an APPID")
            }
        }
    }

    // MARK: blocks and entities

    private var blockRecords: [RawDXF.Record] { table("BLOCK_RECORD")?.records ?? [] }

    private var modelRecordHandle: String? {
        blockRecords.first { $0.name?.lowercased() == "*model_space" }?.handle
    }

    /// The blocks of the `BLOCKS` section: each `BLOCK`, its `ENDBLK` and what lies between.
    private static func blocks(of dxf: RawDXF) -> [Block] {
        var found: [Block] = []
        for record in dxf.records(in: "BLOCKS") {
            switch record.type {
            case "BLOCK": found.append((begin: record, end: nil, members: []))
            case "ENDBLK": if !found.isEmpty { found[found.count - 1].end = record }
            default: if !found.isEmpty { found[found.count - 1].members.append(record) }
            }
        }
        return found
    }

    private mutating func checkBlocks() {
        let found = blockList
        let recordNames = blockRecords.compactMap { $0.name?.lowercased() }
        let blockNames = found.compactMap { $0.begin.name?.lowercased() }
        if Set(blockNames).count != blockNames.count { fail("a block name is repeated") }
        if Set(blockNames) != Set(recordNames) {
            fail("blocks \(blockNames.sorted()) are not the block records \(recordNames.sorted())")
        }
        for block in found {
            let name = block.begin.name ?? ""
            let record = blockRecords.first { $0.name?.lowercased() == name.lowercased() }
            guard let handle = record?.handle else { continue }
            if block.begin.owner != handle {
                fail("BLOCK \(name) is not owned by its block record")
            }
            guard let end = block.end else {
                fail("BLOCK \(name) has no ENDBLK")
                continue
            }
            if end.owner != handle {
                fail("the ENDBLK of \(name) is not owned by its block record")
            }
            if block.begin.first(8) != "0" { fail("BLOCK \(name) is not on layer 0") }
            for member in block.members where member.owner != handle {
                fail(
                    "\(DXFStructureCheck.label(member)) in \(name) is owned by \(member.owner ?? "nothing")"
                )
            }
        }
        let ends = dxf.records(in: "BLOCKS").filter { $0.type == "ENDBLK" }.count
        if ends != found.count { fail("\(found.count) blocks and \(ends) ENDBLK") }
        for record in blockRecords {
            if record.first(340) == nil {
                fail("block record \(record.name ?? "") has no layout group")
            }
            if [70, 280, 281].contains(where: { record.first($0) == nil }) {
                fail("block record \(record.name ?? "") lacks R2007's groups")
            }
        }
    }

    private mutating func checkEntities() {
        let names = Set(blockList.compactMap { $0.begin.name?.lowercased() })
        let layers = Set((table("LAYER")?.records ?? []).compactMap { $0.name?.lowercased() })
        let styles = Set((table("DIMSTYLE")?.records ?? []).compactMap { $0.name?.lowercased() })
        let linetypes = Set((table("LTYPE")?.records ?? []).compactMap { $0.name?.lowercased() })
        let anonymous = Dictionary(
            blockList.compactMap { block in
                block.begin.name.map { ($0, Int(block.begin.number(70) ?? 0) & 1 != 0) }
            }, uniquingKeysWith: { first, _ in first })
        let model = modelRecordHandle
        for entity in entityList where entity.owner != model {
            fail("\(DXFStructureCheck.label(entity)) is not owned by *Model_Space")
        }
        for entity in entityList + blockList.flatMap(\.members) {
            if let layer = entity.first(8), !layers.contains(layer.lowercased()) {
                fail("\(DXFStructureCheck.label(entity)) is on layer \(layer), not in LAYER")
            }
            if let linetype = entity.first(6), !linetypes.contains(linetype.lowercased()) {
                fail("\(DXFStructureCheck.label(entity)) has linetype \(linetype), not in LTYPE")
            }
            if entity.type == "INSERT", let name = entity.name, !names.contains(name.lowercased()) {
                fail("an INSERT of \(name), which is not a block")
            }
            guard entity.type == "DIMENSION" else { continue }
            if let name = entity.name {
                if !names.contains(name.lowercased()) {
                    fail("a DIMENSION names block \(name), which is not a block")
                } else if anonymous[name] != true {
                    fail("block \(name) of a DIMENSION is not anonymous")
                }
            }
            if let style = entity.first(3), !styles.contains(style.lowercased()) {
                fail("a DIMENSION names style \(style), which is not in DIMSTYLE")
            }
            // Bit 32 is always set from R13 on.
            if Int(entity.number(70) ?? 0) & 32 == 0 { fail("a DIMENSION type lacks bit 32") }
        }
    }

    // MARK: objects

    private mutating func checkObjects() {
        let instances = dxf.records(in: "OBJECTS").filter { $0.type == "LAYOUT" }.count
        for record in dxf.records(in: "CLASSES") where record.first(1) == "LAYOUT" {
            if record.first(91) != "\(instances)" {
                fail("the LAYOUT class does not count its \(instances) objects")
            }
        }
        let objects = dxf.records(in: "OBJECTS")
        let byHandle = Dictionary(
            objects.compactMap { record in record.handle.map { ($0.uppercased(), record) } },
            uniquingKeysWith: { first, _ in first })
        guard let root = objects.first, root.type == "DICTIONARY" else {
            fail("the first object is not the root dictionary")
            return
        }
        if root.owner != "0" { fail("the root dictionary has owner \(root.owner ?? "nothing")") }
        func entries(_ dictionary: RawDXF.Record) -> [String: String] {
            var found: [String: String] = [:]
            var name: String?
            for group in dictionary.groups {
                if group.code == 3 { name = group.value }
                if group.code == 350, let key = name { found[key] = group.value }
            }
            return found
        }
        let rootEntries = entries(root)
        for key in ["ACAD_GROUP", "ACAD_LAYOUT"] where rootEntries[key] == nil {
            fail("the root dictionary has no \(key)")
        }
        for dictionary in objects where dictionary.type == "DICTIONARY" {
            if dictionary.handle != root.handle && dictionary.owner != root.handle {
                fail("\(DXFStructureCheck.label(dictionary)) is not owned by the root dictionary")
            }
            for (name, target) in entries(dictionary) where byHandle[target.uppercased()] == nil {
                fail("\(DXFStructureCheck.label(dictionary)) entry \(name) names a missing object")
            }
        }
        let layoutDictionary = rootEntries["ACAD_LAYOUT"].flatMap { byHandle[$0.uppercased()] }
        let layouts = objects.filter { $0.type == "LAYOUT" }
        var layoutNames: [String] = []
        for layout in layouts {
            if layout.owner != layoutDictionary?.handle {
                fail("\(DXFStructureCheck.label(layout)) is not owned by ACAD_LAYOUT")
            }
            // The groups of the AcDbLayout subclass: its name, and the block record it shows.
            var inLayout = false
            var shown: String?
            for group in layout.groups {
                if group.code == 100 { inLayout = group.value == "AcDbLayout" }
                if inLayout, group.code == 1 { layoutNames.append(group.value) }
                if inLayout, group.code == 330 { shown = group.value }
            }
            let record = blockRecords.first { $0.handle?.uppercased() == shown?.uppercased() }
            if record == nil {
                fail("\(DXFStructureCheck.label(layout)) shows block record \(shown ?? "nothing")")
            } else if record?.first(340)?.uppercased() != layout.handle?.uppercased() {
                fail("the block record of \(DXFStructureCheck.label(layout)) does not name it")
            }
        }
        if layoutNames.sorted() != ["Layout1", "Model"] {
            fail("layouts are \(layoutNames), not Model and Layout1")
        }
        if let dictionary = layoutDictionary, Set(entries(dictionary).keys) != Set(layoutNames) {
            fail("ACAD_LAYOUT lists \(entries(dictionary).keys.sorted()), not \(layoutNames)")
        }
        // Each layout is the one block record's layout, and the two default records have one.
        for name in ["*model_space", "*paper_space"] {
            let target = blockRecords.first { $0.name?.lowercased() == name }?.first(340)
            if target == nil || target == "0" { fail("\(name) has no layout") }
        }
        for record in blockRecords {
            guard let target = record.first(340), target != "0" else { continue }
            if byHandle[target.uppercased()]?.type != "LAYOUT" {
                fail("block record \(record.name ?? "") names \(target), which is not a LAYOUT")
            }
        }
    }
}
