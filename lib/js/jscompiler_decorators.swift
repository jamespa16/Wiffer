// T12: compiling decorated classes and auto-accessors (the decorators
// proposal). A class takes this path when it has a class decorator, a
// decorated member or an `accessor` member; any other class compiles
// exactly as before (jscompiler_expr.swift emitClass).
//
// Every step that needs more than bytecode is one `decorate aux, sub`
// instruction (JSDecorateOp, run by jsdecorators.swift). The class's
// decoration record D lives in a hidden class-scope binding
// (JSPseudoName.decorations) so both field initializers can reach it. A
// decorated member or accessor is an "element": the i-th one in member
// order is entry i of D (the aux operand of fieldInit / fieldExtra /
// storage).
//
//   [classDecs]  enter class scope, private names
//   begin            [arr] -> [D]                (stored in the binding)
//   heritage, newClass                          [ctor proto]
//   classCreated     [ctor D] -> []             (metadata object)
//   each element:    [home D home decs key] -element-> [home key], then
//                    the method is defined as usual (auto-accessors are
//                    defined by the element step itself)
//   apply            [D] -> []                  (member decorators)
//   static private brands
//   applyClass       [F D name] -> [C]          (class decorators)
//   inner binding = C; static initializer runs with this = F (getClass)
//   runExtra 2       [C D] -> []                (class addInitializer)
//
// The instance initializer starts with runExtra 1 (method
// addInitializer callbacks), the static one with runExtra 0; a decorated
// field's value goes through fieldInit before it is defined and its
// addInitializer callbacks (fieldExtra) run right after.

enum JSDecorateOp {
    static let begin: UInt8 = 0          // [arr|undefined] -> [D]
    static let classCreated: UInt8 = 1   // [ctor D] -> []; aux 1 = derived
    static let element: UInt8 = 2        // [D home decs key] -> [key]; aux = kind | 8 static | 16 private
    static let apply: UInt8 = 3          // [D] -> []
    static let applyClass: UInt8 = 4     // [F D name] -> [C]; aux 1 = define Symbol.metadata
    static let getClass: UInt8 = 5       // [D] -> [F]
    static let runExtra: UInt8 = 6       // [receiver D] -> []; aux 0 static, 1 instance, 2 class
    static let fieldInit: UInt8 = 7      // [value receiver D] -> [value]; aux = entry
    static let fieldExtra: UInt8 = 8     // [receiver D] -> []; aux = entry
    static let storage: UInt8 = 9        // [D] -> [storage record]; aux = entry

    static func effect(_ sub: UInt8) -> Int {
        switch sub {
        case begin, getClass, storage: return 0
        case apply: return -1
        case classCreated, applyClass, runExtra, fieldInit, fieldExtra: return -2
        case element: return -3
        default: return 0
        }
    }
}

/// Element kinds (the low bits of the element step's aux).
enum JSDecoratedKind {
    static let method: Int = 1, getter: Int = 2, setter: Int = 3, field: Int = 4, accessor: Int = 5
}

extension JSAST {
    /// Whether a class node compiles through the decorators path.
    func classNeedsDecoration(_ n: Int32) -> Bool {
        let node = self[n]
        for m in list(node.c, node.d) {
            let mn = self[m]
            if mn.kind == .decorator { return true }
            if mn.kind == .property && (mn.d > 0 || mn.op == JSPropertyKind.accessor.rawValue) { return true }
        }
        return false
    }

    /// Whether a class has any decorator at all (it then gets Symbol.metadata).
    func classHasDecorators(_ n: Int32) -> Bool {
        let node = self[n]
        for m in list(node.c, node.d) {
            let mn = self[m]
            if mn.kind == .decorator || (mn.kind == .property && mn.d > 0) { return true }
        }
        return false
    }

    /// Whether member m is an element of a decorated class (an entry of D).
    func isDecorationElement(_ m: Int32) -> Bool {
        let mn = self[m]
        return mn.kind == .property && (mn.d > 0 || mn.op == JSPropertyKind.accessor.rawValue)
    }

    /// Member node -> entry index, in member order.
    func decorationEntries(_ n: Int32) -> [Int32: Int] {
        let node = self[n]
        var out: [Int32: Int] = [:]
        for m in list(node.c, node.d) where isDecorationElement(m) { out[m] = out.count }
        return out
    }
}

extension JSCompiler {
    func emitDecorate(_ sub: UInt8, aux: Int = 0) throws(JSCompileError) {
        try emit(.decorate, JSDecorateOp.effect(sub))
        put32(aux)
        fs.code.bytes.append(sub)
    }

    /// The decoration record binding (from the class scope or an initializer).
    func emitGetDecorations() throws(JSCompileError) {
        let b = pseudoBinding(JSPseudoName.decorations)
        if b < 0 { throw internalError("decoration record") }
        try emitGetBinding(b, checked: false)
    }

    /// The decorators' values as an array (undefined for none), in order.
    func emitDecoratorArray(_ decs: [Int32]) throws(JSCompileError) {
        if decs.isEmpty { try emit(.pushUndefined, 1); return }
        try emitU32(.newArray, decs.count, 1)
        for d in decs {
            setPos(d)
            try emitExpr(d)
            try emit(.appendElem, -1)
        }
    }

    /// The class's own decorators (the .decorator members).
    func classDecoratorExprs(_ n: Int32) -> [Int32] {
        let node = ast[n]
        var out: [Int32] = []
        for m in ast.list(node.c, node.d) where ast.kind(m) == .decorator { out.append(ast[m].a) }
        return out
    }

