import Foundation
import SwiftDXF
import Testing

@testable import SwiftJWW

/// The writer's DXF read the way a consumer reads it, with SwiftDXF.
///
/// OCCTSwiftIO reads a JWW this way and matches each rebuilt dimension to the writer's report by
/// the handle SwiftDXF gives as its identity, so these hold what it relies on.
@Suite("DXF writer: read back with SwiftDXF")
struct DXFWriterReaderTests {
    let header = DXFWriterHeaderTests()
    let helper = DXFWriterTests()
    let reportTests = DXFWriterReportTests()

    /// One of each kind of entity, a block with an insert of it, a dimension record, and text with
    /// characters outside ASCII.
    var drawing: JWW.Drawing {
        let japanese = helper.text("寸法 A°", 10, 60)
        var elements = header.mixed.elements
        elements.append(JWW.Element(entity: japanese))
        return helper.drawing(elements, blocks: header.mixed.blocks, scales: [0: 80])
    }

    /// A number as text, so a comparison does not depend on how a double prints.
    func n(_ value: Double) -> String { String(format: "%.4f", value) }

    func p(_ point: DXF.Point) -> String { "(\(n(point.x)), \(n(point.y)), \(n(point.z)))" }

    /// One line for each entity: its kind, layer, colour, where it is and what it says.
    func summary(_ entity: DXF.Entity) -> String {
        switch entity {
        case .line(let a, let b, let layer, let color):
            return "line \(layer) \(color) \(p(a)) \(p(b))"
        case .circle(let center, let radius, let layer, let color):
            return "circle \(layer) \(color) \(p(center)) \(n(radius))"
        case .arc(let center, let radius, let start, let end, let layer, let color):
            return "arc \(layer) \(color) \(p(center)) \(n(radius)) \(n(start)) \(n(end))"
        case .ellipse(let center, let axis, let ratio, let start, let end, let layer, let color):
            return
                "ellipse \(layer) \(color) \(p(center)) \(p(axis)) \(n(ratio)) \(n(start)) \(n(end))"
        case .point(let at, let layer, let color):
            return "point \(layer) \(color) \(p(at))"
        case .text(let at, let height, let rotation, let string, let layer, let color):
            return "text \(layer) \(color) \(p(at)) \(n(height)) \(n(rotation)) \(string)"
        case .dimension(let dimension):
            return
                "dimension \(dimension.layer) \(dimension.color) \(dimension.kind) "
                + "\(dimension.textOverride ?? "-") \(p(dimension.defPoint)) "
                + "\(dimension.defPoint2.map(p) ?? "-") \(dimension.defPoint3.map(p) ?? "-") "
                + "\(n(dimension.rotation ?? 0))"
        default:
            return "other"
        }
    }

    func read(_ drawing: JWW.Drawing, _ options: DXFWriter.Options = .init()) throws -> DXF.Drawing
    {
        try DXF.read(text: DXFWriter.string(drawing, options: options))
    }

    // MARK: what R12 gave is what R2007 gives

    /// The entities SwiftDXF read from this drawing when the writer declared R12 (`AC1009`), kept
    /// here so a later version is held to them: the same kinds, places, layers and text.
    static let expectedEntities = [
        "line 0-0 1 (0.0000, 0.0000, 0.0000) (10.0000, 5.0000, 0.0000)",
        "arc 0-0 1 (1.0000, 2.0000, 0.0000) 3.0000 0.0000 180.0000",
        "circle 0-0 1 (1.0000, 2.0000, 0.0000) 3.0000",
        "ellipse 0-0 1 (1.0000, 2.0000, 0.0000) (4.0000, 0.0000, 0.0000) 0.5000 0.0000 6.2832",
        "point 0-0 1 (1.0000, 2.0000, 0.0000)",
        "text 0-0 1 (1.0000, 2.0000, 0.0000) 2.5000 0.0000 A",
        "dimension 0-3 5 linear 500 (0.0000, 0.0000, 0.0000) (0.0000, 0.5000, 0.0000) "
            + "(10.0000, 0.5000, 0.0000) 0.0000",
        "text 0-0 1 (10.0000, 60.0000, 0.0000) 2.5000 0.0000 寸法 A°",
    ]

