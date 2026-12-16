import Foundation
import SwiftJWW
import Testing

/// The model values a consumer builds, from a file that imports SwiftJWW plainly.
///
/// This file has no `@testable`. An import applies to its own file, so these tests see only what
/// SwiftJWW makes `public`, even though the files beside it say `@testable`: that is what shows the
/// initializers are public (SwiftJWW#53). Against the 2.1.0 sources this file does not compile.
@Suite("Model values built outside the module")
struct PublicInitializerTests {
    typealias Point = JWW.Point

    let a = Point(x: 1, y: 2)
    let b = Point(x: 31, y: 42)

    func lineAndText() -> [JWW.Entity] {
        [
            .line(a: a, b: b, layer: 3, color: 5),
            .text(
                at: Point(x: 10, y: 20), height: 2.5, width: 2, angleRad: 0.5, string: "hello",
                layer: 4, color: 6),
        ]
    }

    @Test("a Point keeps its two coordinates")
    func pointKeepsItsCoordinates() {
        let p = Point(x: -3.5, y: 8)
        #expect(p.x == -3.5 && p.y == 8)
        #expect(p == Point(x: -3.5, y: 8) && p != Point(x: 8, y: -3.5))
    }

    @Test("Counts defaults every count to zero and keeps each one given")
    func countsDefaultToZero() {
        let none = JWW.Drawing.Counts()
        #expect(none.line == 0 && none.arc == 0 && none.point == 0 && none.text == 0)
        #expect(none.solid == 0 && none.block == 0 && none.dim == 0)

        let some = JWW.Drawing.Counts(
            line: 1, arc: 2, point: 3, text: 4, solid: 5, block: 6, dim: 7)
        #expect(some.line == 1 && some.arc == 2 && some.point == 3 && some.text == 4)
        #expect(some.solid == 5 && some.block == 6 && some.dim == 7)
        #expect(JWW.Drawing.Counts(text: 4) != none)
        #expect(JWW.Drawing.Counts(line: 1, text: 1) == JWW.Drawing.Counts(line: 1, text: 1))
    }

    @Test("a drawing holding a line and a text reads the same values back")
    func lineAndTextReadBack() {
        let dwg = JWW.Drawing(
            version: 700, entities: lineAndText(), counts: .init(line: 1, text: 1))
        #expect(dwg.version == 700)
        #expect(dwg.counts == JWW.Drawing.Counts(line: 1, text: 1))
        #expect(dwg.entities.count == 2)

        guard case .line(let ra, let rb, let lineLayer, let lineColor) = dwg.entities[0] else {
            Issue.record("the first entity is not a line")
            return
        }
        #expect(ra == a && rb == b && lineLayer == 3 && lineColor == 5)

        guard
            case .text(
                let at, let height, let width, let angle, let string, let textLayer, let textColor) =
                dwg.entities[1]
        else {
            Issue.record("the second entity is not a text")
            return
        }
        #expect(at == Point(x: 10, y: 20) && height == 2.5 && width == 2 && angle == 0.5)
        #expect(string == "hello" && textLayer == 4 && textColor == 6)
    }