    /// One element of a decorated class, in the class body: stack
    /// [ctor proto] before and after.
    func emitDecoratedMember(_ m: Int32, classScope cs: Int32, staticPrivate: inout [Int32]) throws(JSCompileError) {
        let mn = ast[m]
        let isStatic = mn.flags & JSNodeFlags.isStatic != 0
        let isPrivate = ast.kind(mn.a) == .privateName
        let computed = mn.flags & JSNodeFlags.computed != 0 && !isPrivate
        let pk = JSPropertyKind(rawValue: mn.op) ?? .method
        let kind: Int
        switch pk {
        case .getter: kind = JSDecoratedKind.getter
        case .setter: kind = JSDecoratedKind.setter
        case .field: kind = JSDecoratedKind.field
        case .accessor: kind = JSDecoratedKind.accessor
        default: kind = JSDecoratedKind.method
        }
        setPos(m)
        if isStatic { try emit(.swap, 0) }
        // [.. home]
        try emitGetDecorations()
        try emit(.over, 1)
        try emitDecoratorArray(mn.d > 0 ? Array(ast.list(mn.c, mn.d)) : [])
        setPos(m)
        var privBinding: Int32 = -1
        if isPrivate {
            let id = ast[mn.a].a
            guard let b = sa.scopes[Int(cs)].names[JSPseudoName.privateName(id)] else { throw internalError("private name binding") }
            privBinding = b
            try emitGetBinding(b, checked: false)
        } else if computed {
            try emitExpr(mn.a)
            try emit(.toPropertyKey, 0)
        } else {
            try emitU32(.pushConst, addConst(keyName(mn.a)), 1)
        }
        // [home D home decs key] -> [home key]
        try emitDecorate(JSDecorateOp.element, aux: kind | (isStatic ? 8 : 0) | (isPrivate ? 16 : 0))
        switch kind {
        case JSDecoratedKind.method, JSDecoratedKind.getter, JSDecoratedKind.setter:
            if isPrivate {
                try emit(.pop, -1)
                let id = ast[mn.a].a
                let prefix = kind == JSDecoratedKind.getter ? "get " : kind == JSDecoratedKind.setter ? "set " : ""
                guard mn.b >= 0 else { throw internalError("private method") }
                let code = try compileFunction(mn.b, name: atomValue(prefix + "#" + ast.text(id)))
                try emitU32(.closure, addConst(code.codeObject), 1)
                try emit(.over, 1)
                try emit(.setHomeObject, -1)
                try emitGetBinding(privBinding, checked: false)
                try emit(.swap, 0)
                try emitU8(.setPrivateMethod, kind == JSDecoratedKind.getter ? 1 : kind == JSDecoratedKind.setter ? 2 : 0, -2)
                if isStatic && !staticPrivate.contains(id) { staticPrivate.append(id) }
            } else {
                guard mn.b >= 0 else { throw internalError("method without function") }
                var flags: UInt8 = JSMethodFlags.home
                if kind == JSDecoratedKind.getter { flags |= JSMethodFlags.getter }
                if kind == JSDecoratedKind.setter { flags |= JSMethodFlags.setter }
                let code = try compileFunction(mn.b, name: .string(0))
                try emitU32(.closure, addConst(code.codeObject), 1)
                try emitU8(.defineMethodElem, flags, -2)
            }
        case JSDecoratedKind.field:
            if computed {
                guard let b = sa.scopes[Int(cs)].names[JSPseudoName.computedField(m)] else { throw internalError("field key binding") }
                try emitPutBinding(b, initialize: true)
            } else {
                try emit(.pop, -1)
            }
        default:
            // An auto-accessor: the element step defined its getter/setter.
            try emit(.pop, -1)
            if isPrivate && isStatic {
                let id = ast[mn.a].a
                if !staticPrivate.contains(id) { staticPrivate.append(id) }
            }
        }
        if isStatic { try emit(.swap, 0) }
    }

    /// In a field initializer: an auto-accessor's storage, [] -> [].
    func emitAccessorInit(_ m: Int32, entry: Int) throws(JSCompileError) {
        let mn = ast[m]
        try emitThis()
        try emitGetDecorations()
        try emitDecorate(JSDecorateOp.storage, aux: entry)
        // [this storage]
        if mn.b >= 0 {
            let hint: JSValue = ast.kind(mn.a) == .privateName ? atomValue("#" + ast.text(ast[mn.a].a))
                : mn.flags & JSNodeFlags.computed != 0 ? .string(0) : keyName(mn.a)
            try emitExpr(mn.b, nameHint: hint)
        } else {
            try emit(.pushUndefined, 1)
        }
        try emitFieldInitializers(entry)
        try emit(.definePrivate, -3)
        try emitFieldExtra(entry)
    }

    /// [value] -> [value after the decorators' initializers].
    func emitFieldInitializers(_ entry: Int) throws(JSCompileError) {
        try emitThis()
        try emitGetDecorations()
        try emitDecorate(JSDecorateOp.fieldInit, aux: entry)
    }

    /// A decorated field's addInitializer callbacks, [] -> [].
    func emitFieldExtra(_ entry: Int) throws(JSCompileError) {
        try emitThis()
        try emitGetDecorations()
        try emitDecorate(JSDecorateOp.fieldExtra, aux: entry)
    }
}
