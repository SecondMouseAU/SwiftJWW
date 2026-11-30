import Foundation

/// The handles (group 5) of a DXF, counted in the order the file is built.
struct DXFHandles {
    private var next = 1

    /// The next handle, in hexadecimal, which no record has yet.
    var nextText: String { DXFHandles.text(next) }

    /// The next handle, in hexadecimal.
    mutating func take() -> String {
        defer { next += 1 }
        return nextText
    }

    private static func text(_ value: Int) -> String { String(value, radix: 16, uppercase: true) }
}

/// The records every R2000 file has, whatever the drawing holds, with the handles they take first.
///
/// Every other record points at one of them: an entity at the block record of the space it is in,
/// a table record at its table, a layout at the dictionary that lists it.
struct DXFStructure {
    /// The `TABLE` handles by table name, in the order the tables are written.
    let tables: [(name: String, handle: String)]
    let rootDictionary: String
    let groupDictionary: String
    let layoutDictionary: String
    let modelLayout: String
    let paperLayout: String
    /// The block records of model space and paper space, and the `BLOCK` and `ENDBLK` of each.
    let modelRecord: String
    let paperRecord: String
    let modelBlock: (begin: String, end: String)
    let paperBlock: (begin: String, end: String)

    /// The tables of R2000, in the order AutoCAD writes them.
    static let tableNames = [
        "VPORT", "LTYPE", "LAYER", "STYLE", "VIEW", "UCS", "APPID", "DIMSTYLE", "BLOCK_RECORD",
    ]

    init(handles: inout DXFHandles) {
        tables = DXFStructure.tableNames.map { (name: $0, handle: handles.take()) }
        rootDictionary = handles.take()
        groupDictionary = handles.take()
        layoutDictionary = handles.take()
        modelLayout = handles.take()
        paperLayout = handles.take()
        modelRecord = handles.take()
        paperRecord = handles.take()
        modelBlock = (begin: handles.take(), end: handles.take())
        paperBlock = (begin: handles.take(), end: handles.take())
    }

    /// The handle of the table called `name`.
    func table(_ name: String) -> String {
        tables.first { $0.name == name }?.handle ?? "0"
    }
}
