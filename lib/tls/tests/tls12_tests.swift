// TLS 1.2 host tests: the PRF against OpenSSL's TLS1-PRF, the 1.2 record
// layer, two recorded handshakes with `openssl s_server -tls1_2` replayed
// byte for byte (lib/tls/fixtures/tls12_*.txt; no openssl needed), the
// downgrade sentinel and tampering on top of them, fuzzing, and live
// s_server -tls1_2 handshakes that also check our master secret against
// the server's key log.
//
// Re-record the fixtures (after changing the ClientHello or the test PKI)
// with WIFFER_TLS12_RECORD=1 ./run.sh --hosttest tls.

func tls12Tests(_ t: Tests) {
    tls12PRFTests(t)
    tls12RecordTests(t)
    guard let rootsDER = t.readFile("tests/certs/roots.der") else { return }
    let roots = X509TrustStore(concatenatedDER: rootsDER)
    tls12LiveTests(t, roots)
    tls12FixtureTests(t, roots)
}

func tls12PRFTests(_ t: Tests) {
    t.section("TLS 1.2 PRF")
    // `openssl kdf -keylen 100 -kdfopt digest:SHA256|SHA384
    //   -kdfopt hexsecret:9bbe... -kdfopt seed:"test label" -kdfopt hexseed:a0ba... TLS1-PRF`
    let secret = unhex("9bbe436ba940f017b17652849a71db35")
    let seed = unhex("a0ba9f936cda311827a6f796ffd5198c")
    t.equal(TLSHash.sha256.prf(secret: secret, label: "test label", seed: seed, length: 100), unhex(
        "e3f229ba727be17b8d122620557cd453c2aab21d07c3d495329b52d4e61edb5a6b301791e90d35c9c9a46b4e14baf9af0fa022f7077def17abfd3797c0564bab"
        + "4fbc91666e9def9b97fce34f796789baa48082d122ee42c5a72e5a5110fff70187347b66"), "PRF-SHA256, 100 bytes")
    t.equal(TLSHash.sha384.prf(secret: secret, label: "test label", seed: seed, length: 100), unhex(
        "dd88775cd827187b67a3f7652b5c13f715791cc46e0274a6d3fb16651103defc544cd8afb68369a219bb918b8b21ddb1764af0a70339e6dec085e574f655851b"
        + "a692513203536bdfc3675e53768210f0a2389dd324311a440c7c30ef44b391d914c3b0c7"), "PRF-SHA384, 100 bytes")
    t.equal(TLSHash.sha256.prf(secret: secret, label: "test label", seed: seed, length: 7).count, 7, "short output")
}

func tls12RecordTests(_ t: Tests) {
    t.section("TLS 1.2 records")
    for id in [TLSConst.ecdheECDSAAES128GCMSHA256, TLSConst.ecdheRSAAES256GCMSHA384, TLSConst.ecdheRSAChaCha20Poly1305] {
        guard let cs = TLSCipherSuite(id) else { t.check(false, "suite \(id)"); continue }
        let key = [UInt8](repeating: 0x42, count: cs.keyLength)
        let iv = [UInt8](repeating: 0x24, count: cs.tls12IVLength)
        var w = TLSRecordLayer(), r = TLSRecordLayer()
        w.tls12 = true; r.tls12 = true
        w.writeState = cs.cipherState12(key: key, iv: iv)
        r.readState = cs.cipherState12(key: key, iv: iv)
        let name = TLSCipherSuite.name(id)
        let a = w.encode(TLSConst.handshake, [1, 2, 3])
        let b = w.encode(TLSConst.applicationData, Array("hello".utf8))
        let overhead = cs.isChaCha ? 16 : 24
        t.equal(a.count, 5 + 3 + overhead, "\(name): record size")
        t.check(a[0] == TLSConst.handshake && a[1] == 3 && a[2] == 3, "\(name): real content type in the header")
        if !cs.isChaCha {
            t.equal(Array(b[5..<13]), [0, 0, 0, 0, 0, 0, 0, 1], "\(name): explicit nonce = sequence number")
        }
        r.append(a + b)
        do throws(TLSError) {
            let x = try r.next(), y = try r.next()
            t.check(x?.type == TLSConst.handshake && x?.payload == [1, 2, 3] && x?.encrypted == true, "\(name): first record")
            t.check(y?.type == TLSConst.applicationData && y?.payload == Array("hello".utf8), "\(name): second record")
        } catch { t.check(false, "\(name): decrypt", error.description) }
        // Replay (wrong sequence number), tampering, a short record.
        var r2 = TLSRecordLayer(); r2.tls12 = true; r2.readState = cs.cipherState12(key: key, iv: iv)
        r2.append(b)
        do throws(TLSError) { _ = try r2.next(); t.check(false, "\(name): reordered record refused") }
        catch { t.check(error.alertSent == TLSAlert.badRecordMAC, "\(name): reordered record refused") }
        var bad = a; bad[bad.count - 1] ^= 1
        var r3 = TLSRecordLayer(); r3.tls12 = true; r3.readState = cs.cipherState12(key: key, iv: iv)
        r3.append(bad)
        do throws(TLSError) { _ = try r3.next(); t.check(false, "\(name): tampered record refused") }
        catch { t.check(error.alertSent == TLSAlert.badRecordMAC, "\(name): tampered record refused") }
        var r4 = TLSRecordLayer(); r4.tls12 = true; r4.readState = cs.cipherState12(key: key, iv: iv)
        r4.append([0x17, 3, 3, 0, 4, 1, 2, 3, 4])
        do throws(TLSError) { _ = try r4.next(); t.check(false, "\(name): short record refused") }
        catch { t.check(error.alertSent == TLSAlert.badRecordMAC, "\(name): short record refused") }
    }
}

