import Foundation

/// Placeholder used wherever a secret would otherwise be printed.
enum Redaction {
    static let marker = "<redacted>"
}

/// The API key. Its value never appears in `print`, `dump`, string
/// interpolation or debugger descriptions.
struct APIKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    init(_ value: String) { self.value = value }

    var description: String { Redaction.marker }
    var debugDescription: String { Redaction.marker }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

extension KeyedDecodingContainer {
    /// Decodes an optional value, returning `nil` when the key is missing,
    /// `null`, or holds a value of an unexpected type. Used for informational
    /// fields so that one unexpected value does not make a whole response unreadable.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        guard let value = try? decodeIfPresent(type, forKey: key) else { return nil }
        return value
    }
}

/// Builds a `Mirror` whose secret children are replaced by a placeholder.
func redactedMirror<Subject>(_ subject: Subject, _ children: [(String, Any?)], secrets: Set<String>) -> Mirror {
    let pairs: [Mirror.Child] = children.compactMap { label, value in
        guard let value else { return nil }
        return (label: label, value: secrets.contains(label) ? Redaction.marker : value)
    }
    return Mirror(subject, children: pairs, displayStyle: .struct)
}
