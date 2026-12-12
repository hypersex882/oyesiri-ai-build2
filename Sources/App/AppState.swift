import Foundation
import SwiftUI
import UIKit
import CryptoKit

/// Estado observable de la app (P0: sesiÃ³n mock, datos mock y UI).
final class AppState: ObservableObject {

    // MARK: - Dependencias y preferencias

    let environment: AppEnvironment
    var preferences = Preferences()

    // MARK: - SesiÃ³n y licencia

    @Published var isLoggedIn: Bool = false
    @Published var isDemoSession: Bool = false
    @Published var showBootSequence: Bool = false
    @Published var bootProgress: Double = 0
    @Published var bootStatus: String = "Inicializando JARVIS"
    @Published var licenseStep: LicenseStep = .idle
    @Published var licenseKey: String = ""
    @Published var licenseMessage: String?
    /// Bloqueo temporal de licencia (persistente en Keychain): fin del bloqueo
    /// y segundos restantes para la cuenta atrÃ¡s de la interfaz.
    @Published private(set) var licenseLockoutUntil: Date?
    @Published private(set) var licenseLockoutRemaining: Int = 0
    private var licenseLockoutTimer: Task<Void, Never>?
    private var sessionInvalidObserver: NSObjectProtocol?
    @Published var remoteSession: RemoteSession?
    @Published var studioSessionAvailable: Bool = false
    @Published var loginError: String?
    @Published var aimSync: RemoteSyncState = .idle
    @Published var holoSync: RemoteSyncState = .idle
    @Published var securityWarning: String?
    @Published var activationState: ActivationState = .inactive
    @Published var kernelUnlocked: Bool = false
    @Published var kernelUnlockRunning: Bool = false
    @Published var kernelUnlockError: String?
    @Published var kernelUnlockMessage: String = ""
    @Published var studioAccessError: String?
    @Published var loginStage: LoginStage = .license
    @Published var udidInput: String = ""
    @Published var verifiedUDID: String = ""
    @Published var verifiedLicensePlan: String = ""
    @Published var udidAccessStatus: String = "unknown"
    @Published var udidAccessRequired: Bool = false
    @Published var udidAccessName: String = ""
    @Published var udidBusy: Bool = false

    // MARK: - Free Fire (paso 3 del login + outfit del preview)

    @Published var ffUIDInput: String = ""
    @Published var ffRegion: FFRegion = .br
    /// OpciÃ³n geogrÃ¡fica elegida en el login (EE. UU., SudamÃ©rica, etc.).
    @Published var ffRegionChoice: FFRegionChoice = .fallback
    /// DetecciÃ³n automÃ¡tica de la regiÃ³n al vincular (0.5.0+).
    @Published var ffRegionAuto: Bool = true
    /// RegiÃ³n real que reporta el proveedor (US/ID/INDâ€¦).
    @Published var ffAccountRegion: String?
    /// Origen de la detecciÃ³n: upstream/cache/demo/manual.
    @Published var ffRegionSource: String?
    @Published var ffLinkBusy: Bool = false
    @Published var ffLinkError: String?
    /// Error tipado del Ãºltimo intento de vÃ­nculo. Es lo que decide si se
    /// ofrece la salida "Entrar sin outfit": servidor FF no configurado, caÃ­do,
    /// limitando consultas, catÃ¡logo pendiente, timeout o UDID no verificable.
    /// Un UID invÃ¡lido o rechazado (`uid_not_found`, `region_invalid`,
    /// `already_linked` con otro UID) **no** permite entrar.
    @Published private(set) var ffLinkFailure: FFError?
    /// Fallos consecutivos de red/servidor (no de validaciÃ³n). A partir de 2 se
    /// ofrece "Entrar sin outfit" aunque el error sea genÃ©rico (B-FF2).
    @Published private(set) var ffLinkTransientFailures: Int = 0
    @Published var ffIdentity: FFIdentity?
    @Published var ffNeedsLink: Bool = false
    private var ffLinkTask: Task<Void, Never>?
    @Published var voiceEnabled: Bool = false
    @Published var requiredUpdate: AppUpdateInfo?
    @Published var availableUpdate: AppUpdateInfo?
    @Published var manifestChecked = false
    @Published var dismissedUpdateBuild: Int = 0
    private var updateCheckInFlight = false
    @Published var selectedAim: AimType = .none {
        didSet { preferences.selectedAimRaw = selectedAim.rawValue }
    }
    @Published var selectedHoloArt: HoloArt = .verde {
        didSet { preferences.holoArtRaw = selectedHoloArt.rawValue }
    }
    @Published var selectedHoloGame: HoloGame = .normal {
        didSet { preferences.holoGameRaw = selectedHoloGame.rawValue }
    }
    @Published var holoEnabled: Bool = false {
        didSet { preferences.holoEnabled = holoEnabled }
    }
    /// Estado visible de la tarjeta GLOO (solo build owner).
    @Published var glooStatus: String = "GLOO: listo para preparar"
    /// Estado del code patch Fluorite (solo owner, no publicado a clientes).
    @Published var fluoriteStatus: String = "Fluorite: listo para preparar"
    @Published var fluoritePrepared: Bool = false
    @Published var fluoriteActive: Bool = false
    /// Ajustes del holograma (speed/intensity del payload del Estudio).
    /// Solo aplican con holo activo; al soltar el slider se re-prepara.
    @Published var holoSpeed: Double = 1.0 {
        didSet { preferences.holoSpeed = holoSpeed }
    }
    @Published var holoIntensity: Double = 1.0 {
        didSet { preferences.holoIntensity = holoIntensity }
    }
    /// Restauración automática al volver a JARVIS (visible y desactivable).
    @Published var autoRestoreOnReturn: Bool = true {
        didSet { preferences.autoRestoreOnReturn = autoRestoreOnReturn }
    }

    /// Control de comandos de voz (Â«activarÂ» / Â«desactivarÂ»).
    let speech = SpeechCommandController()

    /// Paquetes .3106 SOLO en memoria, ya preparados (backup de originales).
    private var preparedPackages: [PreparedPatchPackage] = []
    private var preparedGlooPackage: PreparedPatchPackage?
    private var preparedFluoritePackage: PreparedPatchPackage?
    var hasPreparedFluorite: Bool { preparedFluoritePackage != nil }

    /// Control local para Atajos/AssistiveTouch sin abrir JARVIS.
    private let fluoriteControlServer = JarvisControlServer()
    private let fluoriteControlAudio = JarvisControlAudio()
    private var fluoriteControlStarted = false

    /// Build owner-only: la build pública no lleva el recurso Fluorite.
    var ownerFeaturesEnabled: Bool {
        Bundle.main.url(forResource: "Fluorite", withExtension: "3106") != nil
    }

    var canUseOwnerFeatures: Bool {
        ownerFeaturesEnabled || remoteSession?.owner == true
    }
    private var preparedConfigKey: String?
    /// Clave de lo que está escrito en el journal `active` (puede diferir de
    /// `preparedConfigKey` si hay una selección más nueva aún no aplicada).
    private var activeConfigKey: String?
    /// Paquetes NUEVOS preparados para añadir a la sesión activa (delta):
    /// se preparan sin tocar el journal y se aplican con `appendActive`.
    private var stagedIncrementalPackages: [PreparedPatchPackage] = []
    private var stagedConfigKey: String?
    /// Activación por componente (botones separados HOLO / AIM): prepara y
    /// activa SOLO ese componente aunque la selección de la UI lleve el otro.
    private var pendingComponentActivate: PendingComponentActivate?
    /// Tras preparar el delta (o el componente), `appendActive`/`activate`
    /// sin un segundo toque del usuario (AIM · 40% en un solo gesto).
    private var autoAppendAfterPrepare = false
    private var autoActivateAfterPrepare = false
    private var bootTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var preparing = false
    private var prepareQueued = false
    private var prepareBlockedUntil: Date = .distantPast
    /// Clave de la preparación en curso y clave pendiente (debounce). Sirven
    /// para que tocar varias opciones seguidas no lance preparaciones de más.
    private var preparingConfigKey: String?
    private var pendingPrepareKey: String?
    /// Caché acotada de paquetes remotos por configuración: al volver a una
    /// selección ya usada se evita otra ronda de red/decodificación.
    private var remotePackageCache: [String: (packages: [RemotePreparedPackage], at: Date)] = [:]
    private static let remotePackageCacheTTL: TimeInterval = 300
    private static let remotePackageCacheLimit = 4
    /// Momento de la última activación y entrada en segundo plano: alimentan la
    /// restauración automática al volver a JARVIS (proxy razonable del lobby).
    private var activatedAt: Date?
    private var backgroundedAt: Date?
    private var autoRestoreInFlight = false
    /// Reintento automatico de restauracion al volver a primer plano: si un
    /// DESACTIVAR fallo a medias, se reintenta forzado (max. 1/minuto).
    private var lastDeactivateResumeAt: Date?
    /// Inicio del último comando ACTIVAR/DESACTIVAR (Atajo/Back Tap/voz) para
    /// medir la latencia real en el log sin instrumentar cada llamada.
    private var externalCommandStartedAt: Date?

    /// A-3: DESACTIVAR fallÃ³ por destinos cambiados (o la sesiÃ³n quedÃ³ a medias).
    /// Habilita el botÃ³n Â«Forzar desactivaciÃ³nÂ» en Aim sin ir a DiagnÃ³stico.
    @Published private(set) var forceDeactivateAvailable: Bool = false

    // MARK: - Seguridad (anti-tamper)

    /// La parada dura solo se programa una vez por proceso.
    private var hardStopScheduled = false
    /// Enfriamiento por acciÃ³n: un bucle de UI no debe inflar el contador de
    /// intentos ni escalar a parada dura; un atacante que reintenta, sÃ­.
    private var lastViolationAttempt: [String: Date] = [:]
    /// Un fallo del manifest firmado mantiene la app bloqueada hasta verificarse.
    private var manifestSecurityBlock = false
    /// El bloqueo remoto (kill-switch) ya se atendiÃ³ en este proceso.
    private var killSwitchHandled = false
    /// Heartbeat del kill-switch: reintenta la sonda de panic cada 240 s
    /// mientras haya sesiÃ³n y la app estÃ© activa.
    private var killSwitchHeartbeatTask: Task<Void, Never>?
    private var heartbeatObservers: [NSObjectProtocol] = []
    private static let killSwitchHeartbeatInterval: UInt64 = 240 * 1_000_000_000

    // MARK: - NavegaciÃ³n y avisos

    @Published var selectedTab: AppTab = .aim
    @Published var themeMode: ThemeMode
    @Published var language: AppLanguage
    @Published var activeSheet: AppSheet?
    @Published var toast: ToastMessage?
    /// 0.10.26: Funciones se muestra como capa propia del shell (sin
    /// `fullScreenCover`), así ninguna presentación del sistema puede
    /// arrastrar la pantalla.
    @Published var showFunciones: Bool = false
    /// 0.10.27: pantalla interna abierta dentro de Funciones. La barra única
    /// del contenedor cambia de título y «Atrás» vuelve un nivel.
    @Published var funcionesRoute: FuncionesRoute?

    // MARK: - Datos

    @Published var device: DeviceInfo
    @Published var accessStatus: AccessStatus = .ready
    @Published var containers: [AppContainer]
    @Published var logs: [LogEntry]
    @Published var patches: [PatchProject]
    @Published var patchFilter: PatchFilter = .all
    @Published var wallpapers: [WallpaperPackage]
    @Published var cacheGroups: [CacheGroup]
    @Published var cacheTotalBytes: Int64
    @Published var cacheFreedBytes: Int64 = 0
    @Published var backups: [BackupRecord]
    @Published var repositories: [RepositorySource]
    @Published var gestaltSettings: [GestaltSetting]
    @Published var updateInfo: UpdateInfo

    // MARK: - Estados transitorios (solo memoria)

    @Published var filesLoading: Bool = false
    @Published var selectedContainerID: UUID?
    @Published var selectedFolderID: UUID?
    @Published var busyPatchID: UUID?
    @Published var patchProgress: Double = 0
    @Published var patchBusyTitle: String = ""
    @Published var installingWallpaperID: UUID?
    @Published var wallpaperProgress: Double = 0
    @Published var cacheScanning: Bool = false
    @Published var cacheCleaning: Bool = false
    @Published var cacheProgress: Double = 0
    @Published var backupProgressStep: Int = 0
    @Published var updateChecking: Bool = false

    // MARK: - Inicio

