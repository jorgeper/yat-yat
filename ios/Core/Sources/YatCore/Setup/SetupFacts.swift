/// What Yat Yat needs, in the order in which the setup asks for it. The model comes before the keyboard, because its
/// download goes on while somebody is in the Settings app.
public enum SetupStep: String, CaseIterable, Sendable { case microphone, model, keyboard }

/// What is true right now. Nothing here is remembered from a tap.
public struct SetupFacts: Equatable, Sendable {
  public var microphone = false
  /// All files of the chosen model are there.
  public var model = false
  /// Nil when iOS does not show the list of keyboards.
  public var keyboardOn: Bool?
  /// Our keyboard itself has said so, since the setup was started.
  public var fullAccess = false
  /// Our keyboard has loaded the model, in these versions of Yat Yat and iOS. The first time takes about a minute.
  public var modelWorks = false

  public init(
    microphone: Bool = false, model: Bool = false, keyboardOn: Bool? = false, fullAccess: Bool = false, modelWorks: Bool = false
  ) {
    (self.microphone, self.model, self.keyboardOn) = (microphone, model, keyboardOn)
    (self.fullAccess, self.modelWorks) = (fullAccess, modelWorks)
  }

  public func has(_ step: SetupStep) -> Bool {
    switch step {
    case .microphone: microphone
    case .model: model
    case .keyboard: keyboardOn != false && fullAccess
    }
  }

  public var isComplete: Bool { SetupStep.allCases.allSatisfy(has) }

  /// iOS has to prepare the model, and it does that only for a keyboard that can be used.
  public var isModelWaiting: Bool { model && !modelWorks && has(.keyboard) }

  /// After the setup: what is certainly broken. Full Access that was taken away cannot be seen from here.
  public var lost: SetupStep? {
    !microphone ? .microphone : keyboardOn == false ? .keyboard : !model || isModelWaiting ? .model : nil
  }
}

/// The screens of the setup. Nobody has to find a way through them.
public enum SetupScreen: String, Sendable {
  /// All that Yat Yat needs, and one button for the next part of it.
  case list
  /// A text field with our keyboard. When everything is there, the setup comes here by itself.
  case tryIt
  /// After an update, iOS has to get the model ready again, and nobody can dictate before that. So this screen opens by
  /// itself, and goes away when it is done.
  case update

  /// When the app starts. Nil: its pages.
  public init?(isFinished: Bool, _ facts: SetupFacts) {
    if isFinished, !facts.isModelWaiting { return nil }
    self = isFinished ? .update : facts.isComplete ? .tryIt : .list
  }

  /// When a fact has changed. The way from the list to the field is not in here, so that everybody sees the last check mark.
  public func after(_ facts: SetupFacts) -> SetupScreen? {
    switch self {
    case .list: .list
    case .tryIt: facts.isComplete ? .tryIt : .list
    case .update: facts.isModelWaiting ? .update : nil
    }
  }
}
