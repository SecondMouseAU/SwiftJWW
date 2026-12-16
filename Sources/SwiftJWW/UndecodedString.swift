extension JWW {
    /// A string of a file that holds bytes CP932 does not decode.
    public struct UndecodedString: Equatable, Sendable {
        /// The string's bytes, as the file holds them.
        public var bytes: [UInt8]
        /// What the drawing holds for them: every character that decodes, and `U+FFFD` for each
        /// byte that does not.
        public var text: String

        public init(bytes: [UInt8], text: String) {
            self.bytes = bytes
            self.text = text
        }
    }
}
