import Darwin
import os

/// The memory that iOS counts against this process, in MB of 1,048,576 bytes.
public struct Memory: Equatable, Sendable {
  public var used: Double
  public var peak: Double
  /// What is left until iOS ends the process. Nil where no limit is known: in the simulator and on the Mac.
  public var left: Double?
  /// What lies on the Neural Engine. iOS does not count it, and only so the speech model fits into a keyboard.
  public var neuralEngine: Double

  public var limit: Double? { left.map { used + $0 } }

  @Sendable public static func now() -> Memory {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return Memory(
      used: Double(info.phys_footprint) / mb, peak: Double(info.ledger_phys_footprint_peak) / mb, left: available(),
      neuralEngine: Double(info.ledger_tag_neural_nofootprint) / mb)
  }

  private static let mb = 1_048_576.0

  private static func available() -> Double? {
    #if os(iOS) && !targetEnvironment(simulator)
      Double(os_proc_available_memory()) / mb  // zero means that the limit is reached
    #else
      nil
    #endif
  }
}
