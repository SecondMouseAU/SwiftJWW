---
title: SwiftJWW
nav_order: 1
---

# SwiftJWW

A native-Swift reader for **JWW**, the native drawing format of [**Jw_cad**](https://www.jwcad.net/)
(the free 2D CAD program widely used in Japan), plus a **`jww2dxf`** command-line converter.

JWW is an MFC `CArchive`-serialized binary file: a `JwwData.` magic, a version, a large (version-gated)
document header, then an MFC object array of drawing entities. SwiftJWW reads the **geometry** (lines,
arcs/circles/ellipses, points, and text), the layer groups with their scales, dimensions and block
inserts into a neutral ``Drawing``, and converts it to **DXF**.

- Pure Swift, **no third-party dependencies**.
- Clean-room port of the documented JWW byte layout (the published `jwdatafmt` spec + LibreCAD's
  `jwwlib` as the reference reader). **Validated byte-for-byte against the reference reader** on real
  drawings (JWW v7.00): identical entity counts and bounding boxes across thousands of entities.
  Also compared with the DXF published beside 13 real drawings
  ([details](#validation-against-real-drawings)).

What each version changed, with the source-breaking changes called out, is in the
[changelog](https://github.com/SecondMouseAU/SwiftJWW/blob/main/docs/CHANGELOG.md).

---

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/SecondMouseAU/SwiftJWW.git", from: "2.0.0"),
],
```

```swift
.target(name: "YourTarget", dependencies: [.product(name: "SwiftJWW", package: "SwiftJWW")]),
```

---

## Command line

```
swift run jww2dxf drawing.jww            # → drawing.dxf
swift run jww2dxf drawing.jww out.dxf
swift run jww2dxf --full-size --recover-dimensions drawing.jww
```

Prints a one-line summary (version, entity counts, what was skipped, bbox) and writes the DXF. The
skipped solid fills are `Drawing.skippedSolidCount`: those at the top level and those in block
definitions, each counted once. `--full-size` and `--recover-dimensions` set the
[writer options](#scale) of the same names, and with the second the summary adds how many
dimensions were recovered and how many values stayed unexplained.

---

## Library

```swift
import SwiftJWW

let dwg = try JWW.read(contentsOf: url)
print(dwg.version, dwg.counts, dwg.bounds as Any)

for element in dwg.elements {
    let attributes = element.attributes
    switch element.entity {
    case let .line(a, b, layer, color): break
    case let .arc(center, radius, start, sweep, tilt, ratio, full, layer, color): break
    case let .point(at, layer, color): break
    case let .text(at, height, width, angleRad, string, layer, color): break
    case let .insert(def, at, scaleX, scaleY, rotationRad, layer, color): break
    case let .dimension(parts, layer): break
    }
}

let dxf = DXFWriter.string(dwg)          // or: try DXFWriter.write(dwg, to: url)
let full = DXFWriter.string(dwg, options: .init(fullSize: true))   // full-size coordinates
```

`JWW.looksLikeJWW(data)` sniffs the `JwwData.` signature.

### Model

```swift
enum Entity {
    case line(a: Point, b: Point, layer: Int, color: Int)
    case arc(center: Point, radius: Double, start: Double, sweep: Double,
             tilt: Double, ratio: Double, full: Bool, layer: Int, color: Int)   // start/sweep radians
    case point(at: Point, layer: Int, color: Int)
    case text(at: Point, height: Double, width: Double, angleRad: Double,
              string: String, layer: Int, color: Int)                            // decoded from CP932
    case insert(def: Int, at: Point, scaleX: Double, scaleY: Double,
                rotationRad: Double, layer: Int, color: Int)
    case dimension(parts: [Entity], layer: Int)
}

struct Element {                     // Drawing.elements, BlockDef.elements
    var entity: Entity
    var attributes: Attributes       // layerGroup, layer, lineType, color, penWidth, curveAttribute, flags
    var references: [BlockReference] // set on elements produced by block expansion
    var dimension: Dimension? { get }
}
```

`Drawing.counts` exposes per-class counts (line / arc / point / text / solid / block / dim) of the
top-level objects for verification against reference tools; `Drawing.bounds` gives the drawing
extent. `Drawing.entities` is the geometry of `Drawing.elements` without the attributes, kept for
source compatibility.

The reader skips solid fills (`CDataSolid`) without reading their shape, so a count is all that is
left of them. `counts.solid` counts the top-level ones. A solid fill inside a block definition is
counted in that block's `BlockDef.solidCount` instead, and each insert of the block places it again,
including an insert inside another block. `Drawing.skippedSolidCount` is the number the file
stores: the top-level fills plus each block definition's, counted once. `BlockExpansion.solidCount`
is the total the expanded drawing holds: the top-level fills, plus each expanded insert's block
count.

Strings (layer, group, line type and block names, and text) are decoded from CP932 when the file is
read. A byte that is part of no character becomes `U+FFFD`, and the rest of the string is decoded.
`Drawing.undecodedStrings` lists each string where that happened, with the file's bytes, so nothing is
lost without a word: it is empty when everything decoded. `jww2dxf` prints how many there were. A font
name and the header's memo are not read.

`text.angleRad` is in radians. The file stores the angle in degrees; earlier releases passed the stored
number through unconverted, so a text turned 90 degrees read as 90 radians.

`attributes.lineType` is the number of the line type (1 is a solid line; an arrow point holds 100).
`Drawing.sxfLineTypes` holds the SXF line types that the header of a file of version 4.20 or later
names, as `SXFLineType` values: `number` (31 to 62), `name` and `segments`, the lengths of one repeat
of the pattern in millimetres of paper, a dash first. It is empty for a drawing built without them,
so a drawing made from another's elements (an expanded or filtered one) passes it on with
`layerGroups`; [Line types](#line-types) says how the writer uses both.

### Building a drawing

`JWW.Point`, `JWW.Drawing.Counts`, `JWW.BlockDef` and `JWW.Drawing` have public initializers, so code
outside the module can make a drawing without a `.jww` file and without `@testable` (which builds in
a debug configuration only). Every `Entity` case that takes a `Point` can be built the same way.

```swift
let line = JWW.Entity.line(a: .init(x: 0, y: 0), b: .init(x: 100, y: 50), layer: 0, color: 1)
let note = JWW.Entity.text(
    at: .init(x: 10, y: 10), height: 2.5, width: 2.5, angleRad: 0, string: "A", layer: 0, color: 1)
let dwg = JWW.Drawing(version: 700, entities: [line, note], counts: .init(line: 1, text: 1))
let dxf = DXFWriter.string(dwg)
```

| Type | Initializer | Parameters with a default |
|---|---|---|
| `Point` | `init(x:y:)` | none |
| `Drawing.Counts` | `init(line:arc:point:text:solid:block:dim:)` | all of them, 0 |
| `BlockDef` | `init(number:name:entities:solidCount:)` and `init(number:name:elements:solidCount:)` | `solidCount`, 0 |
| `Drawing` | `init(version:entities:blocks:counts:layerGroups:sxfLineTypes:)` and `init(version:elements:blocks:counts:layerGroups:sxfLineTypes:)` | `blocks`, `layerGroups` and `sxfLineTypes`, empty |
| `SXFLineType` | `init(number:name:segments:)` | `segments`, empty |

A `Drawing` or a `BlockDef` takes its `entities` or its `elements`, never both, and derives the other:
the elements of an `entities:` form take each entity's layer and colour (`Element.init(entity:)`) with
the other attributes at their defaults, and the entities of an `elements:` form are the elements'
geometry. Both properties stay `public var`, as before. `counts` has no default: it is the tally of
the objects in a file, and a drawing built by hand states none until the caller says so. With no
layer groups, `scale(ofLayerGroup:)` is nil and `DXFWriter` writes each group as drawn
(`Report.appliedScales` is `[0: 1]` for a drawing of group 0).

`BlockReference` and the results the package returns (`RecoveredDimension`, `DimensionRecovery`,
`BlockExpansion`, `Dimension` and its `Segment` and `Label`, and `DXFWriter.Output`) have no public
initializer.

### Layers and scale

`Drawing.layerGroups` holds the 16 layer groups. Each `LayerGroup` has `name`, `scale`, `state`,
`protection`, `writeLayer` and its 16 `Layer`s, each with `name`, `state` and `protection`.

`scale` is the denominator of the group's sheet scale: 80 means the group is drawn at 1:80, and a drawn
length times it is the full-size length. `Drawing.scale(ofLayerGroup:)` looks it up by the group number
in `Element.attributes.layerGroup`. A drawing can hold groups at different scales.

`state` is 0 hidden, 1 display only, 2 editable, 3 write target.

### Dimensions

A dimension record (`CDataSunpou`) reads through `Element.dimension` as one `Dimension`:

| Property | Meaning |
|---|---|
| `dimensionLine` | the dimension line |
| `label` | the text: position, height, width, angle and string |
| `value` | the number the text states, without prefix, commas or unit |
| `extensionLines` | the two witness lines (file version 4.20 and later) |
| `arrowPoints` | the two arrow points (4.20 and later) |
| `measuredPoints` | the two reference points the dimension measures between (4.20 and later) |
| `measuredDistance` | the distance between them; times the group scale it should equal `value` |

A file holds a record only when the drawing used Jw_cad's dimension command. A drawing converted from
an older format, or whose dimensions were exploded, keeps the pieces as separate lines, points and
text. Jw_cad marks them in the attribute flags: `0x4010` on a value text, `0x0040` on an arrow point,
`0x2000` on a dimension line or extension line.

`Drawing.recoveringDimensions()` rebuilds a `Dimension` from those pieces. It pairs each value text
with two neighbouring arrow points (none between them) whose distance times the layer group scale is
the stated value within one unit of its last decimal place, picks the pair nearest the text, and adds
the lines that end on the points. An exact duplicate of a text is folded into the dimension it repeats.
It is an inference, so `DimensionRecovery.unmatchedValues` lists every value text it could not explain:
radius, diameter and angle values, values in another unit, and values that differ from the drawn
distance. A duplicate of such a text is listed too, so each value text is either among the
`elementIndices` of one recovered dimension or in `unmatchedValues`, and never in both. A recovered
dimension has no reference points, so its `measuredPoints` are its arrow points.

Each `RecoveredDimension` gives its `pieces`: the elements it was built from, in ascending order of
index, each with the `Role` the recovery gave it. Its `elementIndices` are the indices of those pieces,
computed from them, so the two cannot differ:

| `Role` | The piece |
|---|---|
| `valueText` | the value text |
| `valueTextCopy` | a copy of the value text, stored at the same place |
| `arrowPoint` | one of the two arrow points |
| `dimensionLine` | a line parallel to the line through the arrow points (its sine to that line is under 0.001), with both ends within 0.001 of it, that shares more than a point with the span between them |
| `extensionLine` | a line that is not parallel to that line (its sine is 0.001 or more) and has an end on an arrow point |

The role is the recovery's own decision, taken where it collects the lines of a dimension, so a
consumer does not need to apply the 0.001 sine test again to tell the two apart. A line parallel to
the arrow points' line that does not lie along it, or meets it only at a point, is neither and is not
a piece. An element that two chained dimensions share has its role in the `pieces` of each.

**Source-breaking change.** In 1.5.0 `RecoveredDimension.elementIndices` was a stored `var`. It is now
read-only and computed from `pieces`, which are the stored values, so code that assigns
`elementIndices`, or that constructs a `RecoveredDimension` with it, no longer compiles. Reading
`elementIndices` is unchanged, with the same values in the same order. The memberwise initialiser was
internal, so only code using `@testable import` could construct a `RecoveredDimension`.

### Blocks

`Drawing.expandingBlocks(maxDepth:)` returns a `BlockExpansion`. Each insert is replaced in place by
the members of its definition, scaled about the block origin by `scaleX` and `scaleY` (a zero scale
reads as 1), rotated by `rotationRad`, and moved to `at`. Inserts inside a block expand in turn.
Arcs follow any placement exactly, including non-uniform scale and mirroring, where a circle becomes an
ellipse. Text keeps its place, scales in size and turns with the block; it is not mirrored, and a
mirrored block never leaves it upside down (the turn it takes stays within a quarter turn of upright).

Each expanded `Element.references` lists the inserts it came from, outermost first, each with its
definition number, name, position in its container, placement and attributes. A member keeps its own
layer, line type and colour. `BlockExpansion.unresolved` holds inserts left out because the definition
is missing or the block contains itself, and `BlockExpansion.solidCount` the number of solid fills the
expanded drawing holds ([see Model](#model)). Which layer Jw_cad draws a block member on is not checked
against a real file, because none of the drawings that have a DXF export beside them contains a block.

---

## DXF mapping

| JWW | DXF |
|---|---|
| line | `LINE` |
| full circle | `CIRCLE` |
| circular arc | `ARC` |
| elliptical arc (ratio ≠ 1) | `ELLIPSE` |
| point | `POINT` |
| text | `TEXT` |
| block definition | `BLOCK` (in the `BLOCKS` section) |
| block insert | `INSERT` (refers to `BLK<number>`) |
| dimension record | `DIMENSION` (rotated linear), with its parts in an anonymous `*D<n>` block |
| dimension record from a file older than 4.20 | decomposed into `LINE` / `TEXT` / `POINT` parts |
| line type of each object | group 6, with an `LTYPE` record ([Line types](#line-types)) |

A DXF `ARC` or `ELLIPSE` runs counter-clockwise from its start to its end, so a circular or
elliptical arc with a negative sweep is written from its far end. The DXF then covers the same part
of the curve as the JWW.

A DXF `ELLIPSE` has its major axis along the longer axis and a ratio of at most 1. JWW takes the
axis along its tilt as the radius and scales the other by the ratio, so an ellipse with a ratio
above 1 is longer across the tilt. It is written with the perpendicular axis as the major axis, the
reciprocal ratio, and its start and end parameters turned back a quarter turn. The DXF draws the
same curve.

Output is a DXF in text form (not binary), encoded in UTF-8 ([Text encoding](#text-encoding)). JWW pen colours pass through as AutoCAD Color Index values.
[Readers run on the DXF](#readers-run-on-the-dxf) lists the readers it was run through; AutoCAD was
not one of them.

### Header and unit

The file opens with a `HEADER` section that declares `$ACADVER` `AC1021` (R2007), `$INSUNITS` `4`
(millimetres), `$MEASUREMENT` `1` (metric, as millimetres are) and `$HANDSEED`. Jw_cad draws in
millimetres, so a reader gets the unit from the file instead of assuming it, and `SwiftDXF` reports a
version instead of an empty one.

`$LTSCALE` is written only with `fullSize`, when a line type with a pattern is used and the
write-target layer group is not at 1:1 ([Line types](#line-types)).

`$HANDSEED` is the next handle no record has, in hexadecimal, so it is above every handle in the
file, the tables' and the blocks' included. It is worked out after the rest of the file is built and
written before it; `ezdxf` starts the handles it adds at the seed, and without one it warned of
non-unique handles on drawings with blocks. R13 and later always have handles, so the R12 switch `$HANDLING` is not written
(`ezdxf` lists it for R12 only, and Autodesk's header reference does not have it); 2.0.0 wrote
`$HANDLING` `1` under `AC1009`.

**What the version says.** `AC1021` is R2007, the first version whose DXF is UTF-8
([Text encoding](#text-encoding)). 2.1.0 and 2.2.0 declared `AC1015` (R2000) and escaped each
character outside ASCII as `\U+XXXX`; 2.0.0 declared `AC1009`, the version Jw_cad's own export
declares, with the structure of R12
([#46](https://github.com/SecondMouseAU/SwiftJWW/issues/46)). `ELLIPSE` (R13 and later), `$INSUNITS`
and `$MEASUREMENT` (R2000 and later in `ezdxf`'s header table) are native at this version.

No source read asks more structure of an R2007 file than of an R2000 one. `ezdxf`'s file structure
notes give one list of sections and tables for R13 and later, and the minimal `AC1021` file in its
repository (`examples_dxf/Minimal_DXF_AC1021.dxf`) has the same sections and nine tables, and no
object that R2007 added. The structure:

| R13 and later ask for | The writer writes |
|---|---|
| a handle (5) and an owner (330) on every record, with `$HANDSEED` above them | handles counted in the order the file is built, and the owner of each record ([Layers and handles](#layers-and-handles)) |
| a subclass marker (100) per class of each record | `AcDbEntity` and the entity's own markers; `AcDbSymbolTable` and `AcDbSymbolTableRecord` with the table record's own; `AcDbBlockBegin` and `AcDbBlockEnd` on `BLOCK` and `ENDBLK` |
| a `BLOCK_RECORD` for every block, with `*Model_Space` and `*Paper_Space` | one for each block the writer writes, the anonymous `*D<n>` blocks included, and the two default blocks, empty |
| the tables `VPORT`, `LTYPE`, `LAYER`, `STYLE`, `VIEW`, `UCS`, `APPID`, `DIMSTYLE`, `BLOCK_RECORD`, in that order | all nine, with a handle, owner `0`, `AcDbSymbolTable` and the count on each header; `VPORT`, `VIEW` and `UCS` are empty |
| `LTYPE` with `ByBlock`, `ByLayer` and `Continuous`; `STYLE` and `DIMSTYLE` with `Standard`; `APPID` with `ACAD`; layer `0` | each of them (`AcAecLayerStandard` is registered too when a layer has a JWW name), and an `LTYPE` record for each other line type used ([Line types](#line-types)) |
| a `DIMENSION` that names its style, and type 32 added (always set in R13 and later) | `3 Standard`, and group 70 of 32 for the rotated linear type 0 |
| the `OBJECTS` section with the root dictionary and `ACAD_GROUP`, and from R2000 the layouts | the root dictionary with `ACAD_GROUP` (empty) and `ACAD_LAYOUT`, and the `Model` and `Layout1` layouts, each pointing at its block record and named by it |
| a `CLASSES` section, which may be empty | one class, `LAYOUT`, for the layout objects |

Records the writer already has gained groups after R2000. Autodesk's reference lists them and `ezdxf`
writes them with defaults, and so does the writer: on each `BLOCK_RECORD` 70 `0` (no insert unit of
its own), 280 `1` (explodable) and 281 `0` (may be scaled unevenly), which `ezdxf` writes from R2007,
and on the `CLASS` 91 `2`, the number of its objects, which it writes from R2004.

The values of the `Standard` dimension style, of the two layouts (A3 paper, in millimetres) and of
the `Standard` text style (font file `txt`) are the ones `ezdxf` 1.4.5 writes for them.

**The block of a `DIMENSION`.** A `DIMENSION` names the anonymous block that holds the pieces it was
drawn from (group 2), and the writer has always written that block. `ezdxf`'s notes on the entity say
the block is mandatory for AutoCAD ("otherwise AutoCAD will not open the DXF document") and that
BricsCAD draws the dimension itself when the block is missing, so the file is not short of it under
R2007. The block holds the Jw_cad lines, points and text, not the dimension picture AutoCAD writes
(arrow blocks, `MTEXT`), and the writer does not write that picture: what AutoCAD shows for such a
block is not known, since it was not run. The reader side of the same limit is
[SwiftDXF#50](https://github.com/SecondMouseAU/SwiftDXF/issues/50), which does not yet give a consumer
the block name.

**What is checked, and what is not.** The structure above is held by tests that read the raw group
codes of the output ([Tests of the output](#tests-of-the-output)), and the output of the four real
drawings, as 2.1.0 wrote it under `AC1015`, passed `ezdxf` 1.4.5's audit with no error and no fix;
the audit was not run on the `AC1021` output. AutoCAD, ODA, BricsCAD and eDrawings were not run, so
nothing here is shown to open in AutoCAD. The structure is what Autodesk's DXF
reference and `ezdxf`'s file structure notes give for a file of R13 or later, and the values of the
`Standard` styles and of the layouts are those `ezdxf` writes. It is the least those notes list, not
what `ezdxf` or AutoCAD write: `VPORT` is empty (`ezdxf` writes an `*Active` record), and the writer
leaves out the `Defpoints` layer, the other entries of the root dictionary with their objects
(`ACAD_COLOR`, `ACAD_MATERIAL`, `ACAD_MLEADERSTYLE`, `ACAD_MLINESTYLE`, `ACAD_PLOTSETTINGS`,
`ACAD_PLOTSTYLENAME`, `ACAD_SCALELIST`, `ACAD_TABLESTYLE`, `ACAD_VISUALSTYLE`), the lineweight and
plot style groups of a layer, the material handle of a layer (347) and the variables of a dimension
style that R2007 added, the 14 other classes `ezdxf` lists, and the header variables beyond the four
above. Whether AutoCAD opens the file without them, or repairs it, is not known.

The unit is millimetres whatever the options, and what a coordinate measures differs:

| `fullSize` | A coordinate is | A line drawn 10 long in a layer group at 1:80 |
|---|---|---|
| set | real millimetres | written as 800 |
| not set | millimetres of paper, at the drawn scale | written as 10, which is 800 at full size |

Without `fullSize`, the scale of the layer group ([Scale](#scale), `Drawing.layerGroups`) turns a
length into a real one. With it, a layer group with no usable scale is still written as drawn.

### Text encoding

The file is UTF-8, with no byte order mark. Every string from the JWW (text, dimension labels, layer
names, line type names) is written in the characters CP932 decodes to, with no escape and no
translation; a line break, which would end the value, is written as a space. A line type's name is
also made a symbol name, and the header's own is kept beside it ([Line types](#line-types)). `DXFWriter.write(_:to:options:)` and
`jww2dxf` write UTF-8, and a caller that takes the text of `DXFWriter.string(_:options:)` must encode
it as UTF-8 too.

No `$DWGCODEPAGE` is written. A reader has to take the encoding from `$ACADVER`, as `SwiftDXF`,
`ezdxf` and `libdxfrw` do for `AC1021` and later. One that takes it from `$DWGCODEPAGE`, or reads a
code page of its own, shows the Japanese as other characters; [GDAL does](#the-utf-8-output).

2.1.0 and 2.2.0 wrote each character outside ASCII as a `\U+XXXX` escape. `SwiftDXF` 0.6.1 decodes it
in the string of a `TEXT` and not in a name, so a line type named 1点鎖線A reached its caller as a
string of codes. The escape is gone, and there is no option to bring it back.

### Readers run on the DXF

These readers were run on the three things in the output of 2.0.0 that Autodesk's R12 reference does
not list: `ELLIPSE`, `$INSUNITS` and `\U+XXXX` text escapes. That output declared `AC1009`. The writer
then declared `AC1015` ([the R2000 output](#the-r2000-output)) and declares `AC1021` now, with UTF-8
in place of the escapes ([the UTF-8 output](#the-utf-8-output)). The results below are kept as they
were taken. The test
files were a five-entity file in the writer's format, with `$ACADVER` set to each of `AC1009`,
`AC1012`, `AC1014`, `AC1015`, `AC1018`, `AC1021`, `AC1024`, `AC1027` and `AC1032`, and the writer's
output for `ec01`, a TECS drawing with blocks and 25 `ELLIPSE`s. The five-entity file has:

- a `HEADER` of `$ACADVER`, `$INSUNITS` 4, `$HANDLING` 1 and `$HANDSEED`, a `LTYPE` table with
  `CONTINUOUS` and a `LAYER` table with `0` and `0-0`, and every entity on `0-0`;
- a `LINE` from (0, 0) to (100, 50) and a `CIRCLE` of radius 10 at (50, 25);
- an `ELLIPSE` at (200, 25) with major axis (30, 0), ratio 0.5 and parameters 0 to 6.283185 (a full
  ellipse), and an `ELLIPSE` at (300, 25) with the same axis and ratio and parameters 0 to 1.570796
  (a quarter);
- a `TEXT` of `\U+5BF8\U+6CD5 A\U+00B0` at (10, 60).

Each reader in the table that was run was run on the five-entity file under all nine versions.
`ec01` was read by `SwiftDXF`, `ezdxf` and `libdxfrw` under the same nine, and drawn by LibreOffice
Draw as written. *Ran* means the program was run on those files, and *read only* means only its
source was read. The table gives what each reader did under `AC1009`, and each reader that was run
gave the same result under the other eight, apart from the version it reports and two differences in
`ezdxf`. It upgrades `AC1012` and `AC1014` to `AC1015` on load, which adds 20 arrow-head blocks of its
own to `ec01` and leaves the modelspace entities as they are, and from `AC1012` on its audit reports
each `TABLE` header that has no handle (see [Layers and handles](#layers-and-handles)).

| Reader | `ELLIPSE` | `$INSUNITS` | `\U+XXXX` |
|---|---|---|---|
| `SwiftDXF` 0.6.1 (ran) | read exactly (centre, major axis, ratio, parameters) | `insUnits` is 4 (nil when the variable is absent) | decoded to `寸法 A°` |
| `ezdxf` 1.4.5 (ran) | read exactly; the audit finds nothing | `doc.units` is 4 (0 when absent) | `ezdxf.read` keeps it as written, in `dxf.text` and in `plain_text()`; `ezdxf.recover.readfile` and `ezdxf.decode_dxf_unicode` decode it |
| `libdxfrw`: LibreCAD's bundled copy (LibreCAD commit `b91fbdc`) and the standalone one (libdxfrw commit `d68fb1e`) (ran: built from source and run through a small program that prints each `ELLIPSE` and counts the other entities) | both read exactly | held as a header variable, 4 | decoded |
| GDAL OGR 3.13.3, the copy in QGIS 4.2.3 (ran, `ogrinfo`) | read as a line string (91 vertices for the full ellipse, 24 for the quarter arc) | listed as `$INSUNITS=4` in the dataset's `DXF_HEADER_VARIABLES` metadata, and applied to nothing (the layer has no spatial reference, and the coordinates are the file's) | kept as written, in the `Text` field and in the label style |
| OpenSCAD 2026.10.11 (ran, `import()` to SVG) | read: 3 contours (the `CIRCLE` and the two `ELLIPSE`s; the `LINE` is not one), and 1 without the `ELLIPSE`s | ignored: the SVG is the same without the variable | `TEXT` is not imported ("Unsupported DXF Entity 'TEXT'") |
| LibreOffice Draw 26.8.3.1 (ran, headless import to SVG and PNG) | **not drawn** (below) | no effect seen in the output | decoded (the SVG text reads `寸法 A°`) |
| Inkscape 1.4.4, `dxf_input.py` (read only: `inkscape` would not open a DXF here) | `export_ellipse`, with no version test (the script's docstring says it takes a DXF of AutoCAD Release 13, `AC1012`, or later, but it never reads `$ACADVER`) | not read by the script | decoded, with no version test |

assimp 6.0 (ran, `assimp info`) gave one mesh of one line from the five-entity file, with the three
present or absent, so it says nothing about them. LibreCAD itself was not run. Its source (read
only) copies every header variable that `libdxfrw` reads into the drawing, with no version test, and
takes the length unit of the drawing from `$INSUNITS`, so by its source it takes the unit under any
version.

**LibreOffice Draw does not draw `ELLIPSE`, under any of the nine versions.** From the five-entity
file it draws the `LINE` and the `CIRCLE` and neither `ELLIPSE`. The nine SVG renders, one per declared
version, are byte-identical to each other and to the render of the same file with the `ELLIPSE`s
removed, and it draws both curves when they are written as `LINE` segments. For `ec01` as written,
the SVG is byte-identical to the one for the same file with its 25 `ELLIPSE` records removed. Nor does
it draw an `ELLIPSE` in a file that is R2000 in structure as well as in name: for files written by
`ezdxf` as R2000 and R2010 and by `libdxfrw` as R2000, the SVG is byte-identical to the one for the
same file without its `ELLIPSE`s. It is the one reader in the table that drops `ELLIPSE`, and
declaring another version does not help it.

**The escape is ordinary in R12-era output, and the unit and `ELLIPSE` are not.** Other writers were
run at R12 and R2000 on `寸法 A°`. LibreCAD's bundled `libdxfrw` writes `\U+5BF8\U+6CD5 A` and the
degree sign as one byte of `$DWGCODEPAGE` `ANSI_1252` at both, with the hex digits in upper case as this
writer has them (this writer also escapes the degree sign). `ezdxf` 1.4.5 writes the same in lower case at
both, and UTF-8 at R2010. The standalone `libdxfrw` wrote the UTF-8 bytes unchanged at R12 and at R2000,
so not every writer uses the escape. `libdxfrw` writes `$INSUNITS` only for a version after `AC1014`
(its source, and its output at `AC1009` and `AC1015`), and `ezdxf` at R12 leaves it out and logs that
drawing units are not exported for R12. At R12 `libdxfrw` writes an ellipse as a `POLYLINE` of
`VERTEX` records and a `SEQEND` (128 vertices for a full ellipse, the default part count), and at
`AC1015` as an `ELLIPSE`.

**Not run.** AutoCAD, ODA, BricsCAD, eDrawings and Shapr3D were not run on the output, so what any of
them does with a file that declares R12 and holds the three is not known. Inkscape's DXF import was
read, not run, and LibreCAD itself was not run (only the `libdxfrw` it bundles, and its source).

#### The R2000 output

The same readers were run again on the writer's output with `$ACADVER` `AC1015` and the structure of
[Header and unit](#header-and-unit), as 2.1.0 wrote it: on the five-entity file in that form and on the
four real drawings (`2120`, `dd12`, `eitakyouta_3` and `tecs-blocks/ec01`), each drawn, at full size,
and each of those with `recoversDimensions` (16 files, 17 with the five-entity one). Each is
compared with the output of 2.0.0 for the same drawing and options.

| Reader | Result on the R2000 output |
|---|---|
| `SwiftDXF` 0.6.1 (ran, in the test suite) | the same entities as under R12: kinds, coordinates, layers, text and the layers and blocks of the writer; `version` is `AC1015`, `insUnits` 4 and `measurement` 1; each rebuilt dimension has the handle of the report as its identity; a dimension names the `Standard` style, which the drawing has |
| `ezdxf` 1.4.5 (ran, `readfile` and `audit`) | `dxfversion` `AC1015`, `doc.units` 4; no error and no fix on any of the 17 files (the output of 2.0.0 relabelled `AC1015` gave three "invalid table head handle" fixes on each); every entity of the modelspace and of the writer's blocks has the same attributes as under R12 (checked on each of the 17 files, apart from the handle, the owner and, on a `DIMENSION`, its style, type and attachment point); every owner resolves to a block record; `recover.readfile` finds nothing either |
| GDAL OGR 3.13.3, the copy in QGIS 4.4.0 (ran, `ogrinfo`) | `$ACADVER=AC1015` and `$INSUNITS=4` in the dataset metadata; 6,145 features from `ec01` at full size, as from the R12 file |
| OpenSCAD 2026.10.11 (ran, `import()` to SVG) | the same SVG as the R12 file, and `TEXT` still not imported |
| assimp 6.0 (ran, `assimp info`) | the same one mesh of one line from the five-entity file |
| LibreOffice Draw 26.8.3.1 (ran, headless to SVG) | the SVG is byte-identical to the R12 file's for the five-entity file and for each of the four drawings at full size; **`ELLIPSE` is still not drawn** (the five-entity file's SVG is byte-identical to that of the same file with its two `ELLIPSE`s removed), and the text still reads `寸法 A°` |

`libdxfrw`, Inkscape and LibreCAD were not run again. AutoCAD, ODA, BricsCAD, eDrawings and Shapr3D
were not run on either output, so nothing is shown to open in AutoCAD. What `libdxfrw` and LibreCAD
do with an R2000 file is known only from the earlier run, in which both read the same five-entity
file under `AC1015` as under `AC1009`.

#### The UTF-8 output

Readers of the output as it is written now, `AC1021` with the Japanese as UTF-8:

| Reader | Result |
|---|---|
| `SwiftDXF` 0.6.1 (ran) | 293 real drawings, each written as drawn and at full size (586 files): the name and description of every SXF line type, the line type name of each of the 141,884 entities that have a Japanese one, and each of the 22,586 texts (18,408 with Japanese in them) are the JWW's, scalar for scalar; no warning |
| LibreDWG 0.15 (ran, `dxf2dwg` then `dwg2dxf`) | on 8 files (four real drawings, each as drawn and at full size) the line type names and descriptions, each entity's line type name and the text come back unchanged |
| LibreOffice Draw 26.8.3.1 (ran, headless to SVG) | the Japanese text of one real drawing at full size is read; line type names were not checked |
| GDAL OGR 3.13.3, the copy in QGIS 4.4.0 (ran, `ogrinfo`) | 6,145 features from one real drawing at full size, as from the R2000 output. It takes the encoding from `$DWGCODEPAGE`, not `$ACADVER`, and with none reads the UTF-8 as ISO-8859-1, so names and text are garbled. With the configuration option `DXF_ENCODING=UTF-8`, or the open option `ENCODING=UTF-8`, both are right |
| OpenSCAD 2026.10.11 (ran, `import()` to SVG) | the same SVG from one real drawing at full size as from that file relabelled `AC1015` |
| `libdxfrw`, as LibreCAD bundles it (source read, not run) | reads `AC1021` and later as UTF-8, whatever `$DWGCODEPAGE` says |
| `ezdxf` (documentation and source read, not run) | reads `AC1021` and later as UTF-8 |

AutoCAD, ODA, BricsCAD, eDrawings, Shapr3D, Jw_cad, Inkscape and assimp were not run on it, so
nothing is shown to open in AutoCAD.

### Layers and handles

A layer is named `<group>-<layer>` with both numbers in hexadecimal, the convention of Jw_cad's own
DXF and DWG export: layer 14 of group 0 is `0-E`, and layer 14 of group 1 is `1-E`, so the groups no
longer share layers. A `TABLES` section holds the `LAYER` table of layer `0` and every layer the
entities use, which take the `Continuous` linetype the `LTYPE` table lists with `ByBlock` and
`ByLayer`; an entity names its own ([Line types](#line-types)). A layer that has a JWW name carries it as its description, in the `AcAecLayerStandard`
extended data AutoCAD keeps layer descriptions in (so `0-E` is described as 寸法, "dimensions").
2.0.0 named the linetype `CONTINUOUS`; files of R13 and later, and their readers, spell it
`Continuous`.

`DXFWriter.layerName(group:layer:)` gives the name the writer uses for a JWW layer, so a consumer can
name the layer of a JWW element the way the DXF does.

Every record has a handle (group 5, or 105 on a `DIMSTYLE`), in hexadecimal and unique in the file:
the tables, the table records, the blocks, the entities and the objects. They are counted in the
order the file is built, not the order it is written in, so the same drawing and options give the
same handles: first those of the structure every file has (the nine tables, the three dictionaries,
the two layouts, the block records and blocks of model space and paper space), then each block
definition (its block record, `BLOCK`, members and `ENDBLK`), then the entities, an anonymous
dimension block taking its handles where its `DIMENSION` is written, and last the records of the
tables. **Every handle moved from 2.0.0 to this version**, the ones in `Report.recoveredDimensions`
and `recoveredDimensionPieces` too, which are the handles of the `DIMENSION`s in the same file: a
consumer that reads the report and the text of one call finds them as before.

Each record names its owner (group 330, after the handle): an entity of the `ENTITIES` section the
block record of `*Model_Space`, an entity, `BLOCK` or `ENDBLK` of a block the block record of that
block, a table record its table, a table `0`, a dictionary the root dictionary, and a layout the
dictionary of layouts. The `BLOCK_RECORD` of `*Model_Space` and `*Paper_Space` name their layouts in
group 340, and each layout names the block record it shows.

A `TABLE` header is `0 TABLE`, `2 <name>`, `5 <handle>`, `330 0`, `100 AcDbSymbolTable` and `70
<count>`, with `100 AcDbDimStyleTable` after the count on the `DIMSTYLE` table. The name stays right
after `TABLE`: a handle before the `2` group would hide the tables from readers that expect the name
there (`SwiftDXF` read no layers or line types, and `libdxfrw` failed the read, in the run for
2.0.0). The R12 file of 2.0.0 had no handle on a header, as Autodesk's R12 reference and the R12
output of `libdxfrw` have it; from R13 on `ezdxf` and `libdxfrw` write one after the name, and
`ezdxf`'s audit reported a header without one.

### Line types

Every entity, in model space and in a block, names its line type in group 6, from its element's
`attributes.lineType`. The `LTYPE` table holds `ByBlock`, `ByLayer`, `Continuous`, and then one record
for each other line type used, with the number of dashes and gaps (group 73), the length of one repeat
(40) and each of them (49, a gap negative), each followed by `74` `0`. Layers stay `Continuous`.
2.2.0 and earlier wrote no group 6, so a centre line and an outline could not be told apart
([#56](https://github.com/SecondMouseAU/SwiftJWW/issues/56)).

The names and patterns are those of Jw_cad's own DXF export. A number is **checked** when lines, arcs
or circles of that number in a JWW stand on entities that name that line type in the DXF published
beside it, and no other name. The drawings are the two sets under
[Validation against real drawings](#validation-against-real-drawings) and, for 3, 6 and 7, which
neither set draws, engine and bogie drawings from the
[truck page](https://tecs.g2.xrea.com/truck/cad/truck.html) of the same site.

| JWW number | DXF line type | Pattern (mm of paper; negative is a gap) | Checked |
|---|---|---|---|
| 1 | `Continuous` | solid | yes (the export spells it `CONTINUOUS`) |
| 2 | `DASHED1` | 1.25, -1.25 | yes |
| 3 | `DASHED2` | 2.5, -2.5 | yes |
| 4 | `DASHED3` | 3.75, -1.25 | **no** |
| 5 | `CENTER1` | 6.25, -1.25, 1.25, -1.25 | yes |
| 6 | `CENTER2` | 12.5, -2.5, 2.5, -2.5 | yes |
| 7 | `PHANTOM1` | 3.25, -1.25, 1.25, -1.25, 1.25, -1.25 | yes |
| 8 | `PHANTOM2` | 10, -2.5, 1.25, -2.5, 1.25, -2.5 | **no** |
| 9 | `DOT` | 0.625, -1.875 | yes |
| 11 to 15 | `RAND1` to `RAND5` | `1, -2, 3, -4` for `RAND1`, and each length one more for the next | **no** |
| 16 | `LONG1` | 32.5, -2.5, 2.5, -2.5 | **no** |
| 17 | `LONG2` | 30, -2.5, 1.25, -2.5, 1.25, -2.5 | **no** |
| 18 | `LONG3` | 37.5, -2.5 | **no** |
| 19 | `LONG4` | 75, -5 | **no** |
| 31 to 46 | the name the header gives, such as `dashed_spaced` | the header's | **no** |
| 47 to 62 | the name the header gives, such as `1点鎖線A` | the header's | yes for 47 to 51 and 53 |
| any other | `Continuous` | solid | not a line type |

**The numbers that are not checked** (4, 8, 11 to 19 and 31 to 46) are drawn by no line, arc or circle
of the reference drawings. For 4, 8 and 11 to 19 the name and pattern are the ones at that place in
the export's `LTYPE` table, which lists `CONTINUOUS`, `DASHED1`, `DASHED2`, `DASHED3`, `CENTER1`,
`CENTER2`, `PHANTOM1`, `PHANTOM2`, `DOT`, `DUMMY`, `RAND1` to `RAND5` and `LONG1` to `LONG5`: each
checked number stands at its own place in it, and which number draws the others is inferred from that
order, not seen. They are written under those names, not as solid, so that a broken line is not taken
for an edge. `DUMMY` and `LONG5` are given no number. For 31 to 46 the inference is that line type
`30 + n` is slot `n` of the header's SXF table, which is checked for the user's own slots. No entity
has 52 or 54 to 62 either; they follow the rule checked for 47 to 51 and 53. What a slot is called is
not inferred: after `LONG5` the export's table lists every slot from 2 to 32, and in every reference
export each record has the name the rules below give the header's slot, and the header's lengths.

**SXF line types (31 to 62).** A file of version 4.20 or later names them in its header, and the
writer takes the name and the lengths from there, as the export does, so the same number can be a
different line type in another file. A space becomes `_` (the export writes `dashed spaced` as
`dashed_spaced`), and so do the characters a DXF symbol name cannot hold and a space of any other
kind at either end of a name, which a reader would trim. A name outside ASCII is
written as it is ([Text encoding](#text-encoding)). A name that an earlier record has,
without regard to case, takes `_` and the header's slot (`number - 30`), as in the export, so the
second of two types with one name is told from the first. Two rules do not copy the export: a
pattern with no name is called `JWW<number>` (the export calls it `_`), and an SXF number that
`sxfLineTypes` gives neither a name nor a pattern, or does not list, is written as `Continuous`.

**The header's name is kept.** The record's name (group 2, and group 6 of the entities) is a symbol
name, so it may be changed as above. The record's description (group 3) is the header's name as it was
decoded from CP932, with nothing changed or translated. Only a line type that an entity uses has a
record; `sxfLineTypes` has every one the header names. What is not kept: a line break, which no value
can hold, is a space; a reader that trims values (`SwiftDXF` does) drops spaces at the two ends of a
description; and a slot with no pattern whose name is `continuous`, in any case, is written as
`Continuous`, with no record of its own.

**A consumer that finds centre lines by name** finds `CENTER1`, `CENTER2`, `PHANTOM1` and `PHANTOM2`.
It does not find the SXF names, which are Japanese for the user's own types (`1点鎖線` is a chain line
with one dot, `2点鎖線` with two) and `chain` or `long_dashed_dotted` for predefined ones, nor `LONG1`
and `LONG2`, whose patterns are chain lines. Their patterns in the `LTYPE` table say what they are.

**Where the export differs.** Jw_cad's export names no line type on a `TEXT` or a `POINT`; the writer
names the element's on every entity, `Continuous` for the 100 of an arrow point. The export also
writes lines of number 9 on a layer called `ADD_LINE`; the writer keeps them on their own layer.

**Dimensions.** A `DIMENSION` from a record names the record's line type, and each part in its block
the part's own. The reader keeps those by position and no initializer takes them, so an element made
by hand, or made again from a record's entity, gives every part its own line type. One rebuilt from loose pieces names its dimension line's line type (solid when it has
none), since the line type of a text draws nothing, and each piece keeps its own.

**The scale of the patterns.** They are in millimetres of paper, which is what the coordinates are
without `fullSize`. With it, `$LTSCALE` is the scale of the write-target layer group, as in the
export, when that is not 1 and a pattern is used. A group at another scale has its dashes scaled by
the write-target group's, as in the export.

### Tests of the output

The tests read the raw group codes of the writer's output (`RawDXF`, which keeps the order of the
groups of a record) and check what R2007 asks of it (`DXFStructureCheck`): every record has a unique
handle and `$HANDSEED` is above them; every owner names a record of the right kind (entities in model
space the `*Model_Space` block record, entities in a block that block's record, table records their
table, layouts the layout dictionary); every `BLOCK` has a `BLOCK_RECORD` and the reverse; the nine
tables are there in order with the names R2007 needs and a count that matches; the `OBJECTS` section
has the root dictionary, `ACAD_GROUP` and both layouts; each record has its subclass markers in order
and its groups after the marker they belong to. The check also runs on every real drawing in
`SWIFTJWW_FIXTURES`, written each of the four ways, and tests that break a good file one way at a
time hold that the check finds each fault.

`SwiftDXF` is a dependency of the test target only. The tests read the output with it as a consumer
does: the entities, layers, blocks and text are those it read under R12 (the expected values were
taken from the R12 output of 2.0.0, and the same test passes on it but for the version, `measurement`,
the `Standard` style, the two default blocks and the linetype names), and the handle of each dimension the report
lists is the identity `SwiftDXF` gives the `DIMENSION` it reads.

### Dimension records

A record with measured points (file version 4.20 and later) becomes one `DIMENSION` of type 0, a
rotated linear dimension:

| Group | Value |
|---|---|
| 13, 14 | the two measured points |
| 10 | the start of the dimension line, which is on it |
| 50 | the angle of the dimension line from the x axis, in degrees |
| 11 | the text position |
| 1 | the text as written, such as `1,930` |
| 2 | the anonymous block, `*D1`, `*D2` and so on |

The block holds the drawn parts: the dimension line, the text, the two witness lines and the two
arrow points. The measured points are not drawn, so they are only in groups 13 and 14. A reader
measures a rotated linear dimension as the distance between groups 13 and 14 along group 50, so the
dimension line sets what is measured. A record whose dimension line has no length takes the
direction of its measured points.

### Recovered dimensions

`DXFWriter.Options(recoversDimensions: true)` runs `recoveringDimensions()` and writes each
dimension it rebuilds as one rotated linear `DIMENSION`, at the place its first piece had among the
other elements. The loose lines, points and text it was built from go in the anonymous block it names,
and are not written again as entities. A value text no dimension explains stays a loose `TEXT`. A
piece that two chained dimensions share is in both blocks.

| Group | Value |
|---|---|
| 13, 14 | the ends of the two witness lines away from the dimension line; the arrow point on a side with no witness line |
| 10 | the midpoint of the arrow points, which is on the dimension line |
| 50 | the angle of the dimension line from the first arrow point to the second |
| 11 | the text position |
| 1 | the text as written, such as `10,439` |
| 8 | the layer, such as `0-E` |
| 6 | the line type of the dimension line ([Line types](#line-types)) |

If the witness line ends would not measure the arrow distance along the dimension line, which a
slanted witness line causes, both sides take the arrow points.

`DXFWriter.output(_:options:)` returns the text with a `Report`, and `DXFWriter.write(_:to:options:)`
returns the report too:

| Field | Value |
|---|---|
| `recoveredDimensions` | the handles of the `DIMENSION`s rebuilt from loose pieces rather than read from a stored record, in the order written, so a consumer can mark them as inferred |
| `recoveredDimensionPieces` | for each of those handles, the pieces the `DIMENSION` was built from, in the order its block holds them, each as a `RecoveredDimension.Piece` of its `index` and its `role` ([Role](#dimensions)): the `pieces` `recoveringDimensions()` gives for it |
| `recoveredDimensionElements` | for each of those handles, the `index` of each of its `recoveredDimensionPieces`, in the same order, computed from them: the `elementIndices` `recoveringDimensions()` gives for it |
| `unexplainedValues` | the indices into `Drawing.elements` of the dimension value texts no dimension explains |
| `appliedScales` | the factor the top-level elements of each layer group were multiplied by ([Scale](#scale)) |

The four dimension fields are empty without the option. Once the DXF is parsed, a dimension's
handle links it to its pieces in the JWW: the value text, the arrow points, the dimension line and
the extension lines, with each one's text, position and layer, and `recoveredDimensionPieces` says
which of those each is. A piece that two chained dimensions share is listed for both, with its role
in each, and a dimension's value text stored twice at the same place is listed with its copy as a
`valueTextCopy`. A JWW element's position is in drawn coordinates: times `appliedScales` for its
layer group, it is where the DXF draws the piece.

**Source-breaking change.** In 1.5.0 `Report.recoveredDimensionElements` was a stored `var` and a
parameter of `Report.init`. `recoveredDimensionPieces` is now the stored value and
`recoveredDimensionElements` is read-only and computed from it, so the two cannot disagree. Code that
assigns `recoveredDimensionElements`, or that passes `recoveredDimensionElements:` to `Report.init`,
no longer compiles; give the pieces instead. Reading either property is unchanged, with the same
values in the same order, and so is every `Report.init` call that leaves `recoveredDimensionElements`
out.

On the TECS drawings (checked against SwiftDXF 0.4.0, which reads each as a linear `DIMENSION`):

| Drawing | Dimensions | Values unexplained |
|---|---|---|
| `2120` | 29, all on `0-E`, with nothing else left on that layer | 0 |
| `eitakyouta_3` | 13 | 1 |
| `dd12` | 14 | 2 |

With full size, each measures its stated value to within one unit of the last decimal place of its
text, the same tolerance the recovery matches with.

The 29 dimensions of the `2120` hold 29 value texts, 1 copy of a value text, 58 arrow points, 30
dimension lines and 56 extension lines, which is what `recoveredDimensionPieces` reports (a piece two
dimensions share counts once for each).

### Scale

The writer keeps drawn coordinates by default. `DXFWriter.Options(fullSize: true)` multiplies each
element by the scale of its own layer group, so a group at 1:80 is written 80 times larger and a
drawing whose groups differ in scale is not averaged. Lengths, radii, text height and the position
and scale factors of an insert all follow. The layer group is the one in `Element.attributes`; a
drawing with no layer groups, or a group with no usable scale, is written as drawn.

Block members are written as drawn, in the block's own coordinates, and the insert carries the
scale of its own layer group. A member in a layer group of a different scale does not use it.
No drawing that has a DXF export beside it contains a block, so this is not checked against a real
file.

With full size, a `DIMENSION` measures its stated value as it is. Without it, the measured length
times the layer group scale is the stated value.

`Report.appliedScales` gives the factor the writer multiplied the top-level elements of each layer
group by, keyed by group number, for every layer group that holds a top-level element: the group's
scale with full size when that scale is finite and positive, and 1 otherwise. A block member is
written as drawn and takes the factor of the insert that places it, whatever its own group, so a
group only block members use is not listed.

---

## Scope & notes

Covers **lines, arcs/circles/ellipses, points, text, block definitions + inserts, and dimensions**.
Block definitions are exposed on `Drawing.blocks` (keyed by number) and emitted as DXF `BLOCK`s, with
`.insert` entities becoming `INSERT`s; dimension records are decomposed into their drawn parts in
`Drawing.entities`, and the DXF writer writes them as `DIMENSION`s. The DXF writer applies the layer
group scale only when `Options.fullSize` is set.

**Text encoding.** JWW stores text as **CP932 (Shift-JIS)** bytes; `Entity.text` carries the `string`
decoded at read time with the system's CoreFoundation encoding tables, and the DXF writer writes it
as UTF-8 ([Text encoding](#text-encoding)). The decoding is reliable on Apple platforms; on Linux
(swift-corelibs-Foundation) CP932 may be unavailable, so Japanese text may not decode while the
geometry still converts.

**DWG** is out of scope (proprietary). Produce DXF here and convert to DWG downstream (e.g. the free
ODA File Converter) if you need it.

---

## Validation against real drawings

The 13 locomotive drawings on the diesel page of [TECS](https://tecs.g2.xrea.com/cad/dl/dl1.html) are
each published as JWW and as DXF. A test reads each JWW and compares it with its DXF: entity counts per
layer and coordinates must match within 0.01 mm of full size. Across the 13 drawings 58,607 lines,
arcs, circles, points and texts match one for one.

Block expansion is checked on 271 more TECS drawings, the ones whose published DXF holds block
inserts. Each of the 271 JWW files holds a block definition for every insert in its DXF: 29,332
inserts, 22 of them nested. After the inserts of the DXF are placed, 1,323,803 lines, arcs, circles,
points and texts match the block-expanded JWW within 0.01 mm of full size. A second test writes each
drawing with `DXFWriter` at full size, with its blocks, and checks that placing the written inserts
gives the entities of the same drawing written with its blocks already expanded.

The site allows free use for individual hobby purposes and names no licence, so the files are not in
this repository. Put each `<name>.jww` beside its `<name>.dxf` in a folder, at any depth, and run:

```
SWIFTJWW_FIXTURES=/path/to/folder swift test
```

Without the variable the tests are skipped. All 271 block drawings take about two minutes.

The comparison applies the conventions of that DXF export. They were read from these files, not taken
from a specification:

| In the DXF | Convention |
|---|---|
| Coordinates | full size: (drawn value + half the sheet) times `$LTSCALE`, where the sheet is `$EXTMAX / $LTSCALE` |
| `$LTSCALE` | the scale of the write-target layer group, applied to every layer group |
| Layer name | `_<group>-<layer>_<name>`, with group and layer in hex |
| Elliptical arc | written as `LINE` segments, because the R12 format has no `ELLIPSE` |
| Ratio not exactly 1 | an arc or circle whose ratio differs from 1 by only `7.6e-10` is an elliptical arc too (`el15`) |
| Block | a `BLOCK` of the members at full size about the block origin, and an `INSERT` at (position + half the sheet) times `$LTSCALE` with the scale of the JWW insert |
| Line type 9 | the line is written on a layer called `ADD_LINE` |
| Line type | a line, arc or circle names it in group 6 ([Line types](#line-types)); a text and a point name none |
| Layer name characters | some are written as underscores, one per byte (`ブレーキ` is `ブレ__キ`) |

What the comparison showed:

- **Text angle** is stored in degrees. The reader treated it as radians until this comparison
  exposed it.
- **Layer group scale** reads as the DXF's `$LTSCALE` for the write-target group in all 13 drawings,
  for example 1:80 for `2120`. Two drawings (`h15tdl1`, `h15tdl2`) also use a second layer group at
  1:10 and 1:5. The DXF export applies 1:50 to it, so converting those objects with their own group
  scale gives a different size from the DXF.
- **None of the 13 drawings holds a dimension record, a block or a solid.** Their dimensions are
  loose lines, points and text with the dimension attribute flags set. `recoveringDimensions()`
  rebuilt 214 of the 241 dimension values, each with its text at the same place in the DXF. The other
  27 are diameters such as `860φ` and values with decimals that no pair of arrow points explains;
  they are listed in `unmatchedValues`.
- **Block expansion agrees with the export in all 271 block drawings.** The coordinates, layers and
  counts of every expanded member match, with the two differences below. The inserts in these files
  are never rotated or mirrored and never scaled unevenly: 15,462 have scale 0.8 and 13,848 scale 1.
  Rotation, mirroring and uneven scale of block expansion are therefore validated on synthetic
  fixtures only. So are dimension records, since none of the 271 drawings holds one, and solids.
- **Elliptical arcs** are written as `LINE` segments in 194 of the 271 drawings: 2,943 arcs, 44,329
  segments. The 16 circles of `el15` that are written this way have a ratio of `1 - 7.6e-10`, so the
  export reads any ratio other than exactly 1 as an ellipse.
- **28 zero-length lines** in the DXF of two drawings (16 in `hk0805`, 12 in `hk9000`) have no object in the
  JWW. Each is at the end of a JWW line. They are counted as explained, but what writes them is not
  known.

---

## License & provenance

MIT. This is a **clean-room reimplementation** of the JWW byte layout, so no `jwwlib` source is
included. JWW and Jw_cad are the work of their respective authors; LibreCAD's `jwwlib` (GPL) and the
published `jwdatafmt` specification were used as format references.
