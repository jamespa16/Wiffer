// tuples of generic values
func i1<T: FixedWidthInteger>(_ a: T, _ b: T) -> Bool { let s = a.addingReportingOverflow(b); return s.overflow }
func i2<T: FixedWidthInteger>(_ a: T, _ b: T) -> T { let s = a.addingReportingOverflow(b), d = a.subtractingReportingOverflow(b); return s.overflow ? s.partialValue : d.partialValue }
func i3<T: FixedWidthInteger>(_ a: T, _ b: T) -> T { let (s, o) = a.addingReportingOverflow(b); return o ? s : a }
func i4<T: FixedWidthInteger>(_ a: T, _ b: T) -> (T, Bool) { var s = a.addingReportingOverflow(b); s.partialValue = b; let q = a.addingReportingOverflow(b).partialValue; _ = q; return s }
func tw<T>(_ a: T) -> (T, (T, Int)) { let p = (a, (a, 1)); let q = p; return q }
