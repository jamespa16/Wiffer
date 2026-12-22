//===----------- Test.swift -----------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//
//
// Optimizer test infrastructure.
//
// For general documentation on how to write tests see `Test.swift` in the
// SIL module.
// To add an optimizer test, use `FunctionTest` or `ModuleTest` instead of `Test`
// and register it in `registerOptimizerTests`.
//
//===----------------------------------------------------------------------===//

// import SIL
// import OptimizerBridging

/// Like `SIL.Test`,  but provides a `FunctionPassContext` to the invocation closure.
struct FunctionTest {
  let name: String
  let invocation: FunctionTestInvocation

  public init(_ name: String, invocation: @escaping FunctionTestInvocation) {
    self.name = name
    self.invocation = invocation
  }
}

/// Like `SIL.Test`,  but provides a `ModulePassContext` to the invocation closure.
/// This is just a wrapper around a `ModulePass` with the name "test-<testname>".
/// Therefore, module tests must also be added to `Passes.def`.
struct ModuleTest {
  let pass: ModulePass

  public init(_ name: String, invocation: @escaping (ModulePassContext) -> ()) {
    self.pass = ModulePass(name: "test-" + name, invocation)
  }
}

/// The type of the closure passed to a FunctionTest.
typealias FunctionTestInvocation = @convention(thin) (Function, TestArguments, FunctionPassContext) -> ()

