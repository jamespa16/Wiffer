final class Un { var d: Int = 1; var o: Un?; var cb: (() -> Void)?; func go() {}
 func ob() { cb = { [weak self] in self?.d += 1 }; cb = { [weak self] in self?.go() }; cb = { [weak self] in self?.o?.d = 1 }; cb = { [weak self] in self?.d = 1 } } }
