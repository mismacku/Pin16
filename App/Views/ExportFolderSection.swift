import OBDCore
import SwiftUI
import UniformTypeIdentifiers

/// The section of Settings that chooses the folder recordings are copied to.
struct ExportFolderSection: View {
    @EnvironmentObject private var exportFolder: ExportFolderStore

    @State private var isChoosing = false

    private var chooseTitle: String {
        exportFolder.folderName == nil ? "Choose a folder" : "Choose another folder"
    }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Text("Folder")
                Spacer(minLength: 8)
                Text(exportFolder.folderName ?? "None chosen")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Color.secondary)
            }
            .frame(minHeight: 44)
            .id(SettingsAnchor.export)

            Text(exportFolder.status.text)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(exportFolder.status.isProblem ? Color.red : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

            Button(chooseTitle) {
                isChoosing = true
            }
            .frame(minHeight: 44)
            .fileImporter(
                isPresented: $isChoosing,
                allowedContentTypes: [UTType.folder],
                allowsMultipleSelection: false
            ) { (result: Result<[URL], Error>) in
                exportFolder.choose(result)
            }

            if exportFolder.folderName != nil {
                Button("Stop copying") {
                    exportFolder.forget()
                }
                .frame(minHeight: 44)
            }
        } header: {
            Text("Copies")
        } footer: {
            Text("Each finished recording is copied to this folder with its GPS track, marks and summary. Choose a folder in iCloud Drive to have them on your other devices. Deleting a recording in Pin16 leaves its copy, and stopping deletes nothing.")
        }
    }
}
