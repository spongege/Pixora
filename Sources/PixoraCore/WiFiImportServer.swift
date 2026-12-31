import Foundation
import Network
import Combine
import Darwin

/// Zero-dependency local Wi-Fi HTTP server allowing users to drag-and-drop ROMs & ZIP files
/// from any desktop browser straight onto their iPhone or Mac over LAN.
@MainActor
public final class WiFiImportServer: ObservableObject {
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var serverURLString: String?
    @Published public private(set) var recentUploads: [String] = []
    @Published public private(set) var lastError: String?

    private let importer: ROMImporter
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.pixora.wifi-import", qos: .utility)
    public var onImportFinished: ((ImportSummary) -> Void)?

    public init(importer: ROMImporter) {
        self.importer = importer
    }

    public func start(port: UInt16 = 8088) {
        guard !isRunning else { return }
        lastError = nil

        do {
            let nwPort = NWEndpoint.Port(rawValue: port) ?? 8088
            let listener = try NWListener(using: .tcp, on: nwPort)
            self.listener = listener

            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        let ip = Self.localWiFiIPv4() ?? "localhost"
                        let actualPort = listener.port?.rawValue ?? port
                        self.serverURLString = "http://\(ip):\(actualPort)"
                    case .failed(let err):
                        self.lastError = err.localizedDescription
                        self.stop()
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            listener.start(queue: queue)
        } catch {
            lastError = error.localizedDescription
            isRunning = false
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        serverURLString = nil
    }

    private nonisolated func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private nonisolated func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] chunk, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            if error != nil {
                connection.cancel()
                return
            }

            var acc = buffer
            if let chunk { acc.append(chunk) }

            let headerSep = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
            if let range = acc.range(of: headerSep) {
                let headerData = acc[..<range.lowerBound]
                let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                let bodyStart = range.upperBound

                var contentLength = 0
                for line in headerStr.components(separatedBy: "\r\n") {
                    if line.lowercased().hasPrefix("content-length:") {
                        let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                        contentLength = max(0, Int(val) ?? 0)
                    }
                }

                if contentLength > 64 * 1024 * 1024 {
                    self.sendResponse(connection: connection, status: "413 Payload Too Large", contentType: "text/plain", body: Data("File too large (max 64MB)".utf8))
                    return
                }

                let receivedBody = acc.count - bodyStart
                if receivedBody >= contentLength || isComplete {
                    let body = Data(acc[bodyStart..<min(acc.count, bodyStart + contentLength)])
                    Task {
                        await self.routeRequest(header: headerStr, body: body, connection: connection)
                    }
                    return
                }
            }

