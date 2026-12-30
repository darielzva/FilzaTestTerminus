import SwiftUI
import UIKit
import Darwin

@main
struct FilzaTestApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

private func sysctlString(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    guard size > 0 else { return "?" }
    var buffer = [CChar](repeating: 0, count: size)
    sysctlbyname(name, &buffer, &size, nil, 0)
    return String(cString: buffer)
}

private struct Entry: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let isDir: Bool
    let size: Int64?
}

struct ContentView: View {
    @State private var status = "Sin ejecutar."
    @State private var detail = ""
    @State private var running = false
    @State private var escaped = false
    @State private var path = "/"
    @State private var entries: [Entry] = []
    @State private var history: [String] = []
    @State private var browseError = ""
    @State private var diag = ""

    private var machine: String { sysctlString("hw.machine") }
    private var build: String { sysctlString("kern.osversion") }
    private var osName: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                GroupBox("Dispositivo") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Modelo: \(machine)")
                        Text("iOS: \(osName)  build: \(build)")
                        Text("Terminus soportado: \(terminus_os_supported() ? "sí" : "no")")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 10) {
                    Button {
                        runEscape(cachedOnly: false)
                    } label: {
                        Text(running ? "Ejecutando…" : "Ejecutar escape")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(running)

                    Button {
                        runEscape(cachedOnly: true)
                    } label: {
                        Text("Tokens cacheados")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(running)
                }

                Text("Estado: \(status)")
                    .font(.system(size: 13, weight: .semibold))
                if !detail.isEmpty {
                    ScrollView {
                        Text(detail)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 240)
                    .padding(8)
                    .background(Color.gray.opacity(0.15))
                    .cornerRadius(8)
                    Button("Copiar diagnóstico") {
                        UIPasteboard.general.string = detail + "\n\n" + diag
                    }
                    .font(.caption)
                }
                if !diag.isEmpty {
                    Text(diag)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if escaped {
                    HStack {
                        if !history.isEmpty {
                            Button("← Atrás") {
                                path = history.removeLast()
                                load()
                            }
                        }
                        Button("Apps") {
                            history.append(path)
                            path = "/private/var/mobile/Containers/Data/Application"
                            load()
                        }
                        .font(.caption)
                        Text(path)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                        Spacer()
                        Text(browseError.isEmpty ? "" : browseError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    List(entries) { e in
                        Button {
                            if e.isDir {
                                history.append(path)
                                path = e.path
                                load()
                            }
                        } label: {
                            HStack {
                                Text(e.isDir ? "📁" : "📄")
                                VStack(alignment: .leading) {
                                    Text(e.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.primary)
                                    if let size = e.size {
                                        Text(ByteCountFormatter.string(
                                            fromByteCount: size, countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .disabled(!e.isDir)
                    }
                    .listStyle(.plain)
                } else {
                    Text("El explorador se activa solo si el escape consigue los tokens (fuera del sandbox).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("FilzaTest")
            .onAppear {
                if terminus_consume_cached_tokens() {
                    escaped = true
                    status = "Tokens cacheados de este arranque: fuera del sandbox."
                    load()
                }
            }
        }
    }

    private func runEscape(cachedOnly: Bool) {
        running = true
        status = cachedOnly ? "Aplicando tokens cacheados…" : "Ejecutando escape (puede tardar)…"
        DispatchQueue.global(qos: .userInitiated).async {
            let ret: Int32
            if cachedOnly {
                ret = terminus_consume_cached_tokens() ? 0 : -3
            } else {
                ret = terminus_sandbox_escape()
            }
            let last: String = {
                guard let ptr = terminus_last_status() else { return "(sin estado)" }
                return String(cString: ptr)
            }()
            DispatchQueue.main.async {
                running = false
                let tail = self.readLogTail()
                detail = tail.isEmpty ? last : last + "\n\n--- terminus_log.txt (cola) ---\n" + tail
                diag = self.documentsListing()
                if ret == 0 {
                    escaped = true
                    status = "OK: fuera del sandbox."
                    load()
                } else if cachedOnly {
                    escaped = false
                    status = "Sin tokens cacheados en este arranque: primero tiene que funcionar «Ejecutar escape»."
                } else {
                    escaped = false
                    status = "Falló (código \(ret)). Detalle completo abajo."
                }
            }
        }
    }

    private func documentsDir() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func readLogTail() -> String {
        let url = documentsDir().appendingPathComponent("terminus_log.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return "" }
        // Cola del journal de carga ANE (errores del carrier al cargar).
        let journalURL = documentsDir().appendingPathComponent("krw-load-journal.txt")
        let journal = (try? String(contentsOf: journalURL, encoding: .utf8)) ?? ""
        let journalTail = journal.count > 3000 ? String(journal.suffix(3000)) : journal
        let jLines = journal.components(separatedBy: "\n")
        let loadOK = jLines.filter { $0.contains("loaded=1") }.count
        let loadFailLines = jLines.filter { $0.contains("loaded=0") }
        let journalSummary = loadOK + loadFailLines.count == 0 ? "" :
            "ANE loads ok=\(loadOK) fail=\(loadFailLines.count)\n" +
            loadFailLines.prefix(3).joined(separator: "\n") + "\n"
        let keyLines = text.components(separatedBy: "\n").filter {
            $0.contains("KPF PROFILE") || $0.contains("ane_subtype") ||
            $0.contains("carrier_sha") || $0.contains("RESTORE_REFRESH") ||
            $0.contains("redirect_route") || $0.contains("DIFF count") ||
            $0.contains("KREAD PROFILE") || $0.contains("H12_COUNT") ||
            $0.contains("FOOTPRINT")
        }
        let head = keyLines.isEmpty ? "" : keyLines.joined(separator: "\n") + "\n--- cola ---\n"
        let maxChars = 12000
        let tail = text.count > maxChars ? String(text.suffix(maxChars)) : text
        let journalSection = journalTail.isEmpty ? "" :
            "\n--- krw-load-journal.txt resumen+cola ---\n" + journalSummary + journalTail
        return head + tail + journalSection
    }

    private func documentsListing() -> String {
        let dir = documentsDir()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return "" }
        let lines = names.sorted().map { name -> String in
            let size = (try? FileManager.default.attributesOfItem(
                atPath: dir.appendingPathComponent(name).path)[.size] as? NSNumber)?.int64Value ?? -1
            return "\(name)  \(size >= 0 ? ByteCountFormatter.string(fromByteCount: size, countStyle: .file) : "?")"
        }
        return "Documents:\n" + lines.joined(separator: "\n")
    }

    private func load() {
        browseError = ""
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: path)
            entries = names.map { name -> Entry in
                let full = path == "/" ? "/" + name : path + "/" + name
                var isDirObj: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: full, isDirectory: &isDirObj)
                let isDir = exists && isDirObj.boolValue
                var size: Int64?
                if !isDir,
                   let attrs = try? FileManager.default.attributesOfItem(atPath: full),
                   let n = attrs[.size] as? NSNumber {
                    size = n.int64Value
                }
                return Entry(name: name, path: full, isDir: isDir, size: size)
            }.sorted { a, b in
                if a.isDir != b.isDir { return a.isDir }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        } catch {
            entries = []
            browseError = (error as NSError).localizedDescription
        }
    }
}
