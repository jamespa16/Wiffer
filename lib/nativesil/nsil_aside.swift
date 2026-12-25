// Functions that a module has but doesn't list: a client that works on all functions only
// sees those that something needs. lib/silopt/sopt_ondemand.swift.

extension NsilModule {
  /// Takes functions out of `functions`. They keep their bodies and names, and what refers to
  /// them still does. Only once for a module, until `dropSetAside`.
  public func setAside(where isAside: (Function) -> Bool) {
    precondition(asideFunctions.isEmpty && placesInModule.isEmpty, "nativesil: functions are set aside already")
    placesInModule = functionList
    var kept: [SwiftObject] = []
    for (i, p) in functionList.enumerated() {
      let n = p.getAs(NsilFunctionNode.self)
      n.placeInModule = i
      if isAside(p.getAs(Function.self)) {
        n.isSetAside = true
        n.nextInModule = nil
        asideFunctions.append(p)
        continue
      }
      kept.last?.getAs(NsilFunctionNode.self).nextInModule = p
      kept.append(p)
    }
    kept.last?.getAs(NsilFunctionNode.self).nextInModule = nil
    functionList = kept
  }

  public var functionsSetAside: [Function] { asideFunctions.map { $0.getAs(Function.self) } }

  /// Lists the function again, behind the nearest one that was in front of it: whatever the
  /// order in which functions come back, they are listed as they were.
  public func putBack(_ f: Function) {
    let n = f as NsilFunctionNode, p = SwiftObject(f)
    precondition(n.isSetAside, "nativesil: the function isn't set aside")
    n.isSetAside = false
    asideFunctions.remove(at: asideFunctions.firstIndex(of: p)!)
    var k = n.placeInModule - 1, at = 0
    while k >= 0 {
      let q = placesInModule[k]
      if !q.getAs(NsilFunctionNode.self).isSetAside, let i = functionList.firstIndex(of: q) { at = i + 1; break }
      k -= 1
    }
    insertFunction(p, at: at)
  }

  /// Sets a function aside again that came back.
  public func setAsideAgain(_ f: Function) {
    let n = f as NsilFunctionNode, p = SwiftObject(f)
    precondition(!n.isSetAside, "nativesil: the function is set aside already")
    let i = functionList.firstIndex(of: p)!
    if i > 0 { functionList[i - 1].getAs(NsilFunctionNode.self).nextInModule = n.nextInModule }
    functionList.remove(at: i)
    n.nextInModule = nil
    n.isSetAside = true
    asideFunctions.append(p)
  }

  /// The same function again, which nobody finds by its name and which isn't listed.
  /// It goes with `dropSetAside`.
  public func makeCopy(of f: Function) -> Function {
    let n = f as NsilFunctionNode, c = Function()
    c.nsilModule = n.nsilModule
    c.nameIdentifier = n.nameIdentifier
    c.nsilType = n.nsilType
    c.signature = n.signature
    c.nsilLinkage = n.nsilLinkage
    c.flags = n.flags
    c.nsilDeclRef = n.nsilDeclRef
    c.nsilAccessorName = n.nsilAccessorName
    c.specialization = n.specialization
    c.isCopy = true
    copiedFunctions.append(SwiftObject(c))
    NsilInstCloner(self).cloneFunction(n, into: c, isCopy: true)
    return c
  }

  /// What is still set aside loses its body and is a declaration from now on, at the end of the
  /// list; the copies go.
  public func dropSetAside() {
    // Neither may be left with a reference to the other's functions.
    for p in asideFunctions + copiedFunctions { dropAll(p) }
    for p in asideFunctions {
      p.getAs(NsilFunctionNode.self).isSetAside = false
      insertFunction(p, at: functionList.count)
    }
    erasedFunctions += copiedFunctions
    asideFunctions = []
    copiedFunctions = []
    placesInModule = []
  }
}