            if isComplete {
                connection.cancel()
            } else {
                self.receiveHTTPRequest(on: connection, buffer: acc)
            }
        }
    }

    private nonisolated func routeRequest(header: String, body: Data, connection: NWConnection) async {
        let firstLine = header.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? "GET"
        let path = parts.count > 1 ? String(parts[1]) : "/"

        if method == "GET" && (path == "/" || path.hasPrefix("/?")) {
            sendResponse(connection: connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(Self.uploadPageHTML.utf8))
            return
        }

        if method == "POST" && path.hasPrefix("/upload") {
            let fileName = extractQueryFileName(from: path) ?? extractHeaderFileName(from: header) ?? "upload.rom"
            let summary = await importer.importUploadedBytes(body, fileName: fileName)
            let msg: String
            if !summary.imported.isEmpty {
                msg = "Imported \(summary.imported.map(\.title).joined(separator: ", "))"
            } else if !summary.duplicates.isEmpty {
                msg = "Already in library: \(fileName)"
            } else {
                msg = summary.failed.first?.reason ?? "Unsupported file format."
            }

            await MainActor.run {
                self.recentUploads.insert("\(fileName) — \(msg)", at: 0)
                if self.recentUploads.count > 20 { self.recentUploads.removeLast() }
                self.onImportFinished?(summary)
            }

            let ok = !summary.imported.isEmpty || !summary.duplicates.isEmpty
            sendResponse(
                connection: connection,
                status: ok ? "200 OK" : "400 Bad Request",
                contentType: "text/plain; charset=utf-8",
                body: Data(msg.utf8)
            )
            return
        }

        sendResponse(connection: connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
    }

    private nonisolated func extractQueryFileName(from path: String) -> String? {
        guard let comps = URLComponents(string: "http://localhost" + path),
              let name = comps.queryItems?.first(where: { $0.name == "name" })?.value,
              !name.isEmpty else {
            return nil
        }
        return (name as NSString).lastPathComponent
    }

    private nonisolated func extractHeaderFileName(from header: String) -> String? {
        for line in header.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("x-file-name:") {
                let raw = line.dropFirst("x-file-name:".count).trimmingCharacters(in: .whitespaces)
                if let decoded = raw.removingPercentEncoding, !decoded.isEmpty {
                    return (decoded as NSString).lastPathComponent
                }
            }
        }
        return nil
    }

    private nonisolated func sendResponse(connection: NWConnection, status: String, contentType: String, body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    public static func localWiFiIPv4() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let iface = current.pointee
            let family = iface.ifa_addr?.pointee.sa_family
            if family == UInt8(AF_INET) {
                let name = String(cString: iface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(iface.ifa_addr, socklen_t(iface.ifa_addr.pointee.sa_len),
                                   &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                        address = String(cString: hostname)
                        if name == "en0" { break }
                    }
                }
            }
            ptr = iface.ifa_next
        }
        return address
    }

    private static let uploadPageHTML: String = """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <title>Pixora Wi-Fi Transfer</title>
      <style>
        body { margin:0; background:#0f1218; color:#f4f6fb; font-family:-apple-system,BlinkMacSystemFont,sans-serif; display:flex; align-items:center; justify-content:center; min-height:100vh; }
        .card { width:min(540px, 92vw); background:#191f2a; border:1px solid #2b3446; border-radius:20px; padding:28px; box-shadow:0 20px 60px rgba(0,0,0,.45); }
        h1 { margin:0 0 6px; font-size:24px; color:#f5ad3d; letter-spacing:.5px; }
        p { margin:0 0 20px; color:#9aa5b8; font-size:14px; line-height:1.5; }
        .drop { border:2px dashed #3d4b66; border-radius:16px; padding:38px 20px; text-align:center; cursor:pointer; transition:.15s; background:#121720; }
        .drop.over { border-color:#f5ad3d; background:#241f16; }
        .btn { display:inline-block; margin-top:12px; padding:10px 20px; border-radius:999px; background:#f5ad3d; color:#111; font-weight:700; font-size:14px; }
        #log { margin-top:18px; font-size:13px; max-height:220px; overflow:auto; }
        .row { padding:8px 10px; border-radius:8px; background:#121720; margin-top:6px; display:flex; justify-content:space-between; gap:12px; }
        .ok { color:#48d69e; } .err { color:#f26b6b; }
      </style>
    </head>
    <body>
      <div class="card">
        <h1>PIXORA Wi-Fi Transfer</h1>
        <p>Drop your ROMs or ZIP archives below (.nes, .sfc, .smc, .n64, .z64, .gb, .gbc, .gba, .nds, .md, .chd, .pbp, .sms, .gg, .pce, .ch8, .zip). Games appear in your handheld library immediately.</p>
        <div class="drop" id="drop">
          <div>Drag &amp; drop ROM files here</div>
          <div class="btn">Choose Files</div>
          <input id="picker" type="file" multiple hidden>
        </div>
        <div id="log"></div>
      </div>
      <script>
        const drop = document.getElementById('drop'), picker = document.getElementById('picker'), log = document.getElementById('log');
        drop.onclick = () => picker.click();
        drop.ondragover = e => { e.preventDefault(); drop.classList.add('over'); };
        drop.ondragleave = () => drop.classList.remove('over');
        drop.ondrop = e => { e.preventDefault(); drop.classList.remove('over'); sendFiles(e.dataTransfer.files); };
        picker.onchange = () => sendFiles(picker.files);
        async function sendFiles(files) {
          for (const f of files) {
            const row = document.createElement('div');
            row.className = 'row';
            row.innerHTML = '<span>' + f.name + '</span><span>Uploading...</span>';
            log.prepend(row);
            try {
              const res = await fetch('/upload?name=' + encodeURIComponent(f.name), { method: 'POST', body: f });
              const txt = await res.text();
              row.lastChild.textContent = txt;
              row.lastChild.className = res.ok ? 'ok' : 'err';
            } catch (err) {
              row.lastChild.textContent = 'Network error';
              row.lastChild.className = 'err';
            }
          }
        }
      </script>
    </body>
    </html>
    """
}
