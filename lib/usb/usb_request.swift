// lib/usb: control-transfer SETUP packets (USB 2.0 ch. 9, HID 1.11 §7.2,
// USB 2.0 §11.24 hub class, Mass Storage Bulk-Only Transport §3).
//
// A SETUP packet is 8 bytes; xHCI carries it as immediate data in a Setup
// Stage TRB (`XHCITRB.setupStage(_:transfer:)`), so `immediate` gives the
// two little-endian dwords as one UInt64.

struct USBSetupPacket: Equatable {
    var requestType: UInt8
    var request: UInt8
    var value: UInt16
    var index: UInt16
    var length: UInt16

    /// bmRequestType bit 7: data stage device-to-host.
    var isIn: Bool { requestType & 0x80 != 0 }

    var bytes: [UInt8] {
        [requestType, request, UInt8(value & 0xFF), UInt8(value >> 8),
         UInt8(index & 0xFF), UInt8(index >> 8), UInt8(length & 0xFF), UInt8(length >> 8)]
    }

    /// The 8 bytes as a little-endian UInt64 (Setup Stage TRB dwords 0-1).
    var immediate: UInt64 {
        UInt64(requestType) | UInt64(request) << 8 | UInt64(value) << 16
            | UInt64(index) << 32 | UInt64(length) << 48
    }

    init(requestType: UInt8, request: UInt8, value: UInt16, index: UInt16, length: UInt16) {
        self.requestType = requestType; self.request = request
        self.value = value; self.index = index; self.length = length
    }

    /// Parses 8 bytes (for fakes and tests); nil if short.
    init?(_ b: [UInt8]) {
        guard b.count >= 8 else { return nil }
        self.init(requestType: b[0], request: b[1], value: usbLE16(b, 2), index: usbLE16(b, 4),
                  length: usbLE16(b, 6))
    }
}

/// bmRequestType values (direction | type | recipient).
enum USBRequestType {
    static let hostToDevice: UInt8 = 0x00
    static let deviceToHost: UInt8 = 0x80
    static let standard: UInt8 = 0x00
    static let classType: UInt8 = 0x20
    static let vendor: UInt8 = 0x40
    static let device: UInt8 = 0x00
    static let interface: UInt8 = 0x01
    static let endpoint: UInt8 = 0x02
    static let other: UInt8 = 0x03
}

/// Standard bRequest codes.
enum USBRequest {
    static let getStatus: UInt8 = 0
    static let clearFeature: UInt8 = 1
    static let setFeature: UInt8 = 3
    static let setAddress: UInt8 = 5
    static let getDescriptor: UInt8 = 6
    static let setDescriptor: UInt8 = 7
    static let getConfiguration: UInt8 = 8
    static let setConfiguration: UInt8 = 9
    static let getInterface: UInt8 = 10
    static let setInterface: UInt8 = 11
    // HID class
    static let hidGetReport: UInt8 = 0x01
    static let hidGetIdle: UInt8 = 0x02
    static let hidGetProtocol: UInt8 = 0x03
    static let hidSetReport: UInt8 = 0x09
    static let hidSetIdle: UInt8 = 0x0A
    static let hidSetProtocol: UInt8 = 0x0B
    // Hub class (USB 3)
    static let hubSetDepth: UInt8 = 12
    // Bulk-Only Mass Storage
    static let botGetMaxLUN: UInt8 = 0xFE
    static let botReset: UInt8 = 0xFF
}

/// Standard feature selectors.
enum USBFeature {
    static let endpointHalt: UInt16 = 0
    static let deviceRemoteWakeup: UInt16 = 1
}

// MARK: - Standard requests

/// GET_DESCRIPTOR to the device: `type` (USBDescType), `index`, `language`
/// (string descriptors; 0 otherwise).
func usbReqGetDescriptor(type: UInt8, index: UInt8 = 0, language: UInt16 = 0, length: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x80, request: USBRequest.getDescriptor,
                   value: UInt16(type) << 8 | UInt16(index), index: language, length: length)
}

/// GET_DESCRIPTOR(REPORT) for a HID interface (recipient interface).
func usbReqGetHIDReportDescriptor(interface: UInt8, length: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x81, request: USBRequest.getDescriptor,
                   value: UInt16(USBDescType.hidReport) << 8, index: UInt16(interface), length: length)
}

func usbReqSetAddress(_ address: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x00, request: USBRequest.setAddress, value: UInt16(address & 0x7F),
                   index: 0, length: 0)
}

func usbReqSetConfiguration(_ value: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x00, request: USBRequest.setConfiguration, value: UInt16(value),
                   index: 0, length: 0)
}

func usbReqSetInterface(interface: UInt8, alternate: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x01, request: USBRequest.setInterface, value: UInt16(alternate),
                   index: UInt16(interface), length: 0)
}

/// GET_STATUS (2 bytes) to the device, an interface or an endpoint
/// (recipient = USBRequestType.device / .interface / .endpoint).
func usbReqGetStatus(recipient: UInt8, index: UInt16 = 0) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x80 | (recipient & 0x1F), request: USBRequest.getStatus, value: 0,
                   index: index, length: 2)
}

/// CLEAR_FEATURE(ENDPOINT_HALT) for `endpointAddress` (with the IN bit).
func usbReqClearHalt(endpointAddress: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x02, request: USBRequest.clearFeature, value: USBFeature.endpointHalt,
                   index: UInt16(endpointAddress), length: 0)
}

// MARK: - HID class requests

