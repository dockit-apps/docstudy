import SwiftUI

/// Drop-in for `@State`.
///
/// In the macOS 27 SDK `@State` is a macro whose plugin (`SwiftUIMacros`) only ships with
/// full Xcode, so it fails to build with just the Command Line Tools. This wrapper stores a
/// plain `State` value instead. Once Xcode is installed, `@ViewState` can be replaced by `@State`.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private let storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
