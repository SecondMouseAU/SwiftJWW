import Foundation

extension DXFEmitter {
    /// The two blocks every R2000 file has, `*Model_Space` and `*Paper_Space`, both empty.
    ///
    /// The entities of the `ENTITIES` section belong to the first, through its block record.
    func defaultBlocks() -> String {
        var s = ""
        for (name, record, block) in [
            ("*Model_Space", structure.modelRecord, structure.modelBlock),
            ("*Paper_Space", structure.paperRecord, structure.paperBlock),
        ] {
            s += DXFEmitter.blockBegin(name, flags: 0, record: record, handle: block.begin)
            s += DXFEmitter.blockEnd(record: record, handle: block.end)
        }
        return s
    }

    /// Writes a block definition as a `BLOCK` named `BLK<number>`, its members as they are drawn.
    ///
    /// The scale of a full-size drawing is carried by the insert, not by the members.
    mutating func emitBlock(_ def: JWW.BlockDef, into s: inout String) {
        let outer = beginBlock("BLK\(def.number)", flags: 0, into: &s)
        for member in def.elements { emit(member, scale: 1, into: &s) }
        endBlock(restoring: outer, into: &s)
    }

    /// Takes the block record of a block named `name` and writes its `BLOCK`.
    ///
    /// The entities written until ``endBlock(restoring:into:)`` are owned by the block.
    ///
    /// - Returns: The owner to give back to `endBlock`, the one that was in force before.
    mutating func beginBlock(_ name: String, flags: Int, into s: inout String) -> String {
        let record = handle()
        blockRecords.append((name: name, handle: record, layout: "0"))
        s += DXFEmitter.blockBegin(name, flags: flags, record: record, handle: handle())
        let outer = owner
        owner = record
        return outer
    }

    /// Writes the `ENDBLK` of the block ``beginBlock(_:flags:into:)`` opened and gives the owner back.
    mutating func endBlock(restoring outer: String, into s: inout String) {
        s += DXFEmitter.blockEnd(record: owner, handle: handle())
        owner = outer
    }

    /// A `BLOCK` record at the origin: owned by its block record, on layer 0.
    private static func blockBegin(_ name: String, flags: Int, record: String, handle: String)
        -> String
    {
        var s = ""
        for (code, value) in [
            (0, "BLOCK"), (5, handle), (330, record), (100, "AcDbEntity"), (8, "0"),
            (100, "AcDbBlockBegin"), (2, name), (70, "\(flags)"), (10, "0.0"), (20, "0.0"),
            (30, "0.0"), (3, name), (1, ""),
        ] {
            s += group(code, value)
        }
        return s
    }

    /// An `ENDBLK` record, owned by the block record of its block.
    private static func blockEnd(record: String, handle: String) -> String {
        var s = ""
        for (code, value) in [
            (0, "ENDBLK"), (5, handle), (330, record), (100, "AcDbEntity"), (8, "0"),
            (100, "AcDbBlockEnd"),
        ] {
            s += group(code, value)
        }
        return s
    }
}
