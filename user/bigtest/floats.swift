// `bigtest floats`: numbers from text and strides, which ask libwiffer for an `fma`. Each is what
// exact arithmetic gives, rounded once: halves between two numbers, a digit to either side of one,
// what a Float gets wrong by way of a Double, the smallest and the largest.

private let doubles: [(String, UInt64)] = [
    ("2.5", 0x4004000000000000), ("0.1", 0x3FB999999999999A), ("-0.3", 0xBFD3333333333333),
    ("-0", 0x8000000000000000), ("1e23", 0x44B52D02C7E14AF6), ("8.5e22", 0x44B1FFDBF6B2B2EB),
    ("123456789012345678", 0x437B69B4BA630F35), ("9007199254740993", 0x4340000000000000),
    ("9007199254740992.9999999999999999999", 0x4340000000000000),
    ("9007199254740993.00000000000000000001", 0x4340000000000001), ("9007199254740995", 0x4340000000000002),
    ("0.500000000000000166533453693773481063544750213623046875", 0x3FE0000000000002),
    ("1.00000000000000011102230246251565404236316680908203125", 0x3FF0000000000000),
    ("1.00000000000000011102230246251565404236316680908203124", 0x3FF0000000000000),
    ("1.00000000000000011102230246251565404236316680908203126", 0x3FF0000000000001),
    ("62.5364939768271845828", 0x404F44ABD5AA7CA4), ("8.10109172351e-10", 0x3E0BD5CBAEF0FD0C),
    ("3.518437208883201171875e13", 0x42C0000000000002), ("6.631236846766476e-316", 0x0000000008000000),
    ("2.2250738585072011e-308", 0x000FFFFFFFFFFFFF), ("2.2250738585072012e-308", 0x0010000000000000),
    ("2.2250738585072014e-308", 0x0010000000000000), ("5e-324", 0x0000000000000001),
    ("2.4703282292062327e-324", 0x0000000000000000), ("2.4703282292062328e-324", 0x0000000000000001),
    ("1.7976931348623157e308", 0x7FEFFFFFFFFFFFFF), ("1.7976931348623158e308", 0x7FEFFFFFFFFFFFFF),
    ("1.7976931348623159e308", 0x7FF0000000000000), ("1e400", 0x7FF0000000000000),
    ("1e-400", 0x0000000000000000),
]
private let floats: [(String, UInt32)] = [
    ("2.5", 0x40200000), ("0.1", 0x3DCCCCCD), ("-0.3", 0xBE99999A), ("-0", 0x80000000),
    ("16777217", 0x4B800000), ("16777217.000000001", 0x4B800001), ("16777219", 0x4B800002),
    ("8388609.4999999999999", 0x4B000001), ("8388609.5", 0x4B000002), ("8388608.5000000000001", 0x4B000001),
    ("1.00000005960464477539", 0x3F800000), ("1.000000059604644775390625", 0x3F800000),
    ("1.00000005960464477539062501", 0x3F800001), ("1.1754943508222875e-38", 0x00800000),
    ("1.17549429e-38", 0x00800000), ("1.401298464324817e-45", 0x00000001),
    ("7.0064923216240853e-46", 0x00000000), ("7.0064923216240854e-46", 0x00000001),
    ("3.4028235e38", 0x7F7FFFFF), ("3.4028235677973366e38", 0x7F7FFFFF), ("3.4028235677973365e38", 0x7F7FFFFF),
    ("3.4028235677973367e38", 0x7F800000), ("1e39", 0x7F800000), ("1e-60", 0x00000000),
]
/// 0.1 and what follows it below 3, by 0.3.
private let strided: [UInt64] = [
    0x3FB999999999999A, 0x3FD999999999999A, 0x3FE6666666666666, 0x3FF0000000000000, 0x3FF4CCCCCCCCCCCD,
    0x3FF9999999999999, 0x3FFE666666666666, 0x4001999999999999, 0x4004000000000000, 0x4006666666666666,
]
private let wrong = ["", " 2.5", "2.5 ", "2.5x", "e5", "1e", "--1", "0x", "."]

func checkFloats() {
    for (text, bits) in doubles {
        guard let x = Double(text) else { fail("Double(\(text)) is nil") }
        if x.bitPattern != bits { fail("Double(\(text)) is \(x)") }
        // What is printed is read as the same number.
        if x.isFinite, Double("\(x)")?.bitPattern != bits { fail("Double(\(text)) doesn't survive its text") }
    }
    for (text, bits) in floats {
        guard let x = Float(text) else { fail("Float(\(text)) is nil") }
        if x.bitPattern != bits { fail("Float(\(text)) is \(x)") }
    }
    for text in wrong where Double(text) != nil || Float(text) != nil { fail("'\(text)' is a number") }
    guard Double("nan")?.isNaN == true, Double("-inf") == -.infinity else { fail("nan or -inf") }
    var i = 0
    for x in stride(from: 0.1, to: 3.0, by: 0.3) {
        guard i < strided.count, x.bitPattern == strided[i] else { fail("stride: \(x) at \(i)") }
        i += 1
    }
    guard i == strided.count else { fail("stride: \(i) numbers") }
    print("floats: \(doubles.count) + \(floats.count) numbers from text, \(i) strided ok")
}