    @Test("an arc, a point, an insert and a dimension can be built beside a line and a text")
    func theOtherEntityCases() {
        let arc = JWW.Entity.arc(
            center: a, radius: 5, start: 0, sweep: .pi, tilt: 0, ratio: 1, full: false, layer: 1,
            color: 2)
        let dot = JWW.Entity.point(at: b, layer: 3, color: 4)
        let insert = JWW.Entity.insert(
            def: 9, at: a, scaleX: 2, scaleY: 3, rotationRad: 0.25, layer: 5, color: 6)
        let dimension = JWW.Entity.dimension(parts: [arc, dot], layer: 7)
        let dwg = JWW.Drawing(
            version: 700, entities: [arc, dot, insert, dimension], counts: .init(arc: 1, point: 1))

        guard
            case .arc(let center, let radius, _, let sweep, _, let ratio, let full, _, _) =
                dwg.entities[0]
        else {
            Issue.record("the first entity is not an arc")
            return
        }
        #expect(center == a && radius == 5 && sweep == .pi && ratio == 1 && !full)
        guard case .point(let at, _, _) = dwg.entities[1] else {
            Issue.record("the second entity is not a point")
            return
        }
        #expect(at == b)
        guard
            case .insert(let def, let place, let scaleX, let scaleY, let rotation, _, _) =
                dwg.entities[2]
        else {
            Issue.record("the third entity is not an insert")
            return
        }
        #expect(def == 9 && place == a && scaleX == 2 && scaleY == 3 && rotation == 0.25)
        guard case .dimension(let parts, let layer) = dwg.entities[3] else {
            Issue.record("the fourth entity is not a dimension")
            return
        }
        #expect(parts.count == 2 && layer == 7)
    }

    @Test("a drawing built from entities has the elements those entities give")
    func elementsFromEntities() {
        let dwg = JWW.Drawing(version: 700, entities: lineAndText(), counts: .init())
        #expect(dwg.elements.count == 2)
        // A bare entity brings its layer and colour, and the other attributes take their defaults.
        #expect(dwg.elements.map(\.attributes.layer) == [3, 4])
        #expect(dwg.elements.map(\.attributes.color) == [5, 6])
        #expect(dwg.elements.allSatisfy { $0.attributes.layerGroup == 0 && $0.references.isEmpty })
    }

