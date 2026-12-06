import Foundation

/// A command's arguments, read by hand so the tool needs nothing but OBDCore.
///
/// Each command says which options it knows; anything else starting with `--` is a
/// mistake, reported as one rather than taken for a file name.
struct Arguments {
    /// The arguments that are not options, in order.
    private(set) var positional: [String] = []
    private var flags: Set<String> = []
    private var values: [String: [String]] = [:]

    /// `flags` take no value. `single` take one. `multiple` take every argument that
    /// follows up to the next option, and may also be given more than once.
    init(_ arguments: [String], flags known: Set<String> = [], single: Set<String> = [], multiple: Set<String> = []) throws {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if argument == "--" {
                positional.append(contentsOf: arguments[index...])
                break
            }
            guard argument.hasPrefix("--") else {
                positional.append(argument)
                continue
            }
            // "--name=value" is taken the same as "--name value".
            var name = argument
            var inline: String?
            if let equals = argument.firstIndex(of: "=") {
                name = String(argument[..<equals])
                inline = String(argument[argument.index(after: equals)...])
            }
            if known.contains(name) {
                guard inline == nil else { throw ToolError.usage("\(name) takes no value") }
                flags.insert(name)
            } else if single.contains(name) {
                if let inline = inline {
                    values[name, default: []].append(inline)
                } else {
                    guard index < arguments.count else { throw ToolError.usage("\(name) needs a value") }
                    values[name, default: []].append(arguments[index])
                    index += 1
                }
                if values[name, default: []].count > 1 {
                    throw ToolError.usage("\(name) is given more than once")
                }
            } else if multiple.contains(name) {
                var taken = 0
                if let inline = inline {
                    values[name, default: []].append(inline)
                    taken += 1
                }
                while index < arguments.count, !arguments[index].hasPrefix("--") {
                    values[name, default: []].append(arguments[index])
                    index += 1
                    taken += 1
                }
                if taken == 0 { throw ToolError.usage("\(name) needs at least one value") }
            } else {
                throw ToolError.usage("unknown option: \(name)")
            }
        }
    }

    func has(_ flag: String) -> Bool {
        flags.contains(flag)
    }

    func value(_ name: String) -> String? {
        values[name]?.first
    }

    func all(_ name: String) -> [String] {
        values[name] ?? []
    }

    /// The option's value as a finite number, nil if it was not given.
    func number(_ name: String) throws -> Double? {
        guard let text = value(name) else { return nil }
        guard let number = Double(text), number.isFinite else {
            throw ToolError.usage("\(name) needs a number, not \(text)")
        }
        return number
    }

    /// The one positional argument the command needs.
    func single(_ what: String) throws -> String {
        guard positional.count == 1 else {
            throw ToolError.usage(positional.isEmpty ? "give the \(what)" : "give one \(what), not \(positional.count) arguments")
        }
        return positional[0]
    }
}
