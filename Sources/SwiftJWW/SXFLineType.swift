import Foundation

extension JWW {
    /// One of the SXF line types a file's header names (version 4.20 and later).
    public struct SXFLineType: Equatable, Sendable {
        /// The line type number, as ``Attributes/lineType`` holds it: 31 to 62.
        ///
        /// Numbers 31 to 46 are the predefined types and 47 to 62 the user's own.
        public var number: Int
        /// The name, decoded from CP932, empty when the header gives none.
        public var name: String
        /// The lengths of one repeat of the pattern in millimetres of paper, a dash first and then
        /// gaps and dashes by turns, empty for a solid line.
        public var segments: [Double]

        public init(number: Int, name: String, segments: [Double] = []) {
            self.number = number
            self.name = name
            self.segments = segments
        }
    }
}
