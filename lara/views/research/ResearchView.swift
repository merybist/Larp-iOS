//
//  ResearchView.swift
//  lara
//
//  Research tab: on-device tooling for security research / responsible
//  disclosure (Apple Security Bounty) on hardware you own. Modules are added
//  here incrementally. First module: System Artifacts (pull kernelcache,
//  dyld shared cache and on-disk binaries off the device for offline analysis).
//

import SwiftUI

struct ResearchView: View {
    @EnvironmentObject private var mgr: laramgr

    var body: some View {
        NavigationStack {
            List {
                Section(header: HeaderLabel(text: "Research", icon: "ladybug"),
                        footer: Text("On-device research tools. Everything here operates on this device for your own analysis and responsible disclosure. VFS (file read) must be initialized on the Home tab for extraction to work.")) {
                    statusRow
                }

                Section(header: HeaderLabel(text: "Modules", icon: "square.stack.3d.up")) {
                    NavigationLink {
                        SystemArtifactsView()
                    } label: {
                        moduleLabel(icon: "externaldrive.badge.icloud",
                                    title: "System Artifacts",
                                    detail: "Extract kernelcache, dyld shared cache & binaries")
                    }

                    moduleComingSoon(icon: "list.bullet.rectangle",
                                     title: "Runtime Explorer",
                                     detail: "Live ObjC classes, Mach/XPC services, entitlements")
                    moduleComingSoon(icon: "exclamationmark.triangle",
                                     title: "Crash & Panic Triage",
                                     detail: "Collect, symbolicate & build an ASB report bundle")
                    moduleComingSoon(icon: "arrow.left.arrow.right",
                                     title: "Build Diff",
                                     detail: "Snapshot attack surface and diff across iOS builds")
                }
            }
            .navigationTitle("Research")
        }
    }

    private var statusRow: some View {
        HStack(spacing: 12) {
            Image(systemName: mgr.vfsready ? "checkmark.seal.fill" : "lock.fill")
                .foregroundColor(mgr.vfsready ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(mgr.vfsready ? "VFS ready" : "VFS not initialized")
                    .font(.subheadline.weight(.semibold))
                Text(mgr.vfsready
                     ? "File extraction is available."
                     : "Run the exploit and initialize the system on the Home tab first.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private func moduleLabel(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 26)
                .foregroundColor(.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func moduleComingSoon(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 26)
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundColor(.secondary)
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Text("Soon").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.secondary.opacity(0.15), in: Capsule())
        }
        .padding(.vertical, 2)
    }
}
