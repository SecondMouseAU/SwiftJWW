---
type: component
title: Components index
resource: https://github.com/SecondMouseAU/SwiftJWW
tags: [index]
description: Public modules / API surfaces exposed by SwiftJWW.
timestamp: 2026-12-16
---

# Components

- **`SwiftJWW`** (library): parses a `.jww` file into typed 2D entities (lines, arcs, circles,
  ellipses, points, text, block inserts, dimensions) with their layer group, line type and colour,
  reads the layer groups with their scales and the SXF line types the header names
  (`Drawing.sxfLineTypes`), expands blocks, counts the solid fills it skips (at the top level and in
  each block definition), reads or recovers dimensions as one object, and converts the drawing to
  DXF, where every entity names its line type with the names of Jw_cad's own export (`docs/index.md`,
  "Line types", says which numbers are not checked against it). The DXF is R2007 (`$ACADVER`
  `AC1021`) and UTF-8, with Japanese names and text as decoded (2.1.0 and 2.2.0 declared R2000 and
  escaped them; 2.0.0 and earlier declared R12). It has
  the least structure `ezdxf`'s notes list for one: a `HEADER` with `$INSUNITS` 4 (millimetres: real
  ones with full-size coordinates, paper ones at the drawn scale without), `$MEASUREMENT` 1 and a
  `$HANDSEED`; a `CLASSES` section; the nine tables with their `BLOCK_RECORD`s; handles, owners and
  subclass markers on every record; layers named `<group>-<layer>` in hexadecimal with a `LAYER`
  table; dimension records as `DIMENSION` entities; an `OBJECTS` section with two layouts; and
  options to write full-size coordinates and to write recovered dimensions as `DIMENSION`s, with a
  report of them. Tests check the structure on the raw group codes. GDAL needs
  `DXF_ENCODING=UTF-8` for the Japanese, LibreOffice Draw does not draw `ELLIPSE` under any version,
  and AutoCAD, ODA, BricsCAD and eDrawings were not run (`docs/index.md`, "Text encoding", "Header
  and unit" and "Readers run on the DXF").
- **`JWW.Point`, `JWW.Drawing.Counts`, `JWW.BlockDef` and `JWW.Drawing`** (in `SwiftJWW`): the model
  values, with public initializers, so code outside the module can build a drawing in memory with a
  plain `import SwiftJWW`. A `Drawing` or `BlockDef` is built from its `entities` or from its
  `elements` and derives the other; `counts` has no default (`docs/index.md`, "Building a drawing").
- **`JWW.RecoveredDimension`** (in `SwiftJWW`): a dimension rebuilt from loose pieces, with its
  `pieces` (each element it was built from and its role) as the stored source of truth.
  `elementIndices` is computed from `pieces`; it was a settable stored `var` in 1.5.0, so assigning
  it, or constructing a `RecoveredDimension` with it, is a source-breaking change.
- **`jww2dxf`** (executable): CLI wrapper that reads a JWW drawing and writes the DXF equivalent.
- **`DXFWriter.Report`** (in `SwiftJWW`): what the DXF text alone does not say: the handles of the
  recovered `DIMENSION`s with the indices of the elements each was built from and the role of each
  (value text, copy of it, arrow point, dimension line, extension line), the value texts
  nothing explained, and the factor applied to each layer group. `recoveredDimensionPieces` is the
  stored value and `recoveredDimensionElements` is computed from it; it was a settable stored `var`
  and an `init` parameter in 1.5.0, so assigning it, or passing it to `Report.init`, is a
  source-breaking change.
  `DXFWriter.layerName(group:layer:)` gives the layer name the writer uses.
