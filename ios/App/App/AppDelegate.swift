import UIKit
import Capacitor
import AVFoundation
import WebKit

/// Native Startmusik für den ersten Bildschirm (Ladebildschirm/Login).
///
/// - Startet direkt nach dem Öffnen der App, ohne Tippen (AVAudioPlayer,
///   Datei `loading-winter.mp3` ist in der App gebündelt, Loop wie im Web).
/// - Stoppt, sobald das Dorf betreten wird. Das Signal kommt auf zwei Wegen,
///   damit keine Spieländerung nötig ist:
///   1. JS-Bridge: Das Spiel kann
///      `window.webkit.messageHandlers.legendsStartMusic.postMessage({action: "entered"})`
///      senden (oder `window.LegendsStartMusic.entered()` / `.setSettings(...)`,
///      diese Helfer werden unten in die Seite injiziert).
///   2. Gleichwertiges Polling: Die Hülle fragt alle 0,5 s den Spielzustand
///      in der WebView ab (`gameEntered` / `loadScreenOn` / `S.music` /
///      `S.sound` / `S.musicVol`). Damit funktioniert der Stopp auch mit dem
///      aktuellen Server-Spiel, das die Bridge noch nicht kennt.
/// - Musik-Einstellung und -Lautstärke aus dem Spiel werden respektiert und
///   in UserDefaults gespeichert, damit der nächste App-Start schon vor dem
///   Login weiß, ob Musik aus ist. Lautstärke wie im Web: 0,75 × Musik-Regler.
/// - Der Web-Lade-Sound wird in der App stumm geschaltet, sonst liefe derselbe
///   Track nach dem ersten Tippen doppelt (nativ + WebView).
/// - Alles ist fehlertolerant und asynchron: Kein Lade-Hänger, wenn Datei,
///   Audio-Session oder WebView (noch) nicht bereit sind.
@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, WKScriptMessageHandler {

    var window: UIWindow?

    // MARK: - Startmusik-Zustand

    private var startMusicPlayer: AVAudioPlayer?
    private var pollTimer: Timer?
    private var pollInFlight = false
    private weak var bridgedWebView: WKWebView?
    /// true = erster Bildschirm (Laden/Login) ist aktiv, Musik darf laufen.
    private var firstScreenActive = true
    private var appInForeground = true
    /// false, solange das Knusper-Studios-Intro (lokale Startseite) läuft.
    /// Die Startmusik darf erst danach beginnen, sonst liefe sie über den
    /// Intro-Sound. Geöffnet wird die Sperre durch die Bridge-Nachricht
    /// "introDone", durch das Polling (sobald die WebView die Server-Seite
    /// zeigt) oder spätestens durch die Notfall-Frist in
    /// didFinishLaunching – die App darf nie stumm hängen bleiben.
    private var introFinished = false

    private let enabledKey = "legends.startMusic.enabled"
    private let volumeKey = "legends.startMusic.volume"

    private var musicEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Musik-Regler aus dem Spiel, 0…1 (Standard 1).
    private var musicVolume: Float {
        get {
            if UserDefaults.standard.object(forKey: volumeKey) == nil { return 1 }
            return min(1, max(0, UserDefaults.standard.float(forKey: volumeKey)))
        }
        set { UserDefaults.standard.set(min(1, max(0, newValue)), forKey: volumeKey) }
    }

    // MARK: - App-Lebenszyklus

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Direkt nach dem Öffnen starten, ohne Tippen. Asynchron auf der
        // Main-Queue, damit der App-Start nie auf Audio wartet.
        DispatchQueue.main.async { [weak self] in
            self?.startStartMusicIfNeeded()
            self?.startPolling()
        }
        // Notfall-Frist für die Intro-Sperre: Meldet sich die Startseite
        // nicht (z. B. Intro-Datei defekt), darf die Startmusik nach 9 s
        // trotzdem beginnen – die Hülle darf nie dauerhaft stumm bleiben.
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
            guard let self = self, !self.introFinished else { return }
            self.introFinished = true
            self.startStartMusicIfNeeded()
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Anruf/Control Center o. Ä.: kurz pausieren, nicht endgültig stoppen.
        startMusicPlayer?.pause()
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        appInForeground = false
        startMusicPlayer?.pause()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        appInForeground = true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        appInForeground = true
        startStartMusicIfNeeded()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        stopStartMusic(immediate: true)
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return ApplicationDelegateProxy.shared.application(app, open: url, options: options)
    }

    func application(_ application: UIApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
        return ApplicationDelegateProxy.shared.application(application, continue: userActivity, restorationHandler: restorationHandler)
    }

    // MARK: - Startmusik steuern

    private func startStartMusicIfNeeded() {
        guard introFinished, firstScreenActive, appInForeground, musicEnabled else { return }
        if let player = startMusicPlayer {
            player.volume = 0.75 * musicVolume
            if !player.isPlaying { player.play() }
            return
        }
        guard let url = Bundle.main.url(forResource: "loading-winter", withExtension: "mp3") else {
            return // Datei fehlt: still weiter, App darf nie hängen.
        }
        do {
            // .playback: Musik spielt auch bei Stummschalter, wie ein Spiel.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1 // Loop wie der Web-Lade-Sound
            player.volume = 0.75 * musicVolume
            player.prepareToPlay()
            startMusicPlayer = player
            player.play()
        } catch {
            startMusicPlayer = nil
        }
    }

    private func stopStartMusic(immediate: Bool = false) {
        guard let player = startMusicPlayer else { return }
        startMusicPlayer = nil
        if immediate || !player.isPlaying {
            player.stop()
            deactivateAudioSession()
            return
        }
        // Kurzes Ausblenden (~0,25 s) wie im Web, dann hart stoppen.
        player.setVolume(0, fadeDuration: 0.25)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            player.stop()
            self?.deactivateAudioSession()
        }
    }

    private func deactivateAudioSession() {
        // Nur deaktivieren, wenn nicht schon wieder Startmusik läuft.
        guard startMusicPlayer == nil else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            startMusicPlayer?.pause()
        case .ended:
            startStartMusicIfNeeded()
        @unknown default:
            break
        }
    }

    /// Einstellung aus Spiel/Bridge übernehmen, speichern und sofort anwenden.
    private func applyMusicSettings(enabled: Bool?, volume: Float?) {
        if let enabled = enabled { musicEnabled = enabled }
        if let volume = volume { musicVolume = volume }
        if !musicEnabled {
            stopStartMusic()
        } else if let player = startMusicPlayer {
            player.volume = 0.75 * musicVolume
            if firstScreenActive && appInForeground && !player.isPlaying { player.play() }
        } else {
            startStartMusicIfNeeded()
        }
    }

    private func enteredVillage() {
        guard firstScreenActive else { return }
        firstScreenActive = false
        stopStartMusic()
    }

    private func backOnFirstScreen() {
        // z. B. nach Abmelden zurück auf den Login: Startmusik darf wieder laufen.
        guard !firstScreenActive else {
            startStartMusicIfNeeded()
            return
        }
        firstScreenActive = true
        startStartMusicIfNeeded()
    }

    // MARK: - JS-Bridge (Spiel -> Hülle)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "legendsStartMusic" else { return }
        var body: [String: Any] = [:]
        if let dict = message.body as? [String: Any] {
            body = dict
        } else if let text = message.body as? String,
                  let data = text.data(using: .utf8),
                  let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            body = dict
        }
        let action = (body["action"] as? String) ?? ""
        // Lautstärke: 0…1 als Anteil oder 0…100 als Prozent akzeptieren.
        var volume: Float? = nil
        if let raw = body["volume"] as? NSNumber {
            let value = raw.floatValue
            volume = value > 1 ? value / 100 : value
        }
        var enabled: Bool? = nil
        if let music = body["music"] as? Bool { enabled = music }
        if let sound = body["sound"] as? Bool { enabled = (enabled ?? true) && sound }
        if let flag = body["enabled"] as? Bool { enabled = flag }

        switch action {
        case "introDone":
            // Intro ist vorbei (oder übersprungen): Startmusik darf laufen.
            introFinished = true
            startStartMusicIfNeeded()
        case "entered", "stop", "village":
            if enabled != nil || volume != nil { applyMusicSettings(enabled: enabled, volume: volume) }
            enteredVillage()
        case "start", "firstScreen", "login":
            if enabled != nil || volume != nil { applyMusicSettings(enabled: enabled, volume: volume) }
            backOnFirstScreen()
        case "settings":
            applyMusicSettings(enabled: enabled, volume: volume)
        default:
            if enabled != nil || volume != nil { applyMusicSettings(enabled: enabled, volume: volume) }
        }
    }

    // MARK: - Polling des Spielzustands (ohne Spieländerung)

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.pollGameState()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        pollGameState()
    }

    private func findWebView(in view: UIView?) -> WKWebView? {
        guard let view = view else { return nil }
        if let webView = view as? WKWebView { return webView }
        for subview in view.subviews {
            if let found = findWebView(in: subview) { return found }
        }
        return nil
    }

    private func currentWebView() -> WKWebView? {
        if let webView = bridgedWebView { return webView }
        var roots: [UIView?] = [window?.rootViewController?.view]
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                roots.append(contentsOf: windowScene.windows.map { $0.rootViewController?.view })
            }
        }
        for root in roots {
            if let webView = findWebView(in: root) {
                // Bridge einmalig registrieren (Handler lebt so lange wie die App).
                webView.configuration.userContentController.add(self, name: "legendsStartMusic")
                bridgedWebView = webView
                return webView
            }
        }
        return nil
    }

    private func pollGameState() {
        guard !pollInFlight, let webView = currentWebView() else { return }
        pollInFlight = true
        // Zustand lesen, Web-Lade-Sound stumm schalten (native Musik ersetzt
        // ihn, sonst Doppelton nach dem ersten Tippen) und Bridge-Helfer
        // bereitstellen. Fehler (Seite lädt noch) werden ignoriert.
        let script = """
        (function(){try{
          // App läuft nur im Querformat: Login kompakt halten und mit
          // eingeblendeter Tastatur scrollbar/bedienbar lassen.
          if(!document.getElementById('legends-landscape-login')){
            var style=document.createElement('style');
            style.id='legends-landscape-login';
            style.textContent='@media (orientation:landscape) and (max-height:520px){'
              +'#loadscreen.login-on{justify-content:flex-start!important;overflow-y:auto!important;-webkit-overflow-scrolling:touch}'
              +'#loadscreen.login-on .loadlogo{max-height:15%!important;margin-top:4px!important}'
              +'#loadscreen.login-on .loadspacer{flex:0 0 2px!important}'
              +'#loginbox{width:min(430px,94vw)!important;max-height:calc(100dvh - 12px)!important;overflow-y:auto!important;padding:10px 16px!important;margin:4px auto 8px!important}'
              +'#loginbox h2{font-size:19px!important;line-height:1.15!important}'
              +'#loginbox p,#loginbox .loginhint{font-size:11.5px!important;line-height:1.3!important;margin:2px 0 6px!important}'
              +'#loginbox input.textin{min-height:40px!important;padding:7px 11px!important;margin-bottom:6px!important;font-size:16px!important}'
              +'#loginbox .loginrow .btn{min-height:40px!important;padding:7px 9px!important;font-size:14.5px!important}'
              +'#loginconn{margin:4px 0 0!important;font-size:12px!important}'
              +'.loginhelp{gap:6px!important;margin-top:5px!important}'
              +'.loginhelp .btn,.loginhelp a.btn{min-height:32px!important;padding:5px 9px!important;font-size:13px!important}'
              +'}';
            (document.head||document.documentElement).appendChild(style);
          }
          if(!window.LegendsStartMusic&&window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.legendsStartMusic){
            var h=window.webkit.messageHandlers.legendsStartMusic;
            window.LegendsStartMusic={
              entered:function(){h.postMessage({action:'entered'})},
              stop:function(){h.postMessage({action:'stop'})},
              firstScreen:function(){h.postMessage({action:'firstScreen'})},
              setSettings:function(music,sound,volume){h.postMessage({action:'settings',music:music,sound:sound,volume:volume})}
            };
          }
          if(typeof loadAudio!=='undefined'&&loadAudio&&!loadAudio.paused){loadAudio.pause();}
          if(typeof loadSoundStart==='function'&&!window.__legendsNativeStartMusic){
            window.__legendsNativeStartMusic=true;
            loadSoundStart=function(){};
          }
          var entered=(typeof loadScreenOn!=='undefined')?(loadScreenOn===false):(typeof gameEntered!=='undefined'&&gameEntered===true);
          var onLoad=(typeof loadScreenOn!=='undefined')?(loadScreenOn===true):null;
          var s=(typeof S!=='undefined'&&S)?S:null;
          return JSON.stringify({entered:entered,onLoad:onLoad,hasState:!!s,
            remote:(location.hostname==='dorf-spiel-production.up.railway.app'),
            music:s?(s.music!==false):null,sound:s?(s.sound!==false):null,
            vol:(s&&typeof s.musicVol==='number')?s.musicVol:null});
        }catch(e){return null}})()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self = self else { return }
            self.pollInFlight = false
            guard let text = result as? String,
                  let data = text.data(using: .utf8),
                  let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return
            }
            // Intro-Sperre öffnen, sobald die WebView die Server-Seite
            // zeigt (Intro wurde beendet/übersprungen oder umgangen).
            if (state["remote"] as? Bool) == true && !self.introFinished {
                self.introFinished = true
                self.startStartMusicIfNeeded()
            }
            // Einstellung/Lautstärke aus dem Spiel übernehmen + speichern.
            if (state["hasState"] as? Bool) == true {
                let music = state["music"] as? Bool
                let sound = state["sound"] as? Bool
                let vol = (state["vol"] as? NSNumber)?.floatValue
                let enabled = (music ?? true) && (sound ?? true)
                let volume = vol.map { min(1, max(0, $0 / 100)) }
                if enabled != self.musicEnabled || (volume != nil && abs((volume ?? 1) - self.musicVolume) > 0.001) {
                    self.applyMusicSettings(enabled: enabled, volume: volume)
                }
            }
            if (state["entered"] as? Bool) == true {
                self.enteredVillage()
            } else if (state["onLoad"] as? Bool) == true {
                self.backOnFirstScreen()
            }
        }
    }
}
