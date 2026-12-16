# Changelog

Most recent first, one entry per tagged version. The date is the tag's date in the git history: the
tagging date for the annotated tags 1.0.0 to 1.2.2, the commit date for the lightweight tags after
them. Both are in the local time they were recorded in (UTC+10 or UTC+11); for 1.5.0, 2.0.0 and 2.1.0
the UTC date is the day before. Changes that can stop existing code compiling are called out.

## 2.3.0 (2026-12-16)

**The DXF is R2007 (`AC1021`) and UTF-8, so Japanese arrives as Unicode**
([#56](https://github.com/SecondMouseAU/SwiftJWW/issues/56)). 2.2.0 declared `AC1015` and wrote each
character outside ASCII as a `\U+XXXX` escape. `SwiftDXF` 0.6.1 decodes it in the string of a `TEXT`
and not in a name, so a Japanese line type name reached its caller as a string of codes.

- Text, dimension labels, layer names and line type names are written in the characters CP932 decodes
  to, with no escape and no option for one. A line break is written as a space.
- **A caller that stores the text of `DXFWriter.string` itself must encode it as UTF-8.** It was ASCII
  before, so any encoding did. `DXFWriter.write` and `jww2dxf` write UTF-8.
- `$ACADVER` is `AC1021`, so `SwiftDXF`'s `drawing.version` is `AC1021`. `BLOCK_RECORD` gains groups
  70, 280 and 281, and the `CLASS` group 91.
- **A reader that does not take the encoding from `$ACADVER` shows the Japanese as other characters.**
  GDAL 3.13.3 does, unless `DXF_ENCODING=UTF-8` is set.
- AutoCAD has not been run on this output, as on no earlier one.

**The reader no longer loses Japanese text** ([#58](https://github.com/SecondMouseAU/SwiftJWW/issues/58)).

- A block definition's name is decoded from CP932, as every other string is. It was decoded as UTF-8,
  so a Japanese name came out as `U+FFFD`.
- A string with a byte that CP932 does not decode keeps every other character, with `U+FFFD` for that
  byte. One such byte used to cost all the Japanese in the string.
- `Drawing.undecodedStrings` is new: each such string, with the bytes the file holds. `jww2dxf` says how
  many there were.

**The DXF names each entity's line type** ([#56](https://github.com/SecondMouseAU/SwiftJWW/issues/56)).
The reader kept each object's line type and `DXFWriter` never wrote it, so centre lines, dashed lines
and solid lines were the same in the DXF. Additive, so the release that carries it is a minor one. The
one change to an existing public signature is that the two `Drawing` initializers gain a parameter with a
default: calls compile as before, and code that takes one as a function value by its old signature does
not.

- Every entity, in model space and in a block, names its line type in group 6, and the `LTYPE` table has
  a record with its pattern for each one used. A solid line is `Continuous`; the others take the names
  of Jw_cad's own DXF export. Layers stay `Continuous`.
- `Drawing.sxfLineTypes` and `JWW.SXFLineType` are new: the SXF line types that the header of a file of
  version 4.20 or later names (31 to 62). The record of one of them is described (group 3) by the
  header's name as decoded. The reader skipped that part of the header before. Both
  `Drawing` initializers take `sxfLineTypes`, empty by default. **A drawing built from another's
  elements**, to expand or filter it, has to pass it on as it passes `layerGroups`, or its SXF line
  types are written as solid.
- The parts of a dimension record keep their own line types, and so do the pieces of a rebuilt
  dimension. Both were dropped.
- With `fullSize`, the header declares `$LTSCALE`, the scale of the write-target layer group, when a line
  type with a pattern is used and that scale is not 1.
- **Output changes.** A DXF written from the same file differs from 2.2.0's: group 6 on every entity,
  more `LTYPE` records, later handles in a drawing that has a broken line, and `$LTSCALE` in the case
  above. A consumer that compares text or handles with an earlier output will see them.
- **Not checked against Jw_cad's export:** the names of line types 4, 8, 11 to 19 and 31 to 46, which no
  reference drawing draws with. `docs/index.md` ("Line types") gives the table and what each row rests
  on.

## 2.2.0 (2026-12-03)

**`JWW.Point`, `JWW.Drawing.Counts`, `JWW.BlockDef` and `JWW.Drawing` can be built from outside the module** ([#53](https://github.com/SecondMouseAU/SwiftJWW/issues/53)).
All four were public structs with public properties and internal initializers, so code that imports
SwiftJWW could read one and not make one, and could not make the `Entity` cases that take a `Point`
(`.line`, `.arc`, `.point`, `.text` and `.insert`) either. A test that needed a small drawing in memory
had to use `@testable import SwiftJWW`, which builds in a debug configuration only, or read a `.jww`
file. This is additive, so the release that carries it is a minor one. No public signature changes
and no public API is removed; the reader, `DXFWriter` and `jww2dxf` are not edited.

| Type | Public initializers | Parameters with a default |
|---|---|---|
| `Point` | `init(x:y:)` | none |
| `Drawing.Counts` | `init(line:arc:point:text:solid:block:dim:)` | all seven, 0 |
| `BlockDef` | `init(number:name:entities:solidCount:)`, `init(number:name:elements:solidCount:)` | `solidCount`, 0 |
| `Drawing` | `init(version:entities:blocks:counts:layerGroups:)`, `init(version:elements:blocks:counts:layerGroups:)` | `blocks`, empty; `layerGroups`, empty |

- A `Drawing` or `BlockDef` takes its `entities` or its `elements`, not both, and derives the other, so a
  value built by hand starts with the two holding the same geometry (a bare entity gives its layer and
  colour, as `Element.init(entity:)` does). Both stay `public var`. The two internal initializers that
  took `entities:` with an optional `elements:` are replaced by these; nothing in the package or its
  tests passed both.
- `counts` has no default. It is the tally of the objects in a file, and a drawing built by hand
  states none until the caller says so. A parameter can be given a default in a later release without
  breaking a caller; taking one away breaks them.
- `layerGroups` defaults to empty, as its documentation already said of a drawing not read from a file.
  `scale(ofLayerGroup:)` is then nil and `DXFWriter` writes each group as drawn (`appliedScales` is
  `[0: 1]` for a drawing of group 0).
- Still without a public initializer, and not changed here: `BlockReference` (so an `Element` built
  by hand cannot carry `references`, which default to none) and the types the package returns
  (`RecoveredDimension`, `DimensionRecovery`, `BlockExpansion`, `Dimension` with its `Segment` and
  `Label`, `DXFWriter.Output`).

What was run:

- A separate package with a plain `import SwiftJWW` (a path dependency) that builds a drawing of a
  line and a text and reads the same values back. Against 2.1.0 it did not compile: `'JWW.Point'`,
  `'JWW.Drawing.Counts'`, `'JWW.BlockDef'` and `'JWW.Drawing'` initializer is inaccessible due to
  'internal' protection level. With this change it builds and runs under `swift build` and
  `swift build -c release`, and its own test target passes under `swift test` and `swift test -c
  release`. A `@testable import SwiftJWW` in the same package builds in debug and fails in release.
- `PublicInitializerTests` (11 tests) holds the same facts in this package's test target, with a plain
  `import SwiftJWW` in a file beside others that say `@testable`: against the 2.1.0 sources that file
  fails to compile. It also writes hand-built drawings through `DXFWriter`, drawn and full size.
- The other 186 tests pass unedited, nine of them skipping without `SWIFTJWW_FIXTURES` as before
  (197 in all). The DXF `jww2dxf` writes from one real drawing (`2120.jww`: 4,351 lines, 1,921 arcs,
  42 points, 34 texts) is byte for byte the same before and after, plain, with `--full-size`, with
  `--recover-dimensions` and with both.
- Not run: Linux, or any platform but macOS.

## 2.1.0 (2026-12-01)

**The DXF is R2000 (`AC1015`), with the structure of an R2000 file** ([#46](https://github.com/SecondMouseAU/SwiftJWW/issues/46)).
2.0.0 declared `AC1009` (R12) over three things R12 does not have: `ELLIPSE`, `$INSUNITS` and `\U+XXXX`
text escapes. The writer now declares `AC1015`, where all three are native, and writes the structure
of an R2000 file. No public API changes: `DXFWriter`, `Options`, `Report` and `jww2dxf` keep their
signatures, the same entities are written with the same coordinates, layers and text, and there is one
output (no option writes R12). The text of every DXF changes:

- `$ACADVER` is `AC1015`, so SwiftDXF's `drawing.version` is `AC1015` where it was `AC1009`.
  `$INSUNITS` 4 and `$HANDSEED` stay. `$HANDLING` is not written, since R13 and later always have
  handles (`ezdxf` lists it for R12 only), and `$MEASUREMENT` 1 (metric) is, beside the unit.
- **Every handle moved**, those in `Report.recoveredDimensions` and `recoveredDimensionPieces` too. They
  are still the handles of the `DIMENSION`s in the same text, so a consumer that reads the report and
  the text of one call matches them as before (the handle is the identity SwiftDXF gives a `DIMENSION`),
  but a handle kept from an earlier output names nothing in this one. The count now starts with the
  records every file has (the nine tables, the three dictionaries, the two layouts, model space and
  paper space), then the blocks, the entities, and last the records of the tables.
- Every record has an owner (group 330) and its subclass markers (group 100): the 13 kinds that had a
  handle (the eight entities, `BLOCK`, `ENDBLK` and the `LTYPE`, `LAYER` and `APPID` records) gain
  these, and a `TABLE` header, which had none, has a handle, owner `0` and `AcDbSymbolTable`. A
  `DIMENSION` has type 32 where it had 0 (bit 32 is always set from R13 on),
  names the `Standard` dimension style, and has attachment point 5.
- New records: a `BLOCK_RECORD` for every block (`*Model_Space`, `*Paper_Space`, each `BLK<n>` and each
  `*D<n>`), `STYLE` and `DIMSTYLE` `Standard`, `LTYPE` `ByBlock` and `ByLayer`, `APPID` `ACAD`, three
  `DICTIONARY`s and the `Model` and `Layout1` `LAYOUT`s in a new `OBJECTS` section, a `CLASSES` section
  with `LAYOUT`, six more `TABLE`s (`VPORT`, `STYLE`, `VIEW`, `UCS`, `DIMSTYLE`, `BLOCK_RECORD`), and
  the blocks `*Model_Space` and `*Paper_Space`, which a reader's block list now has first.
- The `Continuous` linetype was `CONTINUOUS`, which is how Autodesk and the other writers spell it.
- About 30% more groups and bytes: 30% to 35% on the four real drawings (`ec01` at full size is 65,083
  groups and 632,672 bytes under 2.0.0, and 87,833 and 899,735 now).

What each reader did with it, on the five-entity file and the four real drawings, drawn, full size and
with `recoversDimensions` (2.0.0's output for each is the comparison; the R12 results are in
`docs/index.md`, "Readers run on the DXF"):

| Reader | R2000 output |
|---|---|
| SwiftDXF 0.6.1 | the same entities, layers, blocks and text; `version` `AC1015`; handles are the identity of the `DIMENSION`s the report lists |
| ezdxf 1.4.5 | `AC1015`, no error and no fix in `audit` (2.0.0's output relabelled `AC1015` gave three "invalid table head handle" fixes); the same entities by type |
| GDAL OGR 3.13.3 | the same 6,145 features from `ec01`; `$ACADVER=AC1015`, `$INSUNITS=4` |
| OpenSCAD, assimp | the same result as from the R12 file |
| LibreOffice Draw 26.8.3.1 | an SVG byte-identical to the R12 file's; `ELLIPSE` is still not drawn, as under every version |

A consumer: OCCTSwiftIO reads a JWW through this writer and matches each rebuilt dimension to the
report by handle. Its 72 tests that read a JWW (the loaders, the rebuilt dimensions on the real
drawings, full size, units and warnings) pass on this branch with no change; what it says of the
version in its documentation (`AC1009`) is out of date.

AutoCAD, ODA, BricsCAD and eDrawings were not run, so the output is not shown to open in AutoCAD. The
structure is held by tests on the raw group codes (`DXFStructureCheck`) and follows Autodesk's DXF
reference and `ezdxf`'s file structure notes, which is the least they list: the `VPORT` table is empty
and the root dictionary has only `ACAD_GROUP` and `ACAD_LAYOUT` (`docs/index.md` lists what `ezdxf`
writes that this does not). `SwiftDXF` is now a dependency of the test target only
(`.upToNextMinor(from: "0.6.1")`); the library and `jww2dxf` still depend on nothing, and a package that
depends on SwiftJWW does not resolve it.

Also in this change, documentation: `docs/index.md` now says which readers were run on the three things
R12 does not list and what each did, including that LibreOffice Draw does not draw `ELLIPSE` under any
of the nine versions tried ([#47](https://github.com/SecondMouseAU/SwiftJWW/issues/47)). The install
snippets in the README and `docs/index.md` now say `from: "2.0.0"`, where `from: "1.0.0"` stays on 1.x
([#43](https://github.com/SecondMouseAU/SwiftJWW/issues/43)), and two doc comments on `DXFWriter` no
longer say that AutoCAD and LibreCAD accept the output or render its text correctly, which no run
showed ([#49](https://github.com/SecondMouseAU/SwiftJWW/issues/49)).

## 2.0.0 (2026-11-23)

**Major version: two source-breaking changes, a `HEADER` in every DXF, and a role for each piece of a
rebuilt dimension.** The reader, the source of `jww2dxf` and `Package.swift` are unchanged; every DXF
`jww2dxf` writes gains the `HEADER` below. A dependency declared `from: "1.0.0"` stays on the 1.x line
and does not pick this version up; move it to `from: "2.0.0"`.

**Breaking: `JWW.RecoveredDimension.elementIndices` is now get-only** ([#35](https://github.com/SecondMouseAU/SwiftJWW/issues/35), PR [#37](https://github.com/SecondMouseAU/SwiftJWW/pull/37)).
In 1.5.0 it was a stored `public var`. It is now computed from the new stored `pieces`
(`pieces.map(\.index)`), with the same values in the same ascending order, so the two cannot differ.

- Reading `elementIndices` compiles and behaves as before.
- Assigning to `elementIndices` no longer compiles.
- Constructing a `RecoveredDimension` with `elementIndices:` no longer compiles. That memberwise
  initializer was internal, so only code in the package or under `@testable import` could call it; the
  initializer is now the internal `init(dimension:pieces:)`.
- Migration: stop assigning (work on a copy, `var indices = dimension.elementIndices`), and where you
  built one under `@testable import`, pass `pieces: [.init(index: 3, role: .valueText), ...]`, each
  element with its role, in place of `elementIndices: [3, ...]`.

**Breaking: `DXFWriter.Report.init` no longer takes `recoveredDimensionElements:`** ([#39](https://github.com/SecondMouseAU/SwiftJWW/issues/39), PR [#40](https://github.com/SecondMouseAU/SwiftJWW/pull/40)).
In 1.5.0 `recoveredDimensionElements` was a stored `public var` and an `init` parameter. The stored
value is now `recoveredDimensionPieces`, and `recoveredDimensionElements` is get-only, computed from it
(each list's `map(\.index)`, under the same handles, in the same order). The initializer is now
`init(recoveredDimensions:unexplainedValues:recoveredDimensionPieces:appliedScales:)`.

- Reading `recoveredDimensionElements` or `recoveredDimensionPieces` compiles and behaves as before.
  So does every `Report.init` call that leaves `recoveredDimensionElements:` out, `DXFWriter.Report()`
  included.
- Passing `recoveredDimensionElements:` to `Report.init` no longer compiles.
- Assigning to `recoveredDimensionElements` (for example `report.recoveredDimensionElements[h] = ...`)
  no longer compiles.
- Migration: pass `recoveredDimensionPieces: [handle: [.init(index: 3, role: .valueText), ...]]` in place
  of `recoveredDimensionElements: [handle: [3, ...]]`, and assign to `recoveredDimensionPieces[handle]`
  rather than to `recoveredDimensionElements`.
- `recoveredDimensionElements` is rebuilt on each access, so a loop over many handles should read it
  once into a local, or use `recoveredDimensionPieces`.
- `Report` is still `Equatable`. Its equality now compares `recoveredDimensionPieces`, so the roles
  count as well as the indices.

**Every DXF now opens with a `HEADER` section** ([#34](https://github.com/SecondMouseAU/SwiftJWW/issues/34), PR [#36](https://github.com/SecondMouseAU/SwiftJWW/pull/36); [#38](https://github.com/SecondMouseAU/SwiftJWW/issues/38), PR [#41](https://github.com/SecondMouseAU/SwiftJWW/pull/41)).
Before this `DXFWriter` wrote none, so a reader had no version and no length unit to go on. It declares:

- `$ACADVER` `AC1009` (R12), the version Jw_cad's own DXF export declares.
- `$INSUNITS` `4` (millimetres), with or without `Options.fullSize`. With it the coordinates are real
  millimetres (a layer group with no usable scale stays as drawn). Without it they are millimetres of
  paper at the drawn scale, and a length times the scale of its layer group is the real one.
- `$HANDLING` `1`, the R12 variable that makes the group 5 handles valid.
- `$HANDSEED`, the next handle no record has, in hexadecimal. It comes from the writer's own handle
  counter, so it is above every handle in the file, the tables' and the blocks' included.

`AC1009` says how the file is built (R12 has no subclass markers, and neither does the writer), not
what it holds. The writer still emits `ELLIPSE` (R13 and later), `$INSUNITS` (R2000 and later) and
`\U+XXXX` text escapes, and a reader that holds the file to R12 strictly may skip or reject them.
SwiftDXF and ezdxf 1.4.5 read the same entities as before and report the version and unit, and with the
seed ezdxf no longer warns of non-unique entity handles on drawings with blocks. The `TABLE` header
records carry no handle, as before. AutoCAD was not run.

**Each piece of a rebuilt dimension now has a role** ([#35](https://github.com/SecondMouseAU/SwiftJWW/issues/35), PR [#37](https://github.com/SecondMouseAU/SwiftJWW/pull/37)).
A consumer no longer needs its own copy of the recovery's parallel test (a sine under 0.001) to tell a
dimension line from an extension line ([OCCTSwiftIO#82](https://github.com/SecondMouseAU/OCCTSwiftIO/pull/82)).

- `JWW.RecoveredDimension.pieces: [Piece]`: what each element the dimension was built from is to it, in
  ascending order of index. A `Piece` is an `index` into `Drawing.elements` and a `Role`.
- `JWW.RecoveredDimension.Role`: `valueText`, `valueTextCopy`, `arrowPoint`, `dimensionLine`,
  `extensionLine`. It is `Sendable`, `Hashable` and `CaseIterable` with `String` raw values. Adding a role
  later would break an exhaustive `switch` over it. `Piece` is `Sendable` and `Hashable`.
- `DXFWriter.Report.recoveredDimensionPieces: [String: [JWW.RecoveredDimension.Piece]]`, keyed by the
  handle of the `DIMENSION` like `recoveredDimensionElements`. A piece that two chained dimensions
  share has its role in each, and the role can differ between them.
- A line parallel to the one through the arrow points (its sine to it under 0.001) is a dimension line
  only if both its ends are within 0.001 of that line and it shares more than 0.001 of length with the
  span between the arrow points. Otherwise it is not a piece, and neither is any line of length 0.001 or
  less. The recovery never put such a line in `elementIndices` either. (0.001 is in drawn coordinates.)
- On the `2120` drawing the report's roles equal what `recoveringDimensions()` finds: 29 value texts,
  1 copy, 58 arrow points, 30 dimension lines and 56 extension lines (a piece two dimensions share
  counts once for each). That test runs when `SWIFTJWW_FIXTURES` points at the real drawings.

## 1.5.0 (2026-11-19)

**Rebuilt dimensions name their pieces, solid fills inside blocks are counted, three fixes, and block
expansion is checked against the DXF exports of 271 real drawings with blocks.**
Additive API, apart from one change to the writer's report noted below.

**Added**

- `DXFWriter.Report.recoveredDimensionElements`: for each rebuilt dimension's handle, the indices into
  `Drawing.elements` of the pieces it was built from, the same lists `recoveringDimensions()` gives
  ([#22](https://github.com/SecondMouseAU/SwiftJWW/issues/22)).
- `DXFWriter.Report.appliedScales`: the factor the writer multiplied each layer group's top-level
  elements by, keyed by group ([#22](https://github.com/SecondMouseAU/SwiftJWW/issues/22)).
- `DXFWriter.layerName(group:layer:)` is public: the `<group>-<layer>` hexadecimal name the writer gives
  a layer, such as `0-E` ([#22](https://github.com/SecondMouseAU/SwiftJWW/issues/22)).
- Solid fills inside blocks are counted: `BlockDef.solidCount`, `BlockExpansion.solidCount` (what the
  expanded drawing holds, nested blocks included) and `Drawing.skippedSolidCount` (what the file
  stores, each block definition once), which `jww2dxf` prints among the skipped solids
  ([#24](https://github.com/SecondMouseAU/SwiftJWW/issues/24)).
- Block expansion is checked against the publisher's DXF export of 271 TECS drawings with blocks:
  1,323,803 entities agree within 0.01 mm at full size. The comparison now places a DXF's inserts
  itself, so it can read a DXF that holds blocks ([#29](https://github.com/SecondMouseAU/SwiftJWW/issues/29)).

**Fixed**

- An elliptical arc with a negative sweep was written as the rest of its ellipse. It is now written
  from its counter-clockwise start, as circular arcs already were ([#23](https://github.com/SecondMouseAU/SwiftJWW/issues/23)).
- An ellipse whose minor-to-major ratio is above 1 is written with its axes swapped, the reciprocal
  ratio and its parameters turned back a quarter turn, since DXF allows a ratio of at most 1. The
  written ellipse is the same curve with the same ends ([#27](https://github.com/SecondMouseAU/SwiftJWW/issues/27)).
- A dimension value text that no dimension explains and that is stored twice at the same place: its
  copy is now listed with it among the unexplained values, so every value text is in exactly one list
  ([#28](https://github.com/SecondMouseAU/SwiftJWW/issues/28)).

**Changed**

- `DXFWriter.Report.appliedScales` is filled on every write, so a report no longer equals
  `DXFWriter.Report()` when `recoversDimensions` is off: it holds each group's factor, 1 without
  `fullSize` ([#22](https://github.com/SecondMouseAU/SwiftJWW/issues/22)).
- `Drawing.counts` still counts top-level objects only, and its documentation now says so
  ([#24](https://github.com/SecondMouseAU/SwiftJWW/issues/24)).

## 1.4.0 (2026-11-17)

**DXF dimensions and layer groups.** Additive API; the DXF text changes for every write.

**Added**

- A dimension record with its measured points is written as one rotated linear `DIMENSION`, with the
  dimension line, text, witness lines and arrow points in the anonymous `*D<n>` block it names
  ([#18](https://github.com/SecondMouseAU/SwiftJWW/issues/18)).
- `DXFWriter.Options(fullSize:)`: multiplies each element by the scale of its own layer group, so a
  drawing whose groups differ in scale is not averaged. A block insert scales its position and scale
  factors, and its members follow the insert ([#18](https://github.com/SecondMouseAU/SwiftJWW/issues/18)).
- `DXFWriter.Options(recoversDimensions:)`: writes the dimensions `Drawing.recoveringDimensions()`
  rebuilds as `DIMENSION`s, and keeps the loose pieces they were built from in the block instead of the
  entities ([#19](https://github.com/SecondMouseAU/SwiftJWW/issues/19)).
- `DXFWriter.output(_:options:)` returns the text with a `Report` of the handles of the recovered
  dimensions and the indices of the value texts no dimension explains. `DXFWriter.write(_:to:options:)`
  now returns that report, and ignoring it still compiles ([#19](https://github.com/SecondMouseAU/SwiftJWW/issues/19)).
- `jww2dxf --full-size` and `--recover-dimensions`. The summary line adds the number of dimensions
  recovered and values unexplained ([#19](https://github.com/SecondMouseAU/SwiftJWW/issues/19)).

**Changed**

- Every DXF now has layers named `<group>-<layer>` in hexadecimal, as Jw_cad names them in its own
  export: layer 14 of group 0 is `0-E`. Before, the layer was its bare number and the layer group was
  dropped. A consumer that matches on the old names needs to move ([#19](https://github.com/SecondMouseAU/SwiftJWW/issues/19)).
- Every entity has a handle (group 5), and the file has a `TABLES` section with the `LTYPE` and `LAYER`
  tables. A layer with a JWW name carries it as its description, in the extended data AutoCAD keeps
  layer descriptions in ([#19](https://github.com/SecondMouseAU/SwiftJWW/issues/19)).
- The writer now walks `Drawing.elements`, so each entity keeps its layer group ([#18](https://github.com/SecondMouseAU/SwiftJWW/issues/18)).

**Checked**

- The three drawings with a JWW file were written with both options and read back with SwiftDXF 0.4.0.
  `2120` gives 29 `DIMENSION`s on `0-E` with no value left unexplained and nothing loose on that layer.
  `eitakyouta_3` gives 13 with 1 unexplained, and `dd12` 14 with 2. Every measurement is within one unit
  of its label's last decimal place. That check is not part of the test suite, which has no SwiftDXF
  dependency.
- The layer descriptions are not checked in AutoCAD.
- No real file holds a dimension record or a block, so those paths are covered by synthetic tests. The
  new real-file tests run when `SWIFTJWW_FIXTURES` points at a folder with the `.jww` files and are
  skipped otherwise.

## 1.3.1 (2026-11-12)

**Fixes from the review of 1.3.0.** No API change ([#17](https://github.com/SecondMouseAU/SwiftJWW/pull/17)).

**Fixed**

- Text in a mirrored block was turned by half a turn when the block had a negative X scale. A mirror
  now never leaves text upside down: the turn it takes stays within a quarter turn of upright.

**Tests**

- The real-file comparison now checks dimensions inside blocks, since it recovers them from the
  block-expanded drawing.
- The DXF reader used by the comparison throws on a line that is not a group code, instead of skipping
  it and leaving the parsed drawing short.

## 1.3.0 (2026-11-12)

**Layer groups with scale, per-object attributes, dimensions, and block expansion.** Additive API, one
behavior fix.

**Added**

- `Drawing.layerGroups` and `Drawing.scale(ofLayerGroup:)`: the 16 layer groups with scale
  denominator, state, protection and CP932 names ([#13](https://github.com/SecondMouseAU/SwiftJWW/issues/13)).
- `Drawing.elements`: every object with its `Attributes` (layer group, layer, line type, colour, pen
  width, curve attribute, flags) ([#13](https://github.com/SecondMouseAU/SwiftJWW/issues/13)).
- `Dimension` for dimension records, and `Drawing.recoveringDimensions()` to rebuild dimensions from the
  loose text, arrow and line pieces that files without dimension records carry
  ([#13](https://github.com/SecondMouseAU/SwiftJWW/issues/13)).
- `Drawing.expandingBlocks()`: resolves block inserts to positioned elements with their reference
  chain, handles nesting, mirrors and non-uniform scale, and reports unresolved inserts and cycles
  ([#14](https://github.com/SecondMouseAU/SwiftJWW/issues/14)).
- A real-file comparison suite that checks the reader against 13 TECS JWW and DXF pairs (58,607
  entities). It runs when `SWIFTJWW_FIXTURES` points at a folder of pairs and is skipped otherwise
  ([#14](https://github.com/SecondMouseAU/SwiftJWW/issues/14)).

**Fixed**

- Text angle is stored in degrees in JWW files; it is now read as radians, so rotated text no longer
  comes out wrong in `Entity.text` and in the DXF output.

None of the 13 TECS drawings holds a dimension record or a block, so those two paths are covered by
synthetic tests. Existing `Drawing.entities` and `BlockDef.entities` are unchanged.

Also in this tag, with no effect on the library's API: CI builds and tests on pushes and pull
requests that touch sources, tests or the manifest ([#11](https://github.com/SecondMouseAU/SwiftJWW/pull/11)),
on `macos-latest` ([#12](https://github.com/SecondMouseAU/SwiftJWW/pull/12)); the ecosystem code-style rollout is
applied ([#9](https://github.com/SecondMouseAU/SwiftJWW/issues/9)); and further OKF policies (writing
style, search before building, code structure, issue tracking) and the pull request template are added.

## 1.2.2 (2026-07-20)

**Catch-up release for repository changes since 1.2.1.** SPI hygiene (`.spi.yml`,
[#4](https://github.com/SecondMouseAU/SwiftJWW/issues/4)) and OKF onboarding (policies and the
ecosystem catalog). No API change. Tagged 2026-07-20; its last commit is dated 2026-07-17.

## 1.2.1 (2026-06-22)

**Fixes circular-arc angles in the DXF.** The JWW tilt axis is now applied, and start and end are
normalized and ordered counter-clockwise, so tilted arcs are no longer rotated and negative-sweep arcs
are not truncated. Validated against a reference Jw_cad DXF export: 419 of 420 unique arcs match
exactly.

## 1.2.0 (2026-06-22)

**Text is decoded to Unicode at read time, and the DXF writer emits non-ASCII as `\U+XXXX` escapes**, so
Japanese text renders in AutoCAD and LibreCAD whatever the code page.

- `Entity.text` carries `string: String` where 1.1.0 carried `raw: [UInt8]` (the CP932 bytes). Code that
  matched or built the `raw:` payload does not compile against 1.2.0.
- New public `JWW.decodeCP932(_:)`, the decoder the reader uses for CP932 (Shift-JIS) bytes.

## 1.1.0 (2026-06-22)

**Adds block definitions and inserts, and dimensions.**

- Block definitions are exposed on `Drawing.blocks` and written as DXF `BLOCK`s, and inserts are written
  as `INSERT`s.
- A dimension is decomposed into its drawn parts.
- `Entity` gains the cases `.insert` and `.dimension`, so a `switch` over `Entity` with no `default`
  needs the two new cases.
- The reader parses the MFC block-definition list with the correct per-definition member counts.
- The core line, arc, point and text path is unchanged and still byte-exact against the reference
  reader on real drawings. Block and dimension support is validated on synthetic fixtures.

## 1.0.0 (2026-06-22)

**First release.** A native-Swift, dependency-free reader for the JWW (Jw_cad) binary format, and a
`jww2dxf` converter. Core entities: line, arc/circle/ellipse, point and text. A clean-room port of the
documented byte layout, validated byte-for-byte against the reference reader on real v7.00 drawings
(identical entity counts and bounding boxes).