    @Test("SwiftDXF reads the same entities as it did under R12: kinds, places, layers and text")
    func sameEntities() throws {
        let read = try read(drawing)
        #expect(read.entities.map(summary) == Self.expectedEntities)
        #expect(read.counts.line == 1 && read.counts.arc == 1 && read.counts.circle == 1)
        #expect(read.counts.ellipse == 1 && read.counts.point == 1 && read.counts.text == 2)
        #expect(read.counts.dimension == 1 && read.counts.total == 8)
        // The insert is not an entity of the drawing: it is in references, and counted as skipped.
        #expect(read.skipped == ["INSERT": 1])
    }

    @Test("the insert, its block and the layers are read as they were under R12")
    func sameBlocksAndLayers() throws {
        let read = try read(drawing)
        #expect(read.references.map(\.name) == ["BLK7"])
        let insert = try #require(read.references.first)
        #expect(insert.insertion == DXF.Point(2, 3, 0))
        #expect(insert.layer == "0-0")
        // The writer's own blocks, without the model space and paper space block every R2007 file
        // has, which the R12 file had not.
        let blocks = read.blocks.filter {
            !$0.name.hasPrefix("*Model") && !$0.name.hasPrefix("*Paper")
        }
        #expect(blocks.map(\.name) == ["BLK7", "*D1"])
        #expect(blocks.map(\.entities.count) == [1, 6])
        #expect(read.blocks.map(\.name).prefix(2) == ["*Model_Space", "*Paper_Space"])
        #expect(read.layers.map(\.name).sorted() == ["0", "0-0", "0-3"])
        #expect(read.layers.allSatisfy { $0.lineTypeName == "Continuous" })
    }

    @Test("the anonymous block of a dimension holds the pieces it was drawn from")
    func dimensionBlock() throws {
        let read = try read(drawing)
        let block = try #require(read.blocks.first { $0.name == "*D1" })
        #expect(block.entities.count == 6)
        let kinds = block.entities.map { summary($0).prefix { $0 != " " } }
        #expect(kinds == ["line", "text", "line", "line", "point", "point"])
    }

    @Test("a full-size drawing reads at its scale, with the unit that says millimetres")
    func fullSize() throws {
        let read = try read(drawing, .init(fullSize: true))
        #expect(read.insUnits == 4)
        let line = try #require(read.entities.first)
        #expect(summary(line) == "line 0-0 1 (0.0000, 0.0000, 0.0000) (800.0000, 400.0000, 0.0000)")
    }

    // MARK: the version, the unit and the style

    @Test("the drawing says R2007 and millimetres, metric, with a handle seed")
    func versionAndUnit() throws {
        for option in DXFWriterStructureTests.options {
            let read = try read(drawing, option)
            #expect(read.version == "AC1021", "\(option)")
            #expect(read.insUnits == 4, "\(option)")
            #expect(read.measurement == 1, "\(option)")
            #expect(read.warnings.isEmpty, "\(option): \(read.warnings)")
        }
    }

    @Test("the dimension names the Standard style, which the drawing has")
    func dimensionStyle() throws {
        let read = try read(drawing)
        guard case .dimension(let dimension) = read.entities.first(where: { $0.isDimension })
        else {
            Issue.record("no dimension")
            return
        }
        #expect(dimension.styleName == "Standard")
        #expect(read.dimensionStyles.map(\.name) == ["Standard"])
        // The explicit text is what the dimension states, not a measurement the style formats.
        #expect(dimension.textOverride == "500")
    }

    @Test("the Japanese text arrives as written, from UTF-8 with no escapes")
    func japaneseText() throws {
        let read = try DXF.read(data: Data(DXFWriter.string(drawing).utf8))
        let strings = read.entities.compactMap { entity -> String? in
            if case .text(_, _, _, let string, _, _) = entity { return string }
            return nil
        }
        #expect(strings == ["A", "寸法 A°"])
        #expect(DXFWriter.string(drawing).contains("\n寸法 A°\n"))
        #expect(!DXFWriter.string(drawing).contains("\\U+"))
    }

    // MARK: the handle is the identity

    /// The identity SwiftDXF gives each entity of `drawing`, with the entity.
    func identities(_ drawing: DXF.Drawing) -> [(handle: String?, entity: DXF.Entity)] {
        drawing.entities.indices.map {
            (handle: drawing.identity(ofEntityAt: $0).handle, entity: drawing.entities[$0])
        }
    }

