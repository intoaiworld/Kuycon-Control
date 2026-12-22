import SwiftUI

extension Control {
    var symbol: String {
        switch self {
        case .brightness: "sun.max.fill"
        case .contrast: "circle.lefthalf.filled"
        case .sharpness: "scope"
        case .mode: "thermometer.medium"
        default: "circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .brightness: .orange
        case .contrast: .indigo
        case .sharpness: .teal
        case .red: .red
        case .green: .green
        case .blue: .blue
        case .mode: .orange
        }
    }
}

struct Adjustment: View {
    let model: PanelModel
    let key: Control
    private var current: Int { model.value(key) ?? 0 }
    private var enabled: Bool {
        model.canAdjust && model.value(key) != nil && (!key.isGain || model.values.customColor)
    }

    var body: some View {
        VStack(spacing: key.isGain ? 2 : 5) {
            HStack(spacing: 8) {
                Image(systemName: key.symbol)
                    .font(.system(size: key.isGain ? 10 : 16, weight: .medium))
                    .foregroundStyle(key.tint).frame(width: 18)
                Text(key.title).font(.system(size: 14, weight: .medium))
                Spacer()
                HStack(spacing: 0) {
                    step(-1)
                    Text(model.value(key) == nil ? "–" : String(current))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit().frame(width: 36)
                        .accessibilityLabel("\(key.title)数值")
                    step(1)
                }
                .background(.primary.opacity(0.055), in: Capsule())
            }
            let binding = Binding(get: { Double(current) }, set: { new in
                let n = Int(new.rounded())
                if enabled && current != n { model.change(key, n) }
            })
            Group {
                if key == .sharpness {
                    Slider(value: binding, in: 0...4, step: 1)
                } else {
                    Slider(value: binding, in: 0...100)
                }
            }
                .tint(key.isGain ? key.tint : .blue)
                .accessibilityLabel(key.title)
                .accessibilityValue("\(current)，上限 \(key.limit)")
                .accessibilityIdentifier("slider-\(key.rawValue)")
                .help("\(key.title)  0–\(key.limit)")
        }
        .disabled(!enabled)
    }

    private func step(_ amount: Int) -> some View {
        let description = (amount > 0 ? "增加" : "降低") + key.title
        return Button {
            model.change(key, current + amount)
        } label: {
            Image(systemName: amount > 0 ? "plus" : "minus")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description)
        .help(description)
        .disabled(!key.accepts(current + amount) || model.value(key) == nil)
    }
}

struct PictureControls: View {
    let model: PanelModel
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Control.picture, id: \.self) { key in
                Adjustment(model: model, key: key).frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 3)
    }
}

struct ColorControls: View {
    let model: PanelModel
    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Image(systemName: "thermometer.medium").foregroundStyle(.orange).frame(width: 18)
                Text("色温").font(.system(size: 14, weight: .medium))
                Spacer()
                Picker("色温", selection: Binding(get: { model.values[.mode] ?? -1 },
                                                 set: { model.temperature($0) })) {
                    if model.values[.mode] == nil { Text("不可用").tag(-1) }
                    ForEach(Temperature.allCases, id: \.rawValue) { p in Text(p.title).tag(p.rawValue) }
                }
                .labelsHidden().fixedSize()
                .disabled(model.busy || !model.canAdjust || model.values[.mode] == nil)
            }
            Divider().padding(.vertical, 2)
            ForEach(Control.colors, id: \.self) { key in
                Adjustment(model: model, key: key).frame(maxHeight: .infinity)
            }
            Text(model.values.customColor ? "数值越大，对应颜色越强" : "将色温切换为「自定义」后可调节三色")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

struct PresetsView: View {
    let model: PanelModel
    @State private var deleting: UUID?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let initial = model.library.initial {
                    row(name: "初始设置", settings: initial, id: nil)
                }
                if model.library.presets.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "bookmark").font(.system(size: 24)).foregroundStyle(.secondary)
                        Text("还没有自定义预设").font(.system(size: 14, weight: .medium))
                        Text("调好画面和色彩后，点下方「保存预设」。")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 38)
                }
                ForEach(model.library.presets) { preset in
                    row(name: preset.name, settings: preset.values, id: preset.id)
                }
            }
            .padding(.horizontal, 13)
        }
    }
    @ViewBuilder private func row(name: String, settings: Values, id: UUID?) -> some View {
        let selected = model.values.matches(settings)
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            .accessibilityLabel("与当前设置相同")
                    }
                }
                Text(settings.summary).font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.82)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let id, deleting == id {
                Button("取消") { deleting = nil }.controlSize(.small)
                Button("删除", role: .destructive) { model.remove(id); deleting = nil }
                    .controlSize(.small)
            } else {
                Button("应用") { model.apply(settings) }
                    .controlSize(.small).disabled(model.busy || !model.online)
                    .accessibilityLabel("应用\(name)")
                if let id {
                    Button { deleting = id } label: {
                        Image(systemName: "trash").frame(width: 22, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("删除预设").accessibilityLabel("删除\(name)")
                }
            }
        }
        .frame(height: 62)
        Divider()
    }
}

struct SavePresetView: View {
    let model: PanelModel
    let dismiss: (Bool) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    private func save() {
        if model.save(name) { dismiss(true) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保存当前设置").font(.headline)
            Text(model.values.summary).font(.system(size: 12)).foregroundStyle(.secondary)
            TextField("预设名称，例如「夜间阅读」", text: $name)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .focused($focused).onSubmit { save() }
            Text(!name.isEmpty && !model.uniqueName(name)
                 ? "请用 1 到 24 个字，名称不能重复。" : "预设仅保存在这台 Mac 上。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss(false) }.keyboardShortcut(.cancelAction)
                Button("保存") { save() }.keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave || !model.uniqueName(name))
            }
        }.padding(18).onAppear { focused = true }
    }
}
