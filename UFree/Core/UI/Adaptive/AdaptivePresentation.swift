//
//  AdaptivePresentation.swift
//  UFree
//

import SwiftUI

/// Presents content as a popover on regular width, sheet on compact.
/// Prefer size class over device idiom so iPhone landscape, Stage Manager, and Designed-for-iPad Mac share one path.
struct AdaptiveSheetModifier<Item: Identifiable, SheetContent: View>: ViewModifier {
    @Binding var item: Item?
    let content: (Item) -> SheetContent

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content
                .sheet(item: $item) { value in
                    self.content(value)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                        .presentationSizing(.form)
                }
        } else {
            content
                .sheet(item: $item) { value in
                    self.content(value)
                        .presentationDetents([.medium, .large])
                }
        }
    }
}

/// Bool-driven variant of adaptive sheet/popover presentation.
struct AdaptiveBoolPresentationModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    var detents: Set<PresentationDetent>
    let content: () -> SheetContent

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content
                .sheet(isPresented: $isPresented) {
                    self.content()
                        .presentationDetents(detents)
                        .presentationDragIndicator(.visible)
                        .presentationSizing(.form)
                }
        } else {
            content
                .sheet(isPresented: $isPresented) {
                    self.content()
                        .presentationDetents(detents)
                }
        }
    }
}

/// Notification inbox: full-height page sheet on regular width; medium/large on compact.
struct AdaptiveNotificationCenterPresentationModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        Group {
            if horizontalSizeClass == .regular {
                content
                    .presentationDetents([.large])
                    .presentationSizing(.page)
            } else {
                content
                    .presentationDetents([.medium, .large])
            }
        }
        .presentationDragIndicator(.visible)
    }
}

extension View {
    func adaptiveNotificationCenterPresentation() -> some View {
        modifier(AdaptiveNotificationCenterPresentationModifier())
    }

    func adaptiveSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        modifier(AdaptiveSheetModifier(item: item, content: content))
    }

    func adaptiveSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        detents: Set<PresentationDetent> = [.medium, .large],
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        modifier(AdaptiveBoolPresentationModifier(isPresented: isPresented, detents: detents, content: content))
    }
}
