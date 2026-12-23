// `_ = x!` and members of it: looked at where it is, or read.
struct S { var n = 1; var c: S? { get { nil } set {} }; func m() {} }
class C { var n = 1; var o: C? }
func a1(_ y: S?, _ h: C?) { var h = h, y = y; _ = h!; h = nil; y = nil }
func a2(_ y: S?, _ h: C?) { var h = h, y = y; _ = y!; h = nil; y = nil }
func a3(_ y: S?, _ h: C?) { var h = h, y = y; _ = y!.n; h = nil; y = nil }
func a4(_ y: S?, _ h: C?) { var h = h, y = y; _ = h!.n; _ = h!.o!; _ = h!.o!.n; h = nil; y = nil }
func a5(_ y: S?, _ h: C?) { var h = h, y = y; h!; h = nil; y = nil; _ = y!.c!; _ = (y)!; _ = (y!); (_) = y!; (_, _) = (y!, h!) }
func a6(_ y: S?, _ h: C?) { var y = y; let k = y!; _ = k; _ = y?.n; _ = y?.c; _ = h!; _ = h!.n; y = nil }
func a7(_ y: [S?], _ h: [C?]) { var y = y; _ = y[0]!; _ = h[0]!; _ = y[0]!.n; y = [] }
func a8(_ y: [S?], _ h: [C?], _ c: C, _ k: C?) { var y = y; let q = c; var t = (1, c); var z: (C?, S?) = (k, nil); _ = (c.n, 1); _ = (c.o, q.n); _ = (y[0]!, h[0]!.n); _ = (k!.n, 1); _ = (z.0!.n, z.1!.n); _ = (z.0!, z.1!); _ = z.0!.o!.o!; _ = (t.1.n, t.0); y = []; t = (2, c); z = (nil, nil) }
