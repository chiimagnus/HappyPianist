import CoreMIDI

/// Recoverable device-communication facts. Consumers choose how to present or log them.
public enum MIDIIOIssue: Equatable, Sendable {
    case midi2PortUnavailable
    case connectSourceFailed(status: OSStatus)
    case createMIDI2PortFailed(status: OSStatus)
    case refreshSourcesFailed(reason: String)
    case streamOverflow(protocolName: String)
    case protocolMismatch(messageType: String, expected: Int32, actual: Int32)
    case flushFailed(status: OSStatus)
    case routeFlushFailed(status: OSStatus)
    case sendFailed(status: OSStatus)
}
