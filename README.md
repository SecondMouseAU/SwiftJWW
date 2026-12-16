# SwiftJWW

[![Swift](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FSecondMouseAU%2FSwiftJWW%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/SecondMouseAU/SwiftJWW)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FSecondMouseAU%2FSwiftJWW%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/SecondMouseAU/SwiftJWW)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Docs](https://img.shields.io/badge/docs-page-2ea44f)](https://secondmouseau.github.io/SwiftJWW/)

📖 **Documentation:** <https://secondmouseau.github.io/SwiftJWW/>

**Changelog:** [docs/CHANGELOG.md](docs/CHANGELOG.md), one entry per version, newest first.

A native-Swift reader for **JWW**, the native drawing format of [**Jw_cad**](https://www.jwcad.net/)
(the free 2D CAD program widely used in Japan), plus a **`jww2dxf`** command-line converter.

JWW is an MFC `CArchive`-serialized binary file (`JwwData.` magic, a version, a large version-gated
document header, then an MFC object array of entities). SwiftJWW reads the geometry (**lines,
arcs/circles/ellipses, points, and text**), the layer groups with their scales, dimensions and block
inserts, and converts it to **DXF**.

- Pure Swift, no third-party dependencies (the tests read the DXF back with
  [SwiftDXF](https://github.com/SecondMouseAU/SwiftDXF), a dependency of the test target only).
- Clean-room port of the documented JWW byte layout (the published `jwdatafmt` spec + LibreCAD's
  `jwwlib` as the reference reader). **Validated byte-for-byte** against the reference reader on real
  drawings: identical entity counts and bounding boxes. Also checked against the DXF published beside
  13 real drawings (see [Validation](#validation)).

## Install

```swift
dependencies: [
    .package(url: "https://github.com/SecondMouseAU/SwiftJWW.git", from: "2.0.0"),
],
// target:
.target(name: "YourTarget", dependencies: [.product(name: "SwiftJWW", package: "SwiftJWW")]),
```

## CLI

```
swift run jww2dxf drawing.jww            # → drawing.dxf
swift run jww2dxf drawing.jww out.dxf
swift run jww2dxf --full-size --recover-dimensions drawing.jww
```

`--full-size` writes full-size coordinates and `--recover-dimensions` writes the dimensions that
`recoveringDimensions()` rebuilds as `DIMENSION` entities; see [Scale in the DXF](#scope--notes).

## Library

```swift
import SwiftJWW

let dwg = try JWW.read(contentsOf: url)
print(dwg.version, dwg.counts.line, dwg.counts.arc, dwg.bounds as Any)

for element in dwg.elements {
    let attributes = element.attributes   // layerGroup, layer, lineType, color, penWidth, flags
    switch element.entity {
    case let .line(a, b, layer, color):  …
    case let .arc(center, radius, start, sweep, tilt, ratio, full, layer, color):  …
    case let .point(at, layer, color):  …
    case let .text(at, height, width, angleRad, string, layer, color):  …   // Unicode, angle in radians
    case let .insert(def, at, scaleX, scaleY, rotationRad, layer, color):  …
    case let .dimension(parts, layer):  …
    }
}

let dxf = DXFWriter.string(dwg)          // or DXFWriter.write(dwg, to: url)
let full = DXFWriter.string(dwg, options: .init(fullSize: true))   // full-size coordinates

// Dimensions rebuilt from loose pieces, with a report of what the DXF text does not say.
let out = DXFWriter.output(dwg, options: .init(fullSize: true, recoversDimensions: true))
out.report.recoveredDimensions   // handles of the DIMENSIONs that were rebuilt, not stored
out.report.recoveredDimensionPieces     // for each of those handles, its pieces and their roles
out.report.recoveredDimensionElements   // the same, as indices only, computed from the pieces
out.report.unexplainedValues     // indices into dwg.elements of value texts nothing explains
out.report.appliedScales         // the factor applied to each layer group's top-level elements
DXFWriter.layerName(group: 0, layer: 14)   // "0-E", the layer name the writer uses
```

`JWW.looksLikeJWW(data)` sniffs the `JwwData.` signature. `Drawing.entities` is the same geometry
without the attributes, kept for source compatibility.

**Building a drawing.** `JWW.Point`, `JWW.Drawing`, `JWW.BlockDef` and `JWW.Drawing.Counts` have public
initializers, so a package can make a drawing in memory, for a test or to write a DXF from its own
geometry, with a plain `import SwiftJWW`: no `@testable` and no `.jww` file.

```swift
let line = JWW.Entity.line(a: .init(x: 0, y: 0), b: .init(x: 100, y: 50), layer: 0, color: 1)
let note = JWW.Entity.text(
    at: .init(x: 10, y: 10), height: 2.5, width: 2.5, angleRad: 0, string: "A", layer: 0, color: 1)
let dwg = JWW.Drawing(version: 700, entities: [line, note], counts: .init(line: 1, text: 1))
let dxf = DXFWriter.string(dwg)
```

A `Drawing` or `BlockDef` is built from its `entities` or from its `elements`, and derives the other.
`blocks` and `layerGroups` default to empty, and a drawing with no layer groups is written as drawn.
`counts` has no default, and `Counts` defaults each count to 0.

**Layers and scale.** `Drawing.layerGroups` holds the 16 layer groups, each with its name, its 16
named layers and its `scale`, the denominator of the sheet scale (80 means 1:80). A drawn length
times `dwg.scale(ofLayerGroup:)` is the full-size length.

**Dimensions.** `element.dimension` reads a dimension record as one object: dimension line, text and
its numeric `value`, extension lines, arrow points and measured points. A file stores a record only
when the drawing used Jw_cad's dimension command; the TECS drawings keep the pieces as loose lines,
points and text with the dimension attribute flags set. `dwg.recoveringDimensions()` pairs each
dimension value text with the two arrow points at its stated distance and lists every value it could
not explain. Each `RecoveredDimension` gives its `pieces`: the elements it was built from, each with
its `Role` (value text, a copy of it, arrow point, dimension line or extension line). Its
`elementIndices` are computed from `pieces` and no longer settable, which breaks code that assigns
`elementIndices` or constructs a `RecoveredDimension` with it (see the
[documentation](https://secondmouseau.github.io/SwiftJWW/#dimensions)).

**Blocks.** `dwg.expandingBlocks()` replaces each insert with its block's members, with insertion
point, scale and rotation applied and nested blocks followed. Each member lists the references it came
from in `element.references`; inserts of an undefined block, or of a block that contains itself, are
returned in `unresolved`.

**Solid fills** are skipped, not read. `dwg.counts.solid` counts the top-level ones and
`BlockDef.solidCount` those inside each block definition; `dwg.skippedSolidCount` is the two
together, each definition counted once. `expandingBlocks().solidCount` adds them up as the inserts
place them, nested blocks included.

## Scope & notes

Covers **lines, arcs/circles/ellipses, points, text, block definitions + inserts, and dimensions**.
Block definitions become DXF `BLOCK`s and inserts become `INSERT`s (`Drawing.blocks` holds the defs by
number); a dimension record becomes a DXF `DIMENSION` (a rotated linear dimension: measured points as
groups 13 and 14, rotation as group 50) with its drawn parts in the anonymous block it names, and a
record from a file older than 4.20, which has no measured points, is written as its drawn parts.
`Drawing.entities` holds a record as its decomposed parts.
**Text is decoded to Unicode at read time** (`Entity.text.string`) from the file's CP932 (Shift-JIS)
bytes via `JWW.decodeCP932`, and the DXF writer emits non-ASCII as `\U+XXXX` escapes, so the text does
not depend on a code page. A reader that decodes the escape shows the Japanese text (which readers
were run, and what each did, is in [Readers run on the DXF](docs/index.md#readers-run-on-the-dxf)).
(CP932 decoding uses CoreFoundation, which is reliable on Apple platforms; on Linux it falls back and
Japanese may not decode, but geometry still converts.)

**Layers, handles and recovered dimensions in the DXF.** Each record has a handle (group 5) and an
owner (group 330), and an entity's layer is named `<group>-<layer>` in hexadecimal, as Jw_cad names it in its own DXF and DWG export:
layer 14 of layer group 0 is `0-E`. A `LAYER` table lists the layers used, with the JWW layer name
(such as 寸法) as the description. With `Options.recoversDimensions` each dimension that
`recoveringDimensions()` rebuilds is written as one `DIMENSION` with its loose pieces in the block it
names, and `DXFWriter.output` reports the handles of those `DIMENSION`s, the elements each was built
from with the role of each, and the value texts nothing explained. Dimensions rebuilt from loose pieces
are inferred, so a consumer should treat them as such. `Report.recoveredDimensionElements` is computed
from `recoveredDimensionPieces` and no longer settable, which breaks code that assigns it or passes it
to `Report.init`.

**Line types in the DXF.** Every entity names its line type (group 6), with an `LTYPE` record for each
one used, so a centre line, a dashed line and an outline can be told apart. A solid line is
`Continuous`, and the others take the names of Jw_cad's own DXF export (`DASHED1`, `CENTER1`,
`PHANTOM1`, `DOT` and so on), or for SXF line types the names the file's header gives, which
`Drawing.sxfLineTypes` also holds (a drawing made from another's elements passes it on). Numbers 4,
8, 11 to 19 and 31 to 46 are not checked against the export; [Line types](docs/index.md#line-types)
gives the table.

**Scale in the DXF.** The writer keeps drawn coordinates unless `DXFWriter.Options.fullSize` is set.
With it, each element is multiplied by the scale of its own layer group (a group at 1:80 by 80), so a
part drawn at 1:10 has the bounds of the same part drawn at 1:1, and the measured length of a
`DIMENSION` is its stated value with no further scale. A block insert scales its position and scale
factors, so its members follow the group of the insert, not their own.

**Unit and version in the DXF.** A `HEADER` section declares `$INSUNITS` 4 (millimetres) and
`$MEASUREMENT` 1, so a reader does not have to assume the unit. It is millimetres with or without
`fullSize`: with it the coordinates are real millimetres (a layer group with no usable scale stays as
drawn), and without it they are millimetres of paper at the drawn scale (a length times the scale of
its layer group is the real one). It declares `$ACADVER` `AC1015` (R2000), with a `$HANDSEED` above
every handle, and the file has the structure `ezdxf`'s notes give for an R13-or-later file: a handle
and an owner on every record, subclass markers, a `BLOCK_RECORD` for every block, the nine tables, the
`OBJECTS` section with two layouts and a `CLASSES` section, and little more. `ELLIPSE`, `$INSUNITS` and the `\U+XXXX` text escape are
native to R2000. Releases up to 2.0.0 declared `AC1009` (R12) over the same entities and those three,
so `drawing.version` and every handle differ from them (see [Header and
unit](docs/index.md#header-and-unit)). The output was read by `SwiftDXF`, `ezdxf` (whose audit finds
nothing), GDAL, OpenSCAD, assimp and LibreOffice Draw, and each reads the same entities as from the
R12 file, but LibreOffice Draw does not draw `ELLIPSE` under any version. AutoCAD, ODA, BricsCAD and
eDrawings were not run, so the output is not shown to open in AutoCAD. [Readers run on the
DXF](docs/index.md#readers-run-on-the-dxf) gives the results.

## Validation

The line, arc, point and text core is validated byte-for-byte against the reference reader. In
addition, the 13 locomotive drawings of the [TECS](https://tecs.g2.xrea.com) diesel page, each
published as JWW and DXF, are compared entity by entity: 58,607 lines, arcs, circles, points and
texts match within 0.01 mm of full size, and every remaining difference is explained (see the
[documentation](https://secondmouseau.github.io/SwiftJWW/#validation-against-real-drawings)).
The drawings are not licensed for redistribution, so they are not in this repository. To run the
comparison, put each `<name>.jww` beside its `<name>.dxf` in a folder and run
`SWIFTJWW_FIXTURES=/path/to/folder swift test`; without the variable the test is skipped.

None of those 13 drawings contains a dimension record or a block. Block expansion is checked on 271
further TECS drawings whose DXF holds blocks (29,332 inserts): after the inserts of the DXF are
placed, 1,323,803 entities match the expanded JWW, and the DXF the writer writes for each of them
places to the same entities. Those inserts are never rotated, mirrored or scaled unevenly, so those
cases, dimension records and solids are validated on synthetic fixtures only.

DWG output is out of scope (proprietary); produce DXF here and convert to DWG downstream (e.g. the free
ODA File Converter) if needed.

## License

MIT. JWW and Jw_cad are the work of their respective authors; the reference `jwwlib` is part of
LibreCAD (GPL). This is a clean-room reimplementation of the format, so no jwwlib code is included.
