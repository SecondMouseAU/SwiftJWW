import Foundation

extension DXFEmitter {
    /// Writes a `DIMENSION` and the anonymous block it names, which holds the drawn `members`.
    ///
    /// A rotated linear dimension: the measured points are groups 13 and 14, a point on the
    /// dimension line group 10, the angle of the line group 50, and the text position and text
    /// groups 11 and 1.
    ///
    /// - Returns: The handle of the `DIMENSION`.
    @discardableResult
    mutating func emitDimension(
        _ d: DXFDimension, members: [Member], group: Int, layer: Int, color: Int, lineType: Int,
        into s: inout String
    ) -> String {
        func p(_ code: Int, _ v: String) { s += "\(code)\n\(v)\n" }
        func num(_ v: Double) -> String { DXFWriter.number(v) }
        let name = "*D\(anonymousBlocks.count + 1)"
        var angle = (d.angleRad * 180 / .pi).truncatingRemainder(dividingBy: 360)
        if angle < 0 { angle += 360 }

        let dimensionHandle = handle()
        p(0, "DIMENSION")
        p(5, dimensionHandle)
        p(330, owner)
        p(100, "AcDbEntity")
        p(8, layerName(group: group, layer: layer))
        p(6, lineTypeName(lineType))
        p(62, DXFWriter.aci(color))
        p(100, "AcDbDimension")
        p(2, name)
        p(3, DXFEmitter.dimensionStyleName)
        p(10, num(d.onLine.x))
        p(20, num(d.onLine.y))
        p(30, "0.0")
        p(11, num(d.labelAt.x))
        p(21, num(d.labelAt.y))
        p(31, "0.0")
        // R13 and later always set bit 32 of the type; the type itself is 0, rotated linear.
        p(70, "32")
        p(71, "5")  // the text is attached at its middle
        p(1, DXFWriter.dxfText(d.label))
        p(100, "AcDbAlignedDimension")
        p(13, num(d.first.x))
        p(23, num(d.first.y))
        p(33, "0.0")
        p(14, num(d.second.x))
        p(24, num(d.second.y))
        p(34, "0.0")
        p(50, num(angle))
        p(100, "AcDbRotatedDimension")

        var block = ""
        let outer = beginBlock(name, flags: 1, into: &block)
        for member in members {
            emit(member.entity, group: group, lineType: member.lineType, into: &block)
        }
        endBlock(restoring: outer, into: &block)
        anonymousBlocks.append(block)
        return dimensionHandle
    }

    /// Writes a dimension rebuilt from loose pieces as a `DIMENSION`, with the pieces in its block.
    ///
    /// The pieces are the elements the recovery used, in the order of their indices, written at
    /// the scale of the dimension's layer group, each with its own line type. The `DIMENSION`
    /// takes the line type of its dimension line.
    ///
    /// - Returns: The handle of the `DIMENSION`.
    mutating func emitRecovered(
        _ recovered: JWW.RecoveredDimension, as dimension: DXFDimension, into s: inout String
    ) -> String {
        let attributes = recovered.dimension.attributes
        let scale = scale(ofGroup: attributes.layerGroup)
        let members: [Member] = recovered.elementIndices.map {
            let element = drawing.elements[$0]
            return (element.entity.scaled(by: scale), element.attributes.lineType)
        }
        // The value text's line type draws nothing, so it is not the dimension's.
        let line = recovered.pieces.first { $0.role == .dimensionLine }
        return emitDimension(
            dimension.scaled(by: scale), members: members, group: attributes.layerGroup,
            layer: attributes.layer, color: attributes.color,
            lineType: line.map { drawing.elements[$0.index].attributes.lineType } ?? 1, into: &s)
    }
}
