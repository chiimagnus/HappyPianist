import Diagnostics
import MIDIIO

public extension DiagnosticsReporting {
    /// Preserve product-owned diagnostic policy for native MIDI communication facts.
    func recordMIDIIOIssue(_ issue: MIDIIOIssue) {
        let severity: DiagnosticSeverity
        let stage: String
        let summary: String
        let reason: String
        switch issue {
        case .midi2PortUnavailable:
            (severity, stage, summary, reason) = (.warning, "coreMIDI.inputSubscribe", "MIDI 2.0 端点改用 MIDI 1.0 端口", "midi2PortUnavailable")
        case let .connectSourceFailed(status):
            (severity, stage, summary, reason) = (.error, "coreMIDI.connectSource", "连接 MIDI 输入源失败", "status=\(status)")
        case let .createMIDI2PortFailed(status):
            (severity, stage, summary, reason) = (.warning, "coreMIDI.createMIDI2Port", "MIDI 2.0 端口创建失败，将只使用 MIDI 1.0", "status=\(status)")
        case let .refreshSourcesFailed(error):
            (severity, stage, summary, reason) = (.error, "coreMIDI.refreshSources", "自动刷新 MIDI 输入源失败", error)
        case let .streamOverflow(protocolName):
            (severity, stage, summary, reason) = (.error, "coreMIDI.streamOverflow", "MIDI 输入流溢出，已发送全通道复位", "protocol=\(protocolName)")
        case let .protocolMismatch(messageType, expected, actual):
            (severity, stage, summary, reason) = (.warning, "coreMIDI.protocolMismatch", "检测到 MIDI 协议不匹配", "messageType=\(messageType), expected=\(expected), actual=\(actual)")
        case let .flushFailed(status):
            (severity, stage, summary, reason) = (.error, "coreMIDI.flush", "取消 CoreMIDI 未来事件失败", "status=\(status)")
        case let .routeFlushFailed(status):
            (severity, stage, summary, reason) = (.error, "coreMIDI.routeFlush", "MIDI route 变化时取消未来事件失败", "status=\(status)")
        case let .sendFailed(status):
            (severity, stage, summary, reason) = (.error, "coreMIDI.send", "发送 MIDI 消息失败", "status=\(status)")
        }
        recordSystem(severity: severity, category: .midi, stage: stage, summary: summary, reason: reason)
    }
}
