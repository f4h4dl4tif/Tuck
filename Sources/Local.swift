import SwiftUI

/// Drop-in stand-in for `@State`. The SDK's `@State` is a macro whose plugin ships only with Xcode,
/// so this lets Tuck build with just the Command Line Tools.
@propertyWrapper
struct Local<T>: DynamicProperty {
    final class Box: ObservableObject {
        @Published var value: T
        init(_ v: T) { value = v }
    }

    @StateObject private var box: Box

    init(wrappedValue: T) { _box = StateObject(wrappedValue: Box(wrappedValue)) }

    var wrappedValue: T {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    var projectedValue: Binding<T> {
        let b = box
        return Binding(get: { b.value }, set: { b.value = $0 })
    }
}
