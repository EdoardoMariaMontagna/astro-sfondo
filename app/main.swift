// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Edoardo Maria Montagna
//
// AstroSfondo: mostra la pagina animata in web/ come sfondo della Scrivania, dietro le icone.
import Cocoa
import ServiceManagement
import WebKit

// Cartella della pagina: quella del progetto (modificabile senza ricompilare),
// altrimenti la copia dentro l'app
let webRoot: URL = {
    if let path = Bundle.main.object(forInfoDictionaryKey: "AstroWebRoot") as? String,
       FileManager.default.fileExists(atPath: path + "/index.html") {
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    return Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true)
}()

// Dati dell'app: istantanee per lo sfondo di sistema ed esito delle verifiche automatiche
let supportFolder: URL = {
    let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AstroSfondo", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}()
let verifyLogURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/AstroSfondo/verifica.log")
let launchAgent = "gui/\(getuid())/local.astrosfondo"
let verifyAgent = "gui/\(getuid())/local.astrosfondo.verifica"
// Impostazioni personali per chi installa dal .dmg: l'interno dell'app firmata non è modificabile
let personalConfig = supportFolder.appendingPathComponent("config.local.js")
// Dati Copernicus scaricati dall'app, serviti alla pagina come astro://app/dati/...
let copernicusFolder: URL = {
    let url = supportFolder.appendingPathComponent("copernicus", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}()

// Livelli di dati che si possono sovrapporre al globo
enum ClimateLayer: String, CaseIterable {
    case none, temperature = "t2m", ozone = "o3"

    var title: String {
        switch self {
        case .none: return "Vista naturale"
        case .temperature: return "Anomalia di temperatura · ERA5 (Copernicus C3S)"
        case .ozone: return "Ozono totale · CAMS (Copernicus)"
        }
    }

    static var current: ClimateLayer {
        get { ClimateLayer(rawValue: UserDefaults.standard.string(forKey: "climateLayer") ?? "") ?? .none }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "climateLayer") }
    }
}

// Scarica i dati Copernicus con /usr/bin/curl. È un programma di Apple, che i firewall come LuLu
// consentono già: l'app stessa non apre connessioni, e non serve nuovo permesso a ogni versione.
// Tutto viene salvato in copernicusFolder, così la pagina funziona anche senza rete.
final class CopernicusFeed {
    private let queue = DispatchQueue(label: "local.astrosfondo.copernicus", qos: .utility)
    private var running = false
    private(set) var lastSuccess: Date?
    private(set) var lastError: String?
    // Chiamata a fine controllo: true solo se è stato scaricato qualcosa di nuovo
    var onUpdate: ((Bool) -> Void)?

    private static let pulse = "https://sites.ecmwf.int/data/climatepulse"
    private static let ozoneWMS = "https://eccharts.ecmwf.int/wms/?token=public&service=WMS&version=1.3.0&request=GetMap"
        + "&layers=composition_o3_totalcolumn&styles=sh_all_tco3&crs=EPSG:4326&bbox=-90,-180,90,180"
        + "&width=2048&height=1024&format=image/png&transparent=true"

    private func file(_ name: String) -> URL { copernicusFolder.appendingPathComponent(name) }

