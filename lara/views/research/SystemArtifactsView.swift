//
//  SystemArtifactsView.swift
//  lara
//
//  Pull native iOS artifacts off the device for offline RE: kernelcache,
//  dyld shared cache (+ subcaches), and any on-disk binary by path. Uses the
//  VFS primitive (chunked read) and writes into the app's Documents/Research,
//  from where you can AirDrop / Save to Files via the share sheet.
//

import SwiftUI
import Foundation

private final class CancelBox { var cancelled = false }

private struct ArtifactSpec: Identifiable {
    let id: String
    let name: String
    let note: String
    let candidates: [String]
}

struct SystemArtifactsView: View {
    @EnvironmentObject private var mgr: laramgr

    // Candidate paths are probed at runtime; the first that exists is used.
    // Paths differ by iOS version, so several are listed and the arbitrary-path
    // extractor below covers anything not auto-detected.
    private let specs: [ArtifactSpec] = [
        ArtifactSpec(
            id: "kernelcache",
            name: "Kernelcache",
            note: "Decrypted kernelcache image for static analysis.",
            candidates: [
                "/System/Library/Caches/com.apple.kernelcaches/kernelcache",
                "/System/Library/Caches/com.apple.kernelcaches/kernelcache.release.iphone",
                "/System/Library/Caches/com.apple.kernelcaches/kernelcachefile"
            ]),
        ArtifactSpec(
            id: "dyld_arm64e",
            name: "dyld shared cache (arm64e)",
            note: "Huge (often >1 GB). Subcaches .1/.2/… extract separately below by path.",
            candidates: [
                "/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e",
                "/System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64e",
                "/System/Library/dyld/dyld_shared_cache_arm64e"
            ]),
        ArtifactSpec(
            id: "trustcache",
            name: "Boot trust cache",
            note: "Static trust cache (ad-hoc signed binary hashes).",
            candidates: [
                "/System/Library/Security/OSLaunchPolicyData",
                "/usr/standalone/firmware/FUD/StaticTrustCache.img4"
            ]),
        ArtifactSpec(
            id: "launchd",
            name: "launchd (/sbin/launchd)",
            note: "PID 1 — a common analysis starting point.",
            candidates: ["/sbin/launchd"])
    ]

    @State private var resolved: [String: (path: String, size: Int64)] = [:]
    @State private var probedIDs: Set<String> = []
    @State private var probing = false
    @State private var busyID: String?
    @State private var progress: Double = 0
    @State private var status: String = ""
    @State private var cancelBox = CancelBox()

    @State private var customPath: String = ""
    @State private var customSize: Int64?

    @State private var extracted: [URL] = []