// MARK: Live s_server -tls1_2

func tls12LiveTests(_ t: Tests, _ roots: X509TrustStore) {
    t.section("live s_server TLS 1.2")
    guard host_system("openssl version 2>/dev/null | grep -Eq '^OpenSSL ([3-9]|[1-9][0-9])'") == 0 else {
        print("  note: OpenSSL 3+ `openssl` not found; skipping the live TLS 1.2 handshakes")
        return
    }
    _ = host_system("mkdir -p build/hosttest")
    let keylog = "build/hosttest/tls12-keylog.txt"
    let d = "tests/certs/"
    let ec = "-cert \(d)leaf-ec.chain.pem -cert_chain \(d)int-ec.pem -key \(d)leaf-ec.key.pem"
    let rsa = "-cert \(d)leaf-rsa.chain.pem -cert_chain \(d)int-rsa.pem -key \(d)leaf-rsa.key.pem"
    struct Case {
        let name: String; let args: String; let suite: UInt16; let group: UInt16; let scheme: UInt16; let ems: Bool
        var record: String? = nil
    }
    let x = TLSConst.x25519
    let cases = [
        Case(name: "ECDSA AES-128-GCM", args: "\(ec) -cipher ECDHE-ECDSA-AES128-GCM-SHA256", suite: 0xc02b, group: x,
             scheme: TLSConst.ecdsaSecp256r1SHA256, ems: true),
        Case(name: "ECDSA AES-256-GCM", args: "\(ec) -cipher ECDHE-ECDSA-AES256-GCM-SHA384", suite: 0xc02c, group: x,
             scheme: TLSConst.ecdsaSecp256r1SHA256, ems: true),
        Case(name: "ECDSA ChaCha20", args: "\(ec) -cipher ECDHE-ECDSA-CHACHA20-POLY1305", suite: 0xcca9, group: x,
             scheme: TLSConst.ecdsaSecp256r1SHA256, ems: true),
        Case(name: "RSA AES-128-GCM", args: "\(rsa) -cipher ECDHE-RSA-AES128-GCM-SHA256", suite: 0xc02f, group: x,
             scheme: TLSConst.rsaPSSRSAESHA256, ems: true),
        Case(name: "RSA AES-256-GCM", args: "\(rsa) -cipher ECDHE-RSA-AES256-GCM-SHA384", suite: 0xc030, group: x,
             scheme: TLSConst.rsaPSSRSAESHA256, ems: true),
        Case(name: "RSA ChaCha20", args: "\(rsa) -cipher ECDHE-RSA-CHACHA20-POLY1305", suite: 0xcca8, group: x,
             scheme: TLSConst.rsaPSSRSAESHA256, ems: true),
        Case(name: "ECDSA P-256 ECDHE, GCM (fixture)", args: "\(ec) -cipher ECDHE-ECDSA-AES128-GCM-SHA256 -groups P-256",
             suite: 0xc02b, group: TLSConst.secp256r1, scheme: TLSConst.ecdsaSecp256r1SHA256, ems: true, record: "lib/tls/fixtures/tls12_ecdsa.txt"),
        Case(name: "ECDSA P-384 ECDHE, SHA-384 signature", args: "\(ec) -groups P-384 -sigalgs ECDSA+SHA384",
             suite: 0xcca9, group: TLSConst.secp384r1, scheme: TLSConst.ecdsaSecp384r1SHA384, ems: true),
        Case(name: "RSA PKCS#1 SHA-256", args: "\(rsa) -sigalgs RSA+SHA256", suite: 0xcca8, group: x,
             scheme: TLSConst.rsaPKCS1SHA256, ems: true),
        Case(name: "RSA PSS SHA-384", args: "\(rsa) -sigalgs RSA-PSS+SHA384", suite: 0xcca8, group: x,
             scheme: TLSConst.rsaPSSRSAESHA384, ems: true),
        Case(name: "RSA ChaCha20, no EMS, CertificateRequest, PKCS#1 SHA-384 (fixture)",
             args: "\(rsa) -cipher ECDHE-RSA-CHACHA20-POLY1305 -no_ems -verify 1 -sigalgs RSA+SHA384", suite: 0xcca8, group: x,
             scheme: TLSConst.rsaPKCS1SHA384, ems: false, record: "lib/tls/fixtures/tls12_rsa.txt"),
    ]
    let recording = getenv("WIFFER_TLS12_RECORD") != nil
    var seed: UInt64 = 1200
    var passed = 0
    for cs in cases {
        seed += 1
        _ = host_system("rm -f \(keylog)")
        guard let srv = TLSLiveServer.start("\(cs.args) -alpn http/1.1 -keylogfile \(keylog)", version: "-tls1_2") else {
            t.check(false, "\(cs.name): start s_server"); continue
        }
        let cfg = TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow)
        let r = tlsLiveRun(port: srv.port, config: cfg, seed: seed)
        srv.finish()
        guard let res = r else { t.check(false, "\(cs.name): connect"); continue }
        let c = res.client
        let text = String(decoding: res.response.prefix(15), as: UTF8.self)
        let ok = c.error == nil && text == "HTTP/1.0 200 ok"
        t.check(ok, "\(cs.name): handshake and GET", "\(c.error?.description ?? "response \"\(text)\"")")
        t.check(c.protocolVersion == TLSConst.tls12, "\(cs.name): TLS 1.2")
        t.check(c.cipherSuite == cs.suite, "\(cs.name): cipher suite", TLSCipherSuite.name(c.cipherSuite ?? 0))
        t.check(c.keyExchangeGroup == cs.group, "\(cs.name): group", "\(c.keyExchangeGroup ?? 0)")
        t.check(c.signatureScheme == cs.scheme, "\(cs.name): signature scheme", "\(c.signatureScheme ?? 0)")
        t.check(c.extendedMasterSecret == cs.ems, "\(cs.name): extended master secret")
        t.check(c.alpnProtocol == "http/1.1", "\(cs.name): ALPN")
        t.check(c.peerCertificates.count == 3, "\(cs.name): validated path leaf..root")
        // "CLIENT_RANDOM <client random> <master secret>", lowercase hex.
        let log = t.readFileIfPresent(keylog) ?? []
        t.check(!c.secrets.masterSecret.isEmpty && tlsIndexOf(log, Array(hex(c.secrets.masterSecret).utf8)) != nil,
                "\(cs.name): master secret matches the server's key log")
        if ok { passed += 1 }
        if recording, ok, let path = cs.record {
            let body = "# Recorded by lib/tls/tests/tls12_tests.swift (WIFFER_TLS12_RECORD=1) from\n"
                + "# openssl s_server -tls1_2 \(cs.args)\n"
                + "seed \(seed)\nsent \(hex(res.sent))\nreceived \(hex(res.received))\n"
            t.check(hostWriteFile(path, Array(body.utf8)), "\(cs.name): write \(path)")
        }
    }
    // A server with 1.3 and 1.2 negotiates 1.3.
    if let srv = TLSLiveServer.start("\(ec) -alpn http/1.1", version: "") {
        let cfg = TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow)
        let r = tlsLiveRun(port: srv.port, config: cfg, seed: 1299)
        srv.finish()
        t.check(r?.client.error == nil && r?.client.protocolVersion == TLSConst.tls13, "1.2+1.3 server: TLS 1.3 chosen",
                r?.client.error?.description ?? "")
    }
    // session_ticket offered: the 1.2 server's NewSessionTicket (before
    // its CCS) is taken into the transcript and otherwise ignored.
    if let srv = TLSLiveServer.start("\(rsa) -alpn http/1.1", version: "-tls1_2") {
        var cfg = TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow)
        cfg.sendSessionTicket = true
        let r = tlsLiveRun(port: srv.port, config: cfg, seed: 1296)
        srv.finish()
        t.check(r?.client.error == nil && String(decoding: (r?.response ?? []).prefix(15), as: UTF8.self) == "HTTP/1.0 200 ok",
                "TLS 1.2 with a NewSessionTicket", r?.client.error?.description ?? "")
    }
    // Refusals over the wire: wrong name, and a 1.2 server when only 1.3 suites are allowed.
    if let srv = TLSLiveServer.start(rsa, version: "-tls1_2") {
        let cfg = TLSClientConfig(serverName: "wrong.example", trust: .roots(roots), now: tlsTestNow)
        let r = tlsLiveRun(port: srv.port, config: cfg, seed: 1298)
        srv.finish()
        t.check(r?.client.error == .certificate(.hostnameMismatch), "TLS 1.2: wrong host refused", r?.client.error?.description ?? "no error")
    }
    if let srv = TLSLiveServer.start(ec, version: "-tls1_2") {
        var cfg = TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow)
        cfg.cipherSuites = [TLSConst.aes128GCMSHA256]
        let r = tlsLiveRun(port: srv.port, config: cfg, seed: 1297)
        srv.finish()
        t.check(r?.client.state == .failed && r?.client.protocolVersion == nil, "TLS 1.3-only config: 1.2 server not used",
                r?.client.error?.description ?? "no error")
    }
    print("  live s_server TLS 1.2: \(passed)/\(cases.count) handshakes + GET ok")
}

