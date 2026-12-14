import Foundation

// The rules of the setup, after src/lib/onboarding.ts and src/lib/wizardNav.ts of Yat Yat (MIT, Copyright (c) 2026 Jorge Pereira).

/// One screen each, in this order. One screen is one gate, and a gate opens only for a checked fact.
public enum SetupStep: String, CaseIterable, Codable, Sendable { case welcome, microphone, keyboard, model, tryIt }

/// What is true right now. Nothing here is remembered from a tap.
public struct SetupFacts: Equatable, Sendable {
  public var microphone = false
  /// Nil when iOS does not show the list of keyboards.
  public var keyboardOn: Bool?
  /// Our keyboard itself has said so, since `confirmFrom`.
  public var fullAccess = false
  /// All files of the chosen model are there.
  public var model = false
  /// Our keyboard has loaded it, in these versions of Yat Yat and iOS. The first time takes minutes.
  public var modelWorks = false

  public init(
    microphone: Bool = false, keyboardOn: Bool? = false, fullAccess: Bool = false, model: Bool = false, modelWorks: Bool = false
  ) {
    (self.microphone, self.keyboardOn, self.fullAccess) = (microphone, keyboardOn, fullAccess)
    (self.model, self.modelWorks) = (model, modelWorks)
  }

  /// iOS has to prepare the model, and it does that only for a keyboard that can be used.
  public var isModelWaiting: Bool { model && !modelWorks && keyboardOn != false && fullAccess }

  /// `skips`: what the person does later, or vouches for. iOS does not document where some of these facts come from, so
  /// none of them may lock somebody in.
  public func isMet(_ step: SetupStep, _ skips: Set<SetupStep>) -> Bool {
    switch step {
    case .welcome: microphone || keyboardOn == true || fullAccess || model || !skips.isEmpty
    case .microphone: microphone || skips.contains(step)
    case .keyboard: keyboardOn != false && fullAccess || skips.contains(step)
    case .model: model && !isModelWaiting || skips.contains(step)
    case .tryIt: false  // always the last one, and only its button ends the setup
    }
  }

  /// The first step that is not met. Everything up to here can be visited, nothing behind it.
  public func frontier(_ skips: Set<SetupStep>) -> SetupStep { SetupStep.allCases.first { !isMet($0, skips) }! }

  /// After the setup: what is certainly broken. Full Access that was taken away cannot be seen from here.
  public var lost: SetupStep? {
    !microphone ? .microphone : keyboardOn == false ? .keyboard : !model || isModelWaiting ? .model : nil
  }
}

/// Where the person is, and where they may go.
public struct SetupWalk: Equatable, Sendable {
  public private(set) var step: SetupStep
  public private(set) var facts: SetupFacts
  public private(set) var skips: Set<SetupStep>

  public init(_ facts: SetupFacts, skips: Set<SetupStep> = [], fromTheTop: Bool = false) {
    (self.facts, self.skips) = (facts, skips)
    step = fromTheTop ? .welcome : facts.frontier(skips)
  }

  public var frontier: SetupStep { facts.frontier(skips) }
  public var isMet: Bool { facts.isMet(step, skips) }
  /// The step was done before and is only looked at again.
  public var isReview: Bool { place(step) < place(frontier) }
  public var back: SetupStep? { place(step) > 0 ? SetupStep.allCases[place(step) - 1] : nil }
  public var next: SetupStep? { step == .tryIt ? nil : SetupStep.allCases[place(step) + 1] }
  /// "Jump to where I left off", only when Continue would not lead there anyway.
  public var jump: SetupStep? { next.flatMap { isReview && place(frontier) > place($0) ? frontier : nil } }
  public func canGo(to step: SetupStep) -> Bool { place(step) <= place(frontier) }

  /// Moves on by itself only when the gate on screen has just opened, never away from a step that was open before.
  public mutating func update(_ facts: SetupFacts) {
    let wasMet = isMet
    self.facts = facts
    if !wasMet, isMet { step = frontier }
  }

  /// Back, a dot, or the jump.
  public mutating func go(to step: SetupStep) { if canGo(to: step) { self.step = step } }
  /// Only the welcome asks for nothing.
  public mutating func goOn() { if isMet || step == .welcome, let next { step = next } }
  /// "I'll do this later", or "I allowed Full Access".
  public mutating func skip() {
    skips.insert(step)
    step = frontier
  }
  /// A row with Fix on the last screen, or the banner. It may lie behind the frontier.
  public mutating func fix(_ step: SetupStep) {
    skips.remove(step)
    self.step = step
  }

  private func place(_ step: SetupStep) -> Int { SetupStep.allCases.firstIndex(of: step)! }
}

/// What the app shows when it starts.
public enum SetupStart: Equatable, Sendable {
  /// After an update, iOS has to get the model ready again, and nobody can dictate before that. So this one screen opens
  /// without a tap, and goes away when it is done.
  case app, setup, gettingReady

  public init(isComplete: Bool, _ facts: SetupFacts) {
    self = !isComplete ? .setup : facts.isModelWaiting ? .gettingReady : .app
  }
}
