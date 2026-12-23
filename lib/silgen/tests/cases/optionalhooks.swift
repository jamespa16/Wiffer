class D { var on: ((Int) -> Void)?; var k = 3; func m(_ n: Int) {}
 func a() { on = { [weak self] n in guard let self else { return }; k += n } }
 func b() { on = { [weak self] n in guard let self else { return }; self.k += n } }
 func c() { on = { [weak self] n in guard let self else { return }; m(n) } }
 func d() { on = { [weak self] n in if let self { m(k) } } }
 func e() { on = { [weak self] n in guard let self = self else { return }; m(k); k = 2 } }
 func f() { on = { [self] n in k += n } }
 func g() { on = { [unowned self] n in k += n } }
 func h() -> () -> Int { { [weak self] in guard let self else { return 0 }; return k } }
}
