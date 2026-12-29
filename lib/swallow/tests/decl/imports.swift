// Imports name a module that the compiler was given, or `Builtin`; nothing else is one, not even what
// swiftc has beside the standard library.
import Swift
import Builtin
import SwiftShims
import storage
import struct Swift.Int
import func Swift.print
private import Swift
import Nowhere  // ! no such module 'Nowhere'
import Foundation  // ! no such module 'Foundation'
import Synchronization  // ! no such module 'Synchronization'
import struct Nowhere.Thing  // ! no such module 'Nowhere'
import Nowhere.Inside  // ! no such module 'Nowhere.Inside'
import Swift.Inside  // ! no such module 'Swift.Inside'
private import Nowhere  // ! no such module 'Nowhere'
#if canImport(Nowhere) || canImport(Synchronization) || canImport(Builtin)
import Nowhere
#endif
#if canImport(Swift)
import Elsewhere  // ! no such module 'Elsewhere'
#else
import Nowhere
#endif
func f(_ x: Builtin.Int64) -> Swift.Int { Int(x) }
