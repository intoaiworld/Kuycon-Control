import SwiftUI

private struct RowTitle: View {
    let icon: String
    let tint: Color
    let title: String
    init(_ icon: String, _ tint: Color, _ title: String) {
        self.icon = icon
        self.tint = tint
        self.title = title
    }
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint).frame(width: 19).accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .medium))
        }
    }
}

struct DisplayControls: View {
    let model: PanelModel
    @Binding var pending: InputSource?
    private var video: VideoController { model.video }

    var body: some View {
        VStack(spacing: 0) {
            if let status = video.info, let selection = video.draft {
                HStack {
                    RowTitle("rectangle.inset.filled", .blue, "桌面大小")
                    Spacer()
                    Picker("桌面大小", selection: Binding(get: { selection.mode.size }, set: { video.select(size: $0) })) {
                        ForEach(status.sizes, id: \.self) { size in
                            Text(size.title).tag(size)
                        }
                    }.labelsHidden().fixedSize().accessibilityIdentifier("desktop")
                        .help("选择界面看起来的分辨率。数值越大，能放下的内容越多。")
                }.frame(height: 46)
                Divider()
                HStack {
                    RowTitle("arrow.triangle.2.circlepath", .teal, "刷新率")
                    Spacer()
                    Picker("刷新率", selection: Binding(get: { selection.mode.milliHz }, set: { video.select(rate: $0) })) {
                        ForEach(status.rates(for: selection.mode.size), id: \.self) { r in
                            Text(VideoMode.hz(r)).tag(r)
                        }
                    }.labelsHidden().fixedSize().accessibilityIdentifier("frequency")
                }.frame(height: 46)
                Divider()
                HStack {
                    RowTitle("sun.max.fill", .orange, "高动态范围 HDR")
                    Spacer()
                    if let hdr = selection.hdr {
                        Toggle("HDR", isOn: Binding(get: { hdr }, set: { video.select(hdr: $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .accessibilityIdentifier("hdr")
                    } else {
                        Text("当前不可用").font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(height: 46)
            } else {
                Text("无法读取显示模式，请确认已关闭镜像显示，并只连接一台 P27D。")
                    .font(.callout).foregroundStyle(.secondary).frame(height: 139)
            }
            Divider()
            HStack {
                RowTitle("cable.connector", .indigo, "输入源")
                Spacer()
                if let input = model.input {
                    Menu {
                        ForEach(InputSource.allCases, id: \.rawValue) { source in
                            Button(source.title + (source == input ? "（当前）" : "")) {
                                if source != input { pending = source }
                            }.disabled(source == input)
                        }
                    } label: {
                        Text(input.title)
                    }.fixedSize().accessibilityLabel("输入源").accessibilityIdentifier("input-source")
                        .disabled(model.busy || video.dirty || !model.online)
                        .help("USB-C 也可能显示为 DP。选择后需要再次确认。")
                } else {
                    Text("未识别").foregroundStyle(.secondary).font(.caption)
                }
            }.frame(height: 46)
            Text(video.dirty ? "点「试用设置」后，15 秒内未确认将自动还原。" :
                    "切换输入源需另行确认。USB-C 可能显示为 DP。")
                .font(.system(size: 11.5)).foregroundStyle(video.dirty ? Color.blue : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .frame(height: 37, alignment: .leading)
        }.padding(.horizontal, 16)
    }
}

struct DisplayTrial: View {
    let video: VideoController
    var body: some View {
        VStack(spacing: 12) {
            if video.countdown > 0 {
                ZStack {
                    Circle().stroke(.blue.opacity(0.13), lineWidth: 4)
                    Circle().trim(from: 0, to: CGFloat(video.countdown)/15)
                        .stroke(.blue, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(video.countdown)").font(.system(size: 24, weight: .semibold, design: .rounded))
                }.frame(width: 56, height: 56).padding(.bottom, 2)
                Text("保留新的显示设置？").font(.system(size: 16, weight: .semibold))
                Text(video.draft?.summary ?? "").font(.system(size: 13)).monospacedDigit()
                Text("未确认会自动还原，不影响已保存的预设。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
                Text(video.operation ?? "正在检查显示设置…").foregroundStyle(.secondary)
            }
        }
    }
}

struct InputConfirmation: View {
    let target: InputSource
    let current: InputSource?
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 29)).foregroundStyle(.orange)
            Text("切换到 \(target.title)？").font(.system(size: 17, weight: .semibold))
            Text("切换后可能看不到 Mac 画面，无法自动切回。\n请先备好遥控器，并确认另一台设备已连接。")
                .font(.system(size: 12.5)).lineSpacing(4).multilineTextAlignment(.center)
            Text("当前输入源  \(current?.title ?? "未知")").font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 13).padding(.vertical, 6)
                .background(.primary.opacity(0.06), in: Capsule())
        }
    }
}

struct AutomaticControls: View {
    @Binding var plan: LightSchedule
    let login: LoginItem
    let planUnavailable: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    RowTitle("clock.fill", .blue, "按时调节")
                    Spacer()
                    Toggle("按时调节", isOn: $plan.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .accessibilityIdentifier("schedule-enabled")
                }.frame(height: 37)
                Divider()
                PeriodRow(name: "白天", night: false, rule: $plan.day)
                Divider()
                PeriodRow(name: "夜间", night: true, rule: $plan.night)
                Divider()
                HStack(spacing: 8) {
                    Toggle("夜间暖色", isOn: $plan.warmNight).toggleStyle(.checkbox)
                        .accessibilityIdentifier("warm-night")
                    Spacer()
                    Text(plan.warmNight ? "白天还原色温" : "只调亮度，不改色温")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }.frame(height: 34)
            }.disabled(planUnavailable)
            Divider()
            HStack(spacing: 8) {
                RowTitle("menubar.rectangle", .teal, "登录时启动")
                Spacer()
                if login.needsApproval || login.failure != nil {
                    Button(login.needsApproval ? "打开系统设置" : "检查登录项") { login.openSettings() }
                        .buttonStyle(.link).font(.system(size: 12))
                        .help(login.failure ?? "请在系统设置中允许本应用登录时启动")
                } else {
                    Text("只显示顶栏图标").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Toggle("登录时启动", isOn: Binding(get: { login.enabled }, set: { login.setEnabled($0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .accessibilityIdentifier("start-at-login")
                    .help("开关立即生效。登录 Mac 后在顶栏运行，不弹出面板。")
            }.frame(height: 39)
        }.padding(.horizontal, 16)
            .onAppear { login.refresh() }
    }
}

private struct PeriodRow: View {
    let name: String
    let night: Bool
    @Binding var rule: LightPeriod
    private var time: Binding<Date> {
        // Use a DST-free reference day. The stored value is local wall-clock
        // minutes; it must not shift when the person travels to another zone.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = Date(timeIntervalSince1970: 946684800)
        return Binding(get: { base.addingTimeInterval(Double(rule.minute * 60)) },
                       set: { new in rule.minute = cal.component(.hour, from: new)*60 + cal.component(.minute, from: new) })
    }
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                RowTitle(night ? "moon.fill" : "sun.max.fill", night ? .indigo : .orange, name)
                DatePicker(name + "开始时间", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field).fixedSize()
                    .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .accessibilityIdentifier(night ? "night-time" : "day-time")
                Spacer()
                Text("亮度").foregroundStyle(.secondary).font(.system(size: 12))
                Text(String(rule.brightness)).font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit().frame(width: 28, alignment: .trailing)
                Stepper(name + "亮度", value: $rule.brightness, in: 0...100)
                    .labelsHidden().controlSize(.small).fixedSize()
            }
            Slider(value: Binding(get: { Double(rule.brightness) },
                                  set: { rule.brightness = Int($0.rounded()) }), in: 0...100)
                .tint(night ? .indigo : .blue)
                .accessibilityLabel(name + "亮度")
                .accessibilityValue(String(rule.brightness))
        }.frame(height: 63)
    }
}
