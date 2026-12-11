import SwiftUI

// Shared screen and sheet chrome, so every screen has the same header and
// every sheet closes the same way.
//
// Screens (tabs and full-screen views): put `ScreenHeader` at the top.
//   - leading: a back/close button only when the screen can be left
//     (`ScreenHeader.backButton`), otherwise nothing
//   - trailing: at most one control, usually a `Menu` with an "ellipsis.circle"
//     label (`ScreenHeader.menuLabel`) or a single icon button
//
// Sheets: wrap the content in `.appSheet(title:)`. That gives a NavigationStack
// with an inline title, a "Cancel" button on the left, and an optional primary
// action on the right (e.g. "Save", "Done").

struct ScreenHeader<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    /// Leading and trailing slots share one fixed width so the title is
    /// always centred, whatever (or nothing) sits on either side.
    private static var sideWidth: CGFloat { 88 }

    var body: some View {
        HStack(spacing: 0) {
            // The HStack + Spacer keeps the slot in the layout even when
            // `leading` is EmptyView (a frame on EmptyView takes no space).
            HStack(spacing: 0) {
                leading()
                Spacer(minLength: 0)
            }
            .frame(width: Self.sideWidth, height: 44, alignment: .leading)

            VStack(spacing: 2) {
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                }
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                trailing()
            }
            .frame(width: Self.sideWidth, height: 44, alignment: .trailing)
        }
        .frame(minHeight: 44)
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
        // Opaque, so scrolled content never shows through the header.
        .background(AppTheme.background.ignoresSafeArea(edges: .top))
    }
}

extension ScreenHeader where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: trailing)
    }
}

extension ScreenHeader where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

enum HeaderControls {
    /// Round back button used by every screen that can be left.
    static func backButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.08))
                .clipShape(Circle())
        }
        .accessibilityLabel("Back")
    }

    /// Label for the one "more actions" menu a screen may have.
    static var menuLabel: some View {
        Image(systemName: "ellipsis.circle")
            .font(.title3)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("More")
    }
}

// MARK: - Sheets

private struct AppSheetModifier: ViewModifier {
    let title: String
    let actionTitle: String?
    let actionEnabled: Bool
    let action: (() -> Void)?
    let cancelTitle: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(cancelTitle) { dismiss() }
                        .foregroundStyle(AppTheme.textSecondary)
                }
                if let actionTitle, let action {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(actionTitle, action: action)
                            .fontWeight(.bold)
                            .foregroundStyle(actionEnabled ? AppTheme.accent : AppTheme.textSecondary.opacity(0.5))
                            .disabled(!actionEnabled)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

extension View {
    /// Standard sheet chrome: inline title, Cancel on the left, optional
    /// primary action on the right. Use `cancelTitle: "Done"` for sheets
    /// that only show information.
    func appSheet(
        title: String,
        cancelTitle: String = "Cancel",
        actionTitle: String? = nil,
        actionEnabled: Bool = true,
        action: (() -> Void)? = nil
    ) -> some View {
        modifier(AppSheetModifier(title: title, actionTitle: actionTitle, actionEnabled: actionEnabled, action: action, cancelTitle: cancelTitle))
    }
}
