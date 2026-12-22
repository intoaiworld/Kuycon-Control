import SwiftUI

enum Tab: String, CaseIterable {
    case picture = "画面", color = "色彩", display = "显示", automatic = "自动", presets = "预设"
}

struct Panel: View {
    let model: PanelModel
    @State var tab: Tab = .picture
    @State var naming = false
    @State var pending: InputSource?
    @State var editPlan: LightSchedule?
    private var plan: LightSchedule { editPlan ?? model.schedule.settings }
    private var planDirty: Bool { plan != model.schedule.settings }
    private var locked: Bool { naming || pending != nil || model.video.active }
    @Environment(\.colorScheme) private var scheme

    private var screenInfo: String {
        guard model.online else { return model.busy ? "正在连接" : "未连接" }
        guard let output = model.video.active ? model.video.draft : model.video.info?.current else { return "已连接" }
        let rate = VideoMode.hz(output.mode.milliHz)
        return output.hdr == true ? "已连接 · 4K · \(rate) · HDR" : "已连接  ·  4K  ·  \(rate)"
    }

    var body: some View {
        VStack(spacing: 13) {
            header
            HStack(spacing: 2) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        Text(item.rawValue).font(.system(size: 13, weight: tab == item ? .semibold : .medium))
                            .frame(maxWidth: .infinity).frame(height: 28)
                            .background {
                                if tab == item {
                                    Capsule().fill(scheme == .light ? Color.white : Color(white: 0.34))
                                        .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                }
                            }.contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(3).background(.primary.opacity(0.07), in: Capsule()).disabled(locked)
            Group {
                if model.video.active {
                    DisplayTrial(video: model.video)
                } else if let pending {
                    InputConfirmation(target: pending, current: model.input)
                } else if tab == .display {
                    DisplayControls(model: model, pending: $pending)
                } else if tab == .automatic {
                    AutomaticControls(plan: Binding(get: { plan }, set: { editPlan = $0 }),
                                      login: model.login, planUnavailable: model.invalidPlanFile)
                } else if naming {
                    SavePresetView(model: model) { saved in
                        naming = false
                        if saved { tab = .presets }
                    }
                } else if tab == .presets {
                    PresetsView(model: model)
                } else if !model.online {
                    disconnected
                } else if tab == .picture {
                    PictureControls(model: model)
                } else {
                    ColorControls(model: model)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 249)
            .background(scheme == .light ? Color.white.opacity(0.66) : Color.white.opacity(0.075),
                        in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(.primary.opacity(0.065), lineWidth: 0.7))
            actions
                .controlSize(.large).disabled(naming)
            footer
        }
        .padding(.horizontal, 17).padding(.top, 17).padding(.bottom, 13)
        .frame(width: 368)
        .background(scheme == .light ? Color(red: 0.945, green: 0.954, blue: 0.972).opacity(0.88)
                                     : Color(red: 0.103, green: 0.112, blue: 0.14).opacity(0.87))
        .onDisappear { naming = false; pending = nil }
        .onChange(of: model.input) { _, _ in pending = nil }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let icon = NSImage(named: "Monitor") {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 57, height: 45).accessibilityHidden(true)
            } else {
                Image(systemName: "display").font(.system(size: 34))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Kuycon P27D").font(.system(size: 18, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(model.online ? .green : .secondary).frame(width: 7, height: 7)
                    Text(screenInfo).font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 0)
            Button { model.refresh() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .medium))
                    .frame(width: 30, height: 30).background(.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain).disabled(model.busy || locked).help("重新读取显示器设置")
            .accessibilityLabel("刷新")
        }
        .padding(.horizontal, 3)
    }

    private var disconnected: some View {
        VStack(spacing: 12) {
            if model.busy && model.video.countdown == 0 {
                ProgressView().controlSize(.small)
                Text("正在读取显示器设置…").foregroundStyle(.secondary)
            } else {
                Image(systemName: "display.trianglebadge.exclamationmark").font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("无法读取 Kuycon P27D").font(.headline)
                Text("请检查视频线，确保只连接一台 P27D，\n并在显示器上选择这台 Mac。")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).lineSpacing(3)
                Button("重新连接") { model.refresh() }
            }
        }
    }

    private func action(_ name: String, _ icon: String, _ body: @escaping () -> Void) -> some View {
        Button(action: body) {
            Label(name, systemImage: icon).lineLimit(1).frame(maxWidth: .infinity)
        }
    }
    @ViewBuilder private var actions: some View {
        let video = model.video
        HStack(spacing: 10) {
            if video.active {
                action("立即还原", "arrow.uturn.backward") { video.restore() }
                    .disabled(video.countdown == 0)
                action("保留设置", "checkmark") { video.keep() }
                    .buttonStyle(.borderedProminent).tint(.blue)
                    .disabled(video.countdown == 0)
            } else if let source = pending {
                action("取消", "xmark") { pending = nil }
                action("确认切换", "cable.connector") {
                    if let current = model.input { model.switchInput(from: current, to: source) }
                    pending = nil
                }.buttonStyle(.borderedProminent).tint(.orange)
                    .disabled(model.busy || model.input == nil)
            } else if tab == .display {
                action("撤销更改", "arrow.uturn.backward") { video.reset() }.disabled(!video.dirty)
                action("试用设置", "display") { video.preview() }
                    .buttonStyle(.borderedProminent).tint(.blue)
                    .disabled(!video.dirty || model.busy || !model.online)
            } else if tab == .automatic {
                action("撤销更改", "arrow.uturn.backward") { editPlan = nil }.disabled(!planDirty)
                if model.planWarning != nil && !planDirty && model.hasPendingPlan {
                    action("重新应用", "arrow.clockwise") { model.retrySchedule() }
                        .buttonStyle(.borderedProminent).tint(.blue).disabled(model.busy)
                } else {
                    action(plan.enabled && !model.schedule.settings.enabled ? "保存并启用" :
                           (!plan.enabled && model.schedule.settings.enabled ? "保存并关闭" : "保存计划"), "checkmark") {
                        if model.saveSchedule(plan) { editPlan = nil }
                    }
                    .buttonStyle(.borderedProminent).tint(.blue)
                    .disabled(model.busy || !planDirty || !plan.valid || model.invalidPlanFile || (plan.enabled && !model.canAdjust))
                }
            } else {
                action("恢复初始", "arrow.counterclockwise") {
                    if let initial = model.library.initial { model.apply(initial) }
                }
                .disabled(!model.online || model.library.initial == nil || model.busy)
                .help("恢复第一次打开应用时的画面与色彩设置")
                action("保存预设", "bookmark.fill") { naming = true }
                    .buttonStyle(.borderedProminent).tint(.blue).disabled(!model.canSave)
            }
        }
    }

    private var footerText: String {
        if pending != nil { return "确认前不会切换输入源" }
        if tab == .display, let feedback = model.video.title { return feedback }
        if tab == .automatic {
            if model.login.failure != nil { return "登录项更改未生效，请检查系统设置" }
            if model.login.needsApproval { return "请在系统设置中允许登录时启动" }
            if model.invalidPlanFile { return "计划文件异常，原文件已保留" }
            if !plan.valid { return "白天和夜间的开始时间不能相同" }
            if let warning = model.planWarning { return warning }
            if model.busy && model.video.countdown == 0 { return model.status }
            if !model.online && plan.enabled { return "请先连接显示器" }
            if planDirty { return plan.enabled ? "保存后立即应用当前时段的设置" : "保存后不会自动调整亮度" }
            if !plan.enabled {
                if model.schedule.beforeWarm != nil { return "已关闭，重连后还原色温" }
                return model.login.enabled ? "登录自启已开启  ·  按时调节已关闭" : "自动调节已关闭"
            }
            let night = plan.phase(at: model.now()).night
            let brightness = night ? plan.night.brightness : plan.day.brightness
            let manual = model.value(.brightness).map { $0 != brightness } ?? false
            let current = manual ? "已手调亮度" : (night ? "夜间生效中" : "白天生效中")
            let next = night ? "\(plan.day.label) 切换到白天" : "\(plan.night.label) 切换到夜间"
            return "\(current)  ·  \(next)"
        }
        return model.status
    }

    private var showWarning: Bool {
        if pending != nil { return true }
        if tab == .display && model.video.failed { return true }
        if tab == .automatic {
            return !plan.valid || model.invalidPlanFile || model.planWarning != nil ||
                   model.login.needsApproval || model.login.failure != nil
        }
        return model.hasError
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if model.busy && model.video.countdown == 0 {
                ProgressView().controlSize(.mini).frame(width: 14)
            } else {
                Image(systemName: showWarning ? "exclamationmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(showWarning ? Color.orange : .secondary)
            }
            Text(footerText).lineLimit(1).minimumScaleFactor(0.85)
            Spacer()
            Button("退出应用") { NSApp.terminate(nil) }
                .buttonStyle(.plain).disabled(!model.canClose).help("退出 Kuycon Control")
        }
        .padding(.horizontal, 4)
        .frame(height: 18)
        .font(.system(size: 12)).foregroundStyle(.secondary)
    }
}