    private func readText(_ name: String) -> String? {
        try? String(contentsOf: file(name), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Scarica in un file temporaneo e lo sostituisce solo se il contenuto ha la firma attesa
    private func download(_ url: String, to name: String, magic: [UInt8]) -> Bool {
        let dest = file(name), tmp = file(name + ".part")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["-fsSL", "--max-time", "120", "--retry", "2", "-o", tmp.path, url]
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        guard p.terminationStatus == 0, let head = try? FileHandle(forReadingFrom: tmp).read(upToCount: magic.count),
              Array(head) == magic else {
            try? FileManager.default.removeItem(at: tmp)
            return false
        }
        _ = try? FileManager.default.replaceItemAt(dest, withItemAt: tmp)
        return true
    }

    // Serie e mappe di temperatura escono una volta al giorno; l'ozono ogni 3 ore
    func refresh(layer: ClimateLayer, force: Bool = false) {
        queue.async { [self] in
            guard !running else { return }
            running = true
            defer { running = false }
            var errors: [String] = []
            var changed = false

            let statusURL = "\(Self.pulse)/status/climpulse_status.json"
            if download(statusURL, to: "climpulse_status.json", magic: Array("{".utf8)),
               let json = try? JSONSerialization.jsonObject(with: Data(contentsOf: file("climpulse_status.json"))) as? [String: Any],
               let daily = json["daily"] as? Int {
                let day = String(daily) // AAAAMMGG
                if force || readText("serie.data") != day {
                    if download("\(Self.pulse)/data/series/era5_daily_series_2t_global.csv", to: "t2m_globale.csv", magic: Array("#".utf8)) {
                        try? day.write(to: file("serie.data"), atomically: true, encoding: .utf8)
                        changed = true
                    } else { errors.append("serie della temperatura globale") }
                }
                if layer == .temperature, force || readText("t2m.data") != day {
                    let year = day.prefix(4)
                    let url = "\(Self.pulse)/maps/webp/daily/2t/anomaly/\(year)/climpulse_map_era5_daily_2t_anomaly_\(day).webp"
                    if download(url, to: "t2m_anomalia.webp", magic: Array("RIFF".utf8)) {
                        try? day.write(to: file("t2m.data"), atomically: true, encoding: .utf8)
                        changed = true
                    } else { errors.append("mappa dell'anomalia di temperatura") }
                }
            } else { errors.append("stato di Climate Pulse") }

            if layer == .ozone {
                // passo di 3 ore più recente; se il servizio non l'ha ancora, quello predefinito
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = TimeZone(identifier: "UTC")!
                let now = Date()
                let hour = cal.component(.hour, from: now) / 3 * 3
                let step = cal.date(bySettingHour: hour, minute: 0, second: 0, of: now)!
                let stamp = ISO8601DateFormatter().string(from: step)
                if force || readText("ozono.ora") != stamp {
                    let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
                    if download("\(Self.ozoneWMS)&time=\(stamp)", to: "ozono.png", magic: png)
                        || download(Self.ozoneWMS, to: "ozono.png", magic: png) {
                        try? stamp.write(to: file("ozono.ora"), atomically: true, encoding: .utf8)
                        changed = true
                    } else { errors.append("mappa dell'ozono") }
                }
            }

            DispatchQueue.main.async { [self] in
                if errors.isEmpty { lastSuccess = Date(); lastError = nil }
                else { lastError = "Non scaricati: " + errors.joined(separator: ", ") }
                onUpdate?(changed)
            }
        }
    }
}

// Esegue launchctl e ne restituisce il codice di uscita (0 = servizio presente o comando riuscito)
@discardableResult
func launchctl(_ args: [String]) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return -1 }
    p.waitUntilExit()
    return p.terminationStatus
}

func screenID(_ screen: NSScreen) -> String {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "0"
}

// Registro degli eventi di instabilità (finestre ricreate, motore web riavviato), letto da
// verifica.sh: una riga "secondi-epoch evento [dettaglio]"
let eventsLog = supportFolder.appendingPathComponent("eventi.log")
func logEvent(_ name: String, _ detail: String = "") {
    let line = "\(Int(Date().timeIntervalSince1970)) \(name)\(detail.isEmpty ? "" : " " + detail)\n"
    if let handle = try? FileHandle(forWritingTo: eventsLog) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    } else {
        try? line.write(to: eventsLog, atomically: true, encoding: .utf8)
    }
}

// L'istantanea si cattura sul thread principale, ma la compressione JPEG di un'immagine Retina
// richiede decine di millisecondi: la si fa in background per non bloccare l'interfaccia
func snapshotJPEG(_ webView: WKWebView, completion: @escaping (Data?) -> Void) {
    webView.takeSnapshot(with: nil) { image, _ in
        guard let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion(nil)
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let data = NSMutableData()
            var ok = false
            if let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                ok = CGImageDestinationFinalize(dest)
            }
            DispatchQueue.main.async { completion(ok ? data as Data : nil) }
        }
    }
}

// Luminosità media (0-1) della zona del globo in un'istantanea: se la scena 3D non viene
// disegnata quella zona è nera, anche se il pannello di testo appare normalmente
func globeLuminance(of path: String) -> Double? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let w = Double(image.width), h = Double(image.height)
    guard let globe = image.cropping(to: CGRect(x: w * 0.48, y: h * 0.32, width: w * 0.26, height: h * 0.36)) else { return nil }
    let side = 64
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.draw(globe, in: CGRect(x: 0, y: 0, width: side, height: side))
    var sum = 0.0
    for i in stride(from: 0, to: pixels.count, by: 4) {
        sum += 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
    }
    return sum / Double(side * side) / 255
}

