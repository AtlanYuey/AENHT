import Shared
import SwiftUI

/// How the sync folder is doing, at the top of the screen for a moment.
struct FolderSyncBanner: View {
    @State private var service = FolderSyncService.shared

    var body: some View {
        ZStack {
            if let notice = service.notice {
                HStack(spacing: 8) {
                    icon(notice.kind)
                    Text(text(notice)).font(.footnote)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 20)
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: service.notice)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func icon(_ kind: FolderNoticeKind) -> some View {
        if kind == FolderNoticeKind.synced {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else if kind == FolderNoticeKind.failed {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func text(_ notice: FolderNotice) -> String {
        if notice.kind == FolderNoticeKind.synced {
            guard let device = notice.device else { return String(localized: "Synced") }
            let time = Date(timeIntervalSince1970: Double(notice.updatedAt) / 1000).formatted(.relative(presentation: .named))
            return String(localized: "Synced") + " · \(device) · \(time)"
        }
        if notice.kind == FolderNoticeKind.waiting { return String(localized: "The other device's progress hasn't arrived yet.") }
        if notice.kind == FolderNoticeKind.failed { return String(localized: "Sync failed. See Me › Sync Folder.") }
        return String(localized: "Syncing…")
    }
}
