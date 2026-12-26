import SwiftUI
import UniformTypeIdentifiers

nonisolated struct HabitoBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let content = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = content
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupSection: View {
    @Environment(AccountSyncCoordinator.self) private var accountSync
    @Environment(RemindersCoordinator.self) private var reminders

    @State private var isExporting = false
    @State private var exportDocument = HabitoBackupDocument(data: Data())
    @State private var exportFilename = "habito-backup.habito.json"

    @State private var isImporting = false
    @State private var pendingImportData: Data?
    @State private var isChoosingImportMode = false
    @State private var isConfirmingReplace = false

    private static let exportFailedMessage = "Could not export backup. Please try again."
    private static let importReadFailedMessage = "Could not read the selected backup file."
    private static let importNotFileMessage = "Selected item is not a valid backup file."
    private static let importTooLargeMessage = "Backup file is too large to import (maximum 50 MB)."
    private static let importFailedMessage = "Could not import backup. Please try again."

    private var displayedError: String? {
        if let backupError = accountSync.backupErrorMessage, !backupError.isEmpty {
            return backupError
        }
        return nil
    }

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: HabitoSpacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(.habitAmber))
                    .accessibilityHidden(true)
                Text("Backups are exported as unencrypted plaintext JSON containing your habits, notes, and history. Store exported files securely.")
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, HabitoSpacing.xs)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.backup.warning")

            Button {
                prepareExport()
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    Image(systemName: "square.and.arrow.up")
                        .accessibilityHidden(true)
                    Text("Export Backup")
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .disabled(accountSync.isBusy)
            .accessibilityIdentifier("settings.backup.export")

            Button {
                accountSync.backupErrorMessage = nil
                isImporting = true
            } label: {
                HStack(spacing: HabitoSpacing.sm) {
                    Image(systemName: "square.and.arrow.down")
                        .accessibilityHidden(true)
                    Text("Import Backup")
                }
                .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .disabled(accountSync.isBusy)
            .accessibilityIdentifier("settings.backup.import")

            if let summary = accountSync.lastBackupSummary, !summary.isEmpty {
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.backup.summary")
            }

            if let displayedError {
                Text(displayedError)
                    .font(.footnote)
                    .foregroundStyle(Color(.habitCoral))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.backup.error")
            }
        } header: {
            Text("Backup")
                .accessibilityIdentifier("settings.backup.section")
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                guard (error as NSError).code != NSUserCancelledError else { return }
                accountSync.backupErrorMessage = Self.exportFailedMessage
            } else {
                accountSync.backupErrorMessage = nil
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json]
        ) { result in
            handleImportFileResult(result)
        }
        .confirmationDialog(
            "Import Backup",
            isPresented: $isChoosingImportMode,
            titleVisibility: .visible
        ) {
            Button("Merge with Existing Data") {
                performImport(mode: .merge)
            }
            .accessibilityIdentifier("settings.backup.import.merge")

            Button("Replace All Local Data", role: .destructive) {
                isConfirmingReplace = true
            }
            .accessibilityIdentifier("settings.backup.import.replace")

            Button("Cancel", role: .cancel) {
                pendingImportData = nil
            }
        } message: {
            Text("Merge keeps your current data and updates records that are newer in the backup. Replace marks local records missing from the backup as deleted.")
        }
        .confirmationDialog(
            "Replace All Local Data?",
            isPresented: $isConfirmingReplace,
            titleVisibility: .visible
        ) {
            Button("Replace Local Data", role: .destructive) {
                performImport(mode: .replace)
            }
            .accessibilityIdentifier("settings.backup.import.replace.confirm")

            Button("Cancel", role: .cancel) {
                pendingImportData = nil
            }
        } message: {
            Text("Any local habits, routines, or check-ins not included in this backup will be removed.")
        }
    }

    private func prepareExport() {
        accountSync.backupErrorMessage = nil
        do {
            let data = try accountSync.exportArchiveData()
            exportDocument = HabitoBackupDocument(data: data)
            exportFilename = "habito-backup-\(DayKey.dayKey(for: Date()).rawValue).habito.json"
            isExporting = true
        } catch {
            if accountSync.backupErrorMessage == nil {
                accountSync.backupErrorMessage = Self.exportFailedMessage
            }
        }
    }

    private func handleImportFileResult(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError { return }
            pendingImportData = nil
            accountSync.backupErrorMessage = Self.importReadFailedMessage
        case .success(let url):
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else {
                    pendingImportData = nil
                    accountSync.backupErrorMessage = Self.importNotFileMessage
                    return
                }
                if let fileSize = values.fileSize, fileSize > ExportArchiveLimits.maxArchiveBytes {
                    pendingImportData = nil
                    accountSync.backupErrorMessage = Self.importTooLargeMessage
                    return
                }
                let data = try Data(contentsOf: url)
                guard data.count <= ExportArchiveLimits.maxArchiveBytes else {
                    pendingImportData = nil
                    accountSync.backupErrorMessage = Self.importTooLargeMessage
                    return
                }
                pendingImportData = data
                accountSync.backupErrorMessage = nil
                isChoosingImportMode = true
            } catch {
                pendingImportData = nil
                accountSync.backupErrorMessage = Self.importReadFailedMessage
            }
        }
    }

    private func performImport(mode: ImportMode) {
        guard let data = pendingImportData else { return }
        pendingImportData = nil
        do {
            _ = try accountSync.importArchive(data: data, mode: mode)
            accountSync.backupErrorMessage = nil
            Task { await reminders.reconcile() }
        } catch {
            if accountSync.backupErrorMessage == nil {
                accountSync.backupErrorMessage = Self.importFailedMessage
            }
        }
    }
}