/// SET_IDLE: `duration` in 4 ms units (0 = report only on change), for
/// `reportID` (0 = all reports).
func usbReqHIDSetIdle(interface: UInt8, duration: UInt8 = 0, reportID: UInt8 = 0) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x21, request: USBRequest.hidSetIdle,
                   value: UInt16(duration) << 8 | UInt16(reportID), index: UInt16(interface), length: 0)
}

/// SET_PROTOCOL: boot (true, 0) or report (false, 1) protocol.
func usbReqHIDSetProtocol(interface: UInt8, boot: Bool) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x21, request: USBRequest.hidSetProtocol, value: boot ? 0 : 1,
                   index: UInt16(interface), length: 0)
}

/// HID report types for GET_REPORT / SET_REPORT.
enum HIDReportType {
    static let input: UInt8 = 1
    static let output: UInt8 = 2
    static let feature: UInt8 = 3
}

/// SET_REPORT (e.g. the keyboard LED output report: type 2, id 0, 1 byte).
func usbReqHIDSetReport(interface: UInt8, type: UInt8 = HIDReportType.output, reportID: UInt8 = 0,
                        length: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x21, request: USBRequest.hidSetReport,
                   value: UInt16(type) << 8 | UInt16(reportID), index: UInt16(interface), length: length)
}

func usbReqHIDGetReport(interface: UInt8, type: UInt8 = HIDReportType.input, reportID: UInt8 = 0,
                        length: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0xA1, request: USBRequest.hidGetReport,
                   value: UInt16(type) << 8 | UInt16(reportID), index: UInt16(interface), length: length)
}

// MARK: - Hub class requests

/// Hub and port feature selectors (USB 2.0 table 11-17, USB 3.2 table 10-9).
enum USBHubFeature {
    static let cHubLocalPower: UInt16 = 0
    static let cHubOverCurrent: UInt16 = 1
    static let portConnection: UInt16 = 0
    static let portEnable: UInt16 = 1
    static let portSuspend: UInt16 = 2
    static let portOverCurrent: UInt16 = 3
    static let portReset: UInt16 = 4
    static let portLinkState: UInt16 = 5
    static let portPower: UInt16 = 8
    static let portLowSpeed: UInt16 = 9
    static let cPortConnection: UInt16 = 16
    static let cPortEnable: UInt16 = 17
    static let cPortSuspend: UInt16 = 18
    static let cPortOverCurrent: UInt16 = 19
    static let cPortReset: UInt16 = 20
    static let portTest: UInt16 = 21
    static let portIndicator: UInt16 = 22
    static let portU1Timeout: UInt16 = 23
    static let portU2Timeout: UInt16 = 24
    static let cPortLinkState: UInt16 = 25
    static let cPortConfigError: UInt16 = 26
    static let portRemoteWakeMask: UInt16 = 27
    static let bhPortReset: UInt16 = 28
    static let cBHPortReset: UInt16 = 29
}

/// GET_DESCRIPTOR(HUB): USB 2 (type 0x29) or SuperSpeed (type 0x2A).
func usbReqHubGetDescriptor(superSpeed: Bool = false, length: UInt16 = 71) -> USBSetupPacket {
    let type = superSpeed ? USBDescType.superSpeedHub : USBDescType.hub
    return USBSetupPacket(requestType: 0xA0, request: USBRequest.getDescriptor,
                          value: UInt16(type) << 8, index: 0, length: length)
}

/// GET_STATUS for the hub itself (4 bytes: wHubStatus, wHubChange).
func usbReqHubGetStatus() -> USBSetupPacket {
    USBSetupPacket(requestType: 0xA0, request: USBRequest.getStatus, value: 0, index: 0, length: 4)
}

/// GET_STATUS for a port (4 bytes: wPortStatus, wPortChange); ports from 1.
func usbReqHubGetPortStatus(port: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0xA3, request: USBRequest.getStatus, value: 0, index: UInt16(port), length: 4)
}

/// SET_FEATURE on a port (PORT_POWER, PORT_RESET, BH_PORT_RESET, ...).
/// `selector` goes in the high byte of wIndex (PORT_TEST, PORT_INDICATOR,
/// U1/U2 timeouts, link state).
func usbReqHubSetPortFeature(port: UInt8, feature: UInt16, selector: UInt8 = 0) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x23, request: USBRequest.setFeature, value: feature,
                   index: UInt16(selector) << 8 | UInt16(port), length: 0)
}

/// CLEAR_FEATURE on a port (C_PORT_CONNECTION, C_PORT_RESET, PORT_ENABLE, ...).
func usbReqHubClearPortFeature(port: UInt8, feature: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x23, request: USBRequest.clearFeature, value: feature,
                   index: UInt16(port), length: 0)
}

func usbReqHubClearHubFeature(feature: UInt16) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x20, request: USBRequest.clearFeature, value: feature, index: 0, length: 0)
}

/// SET_HUB_DEPTH (SuperSpeed hubs, before any port request): `depth` is
/// the hub's tier below the root hub, 0 for a hub on a root port.
func usbReqHubSetDepth(_ depth: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x20, request: USBRequest.hubSetDepth, value: UInt16(depth), index: 0, length: 0)
}

// MARK: - Bulk-Only Mass Storage class requests

/// Bulk-Only Mass Storage Reset (then CLEAR_FEATURE(HALT) on both bulk
/// endpoints).
func usbReqBOTReset(interface: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0x21, request: USBRequest.botReset, value: 0, index: UInt16(interface), length: 0)
}

/// Get Max LUN (1 byte; a STALL means a single LUN 0).
func usbReqBOTGetMaxLUN(interface: UInt8) -> USBSetupPacket {
    USBSetupPacket(requestType: 0xA1, request: USBRequest.botGetMaxLUN, value: 0, index: UInt16(interface), length: 1)
}