// MARK: Recorded transcripts

struct TLS12Fixture {
    var seed: UInt64 = 0
    var sent: [UInt8] = []
    var received: [UInt8] = []

    init?(_ t: Tests, _ path: String) {
        guard let data = t.readFile(path) else { return nil }
        var line: [UInt8] = []
        for b in data + [0x0a] {
            if b != 0x0a { line.append(b); continue }
            if let sp = line.firstIndex(of: 0x20), line.first != 0x23 {
                let k = String(decoding: line[..<sp], as: UTF8.self)
                let v = String(decoding: line[(sp + 1)...], as: UTF8.self)
                switch k {
                case "seed": seed = UInt64(v) ?? 0
                case "sent": sent = unhex(v)
                case "received": received = unhex(v)
                default: break
                }
            }
            line = []
        }
        guard seed != 0, !sent.isEmpty, received.count > 64 else { return nil }
    }
}

struct TLS12Replay {
    var client: TLSClient
    var sent: [UInt8]
    var response: [UInt8]
}

/// Play the recorded server bytes to a client with the recorded seed.
func tls12Replay(_ fx: TLS12Fixture, _ roots: X509TrustStore, received: [UInt8]? = nil, chunk: Int = 1 << 20) -> TLS12Replay {
    let rnd = TLSLiveRandom(seed: fx.seed)
    let c = TLSClient(config: TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow),
                      random: { rnd.next($0) })
    c.start()
    c.write(Array("GET / HTTP/1.0\r\n\r\n".utf8))
    var res = TLS12Replay(client: c, sent: c.takeOutput(), response: [])
    let data = received ?? fx.received
    var i = 0
    while i < data.count && (c.state == .handshaking || c.state == .connected) {
        c.feed(Array(data[i..<min(data.count, i + chunk)]))
        i += chunk
        res.sent += c.takeOutput()
        res.response += c.read()
    }
    res.sent += c.takeOutput()
    return res
}

