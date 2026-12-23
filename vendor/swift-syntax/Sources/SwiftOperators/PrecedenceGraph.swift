//===----------------------------------------------------------------------===//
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


/// Describes the relative precedence of two groups.
enum Precedence: Sendable {
  case unrelated
  case higherThan
  case lowerThan

  /// Flip the precedence order around.
  var flipped: Precedence {
    switch self {
    case .unrelated:
      return .unrelated

    case .higherThan:
      return .lowerThan

    case .lowerThan:
      return .higherThan
    }
  }
}

/// A graph formed from a set of precedence groups, which can be used to
/// determine the relative precedence of two precedence groups.
struct PrecedenceGraph: Sendable {
  /// The known set of precedence groups, found by name.
  var precedenceGroups: [PrecedenceGroupName: PrecedenceGroup] = [:]
  /// For each group, those that say `lowerThan` of it.
  private var lowerGroups: [PrecedenceGroupName: [PrecedenceGroupName]] = [:]

  /// Add a new precedence group
  ///
  /// - throws: If there is already a precedence group with the given name,
  ///   throws PrecedenceGraphError.groupAlreadyExists.
  mutating func add(
    _ group: PrecedenceGroup,
    errorHandler: OperatorErrorHandler = { throw $0 }
  ) rethrows {
    if let existing = precedenceGroups[group.name] {
      try errorHandler(
        OperatorError.groupAlreadyExists(
          existing: existing,
          new: group
        )
      )
    } else {
      precedenceGroups[group.name] = group
      for relation in group.relations where relation.kind == .lowerThan {
        lowerGroups[relation.groupName, default: []].append(group.name)
      }
    }
  }

  /// Look for the precedence group with the given name, or return nil if
  /// no such group is known.
  func lookupGroup(_ groupName: PrecedenceGroupName) -> PrecedenceGroup? {
    return precedenceGroups[groupName]
  }

  /// Determine the precedence relationship between two precedence groups.
  ///
  /// Follow the precedence relationships among the precedence groups to
  /// determine the precedence of the start group relative to the end group.
  ///
  /// - Returns: Precedence.lowerThan if startGroupName has lower precedence
  /// than endGroupName, Precedence.higherThan if startGroupName has higher
  /// precedence than endGroup name, and Precedence.unrelated otherwise.
  func precedence(
    relating startGroupName: PrecedenceGroupName,
    to endGroupName: PrecedenceGroupName,
    startSyntax: Syntax,
    endSyntax: Syntax,
    errorHandler: OperatorErrorHandler = { throw $0 }
  ) rethrows -> Precedence {
    if startGroupName == endGroupName {
      return .unrelated
    }
    if try isAbove(startGroupName, endGroupName, syntax: startSyntax, errorHandler: errorHandler) {
      return .higherThan
    }
    return try isAbove(endGroupName, startGroupName, syntax: endSyntax, errorHandler: errorHandler) ? .lowerThan : .unrelated
  }

  /// Whether one group is higher than another, by any mix of `higherThan` in the
  /// upper group and `lowerThan` in the lower one.
  private func isAbove(
    _ upper: PrecedenceGroupName,
    _ lower: PrecedenceGroupName,
    syntax: Syntax,
    errorHandler: OperatorErrorHandler
  ) rethrows -> Bool {
    var seen: Set<PrecedenceGroupName> = [upper]
    var stack: [(PrecedenceGroupName, Syntax)] = [(upper, syntax)]
    while let (name, syntax) = stack.popLast() {
      guard let group = precedenceGroups[name] else {
        try errorHandler(.missingGroup(name, referencedFrom: syntax))
        continue
      }
      for relation in group.relations {
        let relationSyntax: Syntax
        if let known = relation.syntax {
          relationSyntax = Syntax(known)
        } else {
          relationSyntax = Syntax(relation.synthesizedSyntax().precedenceGroups.first!.name)
        }
        if relation.kind == .lowerThan {
          if precedenceGroups[relation.groupName] == nil {
            try errorHandler(.missingGroup(relation.groupName, referencedFrom: relationSyntax))
          }
          continue
        }
        if relation.groupName == lower { return true }
        if seen.insert(relation.groupName).inserted { stack.append((relation.groupName, relationSyntax)) }
      }
      for below in lowerGroups[name] ?? [] {
        if below == lower { return true }
        if seen.insert(below).inserted { stack.append((below, syntax)) }
      }
    }
    return false
  }
}
