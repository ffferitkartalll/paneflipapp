import SwiftUI

/// The first-run / permission-missing screen. Continue stays disabled until everything is granted.
struct PermissionsView: View {
    let model: PermissionsModel
    let onContinue: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("PaneFlip cannot start yet").font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text("PaneFlip needs everything below. This window updates as soon as a permission is granted.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                ForEach(model.items) { item in
                    PermissionRow(item: item,
                                  onGrant: { model.request(item.permission) },
                                  onOpenSettings: { model.openSystemSettings(for: item.permission) })
                }
            }

            HStack {
                Button("Quit", action: onQuit)
                Spacer()
                Button("Continue", action: onContinue)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.allGranted)
            }
        }
        .padding(24)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)   // the window is as tall as its text needs
    }
}