    @Test("a drawing built from elements has the entities of those elements")
    func entitiesFromElements() {
        let element = JWW.Element(
            entity: .line(a: a, b: b, layer: 3, color: 5),
            attributes: .init(layerGroup: 2, layer: 3, lineType: 7, color: 5, penWidth: 4))
        let dwg = JWW.Drawing(version: 700, elements: [element], counts: .init(line: 1))
        #expect(dwg.entities.count == 1 && dwg.elements.count == 1)
        #expect(
            dwg.elements[0].attributes.layerGroup == 2 && dwg.elements[0].attributes.penWidth == 4)
        if case .line(let ra, let rb, _, _) = dwg.entities[0] {
            #expect(ra == a && rb == b)
        } else {
            Issue.record("the entity is not a line")
        }
    }

    @Test("what a drawing built by hand leaves out is empty, and a group has no scale")
    func defaults() {
        let dwg = JWW.Drawing(version: 700, entities: lineAndText(), counts: .init())
        #expect(dwg.blocks.isEmpty && dwg.layerGroups.isEmpty)
        #expect(dwg.scale(ofLayerGroup: 0) == nil && dwg.skippedSolidCount == 0)

        let scaled = JWW.Drawing(
            version: 700, entities: [], counts: .init(),
            layerGroups: [JWW.LayerGroup(index: 0, scale: 80)])
        #expect(scaled.scale(ofLayerGroup: 0) == 80 && scaled.scale(ofLayerGroup: 1) == nil)
    }

    @Test("a block definition built by hand keeps its members and the fills it skipped")
    func blockDefinitions() {
        let fromEntities = JWW.BlockDef(
            number: 1, name: "box", entities: lineAndText(), solidCount: 2)
        #expect(fromEntities.number == 1 && fromEntities.name == "box")
        #expect(fromEntities.entities.count == 2 && fromEntities.solidCount == 2)
        #expect(fromEntities.elements.map(\.attributes.layer) == [3, 4])

        let member = JWW.Element(entity: .point(at: a, layer: 2, color: 1))
        let fromElements = JWW.BlockDef(number: 2, name: "dot", elements: [member], solidCount: 3)
        #expect(fromElements.entities.count == 1 && fromElements.elements.count == 1)
        #expect(fromElements.solidCount == 3)

        let dwg = JWW.Drawing(
            version: 700, entities: [], blocks: [1: fromEntities, 2: fromElements],
            counts: .init(solid: 4))
        #expect(dwg.blocks.count == 2 && dwg.skippedSolidCount == 9)
    }

    @Test("the bounds of a hand-built drawing cover its geometry")
    func bounds() {
        let dwg = JWW.Drawing(version: 700, entities: lineAndText(), counts: .init())
        #expect(dwg.bounds?.min == a && dwg.bounds?.max == b)
        #expect(JWW.Drawing(version: 700, entities: [], counts: .init()).bounds == nil)
    }

    // MARK: through the public writer

    @Test("a hand-built drawing is written as a LINE and a TEXT with the values it holds")
    func writtenByDXFWriter() throws {
        let dwg = JWW.Drawing(version: 700, entities: lineAndText(), counts: .init())
        let dxf = try ReferenceDXF(text: DXFWriter.string(dwg))
        #expect(DXFWriter.output(dwg).report.appliedScales == [0: 1])
        #expect(dxf.entities.map(\.type) == ["LINE", "TEXT"])
        let line = try #require(dxf.entities.first)
        #expect(line.number(10) == 1 && line.number(20) == 2)
        #expect(line.number(11) == 31 && line.number(21) == 42)
        #expect(line.layer == "0-3" && line.number(62) == 5)
        let text = try #require(dxf.entities.last)
        #expect(text.text(1) == "hello" && text.number(10) == 10 && text.number(20) == 20)
        #expect(text.number(40) == 2.5)
        #expect(text.layer == "0-4" && text.number(62) == 6)
    }

    @Test("a hand-built block and layer group go through the writer: the group scales full size")
    func blockAndGroupWritten() throws {
        let block = JWW.BlockDef(
            number: 1, name: "box", entities: [.line(a: a, b: b, layer: 0, color: 1)])
        let insert = JWW.Entity.insert(
            def: 1, at: Point(x: 100, y: 0), scaleX: 1, scaleY: 1, rotationRad: 0, layer: 0,
            color: 1)
        let dwg = JWW.Drawing(
            version: 700, entities: [insert, lineAndText()[0]], blocks: [1: block],
            counts: .init(line: 1, block: 1), layerGroups: [JWW.LayerGroup(index: 0, scale: 80)])

        let drawn = try ReferenceDXF(text: DXFWriter.string(dwg))
        #expect(drawn.entities.map(\.type) == ["INSERT", "LINE"])
        #expect(drawn.entities[0].text(2) == "BLK1" && drawn.entities[0].number(10) == 100)
        #expect(drawn.blocks["BLK1"]?.first?.number(11) == 31)
        #expect(drawn.entities[1].number(11) == 31)

        let full = DXFWriter.output(dwg, options: .init(fullSize: true))
        let scaled = try ReferenceDXF(text: full.text)
        #expect(scaled.entities[0].number(10) == 8000)
        #expect(scaled.entities[1].number(11) == 2480 && scaled.entities[1].number(21) == 3360)
        #expect(full.report.appliedScales == [0: 80])
    }

    @Test("a drawing built by hand takes SXF line types, and the writer names its entities by them")
    func sxfLineTypesByHand() {
        let type = JWW.SXFLineType(number: 47, name: "chain", segments: [10, 2, 1, 2])
        let element = JWW.Element(entity: lineAndText()[0], attributes: .init(lineType: 47))
        let dwg = JWW.Drawing(
            version: 700, elements: [element], counts: .init(line: 1), sxfLineTypes: [type])
        #expect(dwg.sxfLineTypes == [type])
        #expect(DXFWriter.string(dwg).contains("\n6\nchain\n"))
        // Without them the number names nothing, and the line is written as solid.
        let bare = JWW.Drawing(version: 700, elements: [element], counts: .init(line: 1))
        #expect(!DXFWriter.string(bare).contains("chain"))
    }
}