// Esito dell'ultima verifica, scritto da verifica.sh come righe chiave=valore
struct VerifyStatus {
    var level = "none"
    var time: Date?
    var summary = "Nessuna verifica ancora eseguita"
    var details: [String] = []

    static func load() -> VerifyStatus {
        var status = VerifyStatus()
        guard let text = try? String(contentsOf: supportFolder.appendingPathComponent("stato.txt"), encoding: .utf8) else {
            return status
        }
        for line in text.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let value = String(line[line.index(after: eq)...])
            switch line[..<eq] {
            case "level": status.level = value
            case "time": status.time = TimeInterval(value).map(Date.init(timeIntervalSince1970:))
            case "summary": status.summary = value
            case "detail": status.details.append(value)
            default: break
            }
        }
        return status
    }
}

// Serve i file della pagina con lo schema astro://: moduli JS e texture hanno così la stessa
// origine, cosa che WebGL richiede (con file:// le texture verrebbero rifiutate)
final class LocalFiles: NSObject, WKURLSchemeHandler {
    private let types = ["html": "text/html", "js": "text/javascript", "css": "text/css",
                         "png": "image/png", "jpg": "image/jpeg", "json": "application/json",
                         "webp": "image/webp", "csv": "text/csv", "data": "text/plain", "ora": "text/plain"]

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let relative = url.path.isEmpty || url.path == "/" ? "index.html" : String(url.path.dropFirst())
        var file = webRoot.appendingPathComponent(relative).standardizedFileURL
        var root = webRoot.standardizedFileURL.path
        if relative == "config.local.js", !FileManager.default.fileExists(atPath: file.path) {
            file = personalConfig
        } else if relative.hasPrefix("dati/") {
            file = copernicusFolder.appendingPathComponent(String(relative.dropFirst(5))).standardizedFileURL
            root = copernicusFolder.standardizedFileURL.path
        }
        guard file.path.hasPrefix(root + "/") || file == personalConfig,
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = types[file.pathExtension.lowercased()] ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime, "Cache-Control": "no-cache"])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

// Finestra senza bordi al livello della Scrivania: sopra l'immagine di sfondo, sotto le icone,
// presente in tutte le Scrivanie (Spaces) e trasparente ai clic
final class DesktopWindow: NSWindow {
    let webView: WKWebView
    let screenKey: String // schermo per cui la finestra è stata creata

    init(screen: NSScreen, configuration: WKWebViewConfiguration, query: String) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        screenKey = screenID(screen)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
        webView.setValue(false, forKey: "drawsBackground") // niente lampo bianco al caricamento
        webView.isInspectable = true // ispezionabile da Safari > Sviluppo, utile per modifiche
        contentView = webView
        webView.load(URLRequest(url: URL(string: "astro://app/index.html\(query)")!))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// Tiene lo sfondo di sistema uguale alla scena. macOS lo mostra al posto della nostra finestra
// mentre si spostano i widget, in Mission Control e nei cambi di Scrivania: così non si nota.
final class WallpaperSync {
    private let defaults = UserDefaults.standard

    private func originalKey(_ screen: NSScreen) -> String { "originalWallpaper-\(screenID(screen))" }

    // Ricorda lo sfondo scelto dall'utente, per ripristinarlo all'uscita
    private func rememberOriginal(for screen: NSScreen) {
        guard let current = NSWorkspace.shared.desktopImageURL(for: screen),
              !current.path.hasPrefix(supportFolder.path) else { return }
        defaults.set(current.path, forKey: originalKey(screen))
    }

    func update(_ window: DesktopWindow) {
        guard let screen = window.screen else { return }
        rememberOriginal(for: screen)
        snapshotJPEG(window.webView) { jpeg in
            guard let jpeg else { return }
            // macOS non ricarica un'immagine con lo stesso percorso: si alternano due file, scrivendo
            // sempre quello che lo schermo non sta usando. Nessuno dei due va mai cancellato: ogni
            // Scrivania (Space) e la schermata di blocco ricordano il proprio percorso, e un file
            // mancante si vede come un lampo di colore nel cambio di Scrivania.
            let id = screenID(screen)
            let a = supportFolder.appendingPathComponent("sfondo-\(id)-a.jpg")
            let b = supportFolder.appendingPathComponent("sfondo-\(id)-b.jpg")
            let current = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL
            let url = current == a.standardizedFileURL ? b : a
            do {
                try jpeg.write(to: url, options: .atomic)
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
                // l'altro file resta come seconda istantanea più recente, per le Scrivanie che lo usano
                let other = url == a ? b : a
                if !FileManager.default.fileExists(atPath: other.path) { try? jpeg.write(to: other, options: .atomic) }
            } catch {
                NSLog("AstroSfondo: impossibile aggiornare lo sfondo di sistema: \(error)")
            }
        }
    }

