import SwiftUI

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    /// 共有シートを閉じたときに呼ぶ。共有先と、共有し終えたか（キャンセルなら false）
    var onComplete: (@MainActor (UIActivity.ActivityType?, Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        let onComplete = onComplete
        controller.completionWithItemsHandler = { activityType, completed, _, _ in
            // UIKit はメインスレッドで呼ぶ
            MainActor.assumeIsolated {
                onComplete?(activityType, completed)
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
