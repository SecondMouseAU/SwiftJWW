import Foundation

/// The state of one DXF while it is written: handles, the layers and line types used and the
/// dimension blocks.
struct DXFEmitter {
    /// An entity of a dimension's block with its line type number.
    typealias Member = (entity: JWW.Entity, lineType: Int)

    let drawing: JWW.Drawing
    let options: DXFWriter.Options
    /// The records every file has and the handles they took before any entity.
    let structure: DXFStructure
    /// The anonymous blocks of the dimensions written so far, as DXF text.
    var anonymousBlocks: [String] = []
    /// The layers written so far, by name, each with the JWW layer name it stands for.
    var layers: [String: String] = [:]
    /// The line type of each JWW line type number of the drawing.
    let lineTypes: DXFLineTypes
    /// The line type numbers written so far that are not the solid line.
    var usedLineTypes = Set<Int>()
    /// The block records of the blocks written so far, in the order of the `BLOCK_RECORD` table.
    var blockRecords: [(name: String, handle: String, layout: String)] = []
    /// The handle of the block record of the space or block being written, which owns its entities.
    var owner: String
    private var handles = DXFHandles()

    init(drawing: JWW.Drawing, options: DXFWriter.Options) {
        self.drawing = drawing
        self.options = options
        lineTypes = DXFLineTypes(drawing)
        var handles = DXFHandles()
        let structure = DXFStructure(handles: &handles)
        self.handles = handles
        self.structure = structure
        owner = structure.modelRecord
        blockRecords = [
            (name: "*Model_Space", handle: structure.modelRecord, layout: structure.modelLayout),
            (name: "*Paper_Space", handle: structure.paperRecord, layout: structure.paperLayout),
        ]
    }

    /// A group code and its value as DXF text.
    static func group(_ code: Int, _ value: String) -> String { "\(code)\n\(value)\n" }

    /// The factor an element's coordinates are multiplied by: its layer group's scale when writing
    /// full size and the group is known, otherwise 1.
    func scale(of element: JWW.Element) -> Double {
        scale(ofGroup: element.attributes.layerGroup)
    }

    /// The factor for a layer group: its scale when writing full size and it is known, otherwise 1.
    func scale(ofGroup group: Int) -> Double {
        guard options.fullSize, let scale = drawing.scale(ofLayerGroup: group),
            scale.isFinite, scale > 0
        else { return 1 }
        return scale
    }

    /// The next handle (group 5), in hexadecimal, which no record has yet.
    var nextHandleText: String { handles.nextText }

    /// The next handle (group 5), in hexadecimal.
    mutating func handle() -> String { handles.take() }

    /// The name of the DXF layer for a JWW layer group and layer, which it records as used.
    mutating func layerName(group: Int, layer: Int) -> String {
        let name = DXFWriter.layerName(group: group, layer: layer)
        if layers[name] == nil {
            let groups = drawing.layerGroups
            layers[name] =
                groups.indices.contains(group)
                ? groups[group].layers.first { $0.index == layer }?.name ?? "" : ""
        }
        return name
    }

    /// The name of the DXF line type for a JWW line type number, which it records as used.
    mutating func lineTypeName(_ number: Int) -> String {
        let type = lineTypes[number]
        if type != DXFLineTypes.continuous { usedLineTypes.insert(number) }
        return DXFWriter.dxfText(type.name)
    }

    /// The `$LTSCALE` to declare, nil when it is 1 or no line type written has a pattern.
    ///
    /// The patterns are in millimetres of paper. At full size they take the scale of the
    /// write-target layer group, as in Jw_cad's own export.
    var lineTypeScale: Double? {
        guard usedLineTypes.contains(where: { !lineTypes[$0].pattern.isEmpty }),
            let write = drawing.layerGroups.first(where: { $0.state == 3 })
        else { return nil }
        let factor = scale(ofGroup: write.index)
        return factor == 1 ? nil : factor
    }

