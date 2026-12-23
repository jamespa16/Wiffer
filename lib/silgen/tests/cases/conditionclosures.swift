struct Er: Error { var n: Int }
func t(_ n: Int) throws { throw Er(n: n) }
func a(_ n: Int) -> Int { do { try t(n); return 0 } catch where n > 3 { return 1 } catch { return 2 } }
func b(_ n: Int) -> Int { do { try t(n); return 0 } catch let e where n > 3 { _ = e; return 1 } catch _ where n > 2 { return 3 } catch { return 2 } }
func c(_ n: Int) -> Int { do { try t(n); return 0 } catch let e as Er where e.n > 3 { return 1 } catch is Er where n > 1, _ where n == 0 { return 3 } catch { return 2 } }
func d(_ n: Int) throws -> Int { do { try t(n); return 0 } catch where (error as! Er).n > n { return 1 } }
