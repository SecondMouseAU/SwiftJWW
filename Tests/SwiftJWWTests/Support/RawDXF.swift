import Foundation

/// An ASCII DXF as its raw group codes: every record of every section, in file order, with its
/// groups in the order they were written.
///
/// `ReferenceDXF` keeps the groups of a record by code, which loses the order the subclass markers
/// are checked by. This keeps the order, and throws on anything that is not a group code, so a
/// malformed file is not read as a shorter one.
struct RawDXF {
    struct Group: Equatable {
        var code: Int
        var value: String
    }

    /// One record of a section after the `HEADER`: the group 0 type and the groups after it.
    struct Record {
        var section: String
        var type: String
        var groups: [Group]

        func values(_ code: Int) -> [String] { groups.filter { $0.code == code }.map(\.value) }
        func first(_ code: Int) -> String? { groups.first { $0.code == code }?.value }
        func number(_ code: Int) -> Double? { first(code).flatMap { Double($0) } }

        /// The name (group 2).
        var name: String? { first(2) }
        /// The handle: group 5, or group 105 for a dimension style.
        var handle: String? { type == "DIMSTYLE" ? first(105) : first(5) }
        /// The owner (group 330 before any subclass marker's own groups): the first 330.
        var owner: String? { first(330) }
        /// The values of the subclass markers (group 100), in order.
        var markers: [String] { values(100) }
    }

    /// The names of the sections, in file order.
    var sections: [String] = []
    /// The groups of each header variable, by name, in file order of the variables.
    var header: [(name: String, groups: [Group])] = []
    /// The comments (group 999) before the first section.
    var comments: [String] = []
    var records: [Record] = []

    /// A line that should hold a group code but does not, or a file that does not end as DXF does.
    struct MalformedError: Error, CustomStringConvertible {
        var description: String
    }

    func records(in section: String) -> [Record] { records.filter { $0.section == section } }

    /// The first value of group `code` of the header variable `name`.
    func variable(_ name: String, _ code: Int) -> String? {
        header.first { $0.name == name }?.groups.first { $0.code == code }?.value
    }

    init(text: String) throws {
        var lines = text.components(separatedBy: "\n")
        guard lines.last == "" else { throw MalformedError(description: "no final newline") }
        lines.removeLast()
        guard lines.count.isMultiple(of: 2) else {
            throw MalformedError(description: "an odd number of lines")
        }
        var pairs: [Group] = []
        for index in stride(from: 0, to: lines.count, by: 2) {
            let code = lines[index].trimmingCharacters(in: .whitespaces)
            guard let number = Int(code) else {
                throw MalformedError(description: "line \(index + 1) is not a group code: \(code)")
            }
            pairs.append(Group(code: number, value: lines[index + 1]))
        }

        var section: String?
        var variable: (name: String, groups: [Group])?
        var current: Record?
        var sawEnd = false
        var position = 0
        func close() {
            if let finished = current { records.append(finished) }
            current = nil
            if let finished = variable { header.append(finished) }
            variable = nil
        }
        while position < pairs.count {
            let group = pairs[position]
            position += 1
            if sawEnd { throw MalformedError(description: "groups after EOF") }
            if group.code == 999 {
                if section == nil { comments.append(group.value) }
                continue
            }
            if group.code == 0 && group.value == "SECTION" {
                guard section == nil, position < pairs.count, pairs[position].code == 2 else {
                    throw MalformedError(description: "a SECTION with no name, or inside one")
                }
                section = pairs[position].value
                sections.append(pairs[position].value)
                position += 1
            } else if group.code == 0 && group.value == "ENDSEC" {
                guard section != nil else { throw MalformedError(description: "ENDSEC outside") }
                close()
                section = nil
            } else if group.code == 0 && group.value == "EOF" {
                guard section == nil else { throw MalformedError(description: "EOF in a section") }
                sawEnd = true
            } else if let name = section {
                if name == "HEADER" {
                    if group.code == 9 {
                        close()
                        variable = (name: group.value, groups: [])
                    } else {
                        variable?.groups.append(group)
                    }
                } else if group.code == 0 {
                    close()
                    current = Record(section: name, type: group.value, groups: [])
                } else {
                    current?.groups.append(group)
                }
            } else {
                throw MalformedError(description: "group \(group.code) outside a section")
            }
        }
        guard sawEnd else { throw MalformedError(description: "no EOF") }
    }
}
