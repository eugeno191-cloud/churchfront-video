import SwiftUI

// What Cue Live uses from macOS 13 and 14, with stand-ins for a build that also opens on
// macOS 12 (MACOS12=1 ./build.sh share). Newer Macs always take the first branch.

extension View {
    /// onChange with the old and the new value (macOS 14).
    @ViewBuilder
    func onChanged<V: Equatable>(of value: V, _ action: @escaping (V, V) -> Void) -> some View {
        if #available(macOS 14, *) { onChange(of: value, action) }
        else { modifier(ChangeWatcher(value: value, action: action)) }
    }

    /// Where a click landed, in this view (macOS 13).
    @ViewBuilder
    func onClick(_ action: @escaping (CGPoint) -> Void) -> some View {
        if #available(macOS 13, *) { onTapGesture(coordinateSpace: .local, perform: action) }
        else { gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onEnded { action($0.startLocation) }) }
    }

    /// Letter spacing on any view (macOS 13). Only looks: without it, labels sit a little tighter.
    @ViewBuilder
    func letterSpacing(_ amount: CGFloat) -> some View {
        if #available(macOS 13, *) { tracking(amount) } else { self }
    }
}

private struct ChangeWatcher<V: Equatable>: ViewModifier {
    let value: V
    let action: (V, V) -> Void
    @available(macOS, deprecated: 14)
    func body(content: Content) -> some View {
        content.onChange(of: value) { [value] new in action(value, new) }
    }
}

extension Scene {
    /// The size a window first opens at (macOS 13). Before that it opens at its smallest size.
    func opensAt(width: CGFloat, height: CGFloat) -> some Scene {
        if #available(macOS 13, *) { return defaultSize(width: width, height: height) } else { return self }
    }
}

/// A menu that shows exactly the label it's given. macOS 12 can only draw plain text or a
/// picture in a menu, so there the label is drawn as usual with a clear menu of the same size over it.
struct PlainMenu<Content: View, Label: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Label

    var body: some View {
        if #available(macOS 13, *) {
            Menu(content: content, label: label).menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        } else {
            label().overlay(GeometryReader { g in
                Menu(content: content) { Image(nsImage: Self.clear(g.size)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .frame(width: g.size.width, height: g.size.height)
            })
        }
    }

    private static func clear(_ size: CGSize) -> NSImage {
        NSImage(size: NSSize(width: max(1, size.width), height: max(1, size.height)), flipped: false) { _ in true }
    }
}