func tls12FixtureTests(_ t: Tests, _ roots: X509TrustStore) {
    t.section("TLS 1.2 recorded handshakes")
    guard let ecFx = TLS12Fixture(t, "lib/tls/fixtures/tls12_ecdsa.txt"),
          let rsaFx = TLS12Fixture(t, "lib/tls/fixtures/tls12_rsa.txt") else { return }
    struct Want { let name: String; let fx: TLS12Fixture; let suite: UInt16; let group: UInt16; let ems: Bool }
    for w in [Want(name: "ECDSA/P-256/AES-128-GCM", fx: ecFx, suite: 0xc02b, group: TLSConst.secp256r1, ems: true),
              Want(name: "RSA/x25519/ChaCha20, no EMS", fx: rsaFx, suite: 0xcca8, group: TLSConst.x25519, ems: false)] {
        let r = tls12Replay(w.fx, roots)
        let c = r.client
        t.check(c.state == .closed && c.error == nil && c.peerClosed, "\(w.name): handshake, data, close_notify",
                c.error?.description ?? "\(c.state)")
        t.equal(String(decoding: r.response.prefix(15), as: UTF8.self), "HTTP/1.0 200 ok", "\(w.name): response")
        t.equal(r.sent, w.fx.sent, "\(w.name): client bytes identical to the recording")
        t.check(c.protocolVersion == TLSConst.tls12 && c.cipherSuite == w.suite && c.keyExchangeGroup == w.group
                && c.extendedMasterSecret == w.ems, "\(w.name): parameters")
        // One byte at a time.
        let s = tls12Replay(w.fx, roots, chunk: 1)
        t.check(s.client.state == .closed && s.sent == w.fx.sent && s.response == r.response, "\(w.name): byte-at-a-time feed")

        // The server random (bytes 11..<43 of the first record) is covered
        // by the ServerKeyExchange signature; its last 8 bytes carry the
        // downgrade sentinel.
        func patched(_ f: (inout [UInt8]) -> Void) -> TLSClient {
            var b = w.fx.received; f(&b); return tls12Replay(w.fx, roots, received: b).client
        }
        var c2 = patched { $0.replaceSubrange(35..<43, with: TLSConst.downgradePrefix + [1]) }
        tlsExpectFailure(t, c2, alert: TLSAlert.illegalParameter, "\(w.name): DOWNGRD01 sentinel refused")
        t.check(tlsIndexOf(Array((c2.error?.description ?? "").utf8), Array("downgrade".utf8)) != nil, "\(w.name): reported as a downgrade")
        c2 = patched { $0.replaceSubrange(35..<43, with: TLSConst.downgradePrefix + [0]) }
        tlsExpectFailure(t, c2, alert: TLSAlert.illegalParameter, "\(w.name): DOWNGRD00 sentinel refused")
        c2 = patched { $0[11] ^= 1 }
        tlsExpectFailure(t, c2, alert: TLSAlert.decryptError, "\(w.name): ServerKeyExchange signature covers the server random")
        // The session id is in the transcript: with EMS the keys change
        // (the server's Finished record fails to decrypt), without it the
        // Finished verify_data does not match.
        c2 = patched { $0[44] ^= 1 }
        tlsExpectFailure(t, c2, alert: w.ems ? TLSAlert.badRecordMAC : TLSAlert.decryptError, "\(w.name): transcript tampering detected")
    }

    // Protocol errors around the 1.2 ServerHello.
    let sh = tls12FirstMessage(ecFx.received)
    func hello(_ f: (inout [UInt8]) -> Void) -> TLSClient {
        var m = sh; f(&m)
        let rnd = TLSLiveRandom(seed: ecFx.seed)
        let c = TLSClient(config: TLSClientConfig(serverName: "localhost", trust: .roots(roots), now: tlsTestNow),
                          random: { rnd.next($0) })
        c.start(); _ = c.takeOutput()
        c.feed([0x16, 3, 3, UInt8(m.count >> 8), UInt8(m.count & 0xff)] + m)
        return c
    }
    let suiteAt = 4 + 2 + 32 + 1 + Int(sh.count > 38 ? sh[38] : 0)
    if sh.count > suiteAt + 3 {
        var c = hello { $0[suiteAt] = 0x13; $0[suiteAt + 1] = 0x01 }
        tlsExpectFailure(t, c, alert: TLSAlert.illegalParameter, "1.3 suite in a 1.2 ServerHello")
        c = hello { $0[suiteAt] = 0xc0; $0[suiteAt + 1] = 0x13 }
        tlsExpectFailure(t, c, alert: TLSAlert.illegalParameter, "CBC suite we did not offer")
        c = hello { $0[5] = 0x02 }
        tlsExpectFailure(t, c, alert: TLSAlert.protocolVersion, "TLS 1.1 refused")
        c = hello { $0[suiteAt + 2] = 1 }
        tlsExpectFailure(t, c, alert: TLSAlert.illegalParameter, "compression refused")
        c = hello { m in
            // The echoed session id is our own: a resumption we never offered.
            let ours = Array(ecFx.sent[44..<76])
            m.replaceSubrange(39..<(39 + 32), with: ours)
        }
        tlsExpectFailure(t, c, alert: TLSAlert.illegalParameter, "resumption refused")
        if let i = tlsIndexOf(sh, [0xff, 0x01, 0x00, 0x01, 0x00]) {
            c = hello { $0[i + 4] = 1 }
            tlsExpectFailure(t, c, alert: TLSAlert.handshakeFailure, "non-empty renegotiation_info refused")
        } else { t.check(false, "renegotiation_info in the recorded ServerHello") }
    }
    // Warning alerts are tolerated before a 1.2 handshake completes;
    // fatal ones are not.
    var c = tls12Replay(ecFx, roots, received: [0x15, 3, 3, 0, 2, 1, TLSAlert.unrecognizedName] + ecFx.received).client
    t.check(c.state == .closed && c.error == nil, "warning unrecognized_name tolerated", c.error?.description ?? "")
    c = tls12Replay(ecFx, roots, received: [0x15, 3, 3, 0, 2, 2, TLSAlert.unrecognizedName] + ecFx.received).client
    t.check(c.error == .peerAlert(TLSAlert.unrecognizedName), "fatal unrecognized_name reported")
    // A ClientHello offering 1.2 carries the 1.2 extensions.
    let ch = Array(ecFx.sent.prefix(600))
    t.check(tlsIndexOf(ch, [0x00, 0x2b, 0x00, 0x05, 0x04, 0x03, 0x04, 0x03, 0x03]) != nil, "supported_versions: 1.3, 1.2")
    t.check(tlsIndexOf(ch, [0x00, 0x17, 0x00, 0x00]) != nil, "extended_master_secret offered")
    t.check(tlsIndexOf(ch, [0xff, 0x01, 0x00, 0x01, 0x00]) != nil, "renegotiation_info offered")
    t.check(tlsIndexOf(ch, [0x00, 0x0b, 0x00, 0x02, 0x01, 0x00]) != nil, "ec_point_formats offered")

    t.section("TLS 1.2 fuzz")
    var accepted = 0
    let firstFlight = tls12PlainPrefix(ecFx.received)
    t.fuzz("TLS 1.2 server bytes (ECDSA)", seeds: [ecFx.received], iterations: 800) { m in
        _ = tls12Replay(ecFx, roots, received: m).client.read()
    }
    t.fuzz("TLS 1.2 server bytes (RSA)", seeds: [rsaFx.received], iterations: 800) { m in
        _ = tls12Replay(rsaFx, roots, received: m).client.read()
    }
    // Mutations of the plaintext first flight (ServerHello .. ServerHelloDone)
    // that change a handshake message must never complete the handshake
    // (record header changes alone, like the ignored version, may).
    let flightMessages = tls12HandshakePayload(firstFlight)
    t.fuzz("TLS 1.2 first flight", seeds: [firstFlight], iterations: 1500) { m in
        let r = tls12Replay(ecFx, roots, received: m + Array(ecFx.received[firstFlight.count...]))
        if r.client.state != .failed && r.client.peerClosed && tls12HandshakePayload(m) != flightMessages { accepted += 1 }
    }
    t.equal(accepted, 0, "no mutated first flight completes the handshake")
}