    func restoreOriginals() {
        for screen in NSScreen.screens {
            guard let path = defaults.string(forKey: originalKey(screen)) else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [:])
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, WKNavigationDelegate {
    private var screenChangeWork: DispatchWorkItem?
    private var screenNotices = 0
    private let wallpaper = WallpaperSync()
    private let feed = CopernicusFeed()
    private var feedTimer: Timer?
    private var layerItems: [ClimateLayer: NSMenuItem] = [:]
    private var dataStatusItem: NSMenuItem?
    private var wallpaperTimer: Timer?
    private var statusTimer: Timer?
    private var verifySignal: DispatchSourceSignal?
    private var windows: [DesktopWindow] = []
    private var statusItem: NSStatusItem?
    private var verifyItem: NSMenuItem?
    private var pauseItem: NSMenuItem?
    private var loginItem: NSMenuItem?
    private var userPaused = false
    private var screensAsleep = false
    private let configuration: WKWebViewConfiguration = {
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(LocalFiles(), forURLScheme: "astro")
        c.suppressesIncrementalRendering = true
        return c
    }()

    // Argomenti di prova: --query "?t=2027-06-21T12:00:00Z"  --snapshot /percorso/immagine.png
    private func argument(_ name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private static let showMenuNotification = Notification.Name("local.astrosfondo.mostraMenu")

    // Aperta con doppio clic dal Finder e non da launchd: se l'avvio automatico è installato,
    // si lascia l'app a launchd (che la riavvia se si chiude per errore) e si chiede alla copia
    // in esecuzione di aprire il suo menu. Così non partono mai due sfondi sovrapposti.
    private func handOverToLaunchd() -> Bool {
        guard ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] != "local.astrosfondo",
              argument("--snapshot") == nil, argument("--query") == nil else { return false }
        guard launchctl(["print", launchAgent]) == 0 else { return false } // avvio automatico non installato
        launchctl(["kickstart", launchAgent]) // la avvia se era stata chiusa dal menu, altrimenti non fa nulla
        DistributedNotificationCenter.default().postNotificationName(Self.showMenuNotification, object: nil,
                                                                      userInfo: nil, deliverImmediately: true)
        return true
    }

    // Aperta direttamente dal .dmg o da Download (macOS la esegue da una copia temporanea, la
    // "App Translocation"): l'avvio all'accesso e gli aggiornamenti non funzionerebbero da lì
    private func mustBeMovedToApplications() -> Bool {
        let path = Bundle.main.bundleURL.path
        guard argument("--snapshot") == nil, path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return false }
        let alert = NSAlert()
        alert.messageText = "Sposta Astro Sfondo in Applicazioni"
        alert.informativeText = "Trascina Astro Sfondo nella cartella Applicazioni e aprilo da lì: solo così può partire a ogni accesso."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
        return true
    }

    // L'avvio all'accesso è gestito da launchd quando l'app è installata dai sorgenti con install.sh
    private var managedByLaunchd: Bool { launchctl(["print", launchAgent]) == 0 }

    // Installazione dal .dmg: alla prima apertura da /Applications l'app si registra come
    // elemento di login (Impostazioni di Sistema → Generali → Elementi login). Se poi l'utente lo
    // disattiva dal menu, la scelta viene rispettata.
    private func configureLoginItemOnFirstRun() {
        let defaults = UserDefaults.standard
        guard !managedByLaunchd, Bundle.main.bundleURL.path.hasPrefix("/Applications/"),
              !defaults.bool(forKey: "loginItemConfigured") else { return }
        try? SMAppService.mainApp.register()
        defaults.set(true, forKey: "loginItemConfigured")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if mustBeMovedToApplications() || handOverToLaunchd() {
            NSApp.terminate(nil)
            return
        }
        buildWindows()
        if let path = argument("--snapshot") {
            takeSnapshot(to: path)
            return
        }
        configureLoginItemOnFirstRun()
        setupStatusItem()
        DistributedNotificationCenter.default().addObserver(forName: Self.showMenuNotification, object: nil,
                                                            queue: .main) { [weak self] _ in
            self?.statusItem?.button?.performClick(nil)
        }

        // Dati Copernicus: subito dopo l'avvio, poi ogni 3 ore (l'ozono CAMS ha passi di 3 ore)
        feed.onUpdate = { [weak self] changed in self?.copernicusDataUpdated(changed) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.feed.refresh(layer: .current) }
        feedTimer = Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { [weak self] _ in
            self?.feed.refresh(layer: .current)
        }

        // Sfondo di sistema: la prima volta appena la pagina è pronta, poi ogni 3 minuti
        // (in 3 minuti la Terra ruota di 0,75°: la differenza non si vede)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.syncWallpaper() }
        wallpaperTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in
            self?.syncWallpaper()
        }
        statusTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            self?.refreshVerifyStatus()
        }

