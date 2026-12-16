import Foundation

extension DXFEmitter {
    /// The dimension style every `DIMENSION` names and the `DIMSTYLE` table holds.
    static let dimensionStyleName = "Standard"

    /// The `LTYPE` records: the two R2007 needs for entities that take their line type from the
    /// layer or the block, the solid line the layers use, then each other line type the entities
    /// use, in the order of the JWW numbers.
    private var lineTypeRecords: [DXFLineTypes.LineType] {
        ["ByBlock", "ByLayer"].map {
            DXFLineTypes.LineType(name: $0, description: "", pattern: [])
        } + [DXFLineTypes.continuous] + usedLineTypes.sorted().map { lineTypes[$0] }
    }

    /// The `TABLES` section: the tables R2007 needs, the layers and line types the entities use and
    /// the block records of every block written.
    ///
    /// A layer with a JWW name carries it as its description, in the extended data AutoCAD keeps
    /// layer descriptions in. The tables with nothing to list (viewports, views, user coordinate
    /// systems) are empty.
    mutating func tables() -> String {
        var s = "0\nSECTION\n2\nTABLES\n"
        s += tableHeader("VPORT", count: 0) + "0\nENDTAB\n"

        let ltype = structure.table("LTYPE")
        let types = lineTypeRecords
        s += tableHeader("LTYPE", count: types.count)
        for type in types {
            s += record(
                "LTYPE", table: ltype, subclass: "AcDbLinetypeTableRecord",
                name: DXFWriter.dxfText(type.name))
            let length = type.pattern.reduce(0) { $0 + abs($1) }
            // Group 3 of an SXF line type is the header's name, which may be Japanese.
            s += "70\n0\n3\n\(DXFWriter.dxfText(type.description))\n"
            s += "72\n65\n73\n\(type.pattern.count)\n"
            s += "40\n\(type.pattern.isEmpty ? "0.0" : DXFWriter.number(length))\n"
            // 74 is 0 for a plain dash or gap, which R13 and later ask for after each.
            for element in type.pattern { s += "49\n\(DXFWriter.number(element))\n74\n0\n" }
        }
        s += "0\nENDTAB\n"

        let names = Set(layers.keys).union(["0"]).sorted()
        let layerTable = structure.table("LAYER")
        s += tableHeader("LAYER", count: names.count)
        for name in names {
            s += record("LAYER", table: layerTable, subclass: "AcDbLayerTableRecord", name: name)
            s += "70\n0\n62\n7\n6\nContinuous\n"
            if let description = layers[name], !description.isEmpty {
                s += "1001\nAcAecLayerStandard\n1000\n\n1000\n\(DXFWriter.dxfText(description))\n"
            }
        }
        s += "0\nENDTAB\n"

        s += tableHeader("STYLE", count: 1)
        s += record(
            "STYLE", table: structure.table("STYLE"), subclass: "AcDbTextStyleTableRecord",
            name: "Standard")
        s += "70\n0\n40\n0.0\n41\n1.0\n50\n0.0\n71\n0\n42\n2.5\n3\ntxt\n4\n\n0\nENDTAB\n"

        s += tableHeader("VIEW", count: 0) + "0\nENDTAB\n"
        s += tableHeader("UCS", count: 0) + "0\nENDTAB\n"

        var applications = ["ACAD"]
        if layers.values.contains(where: { !$0.isEmpty }) {
            applications.append("AcAecLayerStandard")
        }
        let appTable = structure.table("APPID")
        s += tableHeader("APPID", count: applications.count)
        for name in applications {
            s += record("APPID", table: appTable, subclass: "AcDbRegAppTableRecord", name: name)
            s += "70\n0\n"
        }
        s += "0\nENDTAB\n"

        s += tableHeader("DIMSTYLE", count: 1) + "100\nAcDbDimStyleTable\n"
        s += dimensionStyle(table: structure.table("DIMSTYLE"))
        s += "0\nENDTAB\n"

        let recordTable = structure.table("BLOCK_RECORD")
        s += tableHeader("BLOCK_RECORD", count: blockRecords.count)
        for block in blockRecords {
            s += record(
                "BLOCK_RECORD", table: recordTable, subclass: "AcDbBlockTableRecord",
                name: block.name, handle: block.handle)
            // Then R2007's groups: no insert unit of its own, explodable, scaled unevenly at will.
            s += "340\n\(block.layout)\n70\n0\n280\n1\n281\n0\n"
        }
        return s + "0\nENDTAB\n0\nENDSEC\n"
    }

    /// The `TABLE` record: its name, handle, owner (none) and subclass marker, and the count.
    private func tableHeader(_ name: String, count: Int) -> String {
        "0\nTABLE\n2\n\(name)\n5\n\(structure.table(name))\n330\n0\n100\nAcDbSymbolTable\n70\n\(count)\n"
    }

    /// The groups every table record starts with: type, handle, owner (the table), the two
    /// subclass markers and the name.
    ///
    /// The handle is the next one unless `handle` gives one taken earlier.
    private mutating func record(
        _ type: String, table: String, subclass: String, name: String, handle given: String? = nil
    ) -> String {
        let handle = given ?? self.handle()
        return "0\n\(type)\n5\n\(handle)\n330\n\(table)\n100\nAcDbSymbolTableRecord\n"
            + "100\n\(subclass)\n2\n\(name)\n"
    }

    /// The `Standard` dimension style, with the values of an ISO style in millimetres.
    ///
    /// A dimension style keeps its handle in group 105.
    private mutating func dimensionStyle(table: String) -> String {
        var s =
            "0\nDIMSTYLE\n105\n\(handle())\n330\n\(table)\n100\nAcDbSymbolTableRecord\n"
            + "100\nAcDbDimStyleTableRecord\n2\n\(DXFEmitter.dimensionStyleName)\n70\n0\n"
        for (code, value) in DXFEmitter.dimensionVariables {
            s += DXFEmitter.group(code, value)
        }
        return s
    }

    /// The variables of the `Standard` dimension style, by group code, as `ezdxf` 1.4.5 writes it.
    private static let dimensionVariables: [(Int, String)] = [
        (3, ""), (4, ""), (40, "1.0"), (41, "2.5"), (42, "0.625"), (43, "3.75"), (44, "1.25"),
        (45, "0.0"), (46, "0.0"), (47, "0.0"), (48, "0.0"), (140, "2.5"), (141, "2.5"),
        (142, "0.0"), (143, "0.03937007874"), (144, "1.0"), (145, "0.0"), (146, "1.0"),
        (147, "0.625"), (148, "0.0"), (71, "0"), (72, "0"), (73, "0"), (74, "0"), (75, "0"),
        (76, "0"), (77, "1"), (78, "8"), (79, "3"), (170, "0"), (171, "3"), (172, "1"),
        (173, "0"), (174, "0"), (175, "0"), (176, "0"), (177, "0"), (178, "0"), (179, "2"),
        (271, "2"), (272, "2"), (273, "2"), (274, "3"), (275, "0"), (276, "0"), (277, "2"),
        (278, "44"), (279, "0"), (280, "0"), (281, "0"), (282, "0"), (283, "0"), (284, "8"),
        (285, "0"), (286, "0"), (288, "0"), (289, "3"), (371, "-2"), (372, "-2"),
    ]
}
