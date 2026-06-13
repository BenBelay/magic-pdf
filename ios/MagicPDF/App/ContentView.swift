import SwiftUI
import UniformTypeIdentifiers

private let defaultBackendURLString = "https://actinographic-nicolle-antagonistically.ngrok-free.dev"
private let legacyLocalBackendURLString = "http://127.0.0.1:8787"

struct ContentView: View {
    @StateObject private var workspace = WorkspaceDocument()
    @AppStorage("backendURLString") private var backendURLString = defaultBackendURLString
    @State private var isImporterPresented = false
    @State private var isSettingsPresented = false

    private var backendURL: URL {
        URL(string: backendURLString) ?? URL(string: defaultBackendURLString)!
    }

    var body: some View {
        NavigationStack {
            Group {
                if let pdfURL = workspace.pdfURL {
                    PDFWorkspaceView(
                        pdfURL: pdfURL,
                        workspace: workspace,
                        api: MagicPDFAPI(baseURL: backendURL)
                    )
                } else {
                    EmptyWorkspaceView {
                        isImporterPresented = true
                    }
                }
            }
            .navigationTitle("Magic PDF")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isSettingsPresented = true
                    } label: {
                        Label("Backend Settings", systemImage: "gearshape")
                    }

                    Button {
                        isImporterPresented = true
                    } label: {
                        Label("Open PDF", systemImage: "doc.badge.plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $isImporterPresented,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                guard let url = try? result.get().first else {
                    return
                }

                    workspace.openPDF(at: url)
            }
            .sheet(isPresented: $isSettingsPresented) {
                BackendSettingsView(backendURLString: $backendURLString)
            }
            .onAppear {
                migrateLegacyBackendURLIfNeeded()
            }
        }
    }

    private func migrateLegacyBackendURLIfNeeded() {
        guard backendURLString == legacyLocalBackendURLString else {
            return
        }

        backendURLString = defaultBackendURLString
        print("[MagicPDF] migrated backend URL from \(legacyLocalBackendURLString) to \(defaultBackendURLString)")
    }
}

private struct BackendSettingsView: View {
    @Binding var backendURLString: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Backend URL", text: $backendURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } footer: {
                    Text("Current ngrok URL: \(defaultBackendURLString). For a physical iPad, do not use 127.0.0.1 unless the backend is running on the iPad itself.")
                }
            }
            .navigationTitle("Backend")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct EmptyWorkspaceView: View {
    let openPDF: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "pencil.and.scribble")
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(.blue)

            Text("Open a PDF")
                .font(.title2.weight(.semibold))

            Button(action: openPDF) {
                Label("Choose PDF", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}
