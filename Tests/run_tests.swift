import Foundation

@main
struct TestRunner {
    static func main() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("KlasorEylemimTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        // Test files
        try Data("pdf".utf8).write(to: tempDir.appendingPathComponent("rapor.pdf"))
        try Data("png".utf8).write(to: tempDir.appendingPathComponent("ekran.png"))
        try Data("-----BEGIN PRIVATE KEY-----\nabc".utf8).write(to: tempDir.appendingPathComponent("sunucu.key"))
        try Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]).write(to: tempDir.appendingPathComponent("sunum.key"))
        try Data("hidden".utf8).write(to: tempDir.appendingPathComponent(".gizli"))
        try Data("lock".utf8).write(to: tempDir.appendingPathComponent("~$belge.docx"))
        try Data("partial".utf8).write(to: tempDir.appendingPathComponent("indirme.crdownload"))
        try Data("unknown".utf8).write(to: tempDir.appendingPathComponent("garip.xyz"))

        let fixedDate = Date(timeIntervalSince1970: 1_767_225_600) // fixed timestamp
        let result = OrganizerEngine.organize(
            folderURL: tempDir,
            rules: FolderRule.defaults,
            appendTimestamp: true,
            now: fixedDate
        )

        assert(result.movedCount == 5, "Expected 5 moved, got \(result.movedCount)")
        assert(result.skippedCount == 3, "Expected 3 skipped, got \(result.skippedCount)")
        assert(result.errorCount == 0, "Expected 0 errors, got \(result.errorCount)")

        // Verify .key conflict resolution
        let sertifikaFiles = (try? fm.contentsOfDirectory(atPath: tempDir.appendingPathComponent("Sertifika").path)) ?? []
        let sunumFiles = (try? fm.contentsOfDirectory(atPath: tempDir.appendingPathComponent("Sunum").path)) ?? []
        assert(sertifikaFiles.contains { $0.hasPrefix("sunucu_") && $0.hasSuffix(".key") }, "Private key should go to Sertifika")
        assert(sunumFiles.contains { $0.hasPrefix("sunum_") && $0.hasSuffix(".key") }, "Keynote file should go to Sunum")

        // Verify skipped files remained in root
        assert(fm.fileExists(atPath: tempDir.appendingPathComponent(".gizli").path))
        assert(fm.fileExists(atPath: tempDir.appendingPathComponent("~$belge.docx").path))
        assert(fm.fileExists(atPath: tempDir.appendingPathComponent("indirme.crdownload").path))

        // Verify collision numbering within same minute
        try Data("pdf2".utf8).write(to: tempDir.appendingPathComponent("rapor.pdf"))
        let result2 = OrganizerEngine.organize(
            folderURL: tempDir,
            rules: FolderRule.defaults,
            appendTimestamp: true,
            now: fixedDate
        )
        assert(result2.movedCount == 1)
        let pdfFiles = (try? fm.contentsOfDirectory(atPath: tempDir.appendingPathComponent("PDF").path)) ?? []
        assert(pdfFiles.count == 2, "Expected 2 PDFs with collision suffix, got \(pdfFiles)")

        // Verify undo
        guard let batch = result.batch else { fatalError("Expected batch") }
        let undoResult = OrganizerEngine.undo(batch: batch)
        assert(undoResult.restored == 5, "Expected 5 restored, got \(undoResult.restored)")
        assert(fm.fileExists(atPath: tempDir.appendingPathComponent("rapor.pdf").path))

        // Verify folder name sanitization
        assert(OrganizerEngine.sanitizeFolderName("../kacis") == "Diğer")
        assert(OrganizerEngine.sanitizeFolderName("  .gizli ") == "gizli")
        assert(OrganizerEngine.sanitizeFolderName("A/B") == "A-B")
        assert(OrganizerEngine.sanitizeFolderName("   ") == "Diğer")

        let unsafeRule = [FolderRule(folderName: "../disari", extensions: ["foo"])]
        let unsafeTarget = OrganizerEngine.resolveFolderName(
            for: tempDir.appendingPathComponent("ornek.foo"),
            rules: unsafeRule
        )
        assert(unsafeTarget == "Diğer", "Unsafe rule folder name must fall back to Diğer")

        // Verify SHA-256 parsing and hashing
        let sampleHash = UpdateChecker.sha256Hex(of: Data("merhaba".utf8))
        assert(sampleHash.count == 64)
        assert(UpdateChecker.parseSHA256(from: "\(sampleHash)  app.zip\n") == sampleHash)
        assert(UpdateChecker.parseSHA256(from: "bozuk-veri") == nil)

        // Verify version comparison
        assert(UpdateChecker.isVersion("1.1.0", newerThan: "1.0.0"))
        assert(UpdateChecker.isVersion("1.0.1", newerThan: "1.0.0"))
        assert(UpdateChecker.isVersion("1.0.1.1", newerThan: "1.0.1"))
        assert(!UpdateChecker.isVersion("1.0.1", newerThan: "1.0.1.1"))
        assert(!UpdateChecker.isVersion("1.0.0", newerThan: "1.0.0"))
        assert(!UpdateChecker.isVersion("0.9.9", newerThan: "1.0.0"))

        // Verify backward-compatible settings decoding without selectedIcon
        let legacyJSON = """
        {
          "rules": [],
          "appendTimestamp": true,
          "autoOrganizeEnabled": false,
          "targetFolderPaths": ["/tmp"],
          "hasCompletedOnboarding": true,
          "githubRepo": "sezgintoptas/klasor-eylemim"
        }
        """
        let decodedSettings = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        assert(decodedSettings.selectedIcon == "🍒", "Legacy settings should default to cherry icon")

        // Verify fruit icon catalog size and uniqueness
        let symbols = FruitIconOption.catalog.map(\.symbol)
        assert(symbols.count == 18 && Set(symbols).count == 18, "Expected 18 unique fruit icons")

        print("ALL_TESTS_PASSED")
    }
}