    // MARK: elements

    /// Writes an element with its coordinates multiplied by `scale`.
    ///
    /// A dimension record with its measured points becomes one `DIMENSION`; an older record is
    /// written as its drawn parts.
    mutating func emit(_ element: JWW.Element, scale: Double, into s: inout String) {
        let attributes = element.attributes
        guard case .dimension(let parts, let layer) = element.entity else {
            emit(
                element.entity.scaled(by: scale), group: attributes.layerGroup,
                lineType: attributes.lineType, into: &s)
            return
        }
        // A part read from a file has its own line type; otherwise it takes the record's.
        let members: [Member] = parts.enumerated().map { index, part in
            let own = element.partLineTypes
            return (
                part.scaled(by: scale),
                own.indices.contains(index) ? own[index] : attributes.lineType
            )
        }
        if let record = JWW.Dimension(element), let dimension = DXFDimension(record: record) {
            emitDimension(
                dimension.scaled(by: scale),
                members: Array(members.prefix(JWW.Dimension.PartLayout.drawn.upperBound)),
                group: attributes.layerGroup, layer: layer, color: attributes.color,
                lineType: attributes.lineType, into: &s)
            return
        }
        for member in members {
            emit(member.entity, group: attributes.layerGroup, lineType: member.lineType, into: &s)
        }
    }

    // MARK: entity emit

