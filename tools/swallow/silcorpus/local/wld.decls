// As kernel.decls. lib/wld/wld_script.swift, WLDScriptParser.expression.
enum Op {
  case bin(UInt8, Int)
  case neg
  case not
  case paren
  case fn(String)
}
