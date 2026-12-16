import Foundation

extension DXFEmitter {
    /// The `CLASSES` section: the one class the file's objects need, `LAYOUT`.
    static let classes =
        "0\nSECTION\n2\nCLASSES\n0\nCLASS\n1\nLAYOUT\n2\nAcDbLayout\n3\nObjectDBX Classes\n"
        // 91 counts the objects of the class, the two layouts.
        + "90\n0\n91\n2\n280\n0\n281\n0\n0\nENDSEC\n"

    /// The `OBJECTS` section: the root dictionary with `ACAD_GROUP` (empty) and `ACAD_LAYOUT`, and
    /// the two layouts, `Model` and `Layout1`, which R2007 needs for model space and paper space.
    func objects() -> String {
        let root = structure.rootDictionary
        var s = "0\nSECTION\n2\nOBJECTS\n"
        s += dictionary(
            structure.rootDictionary, owner: "0",
            entries: [
                ("ACAD_GROUP", structure.groupDictionary),
                ("ACAD_LAYOUT", structure.layoutDictionary),
            ])
        s += dictionary(structure.groupDictionary, owner: root, entries: [])
        s += dictionary(
            structure.layoutDictionary, owner: root,
            entries: [("Model", structure.modelLayout), ("Layout1", structure.paperLayout)])
        s += layout(
            structure.modelLayout, name: "Model", plotFlags: 1024, flags: 1, tab: 0,
            record: structure.modelRecord)
        s += layout(
            structure.paperLayout, name: "Layout1", plotFlags: 0, flags: 1, tab: 1,
            record: structure.paperRecord)
        return s + "0\nENDSEC\n"
    }

    /// A `DICTIONARY` of named entries, each the handle of the object it names.
    private func dictionary(_ handle: String, owner: String, entries: [(String, String)])
        -> String
    {
        var s = "0\nDICTIONARY\n5\n\(handle)\n330\n\(owner)\n100\nAcDbDictionary\n281\n1\n"
        for (name, target) in entries { s += "3\n\(name)\n350\n\(target)\n" }
        return s
    }

    /// A `LAYOUT` of A3 paper in millimetres, owned by the layout dictionary.
    ///
    /// `plotFlags` is group 70 of the plot settings, 1024 for the model layout, `flags` group 70
    /// of the layout, `tab` the position of its tab, and `record` the block record of the space it
    /// shows.
    private func layout(
        _ handle: String, name: String, plotFlags: Int, flags: Int, tab: Int, record: String
    ) -> String {
        let plot: [(Int, String)] = [
            (1, ""), (4, "A3"), (6, ""), (40, "7.5"), (41, "20.0"), (42, "7.5"), (43, "20.0"),
            (44, "420.0"), (45, "297.0"), (46, "0.0"), (47, "0.0"), (48, "0.0"), (49, "0.0"),
            (140, "0.0"), (141, "0.0"), (142, "1.0"), (143, "1.0"), (70, "\(plotFlags)"),
            (72, "1"), (73, "0"), (74, "5"), (7, ""), (75, "16"), (76, "0"), (77, "2"),
            (78, "300"), (147, "1.0"), (148, "0.0"), (149, "0.0"),
        ]
        let layout: [(Int, String)] = [
            (1, name), (70, "\(flags)"), (71, "\(tab)"), (10, "0.0"), (20, "0.0"), (11, "420.0"),
            (21, "297.0"), (12, "0.0"), (22, "0.0"), (32, "0.0"), (14, "1e+20"), (24, "1e+20"),
            (34, "1e+20"), (15, "-1e+20"), (25, "-1e+20"), (35, "-1e+20"), (146, "0.0"),
            (13, "0.0"), (23, "0.0"), (33, "0.0"), (16, "1.0"), (26, "0.0"), (36, "0.0"),
            (17, "0.0"), (27, "1.0"), (37, "0.0"), (76, "1"), (330, record),
        ]
        var s =
            "0\nLAYOUT\n5\n\(handle)\n330\n\(structure.layoutDictionary)\n100\nAcDbPlotSettings\n"
        for (code, value) in plot { s += DXFEmitter.group(code, value) }
        s += "100\nAcDbLayout\n"
        for (code, value) in layout { s += DXFEmitter.group(code, value) }
        return s
    }
}