    /// Writes an entity whose coordinates are final.
    mutating func emit(_ e: JWW.Entity, group: Int, lineType: Int, into s: inout String) {
        func p(_ code: Int, _ v: String) { s += "\(code)\n\(v)\n" }
        func num(_ v: Double) -> String { DXFWriter.number(v) }
        func normDeg(_ x: Double) -> Double {
            let a = x.truncatingRemainder(dividingBy: 360)
            return a < 0 ? a + 360 : a
        }
        let deg = 180.0 / Double.pi
        func aci(_ c: Int) -> String { DXFWriter.aci(c) }
        /// The first groups every entity has: its type, handle, owner, layer, line type and colour,
        /// and the marker of the subclass that follows them.
        func head(_ type: String, _ layer: Int, _ color: Int, subclass: String) {
            p(0, type)
            p(5, handle())
            p(330, owner)
            p(100, "AcDbEntity")
            p(8, layerName(group: group, layer: layer))
            p(6, lineTypeName(lineType))
            p(62, aci(color))
            p(100, subclass)
        }

        switch e {
        case .line(let a, let b, let layer, let color):
            head("LINE", layer, color, subclass: "AcDbLine")
            p(10, num(a.x))
            p(20, num(a.y))
            p(30, "0.0")
            p(11, num(b.x))
            p(21, num(b.y))
            p(31, "0.0")

        case .arc(
            let c, let r, let start, let sweep, let tilt, let ratio, let full, let layer, let color):
            if abs(ratio - 1) < 1e-9 {  // circle / circular arc
                if full || abs(abs(sweep) - 2 * .pi) < 1e-6 {
                    head("CIRCLE", layer, color, subclass: "AcDbCircle")
                    p(10, num(c.x))
                    p(20, num(c.y))
                    p(30, "0.0")
                    p(40, num(r))
                } else {
                    head("ARC", layer, color, subclass: "AcDbCircle")
                    p(10, num(c.x))
                    p(20, num(c.y))
                    p(30, "0.0")
                    p(40, num(r))
                    p(100, "AcDbArc")
                    // JWW angles are measured from the tilt axis, DXF angles from the x axis in
                    // degrees, in [0, 360).
                    let ends = JWW.Entity.counterClockwiseEnds(start: tilt + start, sweep: sweep)
                    p(50, num(normDeg(ends.start * deg)))
                    p(51, num(normDeg(ends.end * deg)))
                }
            } else {  // ellipse / elliptical arc
                head("ELLIPSE", layer, color, subclass: "AcDbEllipse")
                // DXF puts the major axis in group 11 and allows a ratio of at most 1. JWW takes
                // the axis along its tilt as the radius and scales the other by the ratio, so a
                // ratio above 1 makes the perpendicular axis the longer one. That axis becomes the
                // major one, the ratio its reciprocal, and each parameter turns back a quarter turn
                // because it is now measured from the other axis.
                let swapped = ratio > 1
                let axis = swapped ? tilt + .pi / 2 : tilt
                let majorRadius = swapped ? r * ratio : r
                p(10, num(c.x))
                p(20, num(c.y))
                p(30, "0.0")
                p(11, num(cos(axis) * majorRadius))
                p(21, num(sin(axis) * majorRadius))
                p(31, "0.0")  // major axis endpoint, rel. to center
                p(40, num(swapped ? 1 / ratio : ratio))
                // The parameters are in radians. Those of a swapped ellipse are brought into
                // [0, 2π), where DXF keeps them.
                func parameter(_ t: Double) -> Double {
                    guard swapped else { return t }
                    let a = (t - .pi / 2).truncatingRemainder(dividingBy: 2 * .pi)
                    return a < 0 ? a + 2 * .pi : a
                }
                let ends = JWW.Entity.counterClockwiseEnds(start: start, sweep: sweep)
                let all = full || abs(abs(sweep) - 2 * .pi) < 1e-6
                p(41, num(all ? 0 : parameter(ends.start)))
                p(42, num(all ? 2 * .pi : parameter(ends.end)))
            }

        case .point(let at, let layer, let color):
            head("POINT", layer, color, subclass: "AcDbPoint")
            p(10, num(at.x))
            p(20, num(at.y))
            p(30, "0.0")

        case .text(let at, let height, _, let angleRad, let string, let layer, let color):
            head("TEXT", layer, color, subclass: "AcDbText")
            p(10, num(at.x))
            p(20, num(at.y))
            p(30, "0.0")
            p(40, num(height > 0 ? height : 2.5))
            p(1, DXFWriter.dxfText(string))
            if abs(angleRad) > 1e-9 { p(50, num(angleRad * deg)) }
            // R2000 closes a TEXT with a second marker, ahead of the vertical alignment it omits.
            p(100, "AcDbText")

        case .insert(let def, let at, let scaleX, let scaleY, let rotationRad, let layer, let color):
            head("INSERT", layer, color, subclass: "AcDbBlockReference")
            p(2, "BLK\(def)")
            p(10, num(at.x))
            p(20, num(at.y))
            p(30, "0.0")
            p(41, num(scaleX == 0 ? 1 : scaleX))
            p(42, num(scaleY == 0 ? 1 : scaleY))
            p(43, "1.0")
            if abs(rotationRad) > 1e-9 { p(50, num(rotationRad * deg)) }

        case .dimension(let parts, _):
            // Decomposed: dimension line, text, witness lines, arrows.
            for part in parts { emit(part, group: group, lineType: lineType, into: &s) }
        }
    }
}

extension JWW.Entity {
    /// This entity with its coordinates and lengths multiplied by `factor` about the origin.
    ///
    /// An insert scales its position and its scale factors, a zero factor reading as 1 as the
    /// writer does, and keeps its rotation.
    func scaled(by factor: Double) -> JWW.Entity {
        guard factor != 1 else { return self }
        if case .insert(
            let def, let at, let scaleX, let scaleY, let rotation, let layer, let color) =
            self
        {
            return .insert(
                def: def, at: JWW.Point(x: at.x * factor, y: at.y * factor),
                scaleX: (scaleX == 0 ? 1 : scaleX) * factor,
                scaleY: (scaleY == 0 ? 1 : scaleY) * factor, rotationRad: rotation, layer: layer,
                color: color)
        }
        return transformed(
            by: Affine(
                scaleX: factor, scaleY: factor, rotation: 0, translation: JWW.Point(x: 0, y: 0)))
    }
}