    init(environment: AppEnvironment = .mock) {
        self.environment = environment
        let stored = Preferences()
        self.themeMode = ThemeMode(rawValue: stored.themeRaw) ?? Preferences.defaultTheme
        self.language = AppLanguage(rawValue: stored.languageRaw) ?? Preferences.defaultLanguage
        self.selectedAim = AimType(rawValue: stored.selectedAimRaw) ?? .none
        self.selectedHoloArt = HoloArt(rawValue: stored.holoArtRaw) ?? .verde
        self.selectedHoloGame = HoloGame(rawValue: stored.holoGameRaw) ?? .normal
        self.holoEnabled = stored.holoEnabled
        self.holoSpeed = stored.holoSpeed
        self.holoIntensity = stored.holoIntensity
        self.autoRestoreOnReturn = stored.autoRestoreOnReturn
        // Cada arranque real de la app empieza SIN selecciÃ³n: Aim=None y
        // Holo=SIN HOLO. AsÃ­ no se pide ninguna generaciÃ³n al servidor hasta
        // que el usuario pulse una tarjeta de Aim o de Holo.
        self.selectedAim = .none
        self.holoEnabled = false
        self.preferences.selectedAimRaw = AimType.none.rawValue
        self.preferences.holoEnabled = false
        self.preferences.selectionDefaultsVersion = 2
        self.device = MockData.device
        self.containers = (try? environment.containers.loadContainers()) ?? []
        self.logs = MockData.logSeed
        self.patches = (try? environment.patches.loadPatches()) ?? []
        self.wallpapers = (try? environment.wallpapers.loadWallpapers()) ?? []
        let scannedGroups = (try? environment.cleaner.scan()) ?? []
        self.cacheGroups = scannedGroups
        self.backups = (try? environment.backups.loadBackups()) ?? []
        self.repositories = MockData.repositories
        self.gestaltSettings = (try? environment.gestalt.loadSettings()) ?? []
        self.updateInfo = MockData.update
        self.cacheTotalBytes = scannedGroups.reduce(Int64(0)) { $0 + $1.bytes }
        #if DEBUG
        applyLaunchArgumentsForPreviews()
        #endif
        enforceLaunchSecurity()
        restoreRemoteSession()
        restorePreparedPackagesIfAvailable()
        refreshKernelState()
        if !isDemoSession {
            ExploitSupport.prepare()
            // RecuperaciÃ³n de una sesiÃ³n de parches anterior (crash-safe): se
            // ejecuta fuera del hilo principal y, si deja informe, se propaga
            // al log y a un aviso (antes el resultado se descartaba en silencio).
            Task { @MainActor [weak self] in
                if self?.preparedPackages.isEmpty != false {
                    _ = await Task.detached(priority: .utility) { () -> Bool in
                        SandboxPatchEngine.shared.recoverIfNeeded()
                    }.value
                }
                guard let self else { return }
                // M-4: el estado de Aim se reconstruye del journal real (si la
                // recuperaciÃ³n fallÃ³, la sesiÃ³n sigue viva y hay que verlo).
                self.refreshPatchEngineStateFromJournal()
                if let report = SandboxPatchEngine.shared.lastRecoveryReport {
                    self.appendLog("Motor: \(report)", kind: .warning)
                    self.showToast(report, style: .info)
                }
            }
        }
        // Se adjunta al final: todos los campos ya estÃ¡n inicializados y un
        // comando externo de Siri/Atajos puede ejecutarse con seguridad.
        JarvisCommandCenter.shared.attach(self)
        installHeartbeatObservers()
        refreshLicenseLockout()
        sessionInvalidObserver = NotificationCenter.default.addObserver(
            forName: .jarvisSessionInvalidated,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSessionInvalidated()
            }
        }
    }

    deinit {
        killSwitchHeartbeatTask?.cancel()
        licenseLockoutTimer?.cancel()
        for observer in heartbeatObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        if let sessionInvalidObserver {
            NotificationCenter.default.removeObserver(sessionInvalidObserver)
        }
    }

    /// Restaura la sesiÃ³n guardada en Keychain y la revalida en segundo plano.
    private func restoreRemoteSession() {
        // El bloqueo de arranque ya se decidiÃ³ en enforceLaunchSecurity(); si
        // hay bloqueo no se restaura sesiÃ³n ni se toca la red.
        if securityWarning != nil { return }
        guard !isDemoSession else { return }
        guard let stored = SessionStore.shared.load() else { return }
        guard !stored.isExpired else {
            SessionStore.shared.clear()
            return
        }
        // Una sesiÃ³n antigua sin Estudio no puede preparar AIM/Holo. Se pide
        // login de nuevo para abrir POST /api/session correctamente.
        guard stored.studioAvailable else {
            SessionStore.shared.clear()
            return
        }
        // Las sesiones previas a la fase de binding no tienen UDID; hay que
        // volver a entrar para que el servidor pueda ligar los paquetes.
        guard let storedUDID = stored.udid, !storedUDID.isEmpty,
              stored.deviceKeyBound else {
            SessionStore.shared.clear()
            return
        }
        verifiedUDID = storedUDID
        remoteSession = stored
        studioSessionAvailable = stored.studioAvailable
        // Identidad FF: si existe, el preview puede pedir el outfit directamente.
        // Si no existe, la app entra igual y Aim ofrece "VINCULAR UID".
        ffIdentity = FFIdentityStore.load()
        ffNeedsLink = (ffIdentity == nil)
        isLoggedIn = true
        isDemoSession = false
        licenseStep = .success
        startBootSequence()
        startKillSwitchHeartbeat()
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let refreshed = try await AuthService.shared.refresh(session: stored)
                self.remoteSession = refreshed
                self.studioSessionAvailable = refreshed.studioAvailable
            } catch let error as RemoteError {
                if error.code == .unauthorized {
                    self.studioSessionAvailable = false
                }
            } catch {
                // Sin conexiÃ³n: se mantiene la sesiÃ³n hasta que caduque.
            }
        }
    }

    #if DEBUG
    /// Argumentos de lanzamiento para capturas automaticas en simulador/CI.
    /// -demoSession: entra sin pasar por el login.
    /// -startTab <home|files|patches|wallpapers|settings>: pestana inicial.
    /// -startSheet <logs|search|backup|gestalt|update|diagnostics|about|license|buy>: abre esa hoja.
    /// -appearance <dark|light|system>: fuerza el tema.
    /// -loginState <offline|invalid|expired|verifying>: estado simulado del login.
    private func applyLaunchArgumentsForPreviews() {
        let args = ProcessInfo.processInfo.arguments

        if args.contains("-demoSession") {
            isLoggedIn = true
            isDemoSession = true
            licenseStep = .success
            // Solo para capturas de CI: no existe un botÃ³n de demo en la app.
            let now = Date().timeIntervalSince1970
            remoteSession = RemoteSession(
                sessionToken: "qa", deviceToken: "qa", csrf: "qa", role: "user",
                owner: false, name: "Cliente Estudio IPA",
                license: RemoteLicense(
                    plan: "Private External", note: "Cliente Estudio IPA",
                    expiresAt: now + 30 * 86400, keyMasked: "â€¢â€¢â€¢â€¢â€¢â€¢â€¢â€¢C63A"
                ),
                expiresAt: now + 7 * 86400, sessionId: "qa",
                savedAt: now, studioAvailable: false
            )
        }

        if let index = args.firstIndex(of: "-startTab"),
           index + 1 < args.count,
           let tab = AppTab(rawValue: args[index + 1]) {
            selectedTab = tab
        }

        if let index = args.firstIndex(of: "-startSheet"), index + 1 < args.count {
            switch args[index + 1] {
            case "logs": activeSheet = .logs
            case "search": activeSheet = .search
            case "backup": activeSheet = .backup
            case "gestalt": activeSheet = .gestalt
            case "update": activeSheet = .update
            case "diagnostics": activeSheet = .diagnostics
            case "about": activeSheet = .about
            case "license": activeSheet = .license
            case "buy": activeSheet = .buy
            default: break
            }
        }

        if let index = args.firstIndex(of: "-appearance"),
           index + 1 < args.count,
           let mode = ThemeMode(rawValue: args[index + 1]) {
            themeMode = mode
        }

        if let index = args.firstIndex(of: "-language"),
           index + 1 < args.count,
           let language = AppLanguage(rawValue: args[index + 1]) {
            self.language = language
        }

        if let index = args.firstIndex(of: "-loginState"), index + 1 < args.count {
            switch args[index + 1] {
            case "offline": licenseStep = .offline
            case "invalid": licenseStep = .invalid
            case "expired": licenseStep = .expired
            case "verifying": licenseStep = .verifying
            default: break
            }
        }
    }
    #endif

    // MARK: - Derivados

    var selectedContainer: AppContainer? {
        guard let id = selectedContainerID else { return nil }
        return containers.first(where: { $0.id == id })
    }

    var selectedFolder: AppFolder? {
        guard let container = selectedContainer, let id = selectedFolderID else { return nil }
        return container.folders.first(where: { $0.id == id })
    }

    var filteredPatches: [PatchProject] {
        switch patchFilter {
        case .all: return patches
        case .saved: return patches.filter { $0.status == .saved }
        case .applied: return patches.filter { $0.status == .applied }
        }
    }

    var installedWallpaperCount: Int {
        wallpapers.filter { $0.installed }.count
    }

    var isBusy: Bool {
        busyPatchID != nil || installingWallpaperID != nil || cacheScanning || cacheCleaning
    }

    // MARK: - NavegaciÃ³n y hojas

    func select(tab: AppTab) {
        selectedTab = tab
    }

    func present(_ sheet: AppSheet) {
        activeSheet = sheet
    }

    func dismissSheet() {
        activeSheet = nil
    }

    // MARK: - Avisos y registros

    func showToast(_ text: String, style: ToastStyle = .info) {
        let message = ToastMessage(id: UUID(), text: text, style: style)
        withAnimation(.easeOut(duration: 0.2)) {
            toast = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self = self else { return }
            if self.toast?.id == message.id {
                withAnimation(.easeIn(duration: 0.2)) {
                    self.toast = nil
                }
            }
        }
    }

    func appendLog(_ text: String, kind: LogKind = .info) {
        let entry = LogEntry(id: UUID(), text: text, date: Date(), kind: kind)
        logs.insert(entry, at: 0)
        if logs.count > 60 {
            logs = Array(logs.prefix(60))
        }
    }

    func clearLogs() {
        logs = []
        showToast("Registros vaciados")
    }

    // MARK: - Apariencia e idioma

    func setTheme(_ mode: ThemeMode) {
        themeMode = mode
        preferences.themeRaw = mode.rawValue
    }

    func setLanguage(_ value: AppLanguage) {
        language = value
        preferences.languageRaw = value.rawValue
        showToast("Idioma: \(value.title)")
    }

    // MARK: - Licencia

    func updateLicenseKey(_ value: String) {
        licenseKey = value
    }

    // MARK: - Bloqueo temporal de licencia

    var isLicenseLockedOut: Bool {
        licenseLockoutRemaining > 0
    }

    var licenseLockoutMessage: String {
        LicenseLockout.message(remaining: TimeInterval(max(0, licenseLockoutRemaining)))
    }

    /// Relee el bloqueo persistido en Keychain y arranca o para la cuenta atrÃ¡s.
    func refreshLicenseLockout() {
        if let status = LicenseLockout.current() {
            licenseLockoutUntil = status.until
            licenseLockoutRemaining = max(1, Int(status.remaining.rounded(.up)))
            startLicenseLockoutCountdown()
        } else {
            licenseLockoutUntil = nil
            licenseLockoutRemaining = 0
            stopLicenseLockoutCountdown()
        }
    }

    private func startLicenseLockoutCountdown() {
        guard licenseLockoutTimer == nil else { return }
        licenseLockoutTimer = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { break }
                guard let self else { return }
                if let status = LicenseLockout.current() {
                    self.licenseLockoutUntil = status.until
                    self.licenseLockoutRemaining = max(1, Int(status.remaining.rounded(.up)))
                } else {
                    self.licenseLockoutUntil = nil
                    self.licenseLockoutRemaining = 0
                    self.licenseLockoutTimer = nil
                    return
                }
            }
        }
    }

    private func stopLicenseLockoutCountdown() {
        licenseLockoutTimer?.cancel()
        licenseLockoutTimer = nil
    }

    /// Registra un intento fallido definitivo y aplica el bloqueo (20 min o el
    /// `retry` del servidor si es mayor). Persistente en Keychain; reporta
    /// `license.fail` sin datos sensibles.
    private func registerLicenseLockout(reason: String, minimum: TimeInterval = LicenseLockout.duration) {
        let status = LicenseLockout.registerFailure(reason: reason, minimum: minimum)
        licenseLockoutUntil = status.until
        licenseLockoutRemaining = max(1, Int(status.remaining.rounded(.up)))
        startLicenseLockoutCountdown()
        SecurityEventReporter.report(
            "license.fail",
            detail: "attempt=\(status.failures);reason=\(status.reason);build=\(AppVersion.build)",
            severity: "warning"
        )
    }

    /// Error genÃ©rico de credenciales: nunca revela formato ni estructura.
    private var genericLicenseError: String {
        "Clave incorrecta. RevÃ­sala en el panel."
    }

    /// Normaliza errores de red/credenciales para que un mensaje crudo del
    /// servidor no pueda revelar detalles del formato de la licencia.
    private func safeLoginError(_ error: Error) -> String {
        if let remote = error as? RemoteError {
            switch remote.code {
            case .invalidKey:
                return genericLicenseError
            case .rateLimited(_):
                return "Demasiados intentos. Espera unos minutos."
            case .server, .badResponse, .unknown:
                return "No se pudo validar la clave. IntÃ©ntalo de nuevo."
            default:
                break
            }
        }
        return (error as? LocalizedError)?.errorDescription
            ?? "No se pudo validar la clave. IntÃ©ntalo de nuevo."
    }

    func submitLicense() {
        guard licenseStep != .verifying else { return }
        loginError = nil
        licenseMessage = nil
        refreshLicenseLockout()
        guard !isLicenseLockedOut else { return }
        guard enforceSecurityGate(action: "login", countsAttempt: true) else { return }
        let key = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            // Un campo vacÃ­o NO cuenta como intento ni activa el bloqueo.
            loginError = "Escribe tu clave de licencia."
            return
        }
        guard RemoteConfig.isValidLicenseFormat(key) else {
            // Intento fallido definitivo: no se llama a la red y se aplica el
            // bloqueo de 20 minutos (el mensaje no revela el formato).
            licenseStep = .invalid
            loginError = genericLicenseError
            registerLicenseLockout(reason: "format")
            return
        }
        licenseStep = .verifying
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let verified = try await LicenseValidator.shared.validate(key: key)
                // ValidaciÃ³n correcta: se limpia cualquier bloqueo/contador.
                LicenseLockout.clear()
                self.refreshLicenseLockout()
                self.verifiedLicensePlan = verified.plan
                self.licenseStep = .idle
                self.licenseMessage = "Licencia verificada Â· paso 2: UDID"
                self.loginStage = .udid
                self.udidAccessStatus = "unknown"
                self.appendLog("Licencia validada Â· ahora verifica el UDID", kind: .success)
                self.showToast("Licencia verificada Â· ahora el UDID", style: .success)
            } catch let failure as LicenseValidator.Failure {
                self.applyLicenseFailure(failure)
                switch failure {
                case .invalidKey, .notFound:
                    self.registerLicenseLockout(reason: "rejected")
                case .rateLimited(let retry):
                    self.registerLicenseLockout(
                        reason: "rate_limited",
                        minimum: TimeInterval(max(Int(LicenseLockout.duration), retry))
                    )
                default:
                    // Red, mantenimiento, caducada, otro dispositivo, etc.: no
                    // cuentan como intento de clave y no bloquean.
                    break
                }
            } catch {
                self.licenseStep = .offline
                self.loginError = "No se pudo validar la licencia. Revisa tu conexiÃ³n."
            }
        }
    }

    /// Paso 2: registra el UDID pegado (obtenido en udid.tech) y abre la
    /// sesiÃ³n del Estudio con licencia + UDID.
    func submitUDID() {
        guard !udidBusy else { return }
        loginError = nil
        refreshLicenseLockout()
        guard !isLicenseLockedOut else { return }
        guard enforceSecurityGate(action: "login", countsAttempt: true) else { return }
        let key = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let udid = Self.normalizeUDID(udidInput)
        guard RemoteConfig.isValidLicenseFormat(key) else {
            loginStage = .license
            loginError = genericLicenseError
            registerLicenseLockout(reason: "format")
            return
        }
        guard !udid.isEmpty else {
            loginError = "Pega tu UDID o pulsa Â«Obtener UDIDÂ»."
            return
        }
        guard udid.count >= 16, udid.count <= 64 else {
            loginError = "UDID no vÃ¡lido. Debe tener 24 o 40 caracteres hexadecimales."
            return
        }
        guard let session = remoteSession else {
            // AÃºn no hay sesiÃ³n local: se crea al abrir la del Estudio.
            udidBusy = true
            Task { @MainActor [weak self] in
                await self?.performUDIDLogin(key: key, udid: udid)
            }
            return
        }
        _ = session
        udidBusy = true
        Task { @MainActor [weak self] in
            await self?.performUDIDLogin(key: key, udid: udid)
        }
    }

    private func performUDIDLogin(key: String, udid: String) async {
        do {
            let access = try await AuthService.shared.requestUDIDAccess(udid: udid, key: key)
            udidAccessStatus = access.status
            udidAccessRequired = access.required
            if access.required && access.status != "approved" {
                loginError = udidStatusMessage(access.status)
                udidBusy = false
                return
            }
            let studio = try await AuthService.shared.login(key: key, udid: udid)
            installStudioSession(studio, udid: udid)
        } catch {
            if let remote = error as? RemoteError {
                switch remote.code {
                case .invalidKey:
                    registerLicenseLockout(reason: "rejected")
                case .rateLimited(let retry):
                    registerLicenseLockout(
                        reason: "rate_limited",
                        minimum: TimeInterval(max(Int(LicenseLockout.duration), retry))
                    )
                default:
                    break
                }
            }
            let detail = safeLoginError(error)
            loginError = detail
            appendLog("UDID/Estudio: \(detail)", kind: .warning)
            udidBusy = false
        }
    }

    private func installStudioSession(_ studio: RemoteSession, udid: String) {
        var session = studio
        if session.license == nil || session.license?.isActive == false {
            session.license = RemoteLicense(
                plan: "Acceso UDID",
                note: "Dispositivo aprobado",
                expiresAt: 0,
                keyMasked: "UDID aprobado",
                activatedAt: 0,
                durationDays: nil
            )
        }
        SessionStore.shared.save(session)
        remoteSession = session
        studioSessionAvailable = true
        verifiedUDID = udid
        studioAccessError = nil
        // Login completado con licencia vÃ¡lida: no debe quedar bloqueo alguno.
        LicenseLockout.clear()
        refreshLicenseLockout()
        udidInput = ""
        udidBusy = false
        appendLog("UDID aprobado Â· sesiÃ³n del Estudio abierta", kind: .success)
        // El login NO termina aquÃ­: el tercer paso (UID de Free Fire) es
        // obligatorio. La sesiÃ³n ya estÃ¡ guardada, asÃ­ que matar la app en este
        // punto no pierde el acceso.
        prepareFFLinkStep()
    }

    /// Prepara la tarjeta del paso 3 con la identidad guardada (si la hay).
    private func prepareFFLinkStep() {
        let stored = FFIdentityStore.load()
        ffIdentity = stored
        ffUIDInput = stored?.uid ?? ""
        ffRegion = stored?.regionValue
            ?? FFRegion.from(preferences.ffRegionRaw)
            ?? .br
        // La opciÃ³n guardada solo vale si pertenece al mismo grupo que la
        // identidad; si no (p. ej. cuenta SG con preferencia BR por defecto),
        // se usa la primera opciÃ³n de ese grupo.
        let storedChoice = FFRegionChoice.choice(for: preferences.ffRegionChoiceRaw)
        ffRegionChoice = (storedChoice?.region == ffRegion ? storedChoice : nil)
            ?? FFRegionChoice.first(for: ffRegion)
            ?? .fallback
        ffRegionAuto = preferences.ffRegionAuto
        ffAccountRegion = stored?.accountRegion
        ffRegionSource = stored?.regionSource
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffLinkBusy = false
        ffNeedsLink = (stored == nil)
        // Se baja el banner "ACCESO CONCEDIDO" a idle: si no, se dibujarÃ­a
        // encima de la tarjeta del UID.
        licenseStep = .idle
        licenseMessage = "Dispositivo verificado Â· paso 3: Free Fire"
        loginStage = .freeFire
    }

    private func udidStatusMessage(_ status: String) -> String {
        switch status {
        case "pending":
            return "UDID pendiente de aprobaciÃ³n. EnvÃ­aselo al dueÃ±o del Estudio y vuelve a pulsar Â«VerificarÂ»."
        case "denied":
            return "El dueÃ±o del Estudio denegÃ³ este UDID. Contacta con soporte."
        case "unknown":
            return "UDID registrado. El dueÃ±o del Estudio debe aprobarlo antes de entrar."
        default:
            return "UDID no aprobado."
        }
    }

    static func normalizeUDID(_ raw: String) -> String {
        String(raw.uppercased().filter { $0.isHexDigit })
    }

    func backToLicense() {
        loginStage = .license
        udidInput = ""
        loginError = nil
        licenseMessage = nil
    }

    func refreshUDIDAccess(notify: Bool = false) {
        let udid = Self.normalizeUDID(udidInput)
        guard udid.count >= 16 else {
            if notify { self.showToast("Pega primero tu UDID", style: .error) }
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let access = try await AuthService.shared.fetchUDIDAccessStatus(udid: udid, key: self.licenseKey)
                self.udidAccessStatus = access.status
                self.udidAccessRequired = access.required
                self.udidAccessName = access.name
                if notify {
                    let label: String
                    switch access.status {
                    case "approved": label = "UDID aprobado Â· pulsa Verificar"
                    case "pending": label = "UDID pendiente de aprobaciÃ³n"
                    case "denied": label = "UDID denegado"
                    default: label = "UDID sin solicitud"
                    }
                    self.showToast(label, style: access.status == "approved" ? .success : .info)
                }
            } catch {
                if notify {
                    let detail = (error as? LocalizedError)?.errorDescription
                        ?? error.localizedDescription
                    self.showToast(detail, style: .error)
                }
            }
        }
    }

    // MARK: - Paso 3: UID de Free Fire

    /// Solo dÃ­gitos, mÃ¡ximo 15, mientras el usuario escribe. El pegado se
    /// valida con `FFUID.isValid` antes de llamar a la red, asÃ­ que un
    /// `12a345` falla en vez de convertirse en `12345`.
    func updateFFUID(_ value: String) {
        ffUIDInput = FFUID.digitsOnly(value)
        if ffLinkError != nil {
            ffLinkError = nil
            ffLinkFailure = nil
            // Corregir el UID empieza una racha nueva: el contador de fallos
            // transitorios no debe arrastrarse de una cuenta a otra.
            ffLinkTransientFailures = 0
        }
    }

    func updateFFRegion(_ region: FFRegion) {
        ffRegion = region
        ffRegionChoice = FFRegionChoice.first(for: region) ?? .fallback
        preferences.ffRegionRaw = region.rawValue
        preferences.ffRegionChoiceRaw = ffRegionChoice.id
        if ffLinkError != nil {
            ffLinkError = nil
            ffLinkFailure = nil
            ffLinkTransientFailures = 0
        }
    }

    /// SelecciÃ³n geogrÃ¡fica concreta (EE. UU., NorteamÃ©rica, SudamÃ©ricaâ€¦): al
    /// servidor le llega el grupo canÃ³nico, pero se conserva la elecciÃ³n.
    func updateFFRegionChoice(_ choice: FFRegionChoice) {
        ffRegionChoice = choice
        ffRegion = choice.region
        ffRegionAuto = false
        preferences.ffRegionRaw = choice.region.rawValue
        preferences.ffRegionChoiceRaw = choice.id
        preferences.ffRegionAuto = false
        if ffLinkError != nil {
            ffLinkError = nil
            ffLinkFailure = nil
            ffLinkTransientFailures = 0
        }
    }

    /// Vuelve a la detecciÃ³n automÃ¡tica de regiÃ³n (sin combo manual).
    func setFFRegionAuto(_ enabled: Bool) {
        ffRegionAuto = enabled
        preferences.ffRegionAuto = enabled
        if ffLinkError != nil {
            ffLinkError = nil
            ffLinkFailure = nil
            ffLinkTransientFailures = 0
        }
    }

    /// Â¿Se puede ofrecer la salida "Entrar sin outfit"?
    ///
    /// - `true` para cualquier estado degradado del servidor FF
    ///   (`apiNotConfigured`, `unavailable`, `upstream` 502/504, `rateLimited`
    ///   429/cuota, `catalogPending`, timeout, UDID no verificable).
    /// - `true` tambiÃ©n si el link ya fallÃ³ **2 veces** por red/servidor.
    /// - `false` para UID invÃ¡lido, `uid_not_found`, `region_invalid` y
    ///   `already_linked` con otro UID: ahÃ­ el usuario debe corregir o soporte.
    var ffCanSkipLink: Bool {
        guard let failure = ffLinkFailure else { return false }
        if failure.allowsOfflineSkip { return true }
        return failure.countsTowardSkipEscalation && ffLinkTransientFailures >= 2
    }

    /// TÃ­tulo del aviso de salida. La clave se localiza aquÃ­ para no duplicar
    /// el mapa en la vista.
    var ffSkipTitle: String {
        if ffLinkFailure == FFError.timedOut {
            return L10n.t("TIEMPO DE ESPERA AGOTADO", language)
        }
        if (ffLinkFailure == FFError.network || ffLinkFailure == FFError.server),
           ffLinkTransientFailures >= 2 {
            return L10n.t("SIN CONEXIÃ“N CON FF", language)
        }
        return L10n.t("SERVIDOR FF NO DISPONIBLE", language)
    }

    /// Mensaje de la salida. Explica siempre que el outfit se activarÃ¡ mÃ¡s
    /// tarde y que se puede vincular desde Aim.
    var ffSkipMessage: String {
        let key: String
        if ffLinkFailure == FFError.timedOut {
            key = "El servidor de Free Fire tardÃ³ demasiado en responder. Puedes entrar sin outfit: se activarÃ¡ mÃ¡s adelante y podrÃ¡s vincular tu UID desde Aim."
        } else if (ffLinkFailure == FFError.network || ffLinkFailure == FFError.server),
                  ffLinkTransientFailures >= 2 {
            key = "No pudimos conectar con Free Fire tras 2 intentos. Puedes entrar sin outfit: el outfit se activarÃ¡ cuando vincules tu UID desde Aim."
        } else {
            key = "El servidor de Free Fire no estÃ¡ disponible ahora mismo. Puedes entrar sin outfit: se activarÃ¡ cuando el servicio se recupere y podrÃ¡s vincular tu UID desde Aim."
        }
        return L10n.t(key, language)
    }

    var ffUIDIsValid: Bool {
        FFUID.isValid(FFUID.normalize(ffUIDInput))
    }

    func submitFFUID() {
        guard !ffLinkBusy, !isLoggedIn else { return }
        ffLinkError = nil
        ffLinkFailure = nil

        let uid = FFUID.normalize(ffUIDInput)
        guard FFUID.isValid(uid) else {
            registerFFLinkFailure(.invalidUID)
            return
        }

        // Identidad ya guardada y coincidente: se adopta sin volver a llamar al
        // servidor. Evita el 409 `ff_already_linked` al re-entrar en la app con
        // la misma cuenta.
        if let stored = ffIdentity ?? FFIdentityStore.load(),
           stored.matches(uid: uid, region: ffRegion) {
            adoptFFIdentity(stored)
            finishLogin()
            return
        }

        guard let session = remoteSession else {
            // Estado imposible en el flujo normal (el paso 2 abre la sesiÃ³n):
            // si ocurre, no se deja al usuario encerrado en el paso 3.
            ffNeedsLink = (ffIdentity == nil)
            finishLogin()
            return
        }

        ffLinkBusy = true
        ffLinkTask?.cancel()
        ffLinkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.ffLinkBusy = false }
            do {
                let link = try await FFAccountService.shared.link(
                    uid: uid,
                    regionCode: self.ffRegionAuto ? "auto" : self.ffRegion.serverCode,
                    session: session
                )
                try Task.checkCancellation()
                let detected = FFRegion.from(link.region) ?? self.ffRegion
                self.ffRegion = detected
                self.ffRegionChoice = FFRegionChoice.first(for: detected) ?? self.ffRegionChoice
                self.ffAccountRegion = link.accountRegion
                self.ffRegionSource = link.regionSource ?? "manual"
                let identity = FFIdentity(
                    uid: FFUID.normalize(link.uid),
                    region: detected.serverCode,
                    nickname: link.nickname,
                    avatarID: link.avatarID,
                    linkedAt: link.linkedAt ?? Date().timeIntervalSince1970,
                    accountRegion: link.accountRegion,
                    regionSource: link.regionSource,
                    isDemo: link.demo
                )
                // 0.5.1: el UID se guarda SIEMPRE en Keychain (tambiÃ©n en
                // demo) para no pedirlo otra vez; `isDemo` permite refrescar la
                // identidad cuando el servidor tenga API key real.
                if link.demo {
                    self.appendLog("Free Fire en modo DEMO Â· UID guardado", kind: .warning)
                } else {
                    // Sin UID (ni siquiera enmascarado) en logs.
                    self.appendLog("Free Fire vinculado", kind: .success)
                }
                FFIdentityStore.save(identity)
                self.adoptFFIdentity(identity)
                self.finishLogin()
            } catch is CancellationError {
                return
            } catch let error as FFError {
                if error == .cancelled { return }
                if error == .alreadyLinked,
                   let stored = self.ffIdentity ?? FFIdentityStore.load(),
                   stored.matches(uid: uid, region: self.ffRegion) {
                    // El servidor ya tenÃ­a este mismo UID: la operaciÃ³n es
                    // idempotente y no debe bloquear.
                    self.adoptFFIdentity(stored)
                    self.finishLogin()
                    return
                }
                self.registerFFLinkFailure(error)
            } catch let remote as RemoteError {
                self.registerFFLinkFailure(FFError.from(remote: remote))
            } catch {
                self.registerFFLinkFailure(.server)
            }
        }
    }

    /// VinculaciÃ³n/actualizaciÃ³n desde la app ya iniciada (hoja de Aim).
    ///
    /// `submitFFUID` estÃ¡ pensado para el login (y se bloquea si `isLoggedIn`);
    /// este mÃ©todo permite revincular la cuenta cuando el Estudio ya tiene API
    /// real, para salir del modo DEMO sin cerrar sesiÃ³n.
    func submitOrRelinkFFUID() {
        if isLoggedIn {
            relinkFFUID()
        } else {
            submitFFUID()
        }
    }

    func relinkFFUID() {
        guard !ffLinkBusy else { return }
        ffLinkError = nil
        ffLinkFailure = nil

        let uid = FFUID.normalize(ffUIDInput)
        guard FFUID.isValid(uid) else {
            registerFFLinkFailure(.invalidUID)
            return
        }
        guard let session = remoteSession else {
            ffLinkError = "La sesiÃ³n del Estudio no estÃ¡ disponible."
            return
        }

        ffLinkBusy = true
        ffLinkTask?.cancel()
        ffLinkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.ffLinkBusy = false }
            do {
                let link = try await FFAccountService.shared.link(
                    uid: uid,
                    regionCode: self.ffRegionAuto ? "auto" : self.ffRegion.serverCode,
                    session: session
                )
                try Task.checkCancellation()
                let detected = FFRegion.from(link.region) ?? self.ffRegion
                self.ffRegion = detected
                self.ffRegionChoice = FFRegionChoice.first(for: detected) ?? self.ffRegionChoice
                self.ffAccountRegion = link.accountRegion
                self.ffRegionSource = link.regionSource ?? "manual"
                let identity = FFIdentity(
                    uid: FFUID.normalize(link.uid),
                    region: detected.serverCode,
                    nickname: link.nickname,
                    avatarID: link.avatarID,
                    linkedAt: link.linkedAt ?? Date().timeIntervalSince1970,
                    accountRegion: link.accountRegion,
                    regionSource: link.regionSource,
                    isDemo: link.demo
                )
                FFIdentityStore.save(identity)
                self.adoptFFIdentity(identity)
                self.appendLog(link.demo
                               ? "Free Fire en modo DEMO Â· UID guardado"
                               : "Cuenta de Free Fire actualizada",
                               kind: link.demo ? .warning : .success)
                self.showToast(link.demo
                               ? "AÃºn en modo DEMO Â· configura la API en el Estudio"
                               : "Cuenta de Free Fire lista",
                               style: link.demo ? .info : .success)
            } catch is CancellationError {
                return
            } catch let error as FFError {
                if error == .cancelled { return }
                self.registerFFLinkFailure(error)
            } catch let remote as RemoteError {
                self.registerFFLinkFailure(FFError.from(remote: remote))
            } catch {
                self.registerFFLinkFailure(.server)
            }
        }
    }

    /// Salida operativa del paso 3. Solo debe invocarse cuando `ffCanSkipLink`
    /// es true: el resto de errores (UID invÃ¡lido, no encontrado, regiÃ³n mala,
    /// ya vinculado a otro UID) no permiten entrar.
    func skipFFUID() {
        guard ffCanSkipLink else { return }
        ffLinkTask?.cancel()
        ffLinkTask = nil
        ffLinkBusy = false
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffNeedsLink = (ffIdentity == nil)
        appendLog("Free Fire sin vincular Â· se pedirÃ¡ desde Aim", kind: .warning)
        finishLogin()
    }

    /// "Cambiar UDID": vuelve al paso 2 sin cerrar la sesiÃ³n ya abierta.
    func backToUDID() {
        ffLinkTask?.cancel()
        ffLinkTask = nil
        ffLinkBusy = false
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        loginStage = .udid
    }

    private func adoptFFIdentity(_ identity: FFIdentity) {
        ffIdentity = identity
        ffNeedsLink = false
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffLinkBusy = false
        ffUIDInput = identity.uid
        if let region = identity.regionValue {
            ffRegion = region
            preferences.ffRegionRaw = region.rawValue
        }
    }

    private func registerFFLinkFailure(_ error: FFError) {
        // El paso 3 NO toca licenseStep, NO registra LicenseLockout y NO cierra
        // la sesiÃ³n: un fallo de red o del servidor FF nunca bloquea el acceso
        // salvo que el usuario no tenga la salida operativa disponible.
        if error.countsTowardSkipEscalation {
            ffLinkTransientFailures += 1
        } else {
            ffLinkTransientFailures = 0
        }
        ffLinkFailure = error
        ffLinkError = error.errorDescription ?? "No se pudo vincular la cuenta."
        ffLinkBusy = false
        ffNeedsLink = (ffIdentity == nil)
        appendLog("Free Fire no vinculado (no bloqueante)", kind: .warning)
    }

    /// Limpieza del estado FF en memoria (demo/reset). No purga la cachÃ© de
    /// outfits: `signOut` es el Ãºnico punto que borra identidad y cachÃ©.
    func resetFFState() {
        ffLinkTask?.cancel()
        ffLinkTask = nil
        ffIdentity = nil
        ffNeedsLink = false
        ffUIDInput = ""
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffLinkBusy = false
    }

    private func applyLicenseFailure(_ failure: LicenseValidator.Failure) {
        loginError = failure.errorDescription
        switch failure {
        case .invalidKey, .notFound, .otherDevice, .udidInvalid, .ipaMismatch:
            licenseStep = .invalid
        case .expired, .revoked, .paused, .banned:
            licenseStep = .expired
        case .network, .rateLimited(_), .maintenance, .udidRequired, .server(_):
            licenseStep = .offline
        }
        appendLog("ValidaciÃ³n rechazada", kind: .warning)
    }

    private func finishLogin() {
        // Idempotente: "Vincular" y "Omitir" (o un doble toque) no pueden
        // ejecutar dos veces el arranque ni duplicar el log.
        guard !isLoggedIn else { return }
        if ffIdentity == nil {
            ffIdentity = FFIdentityStore.load()
        }
        isDemoSession = false
        isLoggedIn = true
        loginStage = .license
        udidInput = ""
        ffUIDInput = ""
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffLinkBusy = false
        ffLinkTask?.cancel()
        ffLinkTask = nil
        // Si no hay identidad FF, Aim mostrarÃ¡ el botÃ³n para vincular.
        ffNeedsLink = (ffIdentity == nil)
        licenseStep = .idle
        licenseMessage = nil
        loginError = nil
        LicenseLockout.clear()
        refreshLicenseLockout()
        selectedTab = .aim
        preferences.demoSession = false
        appendLog("Acceso concedido Â· servidor verificado", kind: .success)
        showToast("Acceso concedido", style: .success)
        startBootSequence()
        startKillSwitchHeartbeat()
        scheduleActivationPrepare()
    }

    /// Pantalla de inicializaciÃ³n posterior al login. Da tiempo a que el
    /// tablero y la vista 3D de AIM se construyan antes de mostrar la interfaz.
    func startBootSequence() {
        guard !isDemoSession else { return }
        bootTask?.cancel()
        showBootSequence = true
        bootProgress = 0
        bootStatus = "Verificando acceso"
        bootTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let steps: [(String, Double, UInt64)] = [
                ("Verificando licencia", 0.18, 160_000_000),
                ("Abriendo sesiÃ³n segura", 0.48, 210_000_000),
                ("Iniciando motor JARVIS", 0.76, 220_000_000),
                ("Interfaz lista", 1.0, 170_000_000)
            ]
            for step in steps {
                guard !Task.isCancelled else { return }
                self.bootStatus = step.0
                withAnimation(.easeInOut(duration: 0.42)) {
                    self.bootProgress = step.1
                }
                try? await Task.sleep(nanoseconds: step.2)
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.42)) {
                self.showBootSequence = false
            }
            self.bootTask = nil
        }
    }

    /// La sesión pertenecía a otra firma/clave de instalación. Se borra la
    /// sesión local y se pide licencia otra vez para registrar la clave actual.
    @MainActor
    private func handleSessionInvalidated() {
        guard !isDemoSession, isLoggedIn || remoteSession != nil else { return }
        appendLog("La firma de instalación cambió: se cierra la sesión para revalidar.", kind: .warning)
        signOut()
        licenseStep = .sessionExpired
        licenseMessage = "La firma de esta instalación cambió. Valida tu licencia otra vez para registrar este dispositivo."
        showToast("Vuelve a validar tu licencia", style: .error)
    }

    func signOut() {
        let current = remoteSession
        stopKillSwitchHeartbeat()
        bootTask?.cancel()
        bootTask = nil
        showBootSequence = false
        prepareTask?.cancel()
        prepareTask = nil
        preparing = false
        prepareQueued = false
        if SandboxPatchEngine.shared.hasJournal {
            Task.detached(priority: .userInitiated) {
                try? SandboxPatchEngine.shared.restore()
            }
        }
        clearTransientPatchWork()
        preparedPackages = []
        preparedConfigKey = nil
        activeConfigKey = nil
        activationState = .inactive
        remoteSession = nil
        studioSessionAvailable = false
        isLoggedIn = false
        isDemoSession = false
        licenseStep = .idle
        licenseMessage = nil
        loginError = nil
        licenseKey = ""
        loginStage = .license
        udidInput = ""
        verifiedUDID = ""
        udidAccessStatus = "unknown"
        udidAccessRequired = false
        udidBusy = false
        // Free Fire: identidad fuera de Keychain y cachÃ© de outfits borrada
        // (nunca debe verse el outfit de la cuenta anterior).
        ffLinkTask?.cancel()
        ffLinkTask = nil
        ffIdentity = nil
        ffNeedsLink = false
        ffUIDInput = ""
        ffLinkError = nil
        ffLinkFailure = nil
        ffLinkTransientFailures = 0
        ffLinkBusy = false
        FFIdentityStore.clear()
        PreparedPackageStore.clear()
        Task { await OutfitService.shared.purgeCache() }
        preferences.demoSession = false
        aimSync = .idle
        holoSync = .idle
        SessionStore.shared.clear()
        dismissSheet()
        appendLog("SesiÃ³n cerrada", kind: .info)
        Task { await AuthService.shared.logout(session: current) }
    }

    // MARK: - ActivaciÃ³n real (paquetes .3106 + motor)

    var hasActivationSelection: Bool {
        selectedAim != .none || holoEnabled
    }

    // MARK: - InformaciÃ³n real de la pantalla de inicializaciÃ³n

    var bootLicensePlan: String {
        remoteSession?.license?.plan ?? "Sin plan"
    }

    var bootLicenseMasked: String {
        remoteSession?.license?.keyMasked ?? "â€”"
    }

    var bootUDIDMasked: String {
        let clean = Self.normalizeUDID(verifiedUDID)
        guard clean.count > 6 else { return clean.isEmpty ? "â€”" : clean }
        return "â€¢â€¢â€¢â€¢â€¢â€¢" + clean.suffix(6)
    }

    var bootDeviceLine: String {
        "\(RealDevice.modelLabel) Â· iOS \(RealDevice.systemVersion)"
    }

    var bootServerLine: String {
        (studioSessionAvailable ? "CONECTADO" : "SIN SESIÃ“N") + " Â· " + (RemoteConfig.studioBase.host ?? "estudio")
    }

    var bootEngineLine: String {
        switch ExploitSupport.backend {
        case .kernel: return kernelUnlocked ? "MOTOR CLÃSICO Â· ACTIVO" : "MOTOR CLÃSICO Â· BLOQUEADO"
        case .badQuery: return "MOTOR A Â· MHA"
        case .worseQuery: return "MOTOR B Â· APP GROUP"
        case .unsupported: return "NO DISPONIBLE"
        }
    }

    var bootSelectionLine: String {
        let aim = selectedAim == .none ? "None" : selectedAim.title
        let holo = holoEnabled ? selectedHoloArt.title : "Sin holo"
        return "AIM: \(aim) Â· HOLO: \(holo)"
    }

    var bootVoiceLine: String {
        voiceEnabled ? "ACTIVA" : "STANDBY"
    }

    var bootVersionLine: String {
        "v\(AppVersion.text)"
    }

    var bootLicenseExpiry: String {
        guard let expires = remoteSession?.license?.expiresAt else { return "â€”" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "dd MMM yyyy"
        return formatter.string(from: Date(timeIntervalSince1970: expires)).uppercased()
    }

    var bootAppLine: String {
        "JARVIS v\(AppVersion.text) Â· \(RealDevice.systemLine)"
    }

    var bootPackagesLine: String {
        if preparedPackages.isEmpty { return "Sin paquetes preparados" }
        return "\(preparedPackages.count) paquete(s) preparado(s)"
    }

    private var activationConfigKey: String {
        Self.makeActivationConfigKey(
            aim: selectedAim,
            holoEnabled: holoEnabled,
            art: selectedHoloArt,
            game: selectedHoloGame,
            speed: holoSpeed,
            intensity: holoIntensity
        )
    }

    /// Clave de configuración de la preparación. Velocidad e intensidad solo
    /// cuentan con holo activo y se redondean a décimos: el ruido binario del
    /// slider no debe invalidar la clave. `speed == nil` conserva el formato
    /// antiguo (sobrescripciones guardadas antes de 0.10.5).
    private static func makeActivationConfigKey(
        aim: AimType,
        holoEnabled: Bool,
        art: HoloArt,
        game: HoloGame,
        speed: Double?,
        intensity: Double?
    ) -> String {
        var key = "\(aim.rawValue)|\(holoEnabled ? art.remoteToken : "none")|\(game.title)"
        if holoEnabled, let speed, let intensity {
            key += "|\(Int((speed * 10).rounded()))|\(Int((intensity * 10).rounded()))"
        }
        return key
    }

    /// Componente que se prepara/activa aparte (botón HOLO o botón AIM).
    private enum PendingComponentActivate {
        case holoOnly
        case aimOnly
    }

    /// Clave de configuración del componente pendiente, o `nil` si la UI ya
    /// no permite ese componente (se cancela la activación por componente).
    private func componentConfigKey(for component: PendingComponentActivate) -> String? {
        switch component {
        case .holoOnly:
            guard holoEnabled else { return nil }
            return Self.makeActivationConfigKey(
                aim: .none,
                holoEnabled: true,
                art: selectedHoloArt,
                game: selectedHoloGame,
                speed: holoSpeed,
                intensity: holoIntensity
            )
        case .aimOnly:
            guard selectedAim != .none else { return nil }
            return Self.makeActivationConfigKey(
                aim: selectedAim,
                holoEnabled: false,
                art: selectedHoloArt,
                game: selectedHoloGame,
                speed: nil,
                intensity: nil
            )
        }
    }

    /// Clave que la preparación/activación en curso debe respetar: la del
    /// componente (HOLO/AIM solo) o la de la selección completa de la UI.
    private var expectedPrepareKey: String {
        if let pending = pendingComponentActivate {
            return componentConfigKey(for: pending) ?? activationConfigKey
        }
        return activationConfigKey
    }

    /// `true` si la sesión activa ya lleva Aim / Holo (para los botones).
    var activeIncludesAim: Bool {
        guard activationState == .active, let key = activeConfigKey else { return false }
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard let first = parts.first else { return false }
        return first != AimType.none.rawValue
    }

    var activeIncludesHolo: Bool {
        guard activationState == .active, let key = activeConfigKey else { return false }
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts[1] != "none"
    }

    /// Relación entre la sesión `active` y la selección actual (activación
    /// incremental al 40%): solo se permite adición pura (Aim sobre Holo en
    /// frío, o Holo sobre Aim); cualquier cambio de lo ya escrito exige
    /// DESACTIVAR.
    private enum SelectionDelta {
        case none
        case addAim
        case addHolo
        case incompatible
    }

    /// Relacion entre la sesion `active` y la seleccion actual (activacion
    /// incremental al 40%): solo se permite adicion pura (Aim sobre Holo en
    /// frio, o Holo sobre Aim); cualquier cambio de lo ya escrito exige
    /// DESACTIVAR.
    ///
    /// 0.10.16: Arte/Juego se comparan con las 3 primeras partes de la clave;
    /// velocidad/intensidad solo se exigen iguales cuando el Aim ya esta
    /// escrito (cambiar el tuning exige desactivar). Asi una clave antigua, o
    /// un ajuste distinto del Holo, ya no bloquea "anadir Aim al 40%" sobre un
    /// Holo activado en frio (era el motivo de que AIM · 40% no hiciera nada).
    private func selectionDelta(fromActive activeKey: String, to candidateKey: String) -> SelectionDelta {
        let a = activeKey.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let c = candidateKey.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard a.count >= 3, c.count >= 3 else { return .incompatible }
        // El paquete Aim depende del token de juego: debe coincidir siempre.
        guard a[2] == c[2] else { return .incompatible }
        let activeAim = a[0]
        let candidateAim = c[0]
        let activeHasHolo = a[1] != "none"
        let candidateHasHolo = c[1] != "none"
        if activeHasHolo && candidateHasHolo {
            guard a[1] == c[1] else { return .incompatible }
            if activeAim == candidateAim {
                // Misma configuracion: reaplicar solo si el tuning coincide.
                guard tuningPartsEqual(a, c) else { return .incompatible }
                return .none
            }
            if activeAim == AimType.none.rawValue, candidateAim != AimType.none.rawValue {
                // Anadir Aim sobre el Holo ya aplicado: el tuning no puede
                // cambiar en el mismo gesto (si cambio, exige DESACTIVAR).
                guard tuningPartsEqual(a, c) else { return .incompatible }
                return .addAim
            }
            return .incompatible
        }
        if !activeHasHolo, candidateHasHolo {
            guard activeAim == candidateAim else { return .incompatible }
            return .addHolo
        }
        if activeHasHolo, !candidateHasHolo {
            return .incompatible
        }
        if activeAim == candidateAim { return .none }
        if activeAim == AimType.none.rawValue, candidateAim != AimType.none.rawValue {
            return .addAim
        }
        return .incompatible
    }

    /// Velocidad/intensidad del Holo iguales, o ausentes en ambas claves
    /// (sobrescrituras anteriores a 0.10.5). Solo se usa cuando ambos
    /// componentes ya estan activos.
    private func tuningPartsEqual(_ a: [String], _ c: [String]) -> Bool {
        // Clave antigua (anterior a 0.10.5, sin velocidad/intensidad):
        // compatible con la actual para no bloquear la adicion del Aim.
        guard a.count > 3, c.count > 3 else { return true }
        guard a[3] == c[3] else { return false }
        if a.count > 4, c.count > 4, a[4] != c[4] { return false }
        return true
    }

    /// `true` cuando la sesión activa no lleva Aim: el selector de Aim se
    /// desbloquea para añadirlo al 40% sin desactivar el Holo.
    var canAddAimWhileActive: Bool {
        guard activationState == .active, let key = activeConfigKey else { return false }
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard let first = parts.first else { return false }
        return first == AimType.none.rawValue
    }

    /// `true` cuando la sesión activa no lleva Holo: se puede añadir Holo
    /// (sobre Aim ya activo) sin desactivar. El Holo recién añadido solo
    /// pintará con FF cerrado (lectura de shaders al arrancar).
    var canAddHoloWhileActive: Bool {
        guard activationState == .active, let key = activeConfigKey else { return false }
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts[1] == "none"
    }

    /// `true` si hay sesión activa y la selección actual es una adición pura
    /// aún no preparada en `stagedIncrementalPackages`.
    var needsIncrementalPrepareForCurrentSelection: Bool {
        guard activationState == .active, let activeKey = activeConfigKey else { return false }
        switch selectionDelta(fromActive: activeKey, to: activationConfigKey) {
        case .addAim, .addHolo:
            return stagedConfigKey != activationConfigKey || stagedIncrementalPackages.isEmpty
        case .none, .incompatible:
            return false
        }
    }

    /// `true` cuando el delta de la selección actual ya está stageado y
    /// ACTIVAR puede hacer `appendActive` sin volver a preparar.
    var hasStagedIncrementalForCurrentSelection: Bool {
        activationState == .active
            && !stagedIncrementalPackages.isEmpty
            && stagedConfigKey == activationConfigKey
    }

    private var engineIsSupported: Bool {
        ExploitSupport.backend != .unsupported
    }

    /// Lanza la preparaciÃ³n en segundo plano cuando cambia la selecciÃ³n.
    /// AsÃ­ al pulsar ACTIVAR en el 40% solo queda escribir (rÃ¡pido).
    // MARK: - Paquete preparado cifrado (Atajo tras reinicio)

    /// Carga el paquete preparado cifrado y restaura la selección, para que el
    /// Atajo ACTIVAR siga funcionando si iOS mató JARVIS. Se acepta un journal
    /// `prepared` (sin escrituras → lista para ACTIVAR) o `active` (escrituras
    /// verificadas → sesión recuperada para reaplicar al 40% o DESACTIVAR).
    private func restorePreparedPackagesIfAvailable() {
        // En sesión DEMO nunca se carga un paquete de parches.
        guard !isDemoSession else { return }
        guard let envelope = PreparedPackageStore.load() else { return }
        let engine = SandboxPatchEngine.shared
        let activeSession = engine.hasActiveSession
        guard activeSession || engine.hasPreparedSession else {
            PreparedPackageStore.clear()
            return
        }
        guard let aim = AimType(rawValue: envelope.aimRaw),
              let art = HoloArt(rawValue: envelope.holoArtRaw),
              let game = HoloGame(rawValue: envelope.holoGameRaw) else {
            PreparedPackageStore.clear()
            return
        }
        selectedAim = aim
        holoEnabled = envelope.holoEnabled
        selectedHoloArt = art
        selectedHoloGame = game
        // Las sobrescripciones nuevas guardan speed/intensity; las antiguas
        // (nil) conservan el formato de clave y el ajuste de preferencias.
        if let speed = envelope.holoSpeed { holoSpeed = speed }
        if let intensity = envelope.holoIntensity { holoIntensity = intensity }
        let expected = Self.makeActivationConfigKey(
            aim: aim,
            holoEnabled: envelope.holoEnabled,
            art: art,
            game: game,
            speed: envelope.holoSpeed,
            intensity: envelope.holoIntensity
        )
        guard envelope.configKey == expected else {
            PreparedPackageStore.clear()
            return
        }
        preparedPackages = envelope.packages
        preparedConfigKey = envelope.configKey
        activeConfigKey = envelope.activeConfigKey ?? envelope.configKey
        stagedIncrementalPackages = []
        stagedConfigKey = nil
        aimSync = .applied
        holoSync = envelope.holoEnabled ? .applied : .idle
        if activeSession {
            // Journal ya ACTIVO: se recupera la sesión (activatedAt = ahora
            // para que el auto-restaurar de seguridad siga operando) y el
            // toque del 40% reescribe en vez de pedir re-preparación.
            activationState = .active
            activatedAt = Date()
            appendLog("Sesión activa recuperada · lista para reaplicar", kind: .success)
        } else {
            activationState = .ready
            appendLog("Preparación cifrada recuperada · lista para ACTIVAR", kind: .success)
        }
    }

    /// Guarda el paquete preparado (cifrado) para sobrevivir a un cierre/kill.
    private func persistPreparedPackages(_ packages: [PreparedPatchPackage]) {
        guard !packages.isEmpty else { return }
        let configKey = preparedConfigKey ?? activationConfigKey
        // aimRaw del paquete ESCRITO (clave del componente), no la UI: si se
        // activó solo HOLO con Aim elegido, el envelope debe cuadrar con la clave.
        let keyParts = configKey.split(separator: "|", omittingEmptySubsequences: false)
        let aimRawFromKey = keyParts.first.map(String.init) ?? selectedAim.rawValue
        let holoFromKey = keyParts.count >= 2 && keyParts[1] != "none"
        let envelope = PreparedPackageEnvelope(
            configKey: configKey,
            activeConfigKey: activeConfigKey,
            aimRaw: aimRawFromKey,
            holoEnabled: holoFromKey,
            holoArtRaw: selectedHoloArt.rawValue,
            holoGameRaw: selectedHoloGame.rawValue,
            holoSpeed: holoFromKey ? holoSpeed : nil,
            holoIntensity: holoFromKey ? holoIntensity : nil,
            savedAt: Date(),
            packages: packages
        )
        let generation = PreparedPackageStore.currentGeneration()
        Task.detached(priority: .utility) {
            // Si desactivamos/limpiamos antes de que termine, save aborta y no
            // deja bytes escritos después del clear.
            try? PreparedPackageStore.save(envelope, generation: generation)
        }
    }

    /// PREPARAR pulsado por el usuario: preparación inmediata (sin debounce),
    /// para que el botón se sienta natural cuando ya está desactivado.
    func prepareActivationNow() {
        guard hasActivationSelection,
              !activationState.isBusy,
              !isDemoSession else { return }
        // Con sesión ACTIVA solo se prepara si la selección es una adición
        // pura (incremental al 40%); el resto ya lo bloquea prepareActivation.
        if activationState == .active, !needsIncrementalPrepareForCurrentSelection {
            return
        }
        prepareTask?.cancel()
        pendingPrepareKey = nil
        prepareTask = Task { @MainActor [weak self] in
            await self?.prepareActivation(force: true)
        }
    }

    func scheduleActivationPrepare() {
        guard hasActivationSelection else {
            if !activationState.isActive && activationState != .unsupported("") {
                activationState = .inactive
            }
            return
        }
        if isDemoSession { return }
        // Una activación por componente (HOLO/AIM solo) en curso no debe ser
        // invalidada por el debounce de la selección completa de la UI.
        if pendingComponentActivate != nil { return }
        guard remoteSession != nil else {
            appendLog("Preparación omitida: sin sesión del Estudio", kind: .warning)
            showToast("Sin sesión del Estudio: valida tu licencia para preparar", style: .error)
            return
        }
        let key = activationConfigKey
        refreshPatchEngineStateFromJournal()
        guard enforceSecurityGate(action: "prepare", countsAttempt: false) else {
            activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed(securityWarning ?? "Bloqueado por seguridad.")
            return
        }
        // Selecciones durante una preparación en curso: encolar la última y
        // cancelar la espera actual. Debe ir ANTES del guard de isBusy porque
        // .preparing cuenta como busy y, si no, el cambio se perdería.
        if preparing {
            if preparingConfigKey == key { return }
            prepareQueued = true
            prepareTask?.cancel()
            return
        }
        if activationState == .active {
            let delta = selectionDelta(fromActive: activeConfigKey ?? preparedConfigKey ?? "", to: key)
            switch delta {
            case .none:
                appendLog("Preparación omitida: ya está ACTIVO", kind: .info)
                showToast("Ya está ACTIVO: desactiva en Aim para cambiar", style: .info)
                return
            case .incompatible:
                appendLog("Preparación omitida: cambio incompatible con la sesión activa", kind: .info)
                showToast("Desactiva en Aim para cambiar Aim/Holo", style: .info)
                return
            case .addAim, .addHolo:
                // Adición pura: se prepara SOLO el componente nuevo (delta)
                // sin tocar el journal; ACTIVAR lo añadirá con appendActive.
                if stagedConfigKey == key, !stagedIncrementalPackages.isEmpty {
                    return
                }
                break
            }
        }
        guard !activationState.isBusy else { return }
        guard engineIsSupported else {
            activationState = .unsupported(engineUnavailableMessage)
            return
        }
        if Date() < prepareBlockedUntil {
            let seconds = Int(ceil(prepareBlockedUntil.timeIntervalSinceNow))
            appendLog("Preparación en espera: límite del servidor · reintenta en \(seconds) s", kind: .warning)
            showToast("Límite del servidor · reintenta en \(seconds) s", style: .info)
            return
        }
        if preparedConfigKey == key, !preparedPackages.isEmpty, activationState.isReady {
            return
        }
        if activationState.isReady, let prepared = preparedConfigKey, prepared != key {
            appendLog("Opción cambiada: el paquete preparado anterior queda invalidado", kind: .warning)
            showToast("Cambiar Aim/Holo invalida el paquete preparado · se prepara de nuevo", style: .info)
        }
        // Evitar reiniciar el debounce por dobles disparos de la misma opción.
        if let pending = pendingPrepareKey, pending == key, prepareTask != nil {
            return
        }
        prepareTask?.cancel()
        pendingPrepareKey = key
        prepareTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.pendingPrepareKey == key { self.pendingPrepareKey = nil }
            if self.preparing {
                self.prepareQueued = true
                return
            }
            guard key == self.activationConfigKey else { return }
            await self.prepareActivation(force: false)
        }
    }

    /// Genera los paquetes en el servidor, los decodifica y hace el backup de
    /// los originales. No escribe nada en el juego todavÃ­a.
    private func prepareActivation(force: Bool) async {
        guard !preparing else {
            prepareQueued = true
            return
        }
        preparing = true
        defer {
            preparing = false
            preparingConfigKey = nil
            if prepareQueued {
                prepareQueued = false
                scheduleActivationPrepare()
            }
        }
        guard enforceSecurityGate(action: "prepare", countsAttempt: false) else {
            // Con journal activo no se degrada a FAILED (el delta no se tocó).
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            autoAppendAfterPrepare = false
            activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed(securityWarning ?? "Bloqueado por seguridad.")
            return
        }
        if !studioSessionAvailable {
            await ensureStudioSession()
        }
        guard !isDemoSession, studioSessionAvailable, let session = remoteSession else {
            let detail = studioAccessError ?? "El servidor del Estudio no abriÃ³ sesiÃ³n."
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            autoAppendAfterPrepare = false
            activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed("Estudio: \(detail) Vuelve a validar tu licencia.")
            return
        }
        guard engineIsSupported else {
            if !SandboxPatchEngine.shared.isActive {
                activationState = .unsupported(engineUnavailableMessage)
            }
            return
        }
        guard !requiresKernelUnlock else {
            if SandboxPatchEngine.shared.isActive {
                activationState = .active
            } else {
                activationState = .failed("iOS 17/18: pulsa DESBLOQUEAR el motor (en Aim) antes de preparar el paquete. El motor clÃ¡sico tarda 10â€“30 s y hay que hacerlo una vez por lanzamiento.")
            }
            return
        }
        guard hasActivationSelection else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = .inactive
            return
        }
        let key = expectedPrepareKey
        if let pending = pendingComponentActivate, componentConfigKey(for: pending) == nil {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            autoAppendAfterPrepare = false
            activationState = SandboxPatchEngine.shared.isActive ? .active : .inactive
            return
        }
        // Sesión ACTIVA: solo se prepara un delta puro (Aim sobre Holo en
        // frío, o Holo sobre Aim); el journal no se toca hasta appendActive.
        // La activación por componente solo corre con el journal inactivo.
        var incrementalDelta: SelectionDelta?
        if SandboxPatchEngine.shared.isActive, pendingComponentActivate == nil {
            switch selectionDelta(fromActive: activeConfigKey ?? preparedConfigKey ?? "", to: key) {
            case .none:
                activationState = .active
                return
            case .incompatible:
                // La sesión sigue activa: no se degrada a FAILED (el journal
                // no se tocó); solo se avisa de que hay que desactivar.
                appendLog("Cambio incompatible con la sesión activa · desactiva para cambiar", kind: .warning)
                showToast("Desactiva en Aim para cambiar Aim/Holo", style: .info)
                activationState = .active
                return
            case .addAim:
                incrementalDelta = .addAim
            case .addHolo:
                incrementalDelta = .addHolo
            }
        }
        if !force, preparedConfigKey == key, !preparedPackages.isEmpty, incrementalDelta == nil {
            activationState = .ready
            return
        }
        if incrementalDelta != nil,
           stagedConfigKey == key, !stagedIncrementalPackages.isEmpty {
            activationState = .active
            return
        }
        preparingConfigKey = key
        let prepareStarted = Date()
        activationState = .preparing
        aimSync = .syncing
        holoSync = .syncing
        // El delta usa una clave de caché aparte: la clave completa podría
        // traer de vuelta AMBOS paquetes (aim+holo) y el append fallaría por
        // duplicado con lo ya activo.
        let cacheKey = incrementalDelta == nil ? key : "delta:\(key)"
        do {
            // Caché corta por configuración: tocar A→B→A no vuelve a pedir los
            // mismos paquetes al servidor (la red es la parte más lenta y la
            // que provoca 429 si el usuario explora opciones rápido).
            let remotePackages: [RemotePreparedPackage]
            if let cached = remotePackageCache[cacheKey],
               Date().timeIntervalSince(cached.at) < Self.remotePackageCacheTTL {
                remotePackages = cached.packages
            } else {
                let udid = verifiedUDID.isEmpty ? (remoteSession?.udid ?? "") : verifiedUDID
                if let incrementalDelta {
                    // Solo el componente NUEVO (el otro ya está en el journal).
                    switch incrementalDelta {
                    case .addAim:
                        let aimPackage = try await RemoteControlService.shared.prepareAim(
                            aim: selectedAim.rawValue,
                            game: RemoteControlService.shared.aimGameToken(for: selectedHoloGame),
                            session: session,
                            udid: udid
                        )
                        remotePackages = [aimPackage]
                    case .addHolo:
                        let holoPackage = try await RemoteControlService.shared.prepareHolo(
                            art: selectedHoloArt,
                            game: selectedHoloGame,
                            speed: holoSpeed,
                            intensity: holoIntensity,
                            session: session,
                            udid: udid
                        )
                        remotePackages = [holoPackage]
                    case .none, .incompatible:
                        remotePackages = []
                    }
                } else if let component = self.pendingComponentActivate {
                    // Activación por componente: SOLO ese paquete, aunque la
                    // UI tenga el otro seleccionado (botón HOLO / AIM · 40%).
                    switch component {
                    case .holoOnly:
                        let holoPackage = try await RemoteControlService.shared.prepareHolo(
                            art: selectedHoloArt,
                            game: selectedHoloGame,
                            speed: holoSpeed,
                            intensity: holoIntensity,
                            session: session,
                            udid: udid
                        )
                        remotePackages = [holoPackage]
                    case .aimOnly:
                        let aimPackage = try await RemoteControlService.shared.prepareAim(
                            aim: selectedAim.rawValue,
                            game: RemoteControlService.shared.aimGameToken(for: selectedHoloGame),
                            session: session,
                            udid: udid
                        )
                        remotePackages = [aimPackage]
                    }
                } else if selectedAim != .none, holoEnabled {
                    // Aim y Holo en paralelo: reduce casi a la mitad la espera
                    // de red de una preparación (solo se ejecuta una a la vez).
                    async let aimRequest = RemoteControlService.shared.prepareAim(
                        aim: selectedAim.rawValue,
                        game: RemoteControlService.shared.aimGameToken(for: selectedHoloGame),
                        session: session,
                        udid: udid
                    )
                    async let holoRequest = RemoteControlService.shared.prepareHolo(
                        art: selectedHoloArt,
                        game: selectedHoloGame,
                        speed: holoSpeed,
                        intensity: holoIntensity,
                        session: session,
                        udid: udid
                    )
                    let (aimPackage, holoPackage) = try await (aimRequest, holoRequest)
                    remotePackages = [aimPackage, holoPackage]
                } else if selectedAim != .none {
                    let aimPackage = try await RemoteControlService.shared.prepareAim(
                        aim: selectedAim.rawValue,
                        game: RemoteControlService.shared.aimGameToken(for: selectedHoloGame),
                        session: session,
                        udid: udid
                    )
                    remotePackages = [aimPackage]
                } else if holoEnabled {
                    let holoPackage = try await RemoteControlService.shared.prepareHolo(
                        art: selectedHoloArt,
                        game: selectedHoloGame,
                        speed: holoSpeed,
                        intensity: holoIntensity,
                        session: session,
                        udid: udid
                    )
                    remotePackages = [holoPackage]
                } else {
                    remotePackages = []
                }
                if Task.isCancelled {
                    activationState = SandboxPatchEngine.shared.isActive ? .active : .inactive
                    return
                }
                if !remotePackages.isEmpty {
                    remotePackageCache[cacheKey] = (remotePackages, Date())
                    if remotePackageCache.count > Self.remotePackageCacheLimit {
                        let oldest = remotePackageCache.min { $0.value.at < $1.value.at }?.key
                        if let oldest { remotePackageCache.removeValue(forKey: oldest) }
                    }
                }
            }
            guard key == self.expectedPrepareKey, !Task.isCancelled else {
                activationState = SandboxPatchEngine.shared.isActive ? .active : .inactive
                return
            }
            guard !remotePackages.isEmpty else {
                if self.pendingComponentActivate != nil {
                    self.pendingComponentActivate = nil
                    self.autoActivateAfterPrepare = false
                }
                activationState = SandboxPatchEngine.shared.isActive ? .active : .inactive
                return
            }
            let (packages, shaderRemaps) = try await Task.detached(priority: .userInitiated) { () throws -> ([PreparedPatchPackage], [String]) in
                var prepared: [PreparedPatchPackage] = []
                var remaps: [String] = []
                for remote in remotePackages {
                    let decoded = try PatchPackageCodec.decode(remote.data, password: nil)
                    guard !decoded.project.rules.isEmpty else {
                        throw PatchEngineError.invalidPackage
                    }
                    // Free Fire cambia el nombre del bundle de shaders entre
                    // versiones. Holo trae un nombre fijo; si no existe, buscar
                    // el shaders.* real del contenedor para que el parche se
                    // aplique en la versión actual del juego.
                    var project = decoded.project
                    remaps.append(contentsOf: ShaderTargetRemap.apply(to: &project))
                    prepared.append(
                        PreparedPatchPackage(
                            label: remote.label,
                            project: project,
                            sha256: remote.sha256
                        )
                    )
                }
                let engine = SandboxPatchEngine.shared
                if incrementalDelta == nil {
                    // Ruta normal: el journal no está activo (o no hay delta).
                    if engine.hasJournal, !engine.isActive {
                        // B-1: una preparaciÃ³n sin escrituras se puede descartar; si
                        // no fuera seguro, `reprepare` la reintenta/decide.
                        _ = engine.discardPrepared()
                    }
                    if engine.hasJournal, !engine.isActive {
                        try engine.reprepare(packages: prepared)
                    } else {
                        try engine.prepare(packages: prepared)
                    }
                }
                // Delta incremental: NO se toca el journal (sigue `active` con
                // los paquetes antiguos); solo se stagean para appendActive.
                return (prepared, remaps)
            }.value

            guard key == self.expectedPrepareKey, !Task.isCancelled else {
                // La selección cambió mientras se respaldaba. Con journal
                // activo se vuelve a `.active`; si no, `.inactive`.
                if self.pendingComponentActivate != nil {
                    self.pendingComponentActivate = nil
                    self.autoActivateAfterPrepare = false
                }
                self.activationState = SandboxPatchEngine.shared.isActive ? .active : .inactive
                return
            }
            if let incrementalDelta {
                self.stagedIncrementalPackages = packages
                self.stagedConfigKey = key
                // La sesión sigue ACTIVA; el staging no se persiste (si iOS
                // mata JARVIS se re-prepara el delta en la próxima vuelta).
                self.activationState = .active
                self.aimSync = .applied
                self.holoSync = holoEnabled ? .applied : .idle
                let component = incrementalDelta == .addAim ? "Aim" : "Holo"
                self.appendLog("\(component) listo para añadir · originales respaldados (sin tocar el journal)", kind: .success)
                if !shaderRemaps.isEmpty {
                    self.appendLog("Shaders remapeados al juego actual: \(shaderRemaps.joined(separator: ", "))", kind: .info)
                }
                let prepareMs = Int(Date().timeIntervalSince(prepareStarted) * 1000)
                self.appendLog("Preparación del delta completada en \(prepareMs) ms", kind: .info)
                // AIM · 40% en un solo toque: si el usuario vino de
                // `activateAimAt40`/`activateHoloOnly`, añadir ya sin AÑADIR.
                if self.autoAppendAfterPrepare {
                    self.autoAppendAfterPrepare = false
                    self.startIncrementalAppend(thenOpenFreeFire: false)
                } else {
                    self.showToast("Listo · pulsa AÑADIR para añadir al 40%", style: .success)
                }
                return
            }
            self.preparedPackages = packages
            self.preparedConfigKey = key
            self.activationState = .ready
            let scopeAim: AimType
            let scopeHolo: Bool
            if let pending = self.pendingComponentActivate {
                scopeAim = pending == .holoOnly ? .none : self.selectedAim
                scopeHolo = pending == .aimOnly ? false : true
            } else {
                scopeAim = self.selectedAim
                scopeHolo = self.holoEnabled
            }
            self.aimSync = scopeAim == .none ? .idle : .applied
            self.holoSync = scopeHolo ? .applied : .idle
            let aimRules = scopeAim == .none ? 0 : packages[0].project.rules.count
            let holoStart = scopeAim == .none ? 0 : 1
            let holoRules = (scopeHolo && holoStart < packages.count) ? packages[holoStart].project.rules.count : 0
            self.appendLog("AIM \(scopeAim == .none ? "desactivado" : "\(aimRules) reglas") Â· Holo \(scopeHolo ? "\(holoRules) reglas" : "desactivado")", kind: .info)
            self.appendLog("Paquete preparado y originales respaldados", kind: .success)
            if !shaderRemaps.isEmpty {
                self.appendLog("Shaders remapeados al juego actual: \(shaderRemaps.joined(separator: ", "))", kind: .info)
            }
            self.persistPreparedPackages(packages)
            let prepareMs = Int(Date().timeIntervalSince(prepareStarted) * 1000)
            self.appendLog("Preparación completada en \(prepareMs) ms", kind: .info)
            if let metrics = SandboxPatchEngine.shared.lastPrepareMetrics {
                self.appendLog(
                    "Peso del paquete: \(metrics.ruleCount) reglas · \(Formatting.bytes(metrics.replacementBytes)) (original \(Formatting.bytes(metrics.originalBytes))) · libre \(Formatting.bytes(metrics.freeBytes))",
                    kind: .info
                )
                if !metrics.abnormalSizeChanges.isEmpty {
                    let preview = metrics.abnormalSizeChanges.prefix(3).joined(separator: ", ")
                    let extra = metrics.abnormalSizeChanges.count > 3 ? " y \(metrics.abnormalSizeChanges.count - 3) más" : ""
                    self.appendLog("Aviso: \(metrics.abnormalSizeChanges.count) archivo(s) cambian de tamaño de forma anómala: \(preview)\(extra)", kind: .warning)
                    self.showToast("Aviso: tamaños de parche anómalos · revisa Diagnóstico", style: .info)
                }
                if metrics.comparedSizeCount > 0 {
                    if metrics.sizeDifferences.isEmpty {
                        self.appendLog("Paridad de pesos: \(metrics.sameSizeCount)/\(metrics.comparedSizeCount) originales == replacement", kind: .success)
                    } else {
                        let preview = metrics.sizeDifferences.prefix(3).map { "\($0.path) (\(Formatting.bytes(Int64(abs($0.deltaBytes)))) \($0.deltaBytes >= 0 ? "más" : "menos"))" }.joined(separator: ", ")
                        let extra = metrics.sizeDifferences.count > 3 ? " y \(metrics.sizeDifferences.count - 3) más" : ""
                        self.appendLog("Paridad de pesos: \(metrics.sameSizeCount)/\(metrics.comparedSizeCount) iguales · diferencias: \(preview)\(extra)", kind: .info)
                    }
                }
            }
            if self.autoActivateAfterPrepare, self.pendingComponentActivate != nil {
                // Activación por componente (HOLO solo / AIM solo): escribir
                // ya con la clave del componente y limpiar el pending al salir.
                self.autoActivateAfterPrepare = false
                let started = self.startActivation(autoRetry: false, thenOpenFreeFire: false)
                if !started {
                    self.pendingComponentActivate = nil
                }
            } else if self.pendingComponentActivate != nil {
                self.pendingComponentActivate = nil
                self.autoActivateAfterPrepare = false
                self.showToast("Listo · pulsa ACTIVAR HOLO o AIM · 40%", style: .success)
            } else {
                self.showToast("Listo · pulsa ACTIVAR en el 40%", style: .success)
                if self.preparedConfigKey != self.activationConfigKey {
                    self.scheduleActivationPrepare()
                }
            }
        } catch is CancellationError {
            self.pendingComponentActivate = nil
            self.autoActivateAfterPrepare = false
            self.autoAppendAfterPrepare = false
            if SandboxPatchEngine.shared.isActive {
                self.activationState = .active
            } else if self.preparedConfigKey == self.activationConfigKey,
                      !self.preparedPackages.isEmpty {
                self.activationState = .ready
            } else {
                self.activationState = .inactive
                self.scheduleActivationPrepare()
            }
        } catch let urlError as URLError where urlError.code == .cancelled {
            self.pendingComponentActivate = nil
            self.autoActivateAfterPrepare = false
            self.autoAppendAfterPrepare = false
            if SandboxPatchEngine.shared.isActive {
                self.activationState = .active
            } else {
                self.activationState = self.preparedPackages.isEmpty ? .inactive : .ready
            }
        } catch let error as RemoteError {
            self.pendingComponentActivate = nil
            self.autoActivateAfterPrepare = false
            self.autoAppendAfterPrepare = false
            if case .rateLimited(let retry) = error.code {
                self.prepareBlockedUntil = Date().addingTimeInterval(TimeInterval(max(5, retry)))
            }
            // Con journal activo un fallo del delta NO degrada la sesión.
            self.activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed(error.message)
            self.aimSync = .failed(error.message)
            self.holoSync = .failed(error.message)
            if error.code == .unauthorized {
                self.studioSessionAvailable = false
            }
        } catch {
            self.pendingComponentActivate = nil
            self.autoActivateAfterPrepare = false
            self.autoAppendAfterPrepare = false
            let message = (error as? LocalizedError)?.errorDescription ?? "No se pudo preparar el paquete."
            self.activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed(message)
            self.aimSync = .failed(message)
            self.holoSync = .failed(message)
            self.appendLog("PreparaciÃ³n fallida: \(message)", kind: .warning)
            Task.detached(priority: .utility) {
                // Solo limpia si es demostrablemente seguro; si hay escrituras,
                // `discardPrepared` se niega y deja el journal intacto (B-1).
                _ = SandboxPatchEngine.shared.discardPrepared()
            }
        }
    }

    /// Botón HOLO: prepara y activa SOLO el Holo (aunque la UI tenga Aim
    /// elegido). Con FF cerrado el holograma pinta al entrar; el Aim se
    /// añade después con el botón AIM al 40%.
    func activateHoloOnly() {
        guard !activationState.isBusy else { return }
        guard holoEnabled else {
            showToast("Selecciona un arte de Holo para activar", style: .info)
            return
        }
        refreshPatchEngineStateFromJournal()
        if activationState == .active {
            if activeIncludesHolo {
                showToast("Holo ya está ACTIVO", style: .info)
                if preparedConfigKey == activationConfigKey, !preparedPackages.isEmpty {
                    startReapply(thenOpenFreeFire: false)
                }
                return
            }
            if hasStagedIncrementalForCurrentSelection {
                startIncrementalAppend(thenOpenFreeFire: false)
                return
            }
            if needsIncrementalPrepareForCurrentSelection {
                autoAppendAfterPrepare = true
                prepareActivationNow()
                return
            }
            showToast("Desactiva en Aim para cambiar Aim/Holo", style: .info)
            return
        }
        // Frío: solo el paquete Holo (clave aim=none), sin tocar la UI.
        pendingComponentActivate = .holoOnly
        autoActivateAfterPrepare = true
        autoAppendAfterPrepare = false
        if activationState.isReady,
           preparedConfigKey == expectedPrepareKey,
           !preparedPackages.isEmpty {
            autoActivateAfterPrepare = false
            _ = startActivation(autoRetry: false, thenOpenFreeFire: false)
            return
        }
        prepareTask?.cancel()
        pendingPrepareKey = nil
        prepareTask = Task { @MainActor [weak self] in
            await self?.prepareActivation(force: true)
        }
    }

    /// Botón AIM · 40%: un solo toque. Inactivo → prepara y activa SOLO el
    /// Aim. Activo sin Aim → prepara el delta (si falta) y lo añade solo.
    func activateAimAt40() {
        guard !activationState.isBusy else { return }
        guard selectedAim != .none else {
            showToast("Elige una zona de Aim primero", style: .info)
            return
        }
        refreshPatchEngineStateFromJournal()
        if activationState == .active {
            if activeIncludesAim {
                showToast("Aim ya está ACTIVO", style: .info)
                if stagedConfigKey == activationConfigKey || preparedConfigKey == activationConfigKey {
                    activatePatches()
                }
                return
            }
            if hasStagedIncrementalForCurrentSelection {
                startIncrementalAppend(thenOpenFreeFire: false)
                return
            }
            if needsIncrementalPrepareForCurrentSelection {
                autoAppendAfterPrepare = true
                prepareActivationNow()
                return
            }
            showToast("Desactiva en Aim para cambiar Aim/Holo", style: .info)
            return
        }
        // Frío: solo el paquete Aim (clave holo=none).
        pendingComponentActivate = .aimOnly
        autoActivateAfterPrepare = true
        autoAppendAfterPrepare = false
        if activationState.isReady,
           preparedConfigKey == expectedPrepareKey,
           !preparedPackages.isEmpty {
            autoActivateAfterPrepare = false
            _ = startActivation(autoRetry: false, thenOpenFreeFire: false)
            return
        }
        prepareTask?.cancel()
        pendingPrepareKey = nil
        prepareTask = Task { @MainActor [weak self] in
            await self?.prepareActivation(force: true)
        }
    }

    /// ACTIVAR: aplica los parches ya preparados. RÃ¡pido (solo escrituras).
    /// `autoRetry` marca el reintento tras un drift (máximo uno por gesto).
    /// `thenOpenFreeFire` (atajo "Abrir Free Fire") espera la preparación si
    /// está en vuelo, activa y luego abre el juego — o lo abre igual si un
    /// guard la bloquea (el motivo queda visible en pantalla y en el log).

    // MARK: - GLOO WALLHACK (solo dueño)

    /// Prepara el .3106 GLOO embebido (muro Gloo transparente, FFTH).
    func prepareGlooWall() {
        guard !activationState.isBusy else {
            glooStatus = "Espera a que termine la operación en curso"
            return
        }
        guard let url = Bundle.main.url(forResource: "GLOO-1-SIN-TEXTO", withExtension: "3106") else {
            glooStatus = "Falta el recurso GLOO en la app"
            appendLog("GLOO: recurso GLOO-1-SIN-TEXTO.3106 no encontrado", kind: .warning)
            showToast("GLOO no disponible", style: .error)
            return
        }
        glooStatus = "Leyendo y validando GLOO…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let data = try Data(contentsOf: url)
                let expected = "670a8351888400b80d7a3c418ebaf0afe321ebe1618609ef37c9d69599e45170"
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard hash == expected else {
                    self.glooStatus = "GLOO corrupto (hash distinto)"
                    self.appendLog("GLOO: hash del recurso no coincide", kind: .warning)
                    self.showToast("GLOO corrupto", style: .error)
                    return
                }
                let result = try await Task.detached(priority: .userInitiated) { () throws -> (PreparedPatchPackage, [String]) in
                    var project = try PatchPackageCodec.decode(data, password: nil).project
                    guard !project.rules.isEmpty else { throw PatchEngineError.invalidPackage }
                    var remaps: [String] = []
                    remaps.append(contentsOf: ShaderTargetRemap.apply(to: &project))
                    return (PreparedPatchPackage(label: "GLOO", project: project, sha256: hash), remaps)
                }.value

                let engine = SandboxPatchEngine.shared
                if engine.isActive {
                    self.glooStatus = "Desactiva el parche activo y vuelve a preparar GLOO"
                    self.appendLog("GLOO: hay un parche activo; desactívalo antes de preparar GLOO", kind: .warning)
                    self.showToast("Desactiva el parche activo primero", style: .info)
                    return
                }
                if engine.hasJournal {
                    _ = engine.discardPrepared()
                }
                try engine.prepare(packages: [result.0])
                self.preparedGlooPackage = result.0
                self.glooStatus = "GLOO preparado · pulsa ACTIVAR GLOO"
                self.appendLog("GLOO preparado: muro transparente (paquete local)", kind: .success)
                if !result.1.isEmpty {
                    self.appendLog("GLOO: shaders remapeados: \(result.1.joined(separator: ", "))", kind: .info)
                }
                self.showToast("GLOO listo · pulsa ACTIVAR GLOO", style: .success)
            } catch {
                self.glooStatus = "Error preparando GLOO"
                self.appendLog("GLOO: \(error.localizedDescription)", kind: .warning)
                self.showToast("No se pudo preparar GLOO", style: .error)
            }
        }
    }

    /// Activa el paquete GLOO preparado (muro transparente).
    func activateGlooWall() {
        guard let package = preparedGlooPackage else {
            glooStatus = "Prepara GLOO primero"
            return
        }
        guard !activationState.isBusy else {
            glooStatus = "Espera a que termine la operación en curso"
            return
        }
        do {
            try SandboxPatchEngine.shared.activatePrepared(packages: [package])
            activationState = .active
            glooStatus = "GLOO ACTIVO · muro transparente"
            appendLog("GLOO activado: muro transparente", kind: .success)
            showToast("GLOO activo", style: .success)
        } catch {
            glooStatus = "Error activando GLOO"
            appendLog("GLOO: \(error.localizedDescription)", kind: .warning)
            showToast("No se pudo activar GLOO", style: .error)
        }
    }

    /// Desactiva/restaura los originales del GLOO (o del parche activo).
    func deactivateGlooWall() {
        preparedGlooPackage = nil
        glooStatus = "GLOO desactivado · restaurando originales…"
        deactivatePatches(forceIfNeeded: true)
        glooStatus = "GLOO desactivado"
    }

    // MARK: - FLUORITE CODE PATCH (solo dueño · no publicado)

    /// Prepara el code patch Fluorite embebido. Es un parche de terceros:
    /// requiere licencia Fluorite y una cuenta de prueba; nunca se publica
    /// automáticamente a los clientes.
    func prepareFluorite() {
        guard canUseOwnerFeatures else {
            fluoriteStatus = "Fluorite: solo disponible para el dueño"
            showToast("Fluorite es solo para el dueño", style: .info)
            return
        }
        guard !activationState.isBusy else {
            fluoriteStatus = "Espera a que termine la operación en curso"
            return
        }
        guard let url = Bundle.main.url(forResource: "Fluorite", withExtension: "3106") else {
            fluoriteStatus = "Falta el recurso Fluorite en la app"
            appendLog("Fluorite: recurso Fluorite.3106 no encontrado", kind: .warning)
            showToast("Fluorite no disponible", style: .error)
            return
        }
        fluoriteStatus = "Leyendo y validando Fluorite…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let data = try Data(contentsOf: url)
                let expected = "4c7bbdc7a30145aa2223b2d8e11b586003c86bd6fee802b4e2ba8c727652a368"
                let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard hash == expected else {
                    self.fluoriteStatus = "Fluorite corrupto (hash distinto)"
                    self.appendLog("Fluorite: hash del recurso no coincide", kind: .warning)
                    self.showToast("Fluorite corrupto", style: .error)
                    return
                }
                let result = try await Task.detached(priority: .userInitiated) { () throws -> (PreparedPatchPackage, [String]) in
                    var project = try PatchPackageCodec.decode(data, password: nil).project
                    guard !project.rules.isEmpty else { throw PatchEngineError.invalidPackage }
                    var remaps: [String] = []
                    remaps.append(contentsOf: ShaderTargetRemap.apply(to: &project))
                    return (PreparedPatchPackage(label: "Fluorite", project: project, sha256: hash), remaps)
                }.value

                let engine = SandboxPatchEngine.shared
                if engine.isActive {
                    self.fluoriteStatus = "Desactiva el parche activo y vuelve a preparar Fluorite"
                    self.appendLog("Fluorite: hay un parche activo; desactívalo antes de preparar", kind: .warning)
                    self.showToast("Desactiva el parche activo primero", style: .info)
                    return
                }
                if engine.hasJournal {
                    _ = engine.discardPrepared()
                }
                try engine.prepare(packages: [result.0])
                self.preparedFluoritePackage = result.0
                self.fluoritePrepared = true
                self.fluoriteActive = false
                self.fluoriteStatus = "Fluorite preparado · pulsa ACTIVAR FLUORITE"
                self.startFluoriteControl()
                self.appendLog("Fluorite preparado: code patch en memoria", kind: .success)
                if !result.1.isEmpty {
                    self.appendLog("Fluorite: remaps: \(result.1.joined(separator: ", "))", kind: .info)
                }
                self.showToast("Fluorite listo · pulsa ACTIVAR", style: .success)
            } catch {
                let detail = error.localizedDescription
                self.fluoritePrepared = false
                self.fluoriteActive = false
                self.fluoriteStatus = "Error: \(detail)"
                self.appendLog("Fluorite: \(detail)", kind: .warning)
                self.showToast(detail, style: .error)
            }
        }
    }

    /// Activa el code patch Fluorite preparado.
    func activateFluorite() {
        guard canUseOwnerFeatures else {
            fluoriteStatus = "Fluorite: solo disponible para el dueño"
            return
        }
        guard let package = preparedFluoritePackage else {
            fluoriteStatus = "Prepara Fluorite primero"
            return
        }
        guard !activationState.isBusy else {
            fluoriteStatus = "Espera a que termine la operación en curso"
            return
        }
        do {
            try SandboxPatchEngine.shared.activatePrepared(packages: [package])
            activationState = .active
            fluoritePrepared = false
            fluoriteActive = true
            fluoriteStatus = "FLUORITE ACTIVO · parche aplicado"
            appendLog("Fluorite: PARCHE ACTIVADO · abre Free Fire para cargar el menú", kind: .success)
            showToast("Parche Fluorite ACTIVADO · abre Free Fire", style: .success)
            startFluoriteControl()
        } catch {
            fluoriteStatus = "Error activando Fluorite"
            appendLog("Fluorite: \(error.localizedDescription)", kind: .warning)
            showToast("No se pudo activar Fluorite", style: .error)
        }
    }

    /// Restaura los originales y desactiva Fluorite.
    func deactivateFluorite() {
        preparedFluoritePackage = nil
        fluoritePrepared = false
        fluoriteActive = false
        fluoriteStatus = "Fluorite desactivado · restaurando originales…"
        deactivatePatches(forceIfNeeded: true)
        fluoriteStatus = "Fluorite desactivado"
        // El servidor local sigue vivo para los atajos de AIM/Holo.
    }

    // MARK: - Control local para Atajos (sin abrir JARVIS)

    private func startFluoriteControl() {
        guard !fluoriteControlStarted else {
            fluoriteControlAudio.start()
            return
        }
        fluoriteControlServer.onCommand = { [weak self] command in
            Task { @MainActor [weak self] in
                self?.handleFluoriteControlCommand(command)
            }
        }
        do {
            try fluoriteControlServer.start()
            fluoriteControlAudio.start()
            fluoriteControlStarted = true
            appendLog("Control local JARVIS: 127.0.0.1:\(JarvisControlServer.port)", kind: .info)
        } catch {
            appendLog("Fluorite control local no disponible: \(error.localizedDescription)", kind: .warning)
        }
    }

    private func stopFluoriteControl() {
        fluoriteControlServer.stop()
        fluoriteControlAudio.stop()
        fluoriteControlStarted = false
    }

    /// Arranca el servidor local aunque Fluorite no se haya preparado: los
    /// atajos de AIM/Holo también pasan por aquí.
    func startJarvisControl() {
        startFluoriteControl()
    }

    private func handleFluoriteControlCommand(_ command: String) {
        switch command {
        case "patchesActivate":
            appendLog("Atajo: activar parches AIM/Holo", kind: .info)
            activatePatches(autoRetry: true, thenOpenFreeFire: false)
        case "patchesDeactivate":
            appendLog("Atajo: desactivar parches AIM/Holo", kind: .info)
            deactivatePatches(forceIfNeeded: true)
        case "prepare":
            prepareFluorite()
        case "activate":
            if fluoritePrepared || fluoriteActive {
                activateFluorite()
            } else {
                appendLog("Atajo Fluorite: no hay paquete preparado", kind: .warning)
            }
        case "deactivate":
            deactivateFluorite()
        case "status":
            appendLog("Atajo Fluorite: \(fluoriteStatus)", kind: .info)
        default:
            break
        }
    }

    func activatePatches(autoRetry: Bool = false, thenOpenFreeFire: Bool = false) {
        guard thenOpenFreeFire else {
            _ = startActivation(autoRetry: autoRetry, thenOpenFreeFire: false)
            return
        }
        // Fase A: el Holo se lee al arrancar Free Fire. Si la selección acaba
        // de cambiar (o se viene de DESACTIVAR), la preparación puede estar en
        // vuelo (debounce + ida al servidor): se espera —forzando sin
        // debounce— en vez de abrir sin escribir, porque el Holo quedaría
        // inerte y solo aplicaría el Aim (leído tras el 40%).
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Con sesión ACTIVA solo se prepara si la selección es una adición
            // pura aún sin stagear (incremental al 40%).
            let needsDeltaPrepare = self.needsIncrementalPrepareForCurrentSelection
            if self.hasActivationSelection,
               !self.activationState.isBusy,
               (self.activationState != .active || needsDeltaPrepare),
               self.preparedConfigKey != self.activationConfigKey
                || self.preparedPackages.isEmpty
                || self.activationState.isFailed
                || needsDeltaPrepare {
                self.prepareActivationNow()
            }
            if self.activationState.isBusy
                || self.prepareTask != nil
                || self.pendingPrepareKey != nil {
                let usable = await self.waitForActivationUsable(timeout: 30)
                if !usable {
                    self.appendLog("Atajo: la preparación no terminó a tiempo · se abre el juego sin activar", kind: .warning)
                }
            }
            let scheduled = self.startActivation(autoRetry: autoRetry, thenOpenFreeFire: true)
            if !scheduled {
                _ = FreeFireLauncher.open()
            }
        }
    }

    /// Espera a que la preparación (o la operación) en vuelo deje la sesión
    /// usable: `.ready`/`.active` → `true`; `.failed`/`.unsupported`, nada en
    /// marcha o tiempo agotado → `false`.
    private func waitForActivationUsable(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            switch activationState {
            case .ready, .active:
                return true
            case .failed, .unsupported:
                return false
            default:
                break
            }
            if !preparing, prepareTask == nil, pendingPrepareKey == nil {
                return false
            }
            if Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return activationState == .ready || activationState == .active
    }

    /// `true` cuando la operación quedó en curso (el Task —o el reaplicado—
    /// abrirá Free Fire al terminar si `thenOpenFreeFire`); `false` si un guard
    /// la bloqueó y corresponde abrir de todos modos.
    private func startActivation(autoRetry: Bool, thenOpenFreeFire: Bool) -> Bool {
        guard enforceSecurityGate(action: "activate", countsAttempt: true) else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = SandboxPatchEngine.shared.isActive
                ? .active
                : .failed(securityWarning ?? "Bloqueado por seguridad.")
            return false
        }
        guard !activationState.isBusy else {
            if pendingComponentActivate != nil, autoActivateAfterPrepare {
                // Otra operación en curso: se reintenta al terminar.
                return false
            }
            return false
        }
        // M-4/M-11: alinea Aim con el journal real antes de decidir.
        refreshPatchEngineStateFromJournal()
        // Fase B: con la sesión ya ACTIVA, ACTIVAR reescribe los destinos
        // (refuerzo al 40%) o AÑADE el delta preparado (incremental).
        if activationState == .active {
            if !stagedIncrementalPackages.isEmpty, stagedConfigKey == activationConfigKey {
                startIncrementalAppend(thenOpenFreeFire: thenOpenFreeFire)
                return true
            }
            if preparedConfigKey == activationConfigKey, !preparedPackages.isEmpty {
                startReapply(thenOpenFreeFire: thenOpenFreeFire)
                return true
            }
            // Selección es adición pura pero aún sin stagear: preparar el delta.
            if needsIncrementalPrepareForCurrentSelection {
                appendLog("Preparando el componente nuevo para añadirlo al 40%…", kind: .info)
                showToast("Preparando el componente nuevo · espera y pulsa AÑADIR", style: .info)
                scheduleActivationPrepare()
                return false
            }
            startReapply(thenOpenFreeFire: thenOpenFreeFire)
            return true
        }
        guard !isDemoSession, remoteSession != nil else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = .failed("No hay sesiÃ³n del Estudio. Vuelve a validar tu licencia.")
            return false
        }
        guard hasActivationSelection || pendingComponentActivate != nil else {
            activationState = .failed("Selecciona al menos un Aim o un Holo antes de activar.")
            return false
        }
        guard engineIsSupported else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = .unsupported(engineUnavailableMessage)
            return false
        }
        guard !requiresKernelUnlock else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = .failed("Desbloquea el motor kernel antes de activar (botÃ³n DESBLOQUEAR en Aim).")
            return false
        }
        guard remoteSession?.license?.isActive != false else {
            pendingComponentActivate = nil
            autoActivateAfterPrepare = false
            activationState = .failed("La licencia ha caducado. Renueva tu clave.")
            return false
        }

        // Regla de seguridad: ACTIVAR solo escribe si el paquete estÃ¡ PREPARADO.
        // Si aÃºn no lo estÃ¡, solo se prepara (nada se escribe en el juego).
        // Con activación por componente (HOLO/AIM solo) la clave esperada es
        // la del componente, no la selección completa de la UI.
        let expectedKey = expectedPrepareKey
        guard activationState.isReady,
              !preparedPackages.isEmpty,
              preparedConfigKey == expectedKey else {
            appendLog("ActivaciÃ³n bloqueada: el paquete no estÃ¡ PREPARADO. Se prepara ahora sin escribir en el juego.", kind: .info)
            showToast("Preparando paquete Â· espera PREPARADO y pulsa ACTIVAR", style: .info)
            if pendingComponentActivate != nil {
                pendingComponentActivate = nil
                autoActivateAfterPrepare = false
            }
            scheduleActivationPrepare()
            return false
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let bgTask = self.beginPatchBackgroundTask("JarvisActivar")
            defer { self.endPatchBackgroundTask(bgTask) }
            let expectedInner = self.expectedPrepareKey
            guard !self.preparedPackages.isEmpty,
                  self.preparedConfigKey == expectedInner,
                  self.activationState.isReady else {
                self.appendLog("La preparaciÃ³n cambiÃ³ antes de activar; vuelve a intentarlo.", kind: .warning)
                self.pendingComponentActivate = nil
                self.autoActivateAfterPrepare = false
                self.scheduleActivationPrepare()
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
                return
            }
            let packages = self.preparedPackages
            self.activationState = .activating
            let activateStarted = Date()
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SandboxPatchEngine.shared.activatePrepared(packages: packages)
                }.value
                self.activationState = .active
                self.activeConfigKey = self.preparedConfigKey ?? expectedInner
                self.forceDeactivateAvailable = false
                self.pendingComponentActivate = nil
                self.autoActivateAfterPrepare = false
                self.autoAppendAfterPrepare = false
                self.activatedAt = Date()
                self.backgroundedAt = nil
                self.autoRestoreInFlight = false
                if let audioError = ActivationSoundPlayer.shared.playActivate(voiceActive: voiceEnabled) { self.appendLog("Audio activar: \(audioError)", kind: .warning) }
                ConfirmationVoice.shared.speak("Parches activados", voiceActive: voiceEnabled)
                let aimText = self.activeConfigKey?.split(separator: "|").first.map(String.init)
                    .flatMap { AimType(rawValue: $0) }
                    .map { $0 == .none ? "Aim desactivado" : "Aim \($0.title)" }
                    ?? (self.selectedAim == .none ? "Aim desactivado" : "Aim \(self.selectedAim.title)")
                let holoPart = self.activeConfigKey?.split(separator: "|").dropFirst().first.map(String.init) ?? "none"
                let holoText = holoPart != "none"
                    ? "Holo \(self.selectedHoloArt.title)/\(self.selectedHoloGame.title)"
                    : "Holo desactivado"
                self.appendLog("Aplicado: \(aimText) · \(holoText)", kind: .info)
                self.appendLog("Parches aplicados en el juego", kind: .success)
                let activateMs = Int(Date().timeIntervalSince(activateStarted) * 1000)
                self.appendLog("Activación aplicada en \(activateMs) ms", kind: .info)
                if let started = self.externalCommandStartedAt {
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    self.appendLog("Activación completada en \(ms) ms", kind: .info)
                    self.externalCommandStartedAt = nil
                }
                self.persistPreparedPackages(packages)
                self.showToast("ACTIVO · entra al juego ahora · se restaurará al volver a JARVIS", style: .success)
                // Resumen honesto del componente realmente escrito (puede
                // diferir de la UI si vino del botón HOLO o AIM solo).
                if let written = self.activeConfigKey {
                    let parts = written.split(separator: "|", omittingEmptySubsequences: false)
                    let writtenAim = parts.first.map(String.init) ?? "none"
                    let writtenHolo = parts.count >= 2 ? parts[1] : "none"
                    if writtenAim == AimType.none.rawValue && self.selectedAim != .none {
                        self.appendLog("Escrito solo HOLO · el Aim elegido se añade con AIM · 40%", kind: .info)
                    } else if writtenHolo == "none" && self.holoEnabled {
                        self.appendLog("Escrito solo AIM · el Holo se activa con su botón (FF cerrado)", kind: .info)
                    }
                }
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            } catch {
                self.pendingComponentActivate = nil
                self.autoActivateAfterPrepare = false
                self.autoAppendAfterPrepare = false
                if let engineError = error as? PatchEngineError,
                   case .targetChanged = engineError {
                    // B-1/P1-6: el juego cambiÃ³ un archivo entre preparar y
                    // activar. En vez de dejar al usuario en un bucle, se
                    // re-prepara automÃ¡ticamente con el estado actual como
                    // nuevo original (y se le dice con honestidad).
                    await self.reprepareAfterDrift(packages: packages, autoRetry: !autoRetry, thenOpenFreeFire: thenOpenFreeFire)
                    return
                }
                let message = (error as? LocalizedError)?.errorDescription ?? "No se pudo aplicar el parche."
                self.activationState = .failed(message)
                self.appendLog("FallÃ³ la activaciÃ³n: \(message)", kind: .warning)
                // Si el journal quedÃ³ con escrituras (applying/active), se
                // ofrece la desactivaciÃ³n forzada desde Aim (A-3).
                if SandboxPatchEngine.shared.isActive {
                    self.forceDeactivateAvailable = true
                }
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            }
        }
        return true
    }

    /// Fase B: reescritura de una sesión ya ACTIVA (el refuerzo del 40%).
    /// Mismo estándar que la activación: verificación SHA+peso por archivo,
    /// sin restaurar originales. Si la verificación del paquete en memoria
    /// falla, se pide DESACTIVAR y volver a preparar (los backups siguen ahí).
    private func startReapply(thenOpenFreeFire: Bool) {
        guard !preparedPackages.isEmpty, preparedConfigKey == activationConfigKey else {
            appendLog("Reaplicar no disponible: los datos del paquete no están en memoria", kind: .warning)
            showToast("No se pueden reescribir los parches: desactiva y vuelve a preparar", style: .error)
            if thenOpenFreeFire {
                _ = FreeFireLauncher.open()
            }
            return
        }
        let packages = preparedPackages
        activationState = .activating
        Task { @MainActor [weak self] in
            guard let self else { return }
            let bgTask = self.beginPatchBackgroundTask("JarvisReaplicar")
            defer { self.endPatchBackgroundTask(bgTask) }
            let started = Date()
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SandboxPatchEngine.shared.reapplyActive(packages: packages)
                }.value
                self.activationState = .active
                self.forceDeactivateAvailable = false
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.appendLog("Reaplicado en \(ms) ms · \(packages.count) paquete(s) reescritos", kind: .success)
                if let external = self.externalCommandStartedAt {
                    let externalMs = Int(Date().timeIntervalSince(external) * 1000)
                    self.appendLog("Reaplicado (atajo) en \(externalMs) ms", kind: .info)
                    self.externalCommandStartedAt = nil
                }
                self.showToast("Reaplicado al 40% ✓ · aim y holo reescritos", style: .success)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? "No se pudieron reaplicar los parches."
                // La sesión sigue activa (sin rollback): los backups permiten
                // DESACTIVAR y el reintento es seguro.
                self.activationState = .active
                self.appendLog("Falló el reaplicado: \(message)", kind: .warning)
                self.showToast(message, style: .error)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            }
        }
    }

    /// Activación incremental al 40%: añade el delta preparado (p. ej. Aim
    /// sobre un Holo activado en frío) al journal `active` SIN reescribir los
    /// paquetes ya aplicados. Tras el éxito, los paquetes en memoria pasan a
    /// ser el conjunto completo (antiguos + nuevos) para reaplicar/desactivar.
    private func startIncrementalAppend(thenOpenFreeFire: Bool) {
        guard !stagedIncrementalPackages.isEmpty, stagedConfigKey == activationConfigKey else {
            appendLog("Añadir no disponible: falta preparar el componente nuevo", kind: .warning)
            showToast("Prepara el componente nuevo y pulsa AÑADIR", style: .error)
            if thenOpenFreeFire {
                _ = FreeFireLauncher.open()
            }
            return
        }
        let deltaPackages = stagedIncrementalPackages
        let newKey = stagedConfigKey ?? activationConfigKey
        let previousPackages = preparedPackages
        activationState = .activating
        Task { @MainActor [weak self] in
            guard let self else { return }
            let bgTask = self.beginPatchBackgroundTask("JarvisAnadir")
            defer { self.endPatchBackgroundTask(bgTask) }
            let started = Date()
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SandboxPatchEngine.shared.appendActive(packages: deltaPackages)
                }.value
                // Conjunto completo para reapply/restore posteriores.
                var full = previousPackages
                for package in deltaPackages where !full.contains(where: { $0.project.id == package.project.id }) {
                    full.append(package)
                }
                self.preparedPackages = full
                self.preparedConfigKey = newKey
                self.activeConfigKey = newKey
                self.stagedIncrementalPackages = []
                self.stagedConfigKey = nil
                self.activationState = .active
                self.forceDeactivateAvailable = false
                self.aimSync = .applied
                self.holoSync = self.holoEnabled ? .applied : .idle
                self.persistPreparedPackages(full)
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.appendLog("Añadido al 40% en \(ms) ms · \(deltaPackages.count) paquete(s) nuevos", kind: .success)
                self.appendLog("Aplicado: Aim \(self.selectedAim == .none ? "desactivado" : self.selectedAim.title) · Holo \(self.holoEnabled ? "\(self.selectedHoloArt.title)/\(self.selectedHoloGame.title)" : "desactivado")", kind: .info)
                if let external = self.externalCommandStartedAt {
                    let externalMs = Int(Date().timeIntervalSince(external) * 1000)
                    self.appendLog("Añadido (atajo) en \(externalMs) ms", kind: .info)
                    self.externalCommandStartedAt = nil
                }
                self.showToast("Añadido al 40% ✓", style: .success)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? "No se pudo añadir el parche."
                // appendActive revierte el delta si falla a medias; la sesión
                // previa sigue activa. Si el journal quedó sucio, DESACTIVAR
                // ofrecerá la vía forzada (targetChanged).
                self.activationState = .active
                self.appendLog("Falló el añadido: \(message)", kind: .warning)
                self.showToast(message, style: .error)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            }
        }
    }

    /// B-1/P1-6: re-prepara tras un drift y, si `autoRetry`, reintenta ACTIVAR
    /// una sola vez (el segundo fallo de drift vuelve a dejar el control al
    /// usuario con el paquete listo).
    private func reprepareAfterDrift(packages: [PreparedPatchPackage], autoRetry: Bool, thenOpenFreeFire: Bool = false) async {
        let key = preparedConfigKey ?? activationConfigKey
        do {
            let (remapped, shaderRemaps) = try await Task.detached(priority: .userInitiated) { () throws -> ([PreparedPatchPackage], [String]) in
                // El juego pudo renombrar el shaders.* entre preparar y activar
                // (update a medias): se re-busca el destino real ANTES de
                // re-preparar, igual que en prepareActivation, para no quedar
                // apuntando a un nombre obsoleto.
                var remaps: [String] = []
                var updated: [PreparedPatchPackage] = []
                for package in packages {
                    var project = package.project
                    remaps.append(contentsOf: ShaderTargetRemap.apply(to: &project))
                    updated.append(
                        PreparedPatchPackage(label: package.label, project: project, sha256: package.sha256)
                    )
                }
                try SandboxPatchEngine.shared.reprepare(packages: updated)
                return (updated, remaps)
            }.value
            preparedPackages = remapped
            preparedConfigKey = key
            persistPreparedPackages(remapped)
            activationState = .ready
            if !shaderRemaps.isEmpty {
                appendLog("Shaders remapeados al juego actual: \(shaderRemaps.joined(separator: ", "))", kind: .info)
            }
            if preparedConfigKey != activationConfigKey {
                scheduleActivationPrepare()
                appendLog("El juego modificó un archivo tras preparar: paquete re-preparado, pero la selección cambió. Vuelve a preparar.", kind: .warning)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
                return
            }
            if autoRetry {
                appendLog("El juego modificó un archivo tras preparar: re-preparado con el estado actual. Reintentando ACTIVAR automáticamente…", kind: .warning)
                showToast("Re-preparado · reintentando activación", style: .info)
                // El reintento reabre Free Fire al terminar (si el atajo lo pidió).
                activatePatches(autoRetry: true, thenOpenFreeFire: thenOpenFreeFire)
            } else {
                let message = "El juego modificÃ³ un archivo tras preparar: paquete re-preparado con el estado actual. Pulsa ACTIVAR otra vez."
                appendLog(message, kind: .warning)
                showToast("Re-preparado con el estado actual Â· pulsa ACTIVAR", style: .info)
                if thenOpenFreeFire {
                    _ = FreeFireLauncher.open()
                }
            }
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? "No se pudo re-preparar."
            activationState = .failed(detail)
            appendLog("Re-preparaciÃ³n fallida: \(detail)", kind: .warning)
            showToast("No se pudo re-preparar Â· revisa DiagnÃ³stico", style: .error)
            if thenOpenFreeFire {
                _ = FreeFireLauncher.open()
            }
        }
    }

    /// Descarta el paquete PREPARADO sin tocar el juego.
    /// No es DESACTIVAR: no hay nada escrito que restaurar.
    ///
    /// A-3: el aviso de Ã©xito solo se muestra si el motor confirma el descarte;
    /// si se niega (indicios de escritura) se avisa y se conserva el estado.
    func discardPreparation() {
        guard activationState.isReady, !activationState.isBusy else { return }
        prepareTask?.cancel()
        prepareTask = nil
        Task { @MainActor [weak self] in
            let discarded = await Task.detached(priority: .utility) { () -> Bool in
                SandboxPatchEngine.shared.discardPrepared()
            }.value
            guard let self else { return }
            if discarded {
                PreparedPackageStore.clear()
                self.preparedPackages = []
                self.preparedConfigKey = nil
                self.pendingComponentActivate = nil
                self.autoActivateAfterPrepare = false
                self.autoAppendAfterPrepare = false
                self.activationState = .inactive
                self.appendLog("PreparaciÃ³n descartada Â· nada escrito en el juego", kind: .info)
                self.showToast("PreparaciÃ³n descartada Â· nada escrito en el juego", style: .info)
            } else {
                let report = SandboxPatchEngine.shared.lastRecoveryReport
                    ?? "El motor no pudo descartar la preparaciÃ³n."
                self.activationState = .failed(report)
                self.appendLog("No se descartÃ³ la preparaciÃ³n: \(report)", kind: .warning)
                self.showToast("No se descartÃ³ la preparaciÃ³n Â· revisa DiagnÃ³stico", style: .error)
            }
        }
    }

    /// M-4/M-11: alinea `activationState` y los paquetes en memoria con el
    /// journal real del motor. Se llama al arrancar (tras recoverIfNeeded),
    /// al preparar/activar y despuÃ©s de operar desde Funciones â†’ Paquetes.
    func refreshPatchEngineStateFromJournal() {
        let engine = SandboxPatchEngine.shared
        if engine.hasJournal {
            if engine.isActive {
                if !activationState.isBusy, activationState != .active {
                    activationState = .active
                }
                // 0.10.16: al recuperar la sesion por el journal (sobre
                // cifrado ausente o app actualizada) puede faltar la clave de
                // lo escrito; sin ella el selector de Aim se bloqueaba.
                if activeConfigKey == nil, let prepared = preparedConfigKey {
                    activeConfigKey = prepared
                }
            } else if !activationState.isBusy, !activationState.isReady {
                activationState = .failed(
                    engine.lastRecoveryReport
                        ?? "Hay una sesiÃ³n de parches pendiente. Revisa Funciones â†’ DiagnÃ³stico."
                )
            }
        } else {
            if !preparedPackages.isEmpty || preparedConfigKey != nil || activeConfigKey != nil {
                preparedPackages = []
                preparedConfigKey = nil
                activeConfigKey = nil
                stagedIncrementalPackages = []
                stagedConfigKey = nil
                if activationState.isReady || activationState == .active {
                    activationState = .inactive
                }
            } else if activationState == .active || activationState.isReady {
                activationState = .inactive
            }
            forceDeactivateAvailable = false
        }
    }

    // MARK: - Kernel (iOS 17 / 18.0â€“18.7.1)

    /// True cuando el backend es la cadena kernel y esta sesiÃ³n aÃºn no se ha
    /// desbloqueado (el acceso dura lo que dura el proceso).
    var requiresKernelUnlock: Bool {
        ExploitSupport.backend == .kernel && !kernelUnlocked
    }

    /// Refresca el estado real del acceso kernel. En otros backends no toca la
    /// sonda del kernel (esa sonda escribe archivos fuera del sandbox).
    func refreshKernelState() {
        guard ExploitSupport.backend == .kernel else {
            kernelUnlocked = false
            kernelUnlockRunning = false
            kernelUnlockError = nil
            kernelUnlockMessage = ""
            return
        }
        kernelUnlocked = KernelSupport.hasAccess
        if kernelUnlocked {
            kernelUnlockMessage = "Acceso kernel activo en esta sesiÃ³n."
        } else if kernelUnlockMessage.isEmpty {
            kernelUnlockMessage = "iOS 17/18: desbloquea el motor una vez por lanzamiento (10â€“30 s)."
        }
    }

    /// Ejecuta la cadena kernel en segundo plano. Nunca se hace sola: el
    /// usuario tiene que pulsar DESBLOQUEAR.
    func unlockKernel() {
        guard ExploitSupport.backend == .kernel else { return }
        guard !kernelUnlockRunning else { return }
        guard enforceSecurityGate(action: "kernel", countsAttempt: true) else { return }
        if let reason = KernelSupport.blockedReason {
            kernelUnlockError = reason
            kernelUnlockMessage = reason
            appendLog("Kernel bloqueado: \(reason)", kind: .warning)
            showToast("Kernel no disponible", style: .error)
            return
        }
        kernelUnlockRunning = true
        kernelUnlockError = nil
        kernelUnlockMessage = "Ejecutando la cadena kernelâ€¦ puede tardar 10â€“30 s. No cierres la app."
        appendLog("Kernel: iniciando cadena", kind: .info)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await Task.detached(priority: .userInitiated) {
                KernelSupport.run()
            }.value
            self.kernelUnlockRunning = false
            switch outcome {
            case .success(let seconds):
                self.kernelUnlocked = true
                self.kernelUnlockMessage = "Kernel activo en \(String(format: "%.1f", seconds)) s. Ya puedes preparar Aim/Holo."
                self.appendLog("Kernel: acceso fuera del sandbox activo", kind: .success)
                self.showToast("Motor desbloqueado", style: .success)
                self.scheduleActivationPrepare()
            case .notNeeded:
                self.kernelUnlocked = KernelSupport.hasAccess
                self.kernelUnlockMessage = "Este iOS no usa la cadena kernel."
            case .refused(let reason):
                self.kernelUnlocked = false
                self.kernelUnlockError = reason
                self.kernelUnlockMessage = reason
                self.appendLog("Kernel rechazado: \(reason)", kind: .warning)
                self.showToast("Kernel no disponible", style: .error)
            case .failed(let reason):
                self.kernelUnlocked = false
                self.kernelUnlockError = reason
                self.kernelUnlockMessage = reason
                self.appendLog("Kernel fallÃ³: \(reason)", kind: .warning)
                self.showToast("No se pudo desbloquear", style: .error)
            }
        }
    }

    /// DESACTIVAR: restaura los originales (Aim y Holo) y borra backups/journal.
    ///
    /// Fail-closed: si algun archivo del juego cambio despues de aplicar el
    /// parche, `restore()` lanza `restoreTargetsChanged` y NO toca nada. En el
    /// boton se ofrece entonces «Forzar desactivacion» (pierde esos cambios).
    ///
    /// `forceIfNeeded` lo usan los Atajos/Siri/voz: si la restauracion normal
    /// falla, se reintenta en modo forzado automaticamente para que al pulsar
    /// DESACTIVAR con el atajo los originales de Aim y Holo queden SIEMPRE
    /// restaurados (es lo que el usuario espera del atajo en el lobby).
    func deactivatePatches(forceIfNeeded: Bool = false) {
        guard !activationState.isBusy else { return }
        if activationState == .inactive { return }
        // Estado FAILED de una preparacion (sin journal): no hay nada que
        // restaurar. Evita lanzar un restore sobre un journal inexistente.
        if !SandboxPatchEngine.shared.hasJournal {
            clearTransientPatchWork()
            preparedPackages = []
            preparedConfigKey = nil
            activeConfigKey = nil
            PreparedPackageStore.clear()
            forceDeactivateAvailable = false
            activationState = .inactive
            appendLog("Nada que desactivar: no hay journal activo", kind: .info)
            return
        }

        if activationState.isReady {
            // Solo habia preparacion (sin escribir): se descarta.
            discardPreparation()
            return
        }

        activationState = .deactivating
        Task { @MainActor [weak self] in
            guard let self else { return }
            let bgTask = self.beginPatchBackgroundTask("JarvisDesactivar")
            defer { self.endPatchBackgroundTask(bgTask) }
            let restoreStarted = Date()
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SandboxPatchEngine.shared.restore()
                }.value
                let restoreMs = Int(Date().timeIntervalSince(restoreStarted) * 1000)
                self.appendLog("Restauracion aplicada en \(restoreMs) ms", kind: .info)
                self.applyDeactivateSuccess()
            } catch {
                // Atajos/Siri/voz: el usuario ordeno DESACTIVAR y espera los
                // originales de Aim y Holo. Si el juego toco los archivos
                // parcheados, se reintenta forzado sin pedir confirmacion.
                if forceIfNeeded, SandboxPatchEngine.shared.hasJournal {
                    let reason = (error as? LocalizedError)?.errorDescription ?? "error de restauracion"
                    self.appendLog(
                        "Atajo: restauracion normal bloqueada (\(reason)) · reintentando forzada para restaurar Aim y Holo",
                        kind: .warning
                    )
                    let forcedStarted = Date()
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            try SandboxPatchEngine.shared.restore(allowChangedTargets: true)
                        }.value
                        let forcedMs = Int(Date().timeIntervalSince(forcedStarted) * 1000)
                        self.appendLog("Restauracion forzada del atajo aplicada en \(forcedMs) ms", kind: .warning)
                        self.applyDeactivateSuccess(forced: true)
                        return
                    } catch {
                        self.handleDeactivateFailure(error)
                        return
                    }
                }
                self.handleDeactivateFailure(error)
            }
        }
    }

    /// DESACTIVAR forzado: restaura aunque el destino haya cambiado (pierde los
    /// cambios externos del juego). Solo tras el aviso de destinos cambiados.
    /// A-3: tambiÃ©n se ofrece cuando la sesiÃ³n quedÃ³ a medias (applying).
    func forceDeactivatePatches() {
        guard !activationState.isBusy else { return }
        guard SandboxPatchEngine.shared.hasJournal else {
            activationState = .inactive
            forceDeactivateAvailable = false
            return
        }
        activationState = .deactivating
        Task { @MainActor [weak self] in
            guard let self else { return }
            let bgTask = self.beginPatchBackgroundTask("JarvisDesactivarForzado")
            defer { self.endPatchBackgroundTask(bgTask) }
            let restoreStarted = Date()
            do {
                try await Task.detached(priority: .userInitiated) {
                    try SandboxPatchEngine.shared.restore(allowChangedTargets: true)
                }.value
                let restoreMs = Int(Date().timeIntervalSince(restoreStarted) * 1000)
                self.appendLog("Restauración forzada: se descartaron cambios del juego en los archivos parcheados", kind: .warning)
                self.appendLog("Restauración forzada aplicada en \(restoreMs) ms", kind: .info)
                self.applyDeactivateSuccess(forced: true)
            } catch {
                self.handleDeactivateFailure(error)
            }
        }
    }

    /// Camino de Ã©xito comÃºn de DESACTIVAR / restauraciÃ³n forzada.
    /// Limpieza de trabajo transitorio tras DESACTIVAR: no debe quedar ninguna
    /// tarea, cola, clave pendiente ni caché de paquetes viva.
    private func clearTransientPatchWork() {
        prepareTask?.cancel()
        prepareTask = nil
        prepareQueued = false
        pendingPrepareKey = nil
        preparingConfigKey = nil
        remotePackageCache.removeAll()
        stagedIncrementalPackages = []
        stagedConfigKey = nil
        pendingComponentActivate = nil
        autoAppendAfterPrepare = false
        autoActivateAfterPrepare = false
    }

    /// Camino de exito comun de DESACTIVAR / restauracion forzada.
    private func applyDeactivateSuccess(forced: Bool = false) {
        // Resumen honesto de lo restaurado: se lee la clave de lo ESCRITO
        // antes de limpiar el estado.
        var restoredComponents: [String] = []
        if let written = activeConfigKey {
            let parts = written.split(separator: "|", omittingEmptySubsequences: false)
            if let first = parts.first, String(first) != AimType.none.rawValue {
                restoredComponents.append("Aim")
            }
            if parts.count >= 2, parts[1] != "none" {
                let token = String(parts[1])
                let art = HoloArt.allCases.first { $0.remoteToken == token }?.title ?? token
                restoredComponents.append("Holo \(art)")
            }
        }
        clearTransientPatchWork()
        PreparedPackageStore.clear()
        activatedAt = nil
        backgroundedAt = nil
        autoRestoreInFlight = false
        lastDeactivateResumeAt = nil
        preparedPackages = []
        preparedConfigKey = nil
        activeConfigKey = nil
        activationState = .inactive
        forceDeactivateAvailable = false
        if let audioError = ActivationSoundPlayer.shared.playDeactivate(voiceActive: voiceEnabled) { appendLog("Audio desactivar: \(audioError)", kind: .warning) }
        ConfirmationVoice.shared.speak("Parches desactivados", voiceActive: voiceEnabled)
        if let report = SandboxPatchEngine.shared.lastRestoreReport {
            appendLog(
                "Restaurados \(report.restoredPaths.count) archivo(s): \(report.assetCount) asset · \(report.shaderCount) shader · \(Formatting.bytes(report.bytes))",
                kind: .success
            )
        }
        let scope = restoredComponents.isEmpty ? "juego original" : restoredComponents.joined(separator: " + ")
        appendLog("Original restaurado y verificado: \(scope)", kind: .success)
        if let started = externalCommandStartedAt {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            appendLog("Desactivación completada en \(ms) ms", kind: .info)
            externalCommandStartedAt = nil
        }
        if forced {
            showToast("Desactivado · originales de Aim y Holo restaurados (forzado)", style: .info)
        } else {
            showToast("Desactivado · juego original", style: .info)
        }
    }

    /// Mensaje claro para destinos cambiados; el resto de errores, tal cual.
    /// En todos los casos con journal vivo se habilita Â«Forzar desactivaciÃ³nÂ»
    /// en Aim (A-3), sin obligar a ir a Funciones â†’ DiagnÃ³stico.
    private func handleDeactivateFailure(_ error: Error) {
        autoRestoreInFlight = false
        if let engineError = error as? PatchEngineError,
           case .restoreTargetsChanged(let paths) = engineError {
            let preview = paths.prefix(3).joined(separator: ", ")
            let message = "Algunos archivos del juego cambiaron tras aplicar el parche (\(preview)). No se ha tocado nada; pulsa Â«Forzar desactivaciÃ³nÂ» si aceptas perder esos cambios."
            activationState = .failed(message)
            forceDeactivateAvailable = SandboxPatchEngine.shared.hasJournal
            appendLog("RestauraciÃ³n bloqueada: \(paths.count) archivo(s) cambiados", kind: .warning)
            showToast("Archivos cambiados Â· pulsa Forzar desactivaciÃ³n", style: .error)
            return
        }
        let message = (error as? LocalizedError)?.errorDescription ?? "No se pudo restaurar."
        activationState = .failed(message)
        forceDeactivateAvailable = SandboxPatchEngine.shared.hasJournal
        appendLog("FallÃ³ la restauraciÃ³n: \(message)", kind: .warning)
        showToast("No se pudo restaurar Â· revisa DiagnÃ³stico", style: .error)
    }

    /// Reintenta abrir la sesiÃ³n del Estudio con la clave que el usuario acaba
    /// de validar (solo en memoria). AsÃ­ ACTIVAR no se bloquea si el primer
    /// intento fallÃ³ o si el servidor estaba ocupado.
    private func ensureStudioSession() async {
        guard !studioSessionAvailable else { return }
        refreshLicenseLockout()
        guard !isLicenseLockedOut else {
            studioAccessError = licenseLockoutMessage
            return
        }
        let key = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard RemoteConfig.isValidLicenseFormat(key) else {
            studioAccessError = studioAccessError ?? "Vuelve a entrar con tu licencia."
            return
        }
        do {
            let studio = try await AuthService.shared.login(
                key: key,
                udid: verifiedUDID.isEmpty ? nil : verifiedUDID
            )
            var merged = studio
            if let localLicense = remoteSession?.license {
                merged.license = localLicense
            }
            remoteSession = merged
            studioSessionAvailable = true
            studioAccessError = nil
            SessionStore.shared.save(merged)
            appendLog("SesiÃ³n del Estudio restablecida", kind: .success)
        } catch {
            if let remote = error as? RemoteError {
                switch remote.code {
                case .invalidKey:
                    registerLicenseLockout(reason: "rejected")
                case .rateLimited(let retry):
                    registerLicenseLockout(
                        reason: "rate_limited",
                        minimum: TimeInterval(max(Int(LicenseLockout.duration), retry))
                    )
                default:
                    break
                }
            }
            let detail = safeLoginError(error)
            studioAccessError = detail
            appendLog("SesiÃ³n del Estudio: \(detail)", kind: .warning)
        }
    }

    private var engineUnavailableMessage: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let patch = v.patchVersion
        let full = "\(v.majorVersion).\(v.minorVersion)" + (patch > 0 ? ".\(patch)" : "")
        let build = SupportPolicy.iosBuild
        if let reason = SupportPolicy.rejectionReason {
            let buildText = build.isEmpty ? "" : " (build \(build))"
            return "iOS \(full)\(buildText): \(reason)"
        }
        return "Este iOS no es compatible con la inyección: \(ExploitSupport.backendDescription)."
    }

    // MARK: - Actualizaciones

    /// Verifica el manifest firmado de assets. Un fallo de red no bloquea;
    /// una firma o hash invÃ¡lidos sÃ­.
    func checkRemoteManifest() async {
        // Rotación de pines: bundle firmado con pin de respaldo. Un fallo de
        // red no bloquea; se mantienen los pines embebidos/último válido.
        await PinBundleService.refreshIfStale()
        // Reintento desde la pantalla de bloqueo (botÃ³n Â«Volver a comprobarÂ») o
        // al volver a primer plano con el bloqueo activo: cuenta como intento
        // del usuario. La primera comprobaciÃ³n automÃ¡tica del arranque no
        // cuenta (manifestChecked == false) para no escalar en el primer aviso.
        if securityWarning != nil, manifestChecked, !manifestSecurityBlock {
            _ = enforceSecurityGate(action: "retry", countsAttempt: true)
        }
        do {
            try await SecurityManifestService.verifyInstalledAssets()
            let assessment = SecurityGuard.freshAssessment()
            await MainActor.run {
                self.manifestChecked = true
                // Solo se retira el bloqueo si venÃ­a del manifest y el entorno
                // local vuelve a estar limpio (nunca se pisa un tamper real).
                if assessment.isClean {
                    if self.manifestSecurityBlock {
                        self.manifestSecurityBlock = false
                        self.securityWarning = nil
                    }
                } else {
                    // El manifest firmado cargÃ³ y aun asÃ­ hay seÃ±ales: tamper real.
                    _ = self.enforceSecurityGate(action: "manifest", countsAttempt: true)
                }
            }
        } catch let error as SecurityManifestError {
            let detail = error.errorDescription ?? "manifest"
            let assessment = SecurityGuard.evaluate()
            let telemetry = AudienceTelemetry.make(
                action: "manifest",
                blockCode: "SEC-3",
                violations: SecurityGuard.violationCount,
                evidence: assessment.evidence
            )
            SecurityEventReporter.report("remote_manifest_failed", detail: detail,
                                         severity: "critical", telemetry: telemetry)
            await MainActor.run {
                self.manifestChecked = true
                switch error {
                case .assetsMismatch:
                    // Los assets locales no coinciden con el manifest firmado:
                    // es manipulaciÃ³n del bundle, se gestiona como tamper real.
                    _ = self.enforceSecurityGate(action: "manifest", countsAttempt: true)
                case .invalidSignature, .badResponse:
                    // Fallo remoto/de red: bloqueo suave sin contar intentos.
                    self.manifestSecurityBlock = true
                    if self.securityWarning == nil {
                        self.securityWarning = SecurityGuard.genericBlockMessage(code: "SEC-3")
                    }
                }
            }
        } catch {
            // Sin red o servidor caÃ­do: se mantiene la comprobaciÃ³n local.
        }
    }

    /// Comprueba /api/app/version. Si la build instalada es menor que el mÃ­nimo
    /// (o la actualizaciÃ³n es forzada), RootView bloquea la app con la pantalla
    /// de actualizaciÃ³n. Un fallo de red no bloquea el uso normal.
    func checkForUpdate() async {
        guard !updateCheckInFlight else { return }
        updateCheckInFlight = true
        defer { updateCheckInFlight = false }
        do {
            let info = try await AppUpdateService.fetch()
            let current = Int(AppVersion.build) ?? 1
            await MainActor.run {
                // PolÃ­tica estricta: cualquier build anterior a la Ãºltima queda
                // bloqueada. No se permite seguir usando una versiÃ³n vieja.
                if current < info.latestBuild || current < info.minimumBuild {
                    self.requiredUpdate = info
                    self.availableUpdate = nil
                } else {
                    self.requiredUpdate = nil
                    self.availableUpdate = nil
                }
            }
        } catch {
            // Sin red o servidor caÃ­do: no se bloquea la app por una actualizaciÃ³n.
            await MainActor.run {
                self.appendLog("No se pudo comprobar actualizaciÃ³n", kind: .info)
            }
        }
        // Kill-switch remoto: el Estudio puede bloquear la app (flag panic del
        // servidor). Si no se puede preguntar, no se bloquea nada.
        if !isDemoSession {
            let killSwitchMessage = await SecurityGuard.probeRemoteKillSwitch()
            if let killSwitchMessage {
                await MainActor.run {
                    self.applyKillSwitch(killSwitchMessage)
                }
            }
        }
    }

    func dismissAvailableUpdate() {
        if let update = availableUpdate {
            dismissedUpdateBuild = update.latestBuild
        }
        availableUpdate = nil
    }

    // MARK: - Seguridad (anti-tamper)

    /// Decide si una operaciÃ³n sensible puede continuar.
    ///
    /// Si hay tamper: bloquea la UI con mensaje genÃ©rico, reporta al Estudio y,
    /// cuando toca (2Âº+ intento y cruce de seÃ±ales), programa la parada dura.
    /// `countsAttempt` solo se activa con acciones del usuario (login, activar,
    /// desbloquear kernel, manifest): los reintentos automÃ¡ticos de fondo no
    /// inflan el contador.
    private func enforceSecurityGate(action: String, countsAttempt: Bool) -> Bool {
        // En la ruta crítica del 40 % (Atajo/Back Tap) se reaprovecha la
        // evaluación de seguridad de los últimos 2,5 s en vez de repetir todos
        // los checks de disco en el hilo principal. Un tamper real se detecta
        // igualmente al volver a primer plano/launch y antes de login.
        let assessment = (action == "activate" || action == "prepare")
            ? SecurityGuard.evaluate()
            : SecurityGuard.freshAssessment()
        guard !assessment.isClean else {
            if manifestSecurityBlock {
                manifestSecurityBlock = false
                securityWarning = nil
            }
            return true
        }
        let message = SecurityGuard.blockMessage(for: assessment)
        securityWarning = message
        if action == "login" { loginError = message }
        var violations = SecurityGuard.violationCount
        if countsAttempt, shouldCountAttempt(action: action) {
            violations = SecurityGuard.registerViolation()
        }
        // TelemetrÃ­a ampliada (firmante + entorno + evidencias) en cada evento.
        let telemetry = AudienceTelemetry.make(
            action: action,
            blockCode: SecurityGuard.blockCode(for: assessment),
            violations: violations,
            evidence: assessment.evidence
        )
        SecurityGuard.report(assessment: assessment, action: action, telemetry: telemetry)
        if countsAttempt {
            SecurityEventReporter.report(
                "tamper.attempt",
                detail: SecurityGuard.reportDetail(
                    assessment: assessment, action: action, violations: violations
                ),
                severity: "critical",
                telemetry: telemetry
            )
        }
        if countsAttempt,
           SecurityGuard.shouldHardStop(
               assessment: assessment, violations: violations, requireConfirmed: false
           ) {
            scheduleHardStop(action: action, telemetry: telemetry)
        }
        return false
    }

    /// Cada acciÃ³n cuenta como mucho una vez cada 15 s: un bucle de UI no
    /// escala a parada dura, pero un atacante que reintenta sÃ­.
    private func shouldCountAttempt(action: String) -> Bool {
        let now = Date()
        if let last = lastViolationAttempt[action],
           now.timeIntervalSince(last) < 15 {
            return false
        }
        lastViolationAttempt[action] = now
        return true
    }

    /// Programa la parada dura (reporte ya hecho; termina el proceso en Release
    /// con tamper re-confirmado, en DEBUG solo deja la pantalla bloqueada).
    /// La telemetrÃ­a completa viaja en el POST previo al `abort()`.
    private func scheduleHardStop(action: String, telemetry: AudienceTelemetry? = nil) {
        guard !hardStopScheduled else { return }
        hardStopScheduled = true
        let assessment = SecurityGuard.freshAssessment()
        let detail = SecurityGuard.reportDetail(
            assessment: assessment, action: action, violations: SecurityGuard.violationCount
        )
        let payload = telemetry ?? AudienceTelemetry.make(
            action: action,
            blockCode: SecurityGuard.blockCode(for: assessment),
            violations: SecurityGuard.violationCount,
            evidence: assessment.evidence
        )
        SecurityEventReporter.report(
            "tamper.hardstop",
            detail: detail,
            severity: "critical",
            telemetry: payload
        )
        Task.detached(priority: .userInitiated) {
            SecurityGuard.hardStop(action: action, assessment: assessment, telemetry: payload)
        }
    }

    /// Bloqueo de arranque: se decide una sola vez, antes de tocar la red.
    private func enforceLaunchSecurity() {
        let assessment = SecurityGuard.freshAssessment()
        guard !assessment.isClean else {
            securityWarning = nil
            return
        }
        let violations = SecurityGuard.registerViolation()
        securityWarning = SecurityGuard.blockMessage(for: assessment)
        let telemetry = AudienceTelemetry.make(
            action: "launch",
            blockCode: SecurityGuard.blockCode(for: assessment),
            violations: violations,
            evidence: assessment.evidence
        )
        SecurityGuard.report(assessment: assessment, action: "launch", telemetry: telemetry)
        SecurityEventReporter.report(
            "tamper.attempt",
            detail: SecurityGuard.reportDetail(
                assessment: assessment, action: "launch", violations: violations
            ),
            severity: "critical",
            telemetry: telemetry
        )
        // Arranque: 1Âª vez pantalla bloqueada; 2Âª+ y cruce CONFIRMADO (>=2
        // seÃ±ales independientes), parada dura. Nunca con una sola seÃ±al para
        // no dejar la app inarrancable por un Ãºnico falso positivo.
        if violations >= 2,
           SecurityGuard.shouldHardStop(
               assessment: assessment, violations: violations, requireConfirmed: true
           ) {
            scheduleHardStop(action: "launch", telemetry: telemetry)
        }
    }

    /// Kill-switch remoto (`panic` del Estudio): cierra sesiÃ³n y bloquea de
    /// forma suave (sin crash).
    private func applyKillSwitch(_ message: String) {
        guard !killSwitchHandled else { return }
        killSwitchHandled = true
        stopKillSwitchHeartbeat()
        let telemetry = AudienceTelemetry.make(
            action: "killswitch",
            blockCode: "SEC-9",
            violations: SecurityGuard.violationCount,
            evidence: SecurityGuard.evaluate().evidence
        )
        SecurityEventReporter.report(
            "killswitch",
            detail: "build=\(AppVersion.build);ver=\(AppVersion.short)",
            severity: "critical",
            telemetry: telemetry
        )
        let cleanMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMessage.isEmpty {
            appendLog("Bloqueo remoto del Estudio activo", kind: .warning)
        }
        if isLoggedIn || remoteSession != nil {
            signOut()
        }
        requiredUpdate = nil
        availableUpdate = nil
        securityWarning = SecurityGuard.killSwitchMessage()
    }

    // MARK: - Heartbeat del kill-switch (cada 240 s)

    /// Observa primer/segundo plano para pausar el heartbeat con la app en
    /// background (iOS suspende el proceso; no tiene sentido sondear allÃ­).
    private func installHeartbeatObservers() {
        let center = NotificationCenter.default
        heartbeatObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.backgroundedAt = Date()
            self?.stopKillSwitchHeartbeat()
            self?.stopLicenseLockoutCountdown()
        })
        heartbeatObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.resumeKillSwitchHeartbeatIfNeeded()
            self?.refreshLicenseLockout()
            self?.resumeInterruptedRestoreIfNeeded()
            self?.maybeAutoRestoreAfterReturn()
        })
    }

    /// Restauracion automatica al volver a JARVIS.
    ///
    /// No existe API para saber si el jugador esta en el lobby; el proxy seguro
    /// es "el usuario volvio a JARVIS tras haber estado fuera con parches
    /// activos". Se exige un margen desde ACTIVAR (45 s) y algo de tiempo en
    /// segundo plano (3 s) para no restaurar si solo vino a mirar.
    ///
    /// 0.10.16 (ritual Holo en frio -> Aim al 40%): si la sesion activa es SOLO
    /// Holo, el usuario esta a mitad del ritual y vuelve a JARVIS al 40% para
    /// anadir el Aim. Restaurar aqui le dejaba el Aim bloqueado y le quitaba el
    /// Holo antes de tiempo; por eso no se hace: la desactivacion del lobby la
    /// ordena el atajo DESACTIVAR (que siempre restaura ambos originales).
    private func maybeAutoRestoreAfterReturn() {
        guard autoRestoreOnReturn,
              activationState == .active,
              !autoRestoreInFlight,
              !isDemoSession else { return }
        // Holo activo sin Aim (o con una adicion pendiente) = ritual a medias.
        guard !(activeIncludesHolo && !activeIncludesAim) else {
            appendLog("Ritual en curso (solo Holo): no se restaura al volver; anade el Aim al 40% o desactiva en el lobby", kind: .info)
            return
        }
        guard !needsIncrementalPrepareForCurrentSelection else { return }
        guard let activatedAt else { return }
        guard Date().timeIntervalSince(activatedAt) >= 45 else { return }
        if let backgroundedAt,
           Date().timeIntervalSince(backgroundedAt) < 3 {
            return
        }
        autoRestoreInFlight = true
        appendLog("Volviste a JARVIS: restaurando originales del lobby…", kind: .info)
        // Forzado si el juego toco los archivos: al volver al lobby deben
        // quedar los originales de Aim y Holo, no un componente a medias.
        deactivatePatches(forceIfNeeded: true)
    }

    /// Si un DESACTIVAR fallo (journal vivo) y el usuario vuelve a JARVIS, se
    /// reintenta la restauracion forzada: asi no queda un componente restaurado
    /// y el otro parcheado. Se limita a un intento por minuto para no repetir
    /// en bucle si el fallo es permanente.
    private func resumeInterruptedRestoreIfNeeded() {
        guard activationState.isFailed,
              SandboxPatchEngine.shared.hasJournal,
              !activationState.isBusy else { return }
        if let last = lastDeactivateResumeAt,
           Date().timeIntervalSince(last) < 60 {
            return
        }
        lastDeactivateResumeAt = Date()
        appendLog("Motor: reintentando restaurar los originales pendientes (Aim y Holo)…", kind: .info)
        deactivatePatches(forceIfNeeded: true)
    }

    /// Arranca el heartbeat si hay sesiÃ³n vÃ¡lida, la app no estÃ¡ en demo y no
    /// se ha aplicado ya un kill-switch. Idempotente.
    private func startKillSwitchHeartbeat() {
        guard killSwitchHeartbeatTask == nil,
              !isDemoSession,
              !killSwitchHandled,
              isLoggedIn,
              remoteSession != nil,
              UIApplication.shared.applicationState == .active else { return }
        killSwitchHeartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.killSwitchHeartbeatInterval)
                guard !Task.isCancelled else { break }
                guard let self,
                      self.isLoggedIn,
                      self.remoteSession != nil,
                      !self.killSwitchHandled else { break }
                if let message = await SecurityGuard.probeRemoteKillSwitch(force: true) {
                    self.applyKillSwitch(message)
                    break
                }
            }
        }
    }

    private func stopKillSwitchHeartbeat() {
        killSwitchHeartbeatTask?.cancel()
        killSwitchHeartbeatTask = nil
    }

    private func resumeKillSwitchHeartbeatIfNeeded() {
        guard isLoggedIn, remoteSession != nil, !isDemoSession, !killSwitchHandled else {
            return
        }
        startKillSwitchHeartbeat()
    }

    // MARK: - Comandos de voz

    func toggleVoiceCommands() {
        if voiceEnabled {
            speech.stop()
            voiceEnabled = false
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let granted = await self.speech.requestPermissions()
            guard granted else {
                self.showToast("Permiso de micrÃ³fono o voz denegado", style: .error)
                return
            }
            self.voiceEnabled = true
            self.speech.start { [weak self] command in
                Task { @MainActor in
                    self?.handleVoiceCommand(command)
                }
            }
            self.appendLog("Comandos de voz activados (siguen en segundo plano)", kind: .info)
            self.showToast("Voz activa Â· sigue escuchando en Free Fire", style: .success)
        }
    }

    func performExternalCommand(_ command: VoiceCommand) {
        externalCommandStartedAt = Date()
        appendLog("Siri/Atajos: \(command.intentLabel) recibido", kind: .info)
        handleVoiceCommand(command)
    }

    private func handleVoiceCommand(_ command: VoiceCommand) {
        // ConfirmaciÃ³n inmediata aunque el audio de confirmaciÃ³n falle o iOS lo
        // silencie en segundo plano. La activaciÃ³n NO depende del sonido.
        UINotificationFeedbackGenerator().notificationOccurred(command == .deactivate ? .warning : .success)
        switch command {
        case .activate:
            appendLog("Voz: activar (segundo plano)", kind: .info)
            showToast("Voz: activar", style: .info)
            activatePatches()
        case .deactivate:
            appendLog("Atajo/Voz: desactivar (segundo plano)", kind: .info)
            showToast("Voz: desactivar", style: .info)
            // El atajo DEBE dejar los originales de Aim y Holo: si el juego
            // toco los archivos parcheados se reintenta forzado automatico.
            deactivatePatches(forceIfNeeded: true)
        case .activateThenOpen:
            // Fase A: con Free Fire cerrado, activar PRIMERO (el Holo se lee
            // al arrancar el juego) y abrir en cuanto termine.
            appendLog("Atajo: activar y abrir Free Fire", kind: .info)
            activatePatches(thenOpenFreeFire: true)
        case .activateFluorite:
            appendLog("Atajo/Voz: activar Fluorite", kind: .info)
            if fluoritePrepared || fluoriteActive {
                activateFluorite()
            } else {
                showToast("Prepara Fluorite primero en Aim", style: .info)
            }
        case .deactivateFluorite:
            appendLog("Atajo/Voz: desactivar Fluorite", kind: .info)
            deactivateFluorite()
        }
    }

    private func beginPatchBackgroundTask(_ name: String) -> UIBackgroundTaskIdentifier {
        var id: UIBackgroundTaskIdentifier = .invalid
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            if id != .invalid {
                UIApplication.shared.endBackgroundTask(id)
                id = .invalid
            }
            self?.appendLog("El sistema interrumpiÃ³ una tarea en segundo plano.", kind: .warning)
        }
        return id
    }

    private func endPatchBackgroundTask(_ id: UIBackgroundTaskIdentifier) {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
    }

    // MARK: - Acceso al sistema

    func checkAccess() {
        guard accessStatus != .pending else { return }
        accessStatus = .pending
        showToast("Comprobando accesoâ€¦")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self = self else { return }
            self.accessStatus = .ready
            self.appendLog("Acceso al sistema comprobado", kind: .success)
            self.showToast("Acceso comprobado Â· todo listo", style: .success)
        }
    }

    // MARK: - Archivos

    func openContainer(_ container: AppContainer) {
        selectedContainerID = container.id
        selectedFolderID = nil
        filesLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
            self.filesLoading = false
            self.appendLog("Contenedor abierto Â· \(container.name)", kind: .info)
        }
    }

    func openFolder(_ folder: AppFolder) {
        selectedFolderID = folder.id
        filesLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
            self.filesLoading = false
        }
    }

    func closeFolder() {
        selectedFolderID = nil
    }

    func closeContainer() {
        selectedContainerID = nil
        selectedFolderID = nil
    }

    func reloadFiles() {
        filesLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self else { return }
            self.filesLoading = false
            self.appendLog("Contenido de Archivos actualizado", kind: .info)
            self.showToast("Contenido actualizado")
        }
    }

    // MARK: - Riesgo (aplicar / restaurar / reset)

    func requestApply(_ patch: PatchProject) {
        present(.risk(RiskRequest(
            id: UUID(),
            title: "Antes de aplicar",
            message: "Aplicar un parche reemplaza archivos de la app de destino. En esta demo solo se simula: no se escribe nada.",
            confirmTitle: "Aplicar de todos modos",
            kind: .applyPatch,
            patchID: patch.id
        )))
    }

    func requestRestore(_ patch: PatchProject) {
        present(.risk(RiskRequest(
            id: UUID(),
            title: "Restaurar originales",
            message: "Se restaurarÃ¡n los archivos originales guardados de Â«\(patch.name)Â». Simulado en esta demo.",
            confirmTitle: "Restaurar",
            kind: .restorePatch,
            patchID: patch.id
        )))
    }

    func requestReset() {
        present(.risk(RiskRequest(
            id: UUID(),
            title: "Â¿Restaurar la demo?",
            message: "Se borrarÃ¡n los cambios de la sesiÃ³n: parches, fondos, backups y registros. VolverÃ¡s al login.",
            confirmTitle: "Restaurar demo",
            kind: .resetDemo,
            patchID: nil
        )))
    }

    func requestSignOut() {
        present(.risk(RiskRequest(
            id: UUID(),
            title: "Â¿Cerrar sesiÃ³n?",
            message: "VolverÃ¡s al login. Los datos de esta demo se conservan hasta que restaures la demo.",
            confirmTitle: "Cerrar sesiÃ³n",
            kind: .signOut,
            patchID: nil
        )))
    }

    func confirmRisk(_ request: RiskRequest) {
        dismissSheet()
        switch request.kind {
        case .applyPatch:
            if let id = request.patchID {
                runPatchFlow(patchID: id, applying: true)
            }
        case .restorePatch:
            if let id = request.patchID {
                runPatchFlow(patchID: id, applying: false)
            }
        case .resetDemo:
            resetDemo()
        case .signOut:
            signOut()
        }
    }
}
