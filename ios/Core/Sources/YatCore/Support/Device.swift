import Darwin
import Foundation

/// Which phone and which system this is, as Apple names them: "iPhone18,1" and "Version 27.2 (Build 24B91)".
public enum Device {
  public static var values: [String: Events.Value] {
    [
      "device": .text(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"].map { "\($0) simulator" } ?? machine),
      "system": .text(ProcessInfo.processInfo.operatingSystemVersionString),
      "build": .text(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""),
    ]
  }

  private static var machine: String {
    var size = 0
    sysctlbyname("hw.machine", nil, &size, nil, 0)
    var bytes = [UInt8](repeating: 0, count: size)
    sysctlbyname("hw.machine", &bytes, &size, nil, 0)
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
  }
}
