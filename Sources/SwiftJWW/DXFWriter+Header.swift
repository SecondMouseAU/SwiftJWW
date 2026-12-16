import Foundation

extension DXFWriter {
    /// The `$ACADVER` the `HEADER` declares: R2007, the first version whose file is UTF-8, so a
    /// Japanese name or text is written as it is.
    static let versionName = "AC1021"

    /// The `$INSUNITS` code the `HEADER` declares: 4, millimetres.
    static let insertionUnits = 4

    /// The `$MEASUREMENT` value the `HEADER` declares: 1, metric, as millimetres are.
    static let measurement = 1

    /// The `HEADER` section: the version, the length unit of the coordinates and that it is metric,
    /// the scale of the line type patterns when there is one, and `handseed` (hexadecimal) as the
    /// next handle free.
    static func header(handseed: String, lineTypeScale: Double?) -> String {
        var s =
            "0\nSECTION\n2\nHEADER\n9\n$ACADVER\n1\n\(versionName)\n"
            + "9\n$INSUNITS\n70\n\(insertionUnits)\n9\n$MEASUREMENT\n70\n\(measurement)\n"
        if let lineTypeScale { s += "9\n$LTSCALE\n40\n\(number(lineTypeScale))\n" }
        return s + "9\n$HANDSEED\n5\n\(handseed)\n0\nENDSEC\n"
    }
}
