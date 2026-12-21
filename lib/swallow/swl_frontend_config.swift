// What `#if` answers (SELF_HOST_ROADMAP.md SH4). The configuration is fixed: what
// build.sh's swiftc decides for x86_64-unknown-none-elf with Embedded and Extern
// on, in its default language mode. lib/swallow/fixtures/conditions.txt holds
// swiftc's answer for every condition in the tree, the stdlib and swift-syntax
// (tools/swallow/conditions.py), and the host tests compare.

/// What Swallow compiles for.
public enum SwlTarget {
    /// The kernel and /bin.
    case wiffer
    /// Static Linux executables over raw system calls: the host `swallow` and tests.
    case linuxRaw

    public var triple: String {
        switch self {
        case .wiffer: return "x86_64-wiffer"
        case .linuxRaw: return "x86_64-linux-raw"
        }
    }

    /// Both targets answer `os(none)`, as swiftc does for x86_64-unknown-none-elf,
    /// and each also answers to its own name. `os(Linux)` is false on linux-raw on
    /// purpose: in the stdlib it means glibc's headers and types and turns on
    /// Float80, and the host tests should run the stdlib that Wiffer runs.
    var osNames: [String] {
        switch self {
        case .wiffer: return ["none", "Wiffer"]
        case .linuxRaw: return ["none", "LinuxRaw"]
        }
    }
}

/// The `#if` configuration, for the vendored SwiftIfConfig.
public struct SwlBuildConfiguration: BuildConfiguration {
    public let target: SwlTarget
    /// `-D` conditions. build.sh passes none.
    public var conditions: Set<String>
    private let features: Set<String>
    private let attributes: Set<String>

    public init(target: SwlTarget = .wiffer, conditions: Set<String> = []) {
        self.target = target
        self.conditions = conditions
        features = Set(swlFeatures.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { String($0) })
        attributes = Set(swlAttributes.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { String($0) })
    }

    public func isCustomConditionSet(name: String) -> Bool {
        if name.utf8.first == UInt8(ascii: "$") { return features.contains(String(name.dropFirst())) }
        return conditions.contains(name)
    }
    public func hasFeature(name: String) -> Bool { features.contains(name) }
    public func hasAttribute(name: String) -> Bool { attributes.contains(name) }

    /// Swallow compiles whole programs from source: the stdlib is the only module
    /// there is to import, apart from the compiler's own `Builtin`, which swiftc
    /// says no to unless it is building the stdlib.
    public func canImport(importPath: [(TokenSyntax, String)], version: CanImportVersion) -> Bool {
        importPath.count == 1 && importPath[0].1 == "Swift"
    }

    public func isActiveTargetOS(name: String) -> Bool { target.osNames.contains(name) }
    public func isActiveTargetArchitecture(name: String) -> Bool { name == "x86_64" }
    public func isActiveTargetEnvironment(name: String) -> Bool { false }
    public func isActiveTargetRuntime(name: String) -> Bool { name == "_Native" }
    public func isActiveTargetPointerAuthentication(name: String) -> Bool { name == "_none" }
    public func isActiveTargetObjectFormat(name: String) -> Bool { name == "ELF" }
    public var targetPointerBitWidth: Int { 64 }
    public var targetAtomicBitWidths: [Int] { [8, 16, 32, 64, 128] }
    public var endianness: Endianness { .little }
    /// Swift 5 mode, which `#if swift(...)` sees as 5.10.
    public var languageVersion: VersionTuple { VersionTuple(5, 10) }
    public var compilerVersion: VersionTuple { VersionTuple(6, 5) }

    /// The features that change what parses.
    var parserFeatures: Parser.LanguageFeatures {
        var result: Parser.LanguageFeatures = []
        for name in features {
            if let feature = Parser.LanguageFeatures(name: name) { result.insert(feature) }
        }
        return result
    }
}

