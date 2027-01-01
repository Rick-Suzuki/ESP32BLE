import Foundation

enum FunctionKeyDisplayMode: CaseIterable, Equatable {
    case left
    case right
    case last
    case both
    case all

    init?(persistedValue: String) {
        switch persistedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "left", "left cmd":
            self = .left
        case "right", "right text":
            self = .right
        case "last", "last txt", "last text":
            self = .last
        case "both", "both text", "both texts":
            self = .both
        case "all", "show all":
            self = .all
        default:
            return nil
        }
    }

    func next(hasThreeFormEntries: Bool = true) -> Self {
        guard hasThreeFormEntries else {
            switch self {
            case .left:
                return .right
            case .right:
                return .last
            case .last:
                return .all
            case .all, .both:
                return .left
            }
        }

        switch self {
        case .left:
            return .right
        case .right:
            return .last
        case .last:
            return .left
        case .both:
            return .left
        case .all:
            return .left
        }
    }

    var persistedValue: String {
        switch self {
        case .left:
            return "left cmd"
        case .right:
            return "right text"
        case .last:
            return "last text"
        case .both:
            return "both texts"
        case .all:
            return "show all"
        }
    }

    var title: String {
        switch self {
        case .left:
            return "Command"
        case .right:
            return "Button"
        case .last:
            return "Btn Text"
        case .both:
            return "All"
        case .all:
            return "Show All"
        }
    }

    func title(hasThreeFormEntries: Bool, isPad: Bool) -> String {
        guard hasThreeFormEntries else {
            switch self {
            case .left:
                return isPad ? "command" : "cmd"
            case .right:
                return isPad ? "button" : "btn"
            case .last:
                return "btn txt"
            case .both:
                return "Button"
            case .all:
                return "show all"
            }
        }

        switch self {
        case .left:
            return isPad ? "command" : "cmd"
        case .right:
            return "Button first"
        case .last:
            return "Button second"
        case .both:
            return "Button"
        case .all:
            return "show all"
        }
    }

    func normalized(hasThreeFormEntries: Bool) -> Self {
        if hasThreeFormEntries {
            switch self {
            case .both, .all:
                return .right
            default:
                return self
            }
        }

        switch self {
        case .left, .right:
            return self
        case .last:
            return .last
        case .both:
            return .right
        case .all:
            return .all
        }
    }
}