    private static let outputDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Research", isDirectory: true)
    }()

    var body: some View {
        List {
            if !mgr.vfsready {
                Section {
                    Label("VFS not initialized — initialize the system on the Home tab first.",
                          systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                }
            }

            Section(header: HeaderLabel(text: "Known Artifacts", icon: "externaldrive"),
                    footer: Text("Tap Probe to detect which paths exist on this build, then Extract. Large images can take a while over VFS.")) {
                Button {
                    probeAll()
                } label: {
                    Label(probing ? "Probing…" : "Probe paths", systemImage: "magnifyingglass")
                }
                .disabled(!mgr.vfsready || probing || busyID != nil)

                ForEach(specs) { spec in
                    artifactRow(spec)
                }
            }

            Section(header: HeaderLabel(text: "Extract by Path", icon: "text.cursor"),
                    footer: Text("Any readable file: a daemon in /usr/libexec, a framework binary, a dyld subcache (…_arm64e.1), etc.")) {
                TextField("/path/to/file", text: $customPath)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(.footnote, design: .monospaced))
                HStack {
                    Button {
                        probeCustom()
                    } label: { Label("Probe", systemImage: "magnifyingglass") }
                    .disabled(!mgr.vfsready || customPath.isEmpty || busyID != nil)
                    Spacer()
                    if let s = customSize {
                        Text(s > 0 ? byteString(s) : "not found")
                            .font(.caption).foregroundColor(s > 0 ? .secondary : .orange)
                    }
                }
                Button {
                    let p = customPath.trimmingCharacters(in: .whitespaces)
                    extract(id: "custom", path: p, filename: (p as NSString).lastPathComponent)
                } label: { Label("Extract", systemImage: "square.and.arrow.down") }
                .disabled(!mgr.vfsready || customPath.isEmpty || busyID != nil)
            }

            if busyID != nil {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: progress)
                        HStack {
                            Text(status).font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Button("Cancel") { cancelBox.cancelled = true }
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }

            Section(header: HeaderLabel(text: "Extracted", icon: "tray.full")) {
                if extracted.isEmpty {
                    Text("Nothing extracted yet.").font(.caption).foregroundColor(.secondary)
                } else {
                    ForEach(extracted, id: \.self) { url in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent).font(.footnote.weight(.semibold))
                                Text(byteString(fileSize(url))).font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                        }
                    }
                    .onDelete(perform: deleteExtracted)
                }
            }
        }
        .navigationTitle("System Artifacts")
        .onAppear(perform: reloadExtracted)
    }

    @ViewBuilder
    private func artifactRow(_ spec: ArtifactSpec) -> some View {
        let hit = resolved[spec.id]
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(spec.name).font(.subheadline.weight(.semibold))
                Spacer()
                if let hit = hit {
                    Text(byteString(hit.size)).font(.caption).foregroundColor(.secondary)
                }
            }
            Text(spec.note).font(.caption2).foregroundColor(.secondary)
            if let hit = hit {
                Text(hit.path).font(.system(.caption2, design: .monospaced))
                    .foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                Button {
                    extract(id: spec.id, path: hit.path, filename: (hit.path as NSString).lastPathComponent)
                } label: { Label("Extract", systemImage: "square.and.arrow.down") }
                .buttonStyle(.borderless)
                .disabled(busyID != nil)
            } else if probedIDs.contains(spec.id) {
                Text("Not found on this build").font(.caption2).foregroundColor(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Probing

    private func probeAll() {
        probing = true
        DispatchQueue.global(qos: .userInitiated).async {
            var out: [String: (path: String, size: Int64)] = [:]
            for spec in specs {
                for path in spec.candidates {
                    let sz = mgr.vfssize(path: path)
                    if sz > 0 { out[spec.id] = (path, sz); break }
                }
            }
            DispatchQueue.main.async {
                resolved = out
                probedIDs = Set(specs.map(\.id))
                probing = false
            }
        }
    }

    private func probeCustom() {
        let p = customPath.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty else { return }
        customSize = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let sz = mgr.vfssize(path: p)
            DispatchQueue.main.async { customSize = max(0, sz) }
        }
    }

    // MARK: - Extraction

    private func extract(id: String, path: String, filename: String) {
        guard mgr.vfsready, busyID == nil else { return }
        let name = filename.isEmpty ? "artifact.bin" : filename
        let dest = Self.outputDir.appendingPathComponent(name)
        cancelBox = CancelBox()
        busyID = id
        progress = 0
        status = "Starting…"

        DispatchQueue.global(qos: .userInitiated).async {
            let written = mgr.vfsextract(
                path: path,
                to: dest,
                progress: { done, total in
                    let frac = total > 0 ? Double(done) / Double(total) : 0
                    DispatchQueue.main.async {
                        progress = frac
                        status = "\(byteString(done)) / \(byteString(total))"
                    }
                },
                shouldCancel: { cancelBox.cancelled })

            DispatchQueue.main.async {
                busyID = nil
                if cancelBox.cancelled {
                    try? FileManager.default.removeItem(at: dest)
                    status = "Cancelled."
                } else if written > 0 {
                    status = "Done: \(byteString(written)) → Documents/Research/\(name)"
                    reloadExtracted()
                } else {
                    try? FileManager.default.removeItem(at: dest)
                    status = "Failed to read \(path)."
                }
            }
        }
    }

    // MARK: - Extracted files

    private func reloadExtracted() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Self.outputDir,
                                                 includingPropertiesForKeys: nil)) ?? []
        extracted = items.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func deleteExtracted(_ offsets: IndexSet) {
        for i in offsets { try? FileManager.default.removeItem(at: extracted[i]) }
        reloadExtracted()
    }

    // MARK: - Helpers

    private func fileSize(_ url: URL) -> Int64 {
        let v = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(v?.fileSize ?? 0)
    }

    private func byteString(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}
