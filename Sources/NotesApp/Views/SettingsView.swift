import SwiftUI

struct SettingsView: View {
    @Bindable var store: VaultStore
    @Environment(\.colorScheme) private var systemColorScheme

    private var effectiveScheme: ColorScheme {
        store.themeMode.preferredColorScheme ?? systemColorScheme
    }

    var body: some View {
        TabView {
            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintpalette")
                }

            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
        }
        .frame(width: 480, height: 360)
        .preferredColorScheme(store.themeMode.preferredColorScheme)
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        Form {
            Section("Theme") {
                HStack(spacing: 10) {
                    ForEach(AppThemeStyle.allCases) { style in
                        themeCard(for: style)
                    }
                }
                .padding(.vertical, 4)

                Picker("Appearance", selection: $store.themeMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Editor") {
                HStack(spacing: 10) {
                    Text("Text Size")
                    Slider(value: $store.editorZoom, in: 0.8...1.5, step: 0.05)
                        .accessibilityLabel("Text Size")
                        .accessibilityValue("\(Int(round(store.editorZoom * 100)))%")
                    Text("\(Int(round(store.editorZoom * 100)))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                    Button("Reset") {
                        store.editorZoom = 1.0
                    }
                    .disabled(abs(store.editorZoom - 1.0) < 0.01)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func themeCard(for style: AppThemeStyle) -> some View {
        let preview = Palette.resolve(style: style, scheme: effectiveScheme)
        let isSelected = store.themeStyle == style

        return Button {
            store.themeStyle = style
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // Mini app chrome preview
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.accent)
                            .frame(width: 24, height: 4)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.inkMuted.opacity(0.45))
                            .frame(width: 18, height: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.inkMuted.opacity(0.3))
                            .frame(width: 22, height: 3)
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .frame(width: 38, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .background(preview.sidebar)

                    Rectangle()
                        .fill(preview.hairline)
                        .frame(width: 1)

                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.inkPrimary.opacity(0.85))
                            .frame(width: 44, height: 5)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.inkSecondary.opacity(0.45))
                            .frame(maxWidth: .infinity, maxHeight: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(preview.inkSecondary.opacity(0.35))
                            .frame(width: 56, height: 3)
                        Spacer(minLength: 0)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(preview.canvas)
                }
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isSelected ? preview.accent : preview.hairline, lineWidth: isSelected ? 2 : 1)
                )

                Text(style.displayName)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Layout") {
                Toggle("3-Pane View (Folders, Notes, Editor)", isOn: Binding(
                    get: { store.isThreePaneVisible },
                    set: { enabled in
                        if enabled != store.isThreePaneVisible {
                            store.toggleThreePaneLayout()
                        }
                    }
                ))

                Picker("3-Pane Note List Sort", selection: $store.noteListSortOrder) {
                    ForEach(NoteListSortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .disabled(!store.isThreePaneVisible)
            }

            Section("Vault") {
                LabeledContent("Location") {
                    Text(store.vaultURL.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                HStack {
                    Button("Open Vault Folder…") {
                        store.openVaultFolderPanel()
                    }
                    Button("Reload Vault Index") {
                        store.editorController.flushSave { flushed in
                            guard flushed, store.flushPendingSave() else {
                                store.showToast("Could not flush unsaved edits before reloading.")
                                return
                            }
                            store.reloadVault()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
