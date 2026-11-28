// Redirect policy.

enum HTTPRedirectDecision {
    /// Not a redirect (or no usable Location): deliver the response.
    case notRedirect
    /// Follow: issue `method` to `url`. When `dropBody` is true the method
    /// changed to GET, so omit the request body and Content-* headers.
    /// `crossOrigin`: the new URL is another origin, so nothing meant for
    /// this one may follow (httpRedirectHeaders filters the request
    /// headers; cookies must be computed again for the new URL).
    case follow(method: [UInt8], url: URLRecord, dropBody: Bool, crossOrigin: Bool)
    case tooMany
    /// Location unparsable or a non-http(s) scheme.
    case invalid
}

let httpMaxRedirects = 10

/// `redirectsSoFar` counts redirects already followed for this request.
func httpRedirectDecision(status: Int, method: [UInt8], location: [UInt8]?,
                          current: URLRecord, redirectsSoFar: Int,
                          maxRedirects: Int = httpMaxRedirects) -> HTTPRedirectDecision {
    switch status {
    case 301, 302, 303, 307, 308: break
    default: return .notRedirect
    }
    guard let raw = location else { return .notRedirect }
    let loc = httpTrim(raw)
    if loc.isEmpty { return .notRedirect }
    if redirectsSoFar >= maxRedirects { return .tooMany }
    guard var next = URLRecord.parseOrNil(loc, base: current) else { return .invalid }
    guard next.scheme == Array("http".utf8) || next.scheme == Array("https".utf8) else { return .invalid }
    if next.fragment == nil { next.fragment = current.fragment }

    let m = method.map { c -> UInt8 in (c >= 0x61 && c <= 0x7a) ? c - 32 : c }
    let isGetOrHead = m == Array("GET".utf8) || m == Array("HEAD".utf8)
    var newMethod = m
    var drop = false
    if status == 303 && !isGetOrHead { newMethod = Array("GET".utf8); drop = true }
    else if (status == 301 || status == 302) && m == Array("POST".utf8) { newMethod = Array("GET".utf8); drop = true }
    return .follow(method: newMethod, url: next, dropBody: drop, crossOrigin: !next.sameOrigin(as: current))
}

/// RFC 9110 section 9.2.1: GET, HEAD, OPTIONS and TRACE.
func httpIsSafeMethod(_ method: [UInt8]) -> Bool {
    httpEqualsIgnoreCase(method, "GET") || httpEqualsIgnoreCase(method, "HEAD")
        || httpEqualsIgnoreCase(method, "OPTIONS") || httpEqualsIgnoreCase(method, "TRACE")
}

/// RFC 9110 section 9.2.2: the safe methods, PUT and DELETE. Only these may
/// be retried automatically (RFC 9112 section 9.3.1), e.g. when a reused
/// connection closes before the response.
func httpIsIdempotentMethod(_ method: [UInt8]) -> Bool {
    httpIsSafeMethod(method) || httpEqualsIgnoreCase(method, "PUT") || httpEqualsIgnoreCase(method, "DELETE")
}

/// The request headers for the next hop of a followed redirect, from the
/// ones the caller gave for this hop.
///   dropBody:    the method became GET, so the request-body headers go
///                (Content-Type, -Encoding, -Language, -Location; Fetch's
///                "request-body-header name").
///   crossOrigin: Authorization, Proxy-Authorization and a caller-set
///                Cookie never go to another origin (Fetch, HTTP-redirect
///                fetch; the cookie jar supplies the new origin's cookies).
///   keepCustom:  false (the default) also drops every other caller-set
///                header on a cross-origin hop except content negotiation
///                (Accept, Accept-Language, Content-Language, Content-Type,
///                User-Agent): custom headers such as API keys were meant
///                for the first server. A CORS layer that checks each hop
///                itself (preflighting custom headers) passes true, as
///                Fetch does.
func httpRedirectHeaders(_ headers: [HTTPHeader], dropBody: Bool, crossOrigin: Bool,
                         keepCustom: Bool = false) -> [HTTPHeader] {
    headers.filter { h in
        let n = h.name
        if dropBody && (httpEqualsIgnoreCase(n, "Content-Type") || httpEqualsIgnoreCase(n, "Content-Encoding")
                        || httpEqualsIgnoreCase(n, "Content-Language") || httpEqualsIgnoreCase(n, "Content-Location")) {
            return false
        }
        if !crossOrigin { return true }
        if httpEqualsIgnoreCase(n, "Authorization") || httpEqualsIgnoreCase(n, "Proxy-Authorization")
            || httpEqualsIgnoreCase(n, "Cookie") {
            return false
        }
        if keepCustom { return true }
        return httpEqualsIgnoreCase(n, "Accept") || httpEqualsIgnoreCase(n, "Accept-Language")
            || httpEqualsIgnoreCase(n, "Content-Language") || httpEqualsIgnoreCase(n, "Content-Type")
            || httpEqualsIgnoreCase(n, "User-Agent")
    }
}
