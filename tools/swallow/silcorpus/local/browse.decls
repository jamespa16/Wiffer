// As kernel.decls. lib/css/syntax.swift.
struct Frame {
  @_hasStorage var kind: UInt8 { get set }
  @_hasStorage var name: String { get set }
  @_hasStorage var items: [CSSComponent] { get set }
}
