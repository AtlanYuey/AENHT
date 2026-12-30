import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension View {
    /// The Files picker, giving [action] copies of the files picked (not
    /// called when it is cancelled). Unlike `fileImporter`, it also works
    /// in a copy of the app signed for another id. The copies are removed after [action].
    func fileCopyImporter(isPresented: Binding<Bool>, types: [UTType], multiple: Bool = false, action: @escaping ([URL]) -> Void) -> some View {
        modifier(FileCopyImporter(isPresented: isPresented, types: types, multiple: multiple, action: action))
    }
}

private struct FileCopyImporter: ViewModifier {
    @Binding var isPresented: Bool
    let types: [UTType]
    let multiple: Bool
    let action: ([URL]) -> Void
    @State private var picked: [URL] = []

    func body(content: Content) -> some View {
        // The files are used once the picker is gone, so an alert about them can show.
        content.sheet(isPresented: $isPresented, onDismiss: use) {
            FileCopyPicker(types: types, multiple: multiple) { picked = $0; isPresented = false }
                .ignoresSafeArea()
        }
    }

    private func use() {
        let files = picked
        picked = []
        guard !files.isEmpty else { return }
        action(files)
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}

private struct FileCopyPicker: UIViewControllerRepresentable {
    let types: [UTType]
    let multiple: Bool
    /// Empty when cancelled.
    let done: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = multiple
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let done: ([URL]) -> Void
        init(done: @escaping ([URL]) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    }
}
