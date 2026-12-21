// What the vendored SwiftIfConfig needs from code Embedded Swift can't
// compile (vendor/swift-syntax/PATCHES.md): SwiftSyntaxBuilder's string
// literals, and `Error.asDiagnostics(at:)`.

/// `"os(Linux)" as ExprSyntax`: parses the literal, as SwiftSyntaxBuilder does.
/// For constants in our own source only: a literal that isn't one valid
/// expression traps. Parse input with `ExprSyntax.parse(from:)`.
extension ExprSyntax: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        var source = value
        self = source.withUTF8 { buffer in
            var parser = Parser(buffer)
            return ExprSyntax.parse(from: &parser)
        }
        precondition(!hasError, "string literal is not a valid expression")
    }
}

/// Upstream's `Error.asDiagnostics(at:)`. That one casts to `any
/// DiagnosticMessage` and prints the error with reflection; neither exists in
/// Embedded Swift, so this knows the error types by name. A build configuration
/// that wants its own message must throw a `DiagnosticsError`: any other type
/// gets a generic one.
func swlDiagnostics(for error: any Error, at node: some SyntaxProtocol) -> [Diagnostic] {
    if let error = error as? DiagnosticsError { return error.diagnostics }
    if let error = error as? IfConfigDiagnostic { return [Diagnostic(node: Syntax(node), message: error)] }
    if let error = error as? OperatorError { return [Diagnostic(node: Syntax(node), message: error)] }
    let message: SwlErrorMessage
    if let error = error as? BuildConfigurationError {
        message = SwlErrorMessage(message: error.description, typeName: "BuildConfigurationError")
    } else if let error = error as? StaticBuildConfiguration.Error {
        switch error {
        case .canImportUnavailable: message = SwlErrorMessage(message: "canImportUnavailable", typeName: "Error")
        }
    } else {
        message = SwlErrorMessage(message: "unknown error in build configuration", typeName: "Error")
    }
    return [Diagnostic(node: Syntax(node), message: message)]
}

private struct SwlErrorMessage: DiagnosticMessage {
    let message: String
    let typeName: String
    var severity: DiagnosticSeverity { .error }
    var diagnosticID: MessageID { MessageID(domain: "SwiftDiagnostics", id: typeName) }
}