    @Test("each handle the report lists is the identity of a DIMENSION SwiftDXF reads")
    func reportHandlesAreIdentities() throws {
        let dwg = reportTests.twoDimensions
        for option in [
            DXFWriter.Options(recoversDimensions: true),
            DXFWriter.Options(fullSize: true, recoversDimensions: true),
        ] {
            let output = DXFWriter.output(dwg, options: option)
            let read = try DXF.read(text: output.text)
            let found = identities(read).filter { $0.entity.isDimension }
            #expect(found.count == 2)
            #expect(found.compactMap(\.handle) == output.report.recoveredDimensions, "\(option)")
            #expect(
                Set(output.report.recoveredDimensionPieces.keys) == Set(found.compactMap(\.handle)))
            // No other entity has a handle the report lists.
            let others = identities(read).filter { !$0.entity.isDimension }.compactMap(\.handle)
            #expect(Set(others).isDisjoint(with: output.report.recoveredDimensions))
        }
    }

    @Test("every entity has a unique handle as SwiftDXF reads it")
    func everyEntityHasAHandle() throws {
        let output = DXFWriter.output(
            reportTests.twoDimensions, options: .init(recoversDimensions: true))
        let read = try DXF.read(text: output.text)
        let handles = identities(read).map(\.handle)
        #expect(handles.allSatisfy { $0 != nil })
        #expect(Set(handles.compactMap { $0 }).count == handles.count)
        for block in read.blocks {
            #expect(block.handle != nil, "\(block.name)")
            #expect(block.identities.allSatisfy { $0.handle != nil }, "\(block.name)")
        }
    }

    @Test(
        "each handle's DIMENSION is the dimension the recovery found, with its pieces in its block")
    func handleLinksTheDimensionToItsPieces() throws {
        let dwg = reportTests.twoDimensions
        let output = DXFWriter.output(dwg, options: .init(recoversDimensions: true))
        let read = try DXF.read(text: output.text)
        let raw = try RawDXF(text: output.text)
        let found = dwg.recoveringDimensions().dimensions
        #expect(found.count == 2)
        for (handle, recovered) in zip(output.report.recoveredDimensions, found) {
            // The DIMENSION of this handle, as SwiftDXF reads it.
            let entity = try #require(identities(read).first { $0.handle == handle }?.entity)
            guard case .dimension(let dimension) = entity else {
                Issue.record("\(handle) is not a dimension")
                continue
            }
            #expect(dimension.textOverride == recovered.dimension.label.string)
            #expect(dimension.layer == DXFWriter.layerName(group: 0, layer: 14))
            // Its block, found by the name in the text, holds one entity for each piece.
            let record = try #require(raw.records(in: "ENTITIES").first { $0.handle == handle })
            let block = try #require(read.blocks.first { $0.name == record.name })
            let pieces = try #require(output.report.recoveredDimensionPieces[handle])
            #expect(pieces == recovered.pieces)
            #expect(block.entities.count == pieces.count)
            for (piece, member) in zip(pieces, block.entities) {
                switch (piece.role, member) {
                case (.valueText, .text), (.valueTextCopy, .text), (.arrowPoint, .point),
                    (.dimensionLine, .line), (.extensionLine, .line):
                    break
                default:
                    Issue.record("\(handle): \(piece.role) is written as \(summary(member))")
                }
            }
            // The value text is written where the element is, as the entity of its place in the block.
            let place = try #require(pieces.firstIndex { $0.role == .valueText })
            guard
                case .text(let at, _, _, _, let string, _, _) =
                    dwg.elements[pieces[place].index].entity
            else {
                Issue.record("\(handle): the value text piece is not a text element")
                continue
            }
            let member = block.entities[place]
            #expect(summary(member).contains(p(DXF.Point(at.x, at.y, 0))), "\(handle)")
            #expect(summary(member).hasSuffix(string), "\(handle)")
        }
    }

    @Test("a dimension record's handle is its identity too, and its block has its own handles")
    func recordHandle() throws {
        let read = try read(helper.drawing([helper.record(length: 10, label: "500")]))
        let found = identities(read)
        #expect(found.count == 1)
        #expect(found.first?.handle != nil)
        let block = try #require(read.blocks.first { $0.name == "*D1" })
        let inside = Set(block.identities.compactMap(\.handle))
        #expect(inside.count == 6)
        #expect(!inside.contains(found.first?.handle ?? ""))
    }
}

extension DXF.Entity {
    fileprivate var isDimension: Bool {
        if case .dimension = self { return true }
        return false
    }

    fileprivate var isText: Bool {
        if case .text = self { return true }
        return false
    }
}
