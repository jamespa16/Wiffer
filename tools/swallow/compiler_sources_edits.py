"""The edits of patch_compiler_sources.py. EDITS: file -> [(tag, old, new, count)].

The texts are those of upstream after the mechanical rewrites. A `Cut` as the old
text removes everything from its first string up to (not including) its second; the
new text takes the place.
"""


class Cut:
    def __init__(self, first, before):
        self.first, self.before = first, before


RENAMES = [
    ('AST/Type.swift', 'AST/ASTType.swift'),
    ('AST/Declarations.swift', 'AST/ASTDeclarations.swift'),
    ('Basic/Utils.swift', 'Basic/BasicUtils.swift'),
]

MIRROR = '''  public var customMirror: Mirror {
    let c: [Mirror.Child] = map { (label: nil, value: $0) }
    return Mirror(self, children: c)
  }
'''


def superclass(old, node, count=1):
    """The vendored classes get native storage by inheriting from it."""
    name = old.split('class ')[1].split(':')[0].strip()
    head = old.split('class ')[0]
    rest = old.split(':', 1)[1].strip()
    return ('storage', old, f'{head}class {name} : {node}, {rest}', count)


EDITS = {
    'Basic/BasicUtils.swift': [
        ('assert', Cut('/// The assert function to be used in the compiler.\n///\n/// This overrides the standard Swift assert',
                       '//===----------------------------------------------------------------------===//\n//                            Debugging Utilities'),
         '// The assert and precondition overloads are not vendored: Swift\'s own are used.\n\n', 1),
        ('reflection', 'public protocol NoReflectionChildren : CustomReflectable { }\n\npublic extension NoReflectionChildren {\n'
         '  var customMirror: Mirror { Mirror(self, children: []) }\n}\n', 'public protocol NoReflectionChildren { }\n', 1),
        ('reflection', 'public protocol BridgedRandomAccessCollection : RandomAccessCollection, CustomReflectable {\n}\n\n'
         'extension BridgedRandomAccessCollection {\n  public var customMirror: Mirror {\n'
         '    Mirror(self, children: self.map { (label: nil, value: $0 as Any) })\n  }\n}',
         'public protocol BridgedRandomAccessCollection : RandomAccessCollection {\n}', 1),
        ('owned-string', '''    let buffer = UnsafeBufferPointer<UInt8>(start: s.data, count: s.count)
    self.init(decoding: buffer, as: UTF8.self)
    s.destroy()
''', '''    self = s.string
''', 1),
        ('empty-array', 'BridgedArrayRef(data: buf.baseAddress!, count: count)', 'BridgedArrayRef(data: buf.baseAddress, count: count)', 1),
    ],
    'AST/ASTType.swift': [
        ('reflection', 'RandomAccessCollection, CustomReflectable', 'RandomAccessCollection', 1),
        ('reflection', '\n' + MIRROR, '', 1),
    ],
    'AST/Conformance.swift': [
        ('reflection', 'RandomAccessCollection, CustomReflectable', 'RandomAccessCollection', 1),
        ('reflection', '\n' + MIRROR, '', 1),
    ],
    'AST/ASTDeclarations.swift': [
        superclass('public class Decl: CustomStringConvertible, Hashable', 'NsilDeclNode'),
        ('decl-context', 'return (decl as! DeclContext)', 'return decl.nsilAsContext()', 1),
        ('decl-context', 'self.parentDeclContext as! EnumDecl', 'bridged.getParent().getAs(EnumDecl.self)!', 1),
        ('parsed-decls', '  final public var bridgedDecl: BridgedDecl { BridgedDecl(raw: bridged.obj) }\n\n', '', 1),
        ('parsed-decls', Cut('\n  public static func create(\n    declContext: DeclContext, enumKeywordLoc', '}\n\nfinal public class StructDecl'), '', 1),
        ('parsed-decls', Cut('final public class GenericTypeParamDecl: TypeDecl {\n', 'final public class AssociatedTypeDecl'),
         'final public class GenericTypeParamDecl: TypeDecl {}\n\n', 1),
        ('parsed-decls', Cut('\n  public func cloneWithoutType() -> ParamDecl', '}\n\nfinal public class SubscriptDecl'), '', 1),
        ('parsed-decls', Cut('\n  public static func create(\n    declContext: DeclContext,\n    name: ASTIdentifier, nameLoc', '}\n\nfinal public class ExtensionDecl'), '', 1),
        ('parsed-decls', Cut('public typealias Expr = BridgedExpr', 'public class ParameterList '), '', 1),
        ('parsed-decls', 'bridged.get(index).asDecl.declObj.getAs(ParamDecl.self)', 'bridged.getDecl(index)', 1),
        ('parsed-decls', Cut('\n  public static func create(\n    leftParenLoc', 'extension BridgedDeclContext {\n  public init?'), '}\n\n', 1),
        ('parsed-decls', Cut('\nextension SourceFile {\n  public init?', None), '', 1),
    ],
    'SIL/Operand.swift': [
        ('reflection', 'RandomAccessCollection, CustomReflectable', 'RandomAccessCollection', 1),
        ('reflection', MIRROR.replace('value: $0)', 'value: $0.value)') + '  \n', '', 1),
    ],
    'SIL/Type.swift': [
        ('reflection', 'RandomAccessCollection, CustomReflectable', 'RandomAccessCollection', 1),
        ('reflection', '\n' + MIRROR, '', 1),
    ],
    'SIL/Utilities/SequenceUtilities.swift': [
        ('reflection', Cut('private struct CustomMirrorChild', '/// Makes a Sequence'), '', 1),
        ('short-description', 'public protocol FormattedLikeArray : Sequence, CustomStringConvertible, CustomReflectable {\n',
         'public protocol FormattedLikeArray : Sequence, CustomStringConvertible {\n  static func nsilShortDescription(_ element: Element) -> String\n', 1),
        ('reflection', Cut('  \n  /// The mirror which adds the children', '}\n\n/// A Sequence which is not consuming'), '', 1),
        ('reflection', ',\n                         /*@retroactive*/ Swift.CustomReflectable', '', 1),
        ('reflection', ',\n                            /*@retroactive*/ Swift.CustomReflectable', '', 2),
        ('reflection', ',\n                               /*@retroactive*/ Swift.CustomReflectable', '', 1),
        ('short-description', '''      if let named = $0 as? HasShortDescription {
        return named.shortDescription
      }
      return String(describing: $0)
''', '''      Self.nsilShortDescription($0)
''', 1),
    ],
    'SIL/Argument.swift': [
        superclass('public class Argument : Value, Hashable', 'NsilOwnedValueNode'),
    ],
    'SIL/BasicBlock.swift': [
        superclass('final public class BasicBlock : CustomStringConvertible', 'NsilBlockNode'),
    ],
    'SIL/Function.swift': [
        superclass('final public class Function : CustomStringConvertible', 'NsilFunctionNode'),
        ('effect-callbacks', Cut('  static func register() {\n', '      // initFn\n'),
         '''  /// Upstream registers these with C++; see NsilEffectFunctions.
  static func nsilEffectFunctions() -> NsilEffectFunctions {
    func checkLayout(_ p: UnsafeMutablePointer<FunctionEffects>,
                     data: UnsafeMutableRawPointer, size: Int) {}

    return NsilEffectFunctions(
''', 1),
    ],
    'SIL/GlobalVariable.swift': [
        superclass('final public class GlobalVariable : CustomStringConvertible', 'NsilGlobalNode'),
    ],
    'SIL/Instruction.swift': [
        ('qualifiers', 'case isFullApplySite, is EndApplyInst', 'case IsFullApplySite(), is EndApplyInst', 1),
        superclass('public class Instruction : CustomStringConvertible, Hashable', 'NsilInstNode'),
        superclass('public final class MultipleValueInstructionResult : Value, Hashable', 'NsilOwnedValueNode'),
    ],
    'SIL/Value.swift': [
        superclass('public final class Undef : Value', 'NsilOwnedValueNode'),
        superclass('final class PlaceholderValue : Value', 'NsilOwnedValueNode'),
        ('value-casts', 'obj.getAs(AnyObject.self) as? Value', 'obj.map { BridgedValue(obj: $0).value }', 1),
    ],
    'SIL/Effects.swift': [
        ('key-paths', '\\.read, for', '{ $0.read = $1 }, for', 1),
        ('key-paths', '\\.write, for', '{ $0.write = $1 }, for', 1),
        ('key-paths', '\\.copy, for', '{ $0.copy = $1 }, for', 1),
        ('key-paths', '\\.destroy, for', '{ $0.destroy = $1 }, for', 1),
        ('key-paths', '_ e: WritableKeyPath<SideEffects.ArgumentEffects, SmallProjectionPath?>,',
         '_ set: (inout SideEffects.ArgumentEffects, SmallProjectionPath?) -> (),', 1),
        ('key-paths', 'arguments[argumentIndex][keyPath: e] = try parseProjectionPathFromSIL()',
         'set(&arguments[argumentIndex], try parseProjectionPathFromSIL())', 1),
    ],
    'SIL/Utilities/Test.swift': [
        ('test-registry', '@convention(thin) (Function, TestArguments, TestContext) -> ()', '(Function, TestArguments, TestContext) -> ()', 1),
        ('test-registry', Cut('/// Registration of each test in the SIL module.', '    parseTestSpecificationTest,\n'),
         '''/// All tests. Upstream registers them with C++.
public func nsilTests() -> [Test] {
  [
''', 1),
        ('test-registry', Cut('    addressableTest\n  )\n', '// Arguments:\n// - string:'),
         '''    addressableTest
  ]
}

/// Runs the test of this name, which is what `specify_test` does. False if there is none.
public func nsilRunTest(_ name: String, _ function: Function, _ arguments: NsilTestArguments,
                        _ context: NsilContext) -> Bool {
  guard let test = nsilTests().first(where: { $0.name == name }) else { return false }
  test.invocation(function, BridgedTestArguments(arguments).native, TestContext(bridged: context.bridged))
  return true
}

''', 1),
    ],
    'SIL/Context.swift': [
        ('context-requirements', 'public protocol Context {\n  var _bridged: BridgedContext { get }\n}\n',
         '''public protocol Context {
  var _bridged: BridgedContext { get }
  var stageFloor: SILStage { get }
  var currentModuleContext: ModuleDecl { get }
  var moduleIsSerialized: Bool { get }
  var usesOpaqueValues: Bool { get }
  func lookupDeinit(ofNominal: NominalTypeDecl) -> Function?
  func lookupSpecializedDeinit(ofType type: Type) -> Function?
  func addSpecializedDeinit(ofType type: Type, _ deinitFunc: Function)
  func getBuiltinIntegerType(bitWidth: Int) -> Type
  func getBuiltinWordType() -> Type
  func getTupleType(elements: [Type]) -> ASTType
  func getTupleType(elements: [ASTType]) -> ASTType
  func getTupleType(elements: [(label: ASTIdentifier, type: ASTType)]) -> ASTType
  var swiftArrayDecl: NominalTypeDecl { get }
  var swiftIntDecl: NominalTypeDecl { get }
  var swiftInt64Decl: NominalTypeDecl { get }
  var swiftInt32Decl: NominalTypeDecl { get }
  var swiftInt16Decl: NominalTypeDecl { get }
  var swiftInt8Decl: NominalTypeDecl { get }
  var swiftUIntDecl: NominalTypeDecl { get }
  var swiftUInt64Decl: NominalTypeDecl { get }
  var swiftUInt32Decl: NominalTypeDecl { get }
  var swiftUInt16Decl: NominalTypeDecl { get }
  var swiftUInt8Decl: NominalTypeDecl { get }
  var swiftStringDecl: NominalTypeDecl { get }
  var swiftMutableSpan: NominalTypeDecl { get }
  func lookupFunction(name: String) -> Function?
  func lookupWitnessTable(for conformance: Conformance) -> WitnessTable?
  func substituteOpaqueTypes(in conformance: Conformance) -> Conformance
  func lookupVTable(for classDecl: NominalTypeDecl) -> VTable?
  func lookupSpecializedVTable(for classType: Type) -> VTable?
  func lookupStdlibFunction(name: StaticString) -> Function?
}
''', 1),
        ('context-requirements', '  var notifyInstructionChanged: (Instruction) -> () { get }\n}\n',
         '''  var notifyInstructionChanged: (Instruction) -> () { get }
  func verifyIsTransforming(function: Function)
  func verifyModifying(instruction: Instruction)
  func notifyInstructionsChanged()
  func notifyCallsChanged()
  func notifyBranchesChanged()
  func notifyEffectsChanged()
  func hasChanged(_ kind: BridgedContext.NotificationKind) -> Bool
  func createGlobalVariable(name: String, type: Type, linkage: Linkage, isLet: Bool, markedAsUsed: Bool) -> GlobalVariable
  func splitBlock(before inst: Instruction) -> BasicBlock
  func splitBlock(after inst: Instruction) -> BasicBlock
  func createBlock(after block: BasicBlock) -> BasicBlock
  func erase(instruction: Instruction, salvageDebugInfo: Bool)
  func erase(instruction: Instruction)
  func erase(instructionIncludingAllUsers inst: Instruction)
  func erase(block: BasicBlock)
  func salvageDebugInfo(of instruction: Instruction)
}
''', 1),
    ],
    'SIL/Utilities/Verifier.swift': [
        ('registration', 'private protocol VerifiableInstruction', 'protocol VerifiableInstruction', 1),
        ('registration', Cut('func registerVerifier() {', None),
         '''/// Runs the verifier. The errors are in the module's `verifierErrors`.
public func nsilVerify(_ function: Function, _ context: NsilContext) {
  function.verify(VerifierContext(_bridged: context.bridged))
}
''', 1),
    ],
    'SIL/Utilities/BorrowUtils.swift': [
        ('print', '    print(bi)\n', '    print("\\(bi)")\n', 1),
        ('print', '    print(ev)\n', '    print("\\(ev)")\n', 1),
        ('any-context', 'public struct BorrowIntroducers<Ctxt: Context> :', 'public struct BorrowIntroducers :', 1),
        ('any-context', 'public struct EnclosingValues<Ctxt: Context> :', 'public struct EnclosingValues :', 1),
        ('any-context', '  let context: Ctxt\n', '  let context: any Context\n', 2),
        ('any-context', 'getBorrowIntroducers<Ctxt: Context>(\n    _ context: Ctxt\n  ) -> LazyMapSequence<BorrowIntroducers<Ctxt>,',
         'getBorrowIntroducers(\n    _ context: any Context\n  ) -> LazyMapSequence<BorrowIntroducers,', 1),
        ('any-context', 'getEnclosingValues<Ctxt: Context>(_ context: Ctxt) -> EnclosingValues<Ctxt> {',
         'getEnclosingValues(_ context: any Context) -> EnclosingValues {', 1),
    ],
    'SIL/Utilities/SSAUpdater.swift': [
        ('unreachable-cycle', '    return computedValuesAtBeginOfBlocks[block]!\n',
         '    return computedValuesAtBeginOfBlocks[block] ?? Undef.get(type: type, context)\n', 1),
        ('unreachable-cycle', '      let predVal = getComputedValue(atEndOf: pred)!\n',
         '      let predVal = getComputedValue(atEndOf: pred) ?? Undef.get(type: type, context)\n', 1),
    ],
    'SIL/Utilities/PhiUpdater.swift': [
        ('registration', Cut('func registerPhiUpdater() {', '  struct PhiUpdaterContext'), 'private enum NsilPhiUpdaterScope {\n', 1),
    ],
}
