import SwiftUI
import AppKit
import UniformTypeIdentifiers
import HarborDesign

/// Turns any picture the user picks into a small square PNG, so it syncs to the phone cheaply.
enum IconImport {
    static func png(from url: URL, side: Int = 160) -> Data? {
        guard let src = NSImage(contentsOf: url), src.size.width > 0 else { return nil }
        let s = min(src.size.width, src.size.height)
        let crop = NSRect(x: (src.size.width - s) / 2, y: (src.size.height - s) / 2, width: s, height: s)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current?.imageInterpolation = .high
        src.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: crop, operation: .copy, fraction: 1)
        return rep.representation(using: .png, properties: [:])
    }
}

/// Rename an app and give it an icon. Drop a picture on the tile or choose a file.
struct EditAppSheet: View {
    @ObservedObject var model: AppModel
    let project: Project
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var file: URL?
    @State private var reset = false
    @State private var preview: Data?
    init(model: AppModel, project: Project) { self.model = model; self.project = project; _name = State(initialValue: project.name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit app").font(HarborFont.display(22)).foregroundStyle(HarborColor.text)
            HStack(spacing: 16) {
                Group {
                    if let preview, let img = NSImage(data: preview) { Image(nsImage: img).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 72 * HarborRadius.tile, style: .continuous)) }
                    else if reset { AppIconTile(id: project.id, symbol: project.card.symbol, size: 72, custom: false) }
                    else { AppIconTile(id: project.id, symbol: project.card.symbol, size: 72) }
                }
                .onDrop(of: [.fileURL], isTargeted: nil) { items in
                    items.first?.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { d, _ in
                        if let d = d as? Data, let u = URL(dataRepresentation: d, relativeTo: nil) { DispatchQueue.main.async { pick(u) } }
                    }; return true
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Button("Choose icon…") { choose() }; Button("Use default") { reset = true; file = nil; preview = nil }.disabled(file == nil && AppIconStore.shared.data[project.id] == nil) }
                    Text("PNG, JPG or ICNS. It is cropped square and also appears on your iPhone.").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("NAME").font(HarborFont.mono(10.5)).foregroundStyle(HarborColor.textSecondary)
                TextField("App name", text: $name).textFieldStyle(.roundedBorder).onSubmit(save)
                Text("Only changes how Harbor shows it. The folder keeps its name.").font(.system(size: 11.5)).foregroundStyle(HarborColor.textSecondary)
            }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(24).frame(width: 440)
    }
    private func pick(_ u: URL) { file = u; reset = false; preview = IconImport.png(from: u) }
    private func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.png, .jpeg, .icns, .image]; p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { pick(u) }
    }
    private func save() { model.editApp(project.id, name: name, iconFile: file, resetIcon: reset); dismiss() }
}