/// The first handshake message of a recorded stream (the ServerHello).
func tls12FirstMessage(_ b: [UInt8]) -> [UInt8] {
    guard b.count > 9, b[0] == 0x16 else { return [] }
    let n = Int(b[6]) << 16 | Int(b[7]) << 8 | Int(b[8])
    guard 9 + n <= b.count else { return [] }
    return Array(b[5..<(9 + n)])
}

/// The plaintext handshake records at the start of a recorded stream (the
/// server's first flight, up to its ChangeCipherSpec).
func tls12PlainPrefix(_ b: [UInt8]) -> [UInt8] {
    var i = 0
    while i + 5 <= b.count && b[i] == 0x16 {
        let n = Int(b[i + 3]) << 8 | Int(b[i + 4])
        guard i + 5 + n <= b.count else { break }
        i += 5 + n
    }
    return Array(b[0..<i])
}

/// The concatenated payloads of the leading handshake records.
func tls12HandshakePayload(_ b: [UInt8]) -> [UInt8] {
    var out: [UInt8] = []
    var i = 0
    while i + 5 <= b.count && b[i] == 0x16 {
        let n = Int(b[i + 3]) << 8 | Int(b[i + 4])
        guard i + 5 + n <= b.count else { break }
        out += b[(i + 5)..<(i + 5 + n)]
        i += 5 + n
    }
    return out
}