        // verifica.sh chiede un'istantanea di controllo con il segnale USR1
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { [weak self] in self?.writeVerificationSnapshot() }
        source.resume()
        verifySignal = source

        let workspace = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true),
                               (NSWorkspace.screensDidWakeNotification, false),
                               (NSWorkspace.sessionDidResignActiveNotification, true),
                               (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.screensAsleep = asleep
                self?.applyPause()
                if !asleep {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.syncWallpaper() }
                    // al risveglio i dati possono essere vecchi: si scarica solo ciò che è cambiato
                    self?.feed.refresh(layer: .current)
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        // Ogni Scrivania (Space) ha il proprio sfondo di sistema: arrivandoci lo si aggiorna subito
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil,
                              queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.syncWallpaper() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.applyPause()
        }
    }

    private func buildWindows() {
        windows.forEach { $0.close() }
        let query = argument("--query") ?? "?layer=\(ClimateLayer.current.rawValue)"
        windows = NSScreen.screens.map {
            let window = DesktopWindow(screen: $0, configuration: configuration, query: query)
            window.webView.navigationDelegate = self
            return window
        }
        windows.forEach { $0.orderFrontRegardless() }
    }

    // macOS avvisa che "i parametri dello schermo sono cambiati" anche per cose che non toccano lo
    // sfondo, come la barra dei menu che compare o i passaggi a tutto schermo, a volte decine di
    // volte al secondo. Ricreare le finestre a ogni avviso ricaricava la pagina centinaia di volte
    // (picchi di CPU e schermo che sfarfalla): si aspetta che gli avvisi cessino e si interviene solo
    // se gli schermi sono davvero cambiati.
    private func screensChanged() {
        screenNotices += 1
        screenChangeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.applyScreenChanges() }
        screenChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func applyScreenChanges() {
        let notices = screenNotices
        screenNotices = 0
        let screens = NSScreen.screens
        let sameScreens = screens.count == windows.count
            && zip(screens, windows).allSatisfy { screenID($0) == $1.screenKey }
        if sameScreens {
            // stessi schermi: se è cambiata la risoluzione si adatta la finestra, senza ricaricare
            for (screen, window) in zip(screens, windows) where window.frame != screen.frame {
                window.setFrame(screen.frame, display: true)
            }
            if notices > 10 { logEvent("avvisi-schermo", "\(notices)") }
            return
        }
        logEvent("finestre", "\(windows.count)→\(screens.count) schermi, \(notices) avvisi")
        buildWindows()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.syncWallpaper() }
    }

    // Il processo che esegue la pagina può chiudersi (memoria, errore del processo grafico):
    // senza questo la Scrivania resterebbe nera fino al riavvio dell'app
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        logEvent("motore-web")
        webView.reload()
    }

    // Ferma le animazioni quando non servono: pausa scelta dall'utente, schermo spento,
    // sessione bloccata o Scrivania interamente coperta da altre finestre
    private func applyPause() {
        for window in windows {
            let hidden = !window.occlusionState.contains(.visible)
            let paused = userPaused || screensAsleep || hidden
            window.webView.evaluateJavaScript("window.astroPause && window.astroPause(\(paused))")
        }
    }

    // Con lo schermo spento o la Scrivania interamente coperta WebKit non disegna: un'istantanea
    // presa in quel momento (per esempio subito dopo un riavvio) sarebbe nera, quindi si aspetta
    private func syncWallpaper() {
        guard !screensAsleep else { return }
        windows.filter { $0.occlusionState.contains(.visible) }.forEach { wallpaper.update($0) }
    }

    // Istantanea di controllo per verifica.sh. A schermo spento, sessione bloccata o Scrivania
    // coperta WebKit non disegna e l'istantanea sarebbe nera: si risponde "non verificabile"
    // invece di far credere a un guasto
    private func writeVerificationSnapshot() {
        guard let window = windows.first else { return }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let locked = (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false
        var reason: String?
        if screensAsleep || CGDisplayIsAsleep(CGMainDisplayID()) != 0 { reason = "schermo spento" }
        else if locked { reason = "sessione bloccata" }
        else if !window.occlusionState.contains(.visible) { reason = "Scrivania coperta da altre finestre" }
        if let reason {
            try? reason.write(to: supportFolder.appendingPathComponent("verifica.skip"), atomically: true, encoding: .utf8)
            return
        }
        snapshotJPEG(window.webView) { jpeg in
            try? jpeg?.write(to: supportFolder.appendingPathComponent("verifica.jpg"), options: .atomic)
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        // Le voci della verifica automatica esistono solo nell'installazione dai sorgenti
        if launchctl(["print", verifyAgent]) == 0 {
            let verify = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
            verify.isEnabled = false
            verifyItem = verify
            menu.addItem(withTitle: "Verifica adesso", action: #selector(verifyNow), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Apri il registro delle verifiche", action: #selector(openVerifyLog), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Ricarica lo sfondo", action: #selector(reload), keyEquivalent: "r").target = self
        let pause = menu.addItem(withTitle: "Metti in pausa le animazioni", action: #selector(togglePause), keyEquivalent: "p")
        pause.target = self
        pauseItem = pause
        menu.addItem(withTitle: "Personalizza luogo e impostazioni…", action: #selector(reveal), keyEquivalent: "").target = self

        // Dati Copernicus: livello sul globo, aggiornamento e stato dell'ultimo scaricamento
        let dataMenu = NSMenu()
        for layer in ClimateLayer.allCases {
            let item = dataMenu.addItem(withTitle: layer.title, action: #selector(chooseLayer(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layer.rawValue
            layerItems[layer] = item
        }
        dataMenu.addItem(.separator())
        dataMenu.addItem(withTitle: "Aggiorna i dati adesso", action: #selector(refreshData), keyEquivalent: "").target = self
        let dataStatus = dataMenu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        dataStatus.isEnabled = false
        dataStatusItem = dataStatus
        menu.addItem(withTitle: "Dati Copernicus", action: nil, keyEquivalent: "").submenu = dataMenu
        refreshDataMenu()
        if !managedByLaunchd {
            let login = menu.addItem(withTitle: "Apri all'accesso", action: #selector(toggleLoginItem), keyEquivalent: "")
            login.target = self
            loginItem = login
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Esci da Astro Sfondo", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
        refreshVerifyStatus()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshVerifyStatus()
        refreshDataMenu()
        loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func refreshDataMenu() {
        for (layer, item) in layerItems { item.state = layer == .current ? .on : .off }
        if let error = feed.lastError {
            dataStatusItem?.title = "⚠︎ \(error)"
        } else if let time = feed.lastSuccess {
            let f = DateFormatter()
            f.locale = Locale(identifier: "it_IT")
            f.dateFormat = "d MMM, HH:mm"
            dataStatusItem?.title = "Aggiornati il \(f.string(from: time))"
        } else {
            dataStatusItem?.title = "Fonti: Copernicus C3S e CAMS (ECMWF)"
        }
    }

    @objc private func chooseLayer(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let layer = ClimateLayer(rawValue: raw) else { return }
        ClimateLayer.current = layer
        windows.forEach { $0.webView.evaluateJavaScript("window.astroLayer && window.astroLayer('\(raw)')") }
        refreshDataMenu()
        feed.refresh(layer: layer) // scarica la mappa del nuovo livello, se non c'è già
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.syncWallpaper() }
    }

    @objc private func refreshData() {
        feed.refresh(layer: .current, force: true)
    }

    // Nuovi dati salvati: la pagina li rilegge senza ricaricarsi
    // Solo se è arrivato qualcosa di nuovo la pagina rilegge e ridecodifica i dati: prima lo faceva
    // a ogni controllo, cioè a ogni risveglio dello schermo
    private func copernicusDataUpdated(_ changed: Bool) {
        refreshDataMenu()
        guard changed else { return }
        windows.forEach { $0.webView.evaluateJavaScript("window.astroData && window.astroData()") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.syncWallpaper() }
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister() } else { try? service.register() }
        UserDefaults.standard.set(true, forKey: "loginItemConfigured")
    }

    // Icona e prima riga del menu riflettono l'esito dell'ultima verifica automatica
    private func refreshVerifyStatus() {
        let status = VerifyStatus.load()
        let problem = status.level == "error" || status.level == "warning"
        let symbol = problem ? "exclamationmark.triangle" : "globe.europe.africa"
        statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Astro Sfondo")

        let mark = ["ok": "✓", "info": "ℹ︎", "warning": "⚠︎", "error": "✕"][status.level] ?? "·"
        var title = "\(mark) \(status.summary)"
        if let time = status.time {
            let f = DateFormatter()
            f.locale = Locale(identifier: "it_IT")
            f.dateFormat = "d MMM, HH:mm"
            title += " · \(f.string(from: time))"
        }
        verifyItem?.title = title
        if status.details.isEmpty {
            verifyItem?.submenu = nil
        } else {
            let details = NSMenu()
            status.details.forEach { details.addItem(withTitle: $0, action: nil, keyEquivalent: "").isEnabled = false }
            verifyItem?.submenu = details
            verifyItem?.isEnabled = true
        }
    }

    @objc private func verifyNow() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["kickstart", verifyAgent]
        try? process.run()
    }

    @objc private func openVerifyLog() {
        NSWorkspace.shared.open(verifyLogURL)
    }

    @objc private func reload() {
        windows.forEach { $0.webView.reloadFromOrigin() }
    }

    @objc private func togglePause() {
        userPaused.toggle()
        pauseItem?.title = userPaused ? "Riprendi le animazioni" : "Metti in pausa le animazioni"
        applyPause()
    }

    // Uscita scelta dall'utente: rimette lo sfondo originale. Allo spegnimento invece non lo si
    // ripristina, così all'accesso successivo non compare per qualche secondo quello vecchio.
    @objc private func quit() {
        wallpaper.restoreOriginals()
        NSApp.terminate(nil)
    }

    // Installazione dai sorgenti: si modifica web/config.local.js nel progetto. Installazione dal
    // .dmg: si usa config.local.js nella cartella dati dell'app, creato qui con un modello.
    @objc private func reveal() {
        let projectConfig = webRoot.appendingPathComponent("config.local.js")
        guard webRoot.path.hasPrefix(Bundle.main.bundleURL.path) else {
            let exists = FileManager.default.fileExists(atPath: projectConfig.path)
            NSWorkspace.shared.activateFileViewerSelecting([exists ? projectConfig : webRoot.appendingPathComponent("config.js")])
            return
        }
        if !FileManager.default.fileExists(atPath: personalConfig.path) {
            let template = """
            // Impostazioni personali di Astro Sfondo. Togli "//" dalle righe da usare, cambia i valori,
            // salva e scegli "Ricarica lo sfondo" dal menu dell'app.
            export const CONFIG = {
              // location: { name: 'Parigi', lat: 48.8566, lon: 2.3522 },
              // fps: 15,
            };

            """
            try? template.write(to: personalConfig, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.activateFileViewerSelecting([personalConfig])
    }

    private func takeSnapshot(to path: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            guard let webView = self.windows.first?.webView else { exit(1) }
            webView.takeSnapshot(with: nil) { image, error in
                guard let image, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                    FileHandle.standardError.write("snapshot non riuscito: \(String(describing: error))\n".data(using: .utf8)!)
                    exit(1)
                }
                try? png.write(to: URL(fileURLWithPath: path))
                exit(0)
            }
        }
    }
}

// Comandi di servizio per verifica.sh: rispondono e terminano senza aprire finestre
if let i = CommandLine.arguments.firstIndex(of: "--check-image"), i + 1 < CommandLine.arguments.count {
    guard let luminance = globeLuminance(of: CommandLine.arguments[i + 1]) else { exit(2) }
    print(String(format: "%.3f", luminance))
    exit(0)
}
if CommandLine.arguments.contains("--print-wallpaper") {
    print(NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0)?.path } ?? "")
    exit(0)
}
if CommandLine.arguments.contains("--restore-wallpaper") { // usato da uninstall.sh
    WallpaperSync().restoreOriginals()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
