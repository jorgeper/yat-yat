import Darwin
import Foundation

/// Which phone and which system this is, as Apple names them: "iPhone18,1" and "Version 27.2 (Build 24B91)".
public enum Device {
  public static var values: [String: Events.Value] {
    [
      "device": .text(simulated.map { "\($0) simulator" } ?? machine),
      "system": .text(system),
      "build": .text(build),
    ]
  }

  public static var isDuo: Bool { (simulated ?? machine) == "iPhone19,4" }
  public static var system: String { ProcessInfo.processInfo.operatingSystemVersionString }
  /// script/device gives every installation another one.
  public static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

  private static var simulated: String? { ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] }
  private static var machine: String {
    var size = 0
    sysctlbyname("hw.machine", nil, &size, nil, 0)
    var bytes = [UInt8](repeating: 0, count: size)
    sysctlbyname("hw.machine", &bytes, &size, nil, 0)
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
  }
}
