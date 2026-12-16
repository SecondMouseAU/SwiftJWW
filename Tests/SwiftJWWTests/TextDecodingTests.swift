import Foundation
import Testing

@testable import SwiftJWW

@Suite("CP932 decoding")
struct TextDecodingTests {
    private typealias Builder = SwiftJWWTests.Builder

    /// `寸法` in CP932.
    private let sunpou: [UInt8] = [0x90, 0xA1, 0x96, 0x40]
    /// `部品` in CP932.
    private let buhin: [UInt8] = [0x95, 0x94, 0x95, 0x69]

    @Test("a byte that does not decode costs that byte only")
    func oneBadByte() {
        // A lead byte cut off at the end, one followed by no trail byte, and a byte CP932 leaves out.
        #expect(JWW.decodeCP932(sunpou + [0x90]) == "寸法\u{FFFD}")
        #expect(JWW.decodeCP932(sunpou + [0x90, 0x20, 0x41]) == "寸法\u{FFFD} A")
        #expect(JWW.decodeCP932([0x41, 0xFF] + sunpou + [0xA0]) == "A\u{FFFD}寸法\u{FFFD}")
        #expect(JWW.decodeCP932(sunpou) == "寸法")
    }

    @Test("the IBM extension lead bytes, FA to FC, are read in a string with a bad byte")
    func extensionLeadBytes() {
        // Characters common in Japanese names, which a lead byte range ending at EF would lose.
        #expect(JWW.decodeCP932([0xFB, 0xFC, 0xFA, 0xB1, 0xFF]) == "髙﨑\u{FFFD}")
    }

    @Test("a block's Japanese name is read as CP932")
    func blockName() throws {
        let drawing = try JWW.read(data: file(blockName: buhin + Array("@@SfigorgFlag@@4".utf8)))
        #expect(drawing.blocks[7]?.name == "部品")
        #expect(drawing.undecodedStrings.isEmpty)
    }

    @Test("the drawing keeps the bytes of each string that did not decode whole")
    func undecodedStringsAreKept() throws {
        // Every kind of string the reader decodes, each cut after a lead byte, in file order.
        let layer = sunpou + [0x90]
        let group = buhin + [0x95]
        let lineType = sunpou + [0x8C]
        let text = [0xFF] + buhin
        let block = buhin + [0x90]
        let drawing = try JWW.read(
            data: file(
                layerName: layer, groupName: group, lineTypeName: lineType, text: text,
                blockName: block))
        #expect(drawing.layerGroups[0].layers[0].name == "寸法\u{FFFD}")
        #expect(drawing.layerGroups[0].name == "部品\u{FFFD}")
        #expect(drawing.sxfLineTypes.first?.name == "寸法\u{FFFD}")
        #expect(drawing.blocks[7]?.name == "部品\u{FFFD}")
        #expect(drawing.undecodedStrings.map(\.bytes) == [layer, group, lineType, text, block])
        #expect(
            drawing.undecodedStrings.map(\.text) == [
                "寸法\u{FFFD}", "部品\u{FFFD}", "寸法\u{FFFD}", "\u{FFFD}部品", "部品\u{FFFD}",
            ])
    }

    @Test("a string of an object that a truncated file does not finish is not listed")
    func truncatedObject() throws {
        let text = [0xFF] + buhin
        let whole = file(text: text, blockName: buhin + [0x90])
        // Without its member count the block definition is unfinished and dropped.
        let drawing = try JWW.read(data: whole.dropLast(2))
        #expect(drawing.blocks.isEmpty)
        #expect(drawing.undecodedStrings.map(\.bytes) == [text])
    }

    /// A file with one layer name, group name and line type name, one text and one empty block
    /// definition, number 7.
    private func file(
        layerName: [UInt8] = [], groupName: [UInt8] = [], lineTypeName: [UInt8] = [],
        text: [UInt8] = [], blockName: [UInt8]
    ) -> Data {
        var b = Builder()
        b.header(
            layerNames: [0: [0: layerName]], groupNames: [0: groupName],
            sxfLineTypes: [1: (name: lineTypeName, segments: [])])
        b.u16(1)
        b.classTag("CDataMoji")
        b.base()
        for _ in 0..<4 { b.f64(0) }
        b.u32(1)
        for value in [2.0, 2.0, 0.0, 0.0] { b.f64(value) }
        b.str("MS Gothic")
        b.rawStr(text)
        b.u16(1)
        b.classTag("CDataList")
        b.base()
        b.u32(7)
        b.u32(0)
        b.u32(0)
        b.rawStr(blockName)
        b.u16(0)
        return b.d
    }
}
