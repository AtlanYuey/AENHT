import SwiftUI
import UIKit

/// The time and the battery over the pages (Display › Show Clock and
/// Battery), where the status bar was: together on the right, or on both
/// sides of a camera at the top.
struct ReaderClock: View {
    /// The screen's.
    let width: CGFloat

    @State private var battery: Int?

    var body: some View {
        GeometryReader { geometry in
            let top = max(geometry.safeAreaInsets.top, geometry.frame(in: .global).minY)
            let sides = max(18, geometry.safeAreaInsets.leading, geometry.safeAreaInsets.trailing)
            let split = top > 34 && UIDevice.current.userInterfaceIdiom == .phone
            TimelineView(.everyMinute) { context in
                HStack(spacing: 7) {
                    capsule(Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()), alone: split)
                    if split { Spacer(minLength: 0) }
                    if let battery { capsule(Text(verbatim: "\(battery)%"), alone: split) }
                }
                .padding(.horizontal, split ? 0 : 8)
                .padding(.vertical, split ? 0 : 2)
                .background { if !split { Capsule().fill(.black.opacity(0.45)) } }
                .accessibilityElement(children: .combine)
                .onChange(of: context.date, initial: true) { readBattery() }
            }
            .frame(width: max(0, width - 2 * sides), height: max(top, 28), alignment: .trailing)
            .offset(x: sides - geometry.frame(in: .global).minX, y: -geometry.frame(in: .global).minY)
        }
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in readBattery() }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            readBattery()
        }
        .onDisappear { UIDevice.current.isBatteryMonitoringEnabled = false }
    }

    private func capsule(_ text: Text, alone: Bool) -> some View {
        text
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .padding(.horizontal, alone ? 8 : 0)
            .padding(.vertical, alone ? 2 : 0)
            .background { if alone { Capsule().fill(.black.opacity(0.45)) } }
    }

    private func readBattery() {
        let level = UIDevice.current.batteryLevel
        battery = level >= 0 ? Int((level * 100).rounded()) : nil
    }
}
