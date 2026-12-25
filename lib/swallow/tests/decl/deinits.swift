class D { deinit {} }
struct W { static var `deinit`: Int { 1 }; var `deinit`: Int { 1 } }
class V { var `deinit`: Int { 1 }; deinit {} }
func a1(_ d: D) { d.deinit() }  // ! deinitializers cannot be accessed
func a2(_ d: D) { _ = d.deinit }  // ! deinitializers cannot be accessed
func a3(_ d: W) { _ = d.deinit + W.deinit }
func a4(_ d: V) { _ = d.deinit }
func a5(_ d: D) { _ = d.`deinit` }  // ! deinitializers cannot be accessed
func a6() { _ = D.deinit }  // ! deinitializers cannot be accessed
