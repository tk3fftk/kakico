import AppKit
import SwiftUI

enum LabPreferences {
    static let visibilityKey = "showExperimentalLab"
}

struct LabMenu: View {
    let controller: CanvasController
    @AppStorage(LabPreferences.visibilityKey) private var showsLab = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if showsLab {
            Menu {
                Section("Lab (Experimental)") {
                    Button(Tool.backgroundTransparency.label) {
                        controller.tool = .backgroundTransparency
                    }
                    Divider()
                    Button("Copy PNG as Base64") {
                        copyPNG(as: .base64)
                    }
                    Button("Copy PNG as Data URL") {
                        copyPNG(as: .dataURL)
                    }
                }
            } label: {
                tileIcon("flask", tint: MiroTheme.textSecondary(scheme),
                         iconSize: 16, tile: 36, yOffset: 1)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(MiroTileButtonStyle())
            .frame(width: 36, height: 36)
            .accessibilityLabel("Lab (Experimental)")
            .help("Lab (Experimental)")
        }
    }

    private enum PNGTextFormat { case base64, dataURL }

    private func copyPNG(
        as format: PNGTextFormat,
        clipboard: NSPasteboard = .general
    ) {
        guard let png = ExportService.pngData(controller) else { NSSound.beep(); return }
        let base64 = png.base64EncodedString()
        let text = format == .dataURL ? "data:image/png;base64," + base64 : base64
        clipboard.clearContents()
        guard clipboard.setString(text, forType: .string) else { NSSound.beep(); return }
        controller.flashToast(format == .dataURL ? "Copied PNG as Data URL" : "Copied PNG as Base64")
    }
}