/// Every feature the pinned swiftc has on with build.sh's flags for programs
/// (`tools/swallow/conditions.py --names`). SymbolLinkageMarkers, which build.sh
/// also passes for the kernel, is always on.
private let swlFeatures = """
    ABIAttributeSE0479 Actors AddressOfProperty2 AlwaysInheritActorContext AlwaysUnsafeAttribute
    AnyAppleOSAvailability AssociatedTypeAvailability AssociatedTypeImplements AsyncAwait
    AsyncExecutionBehaviorAttributes AsyncSequenceFailure AttachedMacros BitwiseCopyable BitwiseCopyable2
    BodyMacros BorrowAndMutateAccessors BorrowInout BorrowingForLoop BorrowingSequence BorrowingSwitch
    BuiltinAddTaskLocalValue BuiltinAddressOfRawLayout BuiltinAllocRawTyped BuiltinApplyIsolatedUnchecked
    BuiltinAssumeAlignment BuiltinBuildComplexEqualityExecutor BuiltinBuildExecutor
    BuiltinBuildMainExecutor BuiltinBuildTaskExecutorRef BuiltinCancellationHandlerWithReason
    BuiltinConcurrencyStackNesting BuiltinContinuation BuiltinContinuationNonCopyableSuccess
    BuiltinCreateAsyncDiscardingTaskInGroup BuiltinCreateAsyncTaskInGroup
    BuiltinCreateAsyncTaskInGroupWithExecutor BuiltinCreateAsyncTaskName
    BuiltinCreateAsyncTaskOwnedTaskExecutor BuiltinCreateAsyncTaskWithExecutor
    BuiltinCreateSynchronousDiscardingTask BuiltinCreateTask BuiltinCreateTaskGroupWithFlags
    BuiltinDereferenceable BuiltinEmplaceTypedThrows BuiltinExecutor BuiltinExtendVectorLanes
    BuiltinGepProjection BuiltinHopToActor BuiltinIntLiteralAccessors BuiltinInterleave BuiltinJob
    BuiltinMarkDependence BuiltinRelaxedFP BuiltinSelect BuiltinStackAlloc BuiltinStoreRaw
    BuiltinTaskCancellationScope BuiltinTaskCancellationShield BuiltinTaskDeadline
    BuiltinTaskGroupWithArgument BuiltinTaskRunInline BuiltinTypedAllocationID BuiltinUnprotectedAddressOf
    BuiltinUnprotectedGepProjection BuiltinUnprotectedStackAlloc BuiltinVectorsExternC CAttribute
    ClosureLifetimes ConcurrentFunctions ConformanceSuppression DeinitableProtocol
    DistributedActorResignRemoteID EffectfulProp Embedded ExcludePrivateFromMemberwiseInit
    ExpressionMacroDefaultArguments ExtensionMacroAttr ExtensionMacros Extern
    ForeignReferenceTypeInheritance FreestandingExpressionMacros FreestandingMacros
    GeneralizedIsSameMetaTypeBuiltin GlobalActors ImplicitSelfCapture ImportCxxMembersLazily
    ImportUnsafeCxxMethodsAsAlwaysUnsafe InheritActorContext InlineAlways InlineArrayTypeSugar
    InoutLifetimeDependence IsolatedAny IsolatedAny2 IsolatedConformances IsolatedDeinit
    LayoutPrespecialization LexicalLifetimes LifetimeDependenceMutableAccessors Macros MarkerProtocol
    MemorySafetyAttributes ModuleSelector MoveOnly MoveOnlyPartialConsumption MoveOnlyResilientTypes
    NewCxxMethodSafetyHeuristics NoAsyncAvailability NoncopyableGenerics NoncopyableGenerics2
    NonescapableAccessorOnTrivial NonescapableTypes NonexhaustiveAttribute NonfrozenEnumExhaustivity
    ObjCImplementation OptionalIsolatedParameters ParameterPacks ParserRoundTrip ParserValidation
    PrimaryAssociatedTypes2 RawIdentifiers RethrowsProtocol RetroactiveAttribute Sendable
    SendableCompletionHandlers SendingArgsAndResults SourceWarningControl
    SpecializeAttributeWithAvailability SuppressedAssociatedTypesWithDefaults SymbolLinkageMarkers
    TildeSendable TypedThrows UnavailableFromAsync UnsafeInheritExecutor ValueGenerics
    ValueGenericsNameLookup
    """

/// Every attribute name `hasAttribute` knows there.
private let swlAttributes = """
    GKInspectable IBAction IBDesignable IBInspectable IBOutlet IBSegueAction NSApplicationMain NSCopying
    NSManaged Sendable UIApplicationMain _accessScope _addressable _extern _lifetime _local _noMetadata
    _opaqueReturnTypeOf _owned _scopeParams _scoped abi attached autoclosure available backDeployed
    callable com concurrent const constInitialized convention cxx derivative diagnose differentiable
    discardableResult dynamicCallable dynamicMemberLookup escaping exclusivity export frozen globalActor
    implementation inlinable inline isolated lifetime main noDerivative nonexhaustive nonisolated nonobjc
    objc objcMembers once preconcurrency propertyWrapper reasync reparented requires_stored_property_inits
    resultBuilder retroactive safe section specialized storageRestrictions testable transpose unchecked
    unsafe usableFromInline used warn_unqualified_access yield_once yield_once_2
    """
