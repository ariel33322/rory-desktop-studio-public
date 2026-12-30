pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "decor"
import "edit"
import "flotantes"

ShellRoot {
    id: root
    readonly property string deckSocket: {
        const runtime = Quickshell.env("XDG_RUNTIME_DIR")
        return runtime ? runtime + "/skwd-wall-v2/wall.sock" : ""
    }
    DeckWallpaperObserver {
        id: deckObserver
        endpoint: root.deckSocket
        referenceOutput: Quickshell.env("RORY_REFERENCE_OUTPUT") || (Quickshell.screens.map(s => s.name).sort()[0] ?? "")
        onPathChanged: if (path) console.info("RORY_DECK_WALLPAPER", path)
    }
    AiMonitorService {
        id: aiService
        onOpenRequested: studio.open("aiMonitor")
    }
    AiMonitorToast { service: aiService }
    UpdateService {
        id: updateService
        onSettingsRequested: studio.open("updates")
        onOpenRequested: studio.open("updates")
    }
    SystemState { id: systemState; aiMonitor: aiService; updates: updateService }
    RoryNotificationSource {
        id: notifications
        enabledReceiver: studio.notificationOptions.receive
        rory: roryAssistant
        roryOptions: studio.roryAssistantOptions
    }
    RoryAgentToast { id: agentToast; source: notifications; quiet: studio.notificationOptions.quiet || modos.silencio; lower: assistantNotifier.popupOpen }

    RoryAssistantLink { id: roryAssistant; active: true }
    RoryAssistantNotifier { id: assistantNotifier; link: roryAssistant; options: studio.roryAssistantOptions; barQuiet: studio.notificationOptions.quiet || modos.silencio }
    ClockSettings { id: clockSettings
        storagePath:"file://"+Quickshell.shellPath(".clock-settings.ini")
        onEditorOpenChanged: studio.externalClockOpened()
    }
    ClockProfileManager { id: clockProfiles; settings: clockSettings }
    StudioController {
        id:studio
        associations:associations
        storagePath:"file://"+Quickshell.shellPath(".studio-settings.ini")
        clockSettings:clockSettings;wallpaperSettings:wallpaperSettings
        clockManager:clockProfiles;audioManager:studioProfiles
        screens:Quickshell.screens
        aiMonitor:aiService
        updates:updateService
    }
    StudioAssociations {
        id:associations
        storagePath:"file://"+Quickshell.shellPath(".studio-associations.ini")
        clockManager:clockProfiles;audioManager:studioProfiles;wallpaperSettings:wallpaperSettings
    }
    Connections {
        target:wallpaperSettings
        function onVisualizerEditorOpenChanged(){studio.externalAudioOpened()}
    }
    WallpaperSettings { id: wallpaperSettings;profileManager:studioProfiles;studioController:studio;studioVisibility:associations.audioVisible && !modos.sinAudio;externalWallpaper:!!root.deckSocket;observedWallpaper:deckObserver.path }
    VisualizerHistory {id:visualizerHistory;settings:wallpaperSettings}
    StudioProfileManager {id:studioProfiles;controller:visualizerHistory;settings:wallpaperSettings;associationManager:associations}
    CrimsonCoordinator {id: crimson; services: systemState}
    TaskbarStore {
        id: taskbars
        crimson:crimson
        storagePath:"file://"+Quickshell.shellPath(".taskbars.ini")
        associations:associations
        wallpaperSettings:wallpaperSettings
        studio:studio
        services:systemState
        notifications:notifications
        sysmon:sysmon
    }
    // Modos, indicadores flotantes, Alt+Tab y buscador central (carpeta flotantes/). Los modos
    // solo ocultan mientras duran: no escriben en los ajustes guardados.
    ModosEscritorio {
        id: modos
        onCambio: modo => osd.mostrar(modo.id, "Modo " + modo.nombre.toLowerCase(), -1, modo.id === "normal" ? modo.detalle : "Super+M para cambiarlo")
        onFallo: texto => osd.mostrar("aviso", "No se pudo cambiar el modo", -1, texto)
    }
    RoryOsd { id: osd; services: systemState; theme: studio.roryBarTheme }
    SelectorVentanas {
        id: selectorVentanas
        theme: studio.roryBarTheme
        onAbiertoChanged: if (abierto) { buscador.cerrar(); portapapeles.cerrar() }
    }
    Buscador {
        id: buscador
        theme: studio.roryBarTheme; modos: modos; rory: roryAssistant; selector: selectorVentanas; studio: studio; portapapeles: portapapeles
        onAbiertoChanged: if (abierto) { selectorVentanas.cancelar(); portapapeles.cerrar() }
        onAviso: (titulo, texto) => osd.mostrar("aviso", titulo, -1, texto)
    }
    Portapapeles {
        id: portapapeles
        theme: studio.roryBarTheme; rory: roryAssistant
        onAbiertoChanged: if (abierto) { buscador.cerrar(); selectorVentanas.cancelar() }
        onAviso: (titulo, texto) => osd.mostrar("portapapeles", titulo, -1, texto)
    }
    CapturaRapida {
        id: capturaRapida
        theme: studio.roryBarTheme; rory: roryAssistant; silenciado: modos.actual === "juego"
        onAviso: (titulo, texto) => osd.mostrar("aviso", titulo, -1, texto)
    }
    CompaneraJuego { theme: studio.roryBarTheme; rory: roryAssistant }
    TaskbarHost {oculto:modos.sinBarra;store:taskbars;studio:studio;services:systemState;coverage:windowCoverage}

    // Universal decorations follow the RoryBar theme; audio reaches them only
    // while some layer asks for it and CAVA is already running.
    // Edición común de Studio (selección directa, guías, ajuste): un solo sistema.
    Binding { target: EditBus; property: "studio"; value: studio }
    Binding { target: EditBus; property: "store"; value: studio.editStore }
    Binding { target: EditBus; property: "barStore"; value: taskbars }
    Binding { target: DecorBus; property: "theme"; value: studio.roryBarTheme === "sakura" ? "sakura" : "crimson" }
    Binding {
        target: DecorBus; property: "audioLevel"; when: DecorBus.wantsAudio
        value: { const s = wallpaperSettings.spectrum; if (!s || !s.length) return 0; let sum = 0; for (const v of s) sum += v; return Math.min(1, sum / s.length / 400) }
        restoreMode: Binding.RestoreValue
    }

    // Rory System Monitor (Super+P › Monitor, RoryBar, phone, IPC).
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        monitorShown: studio.monitorOpen
        overlayShown: sysmon.settings.overlayEnabled && !monitorStudio.replacesLegacy
        // Rory Bar Studio (fase 3): los módulos de las barras son un consumidor más
        // del mismo recolector (se unen sus categorías; el monitor no cambia).
        studioShown: monitorStudio.layerShown || taskbars.dataHub.sysmonWanted
        studioNeed: !monitorStudio.layerShown ? taskbars.dataHub.sysmonNeed : monitorStudio.needCats.concat(taskbars.dataHub.sysmonNeed.filter(c => monitorStudio.needCats.indexOf(c) < 0))
        studioRates: { if (!monitorStudio.layerShown) return taskbars.dataHub.sysmonRates; const r = Object.assign({}, taskbars.dataHub.sysmonRates); const m = monitorStudio.rates; for (const k in m) r[k] = r[k] ? Math.min(r[k], m[k]) : m[k]; return r }
        studioInterval: monitorStudio.layerShown ? monitorStudio.interval : taskbars.dataHub.sysmonInterval
        designer: monitorStudio
        Component.onCompleted: studio.monitorService = sysmon
    }
    // Rory System Monitor Studio: free indicators on the desktop. Without a saved
    // design the original overlay below keeps drawing exactly as before.
    SysMonStudioSettings {
        id: monitorStudio
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        service: sysmon
        studio: studio
        wallpaperSettings: wallpaperSettings
    }
    Variants {
        id: systemMonitors
        reloadableId: "systemMonitors"
        model: Quickshell.screens
        SystemMonitor { studio: studio; service: sysmon }
    }
    Variants {
        id: monitorOverlays
        reloadableId: "monitorOverlays"
        model: Quickshell.screens
        SysMonOverlay { studio: studio; service: sysmon; replaced: monitorStudio.replacesLegacy }
    }
    Variants {
        id: monitorStudioLayers
        reloadableId: "monitorStudioLayers"
        // Created only while there is something to draw (design or editor).
        model: monitorStudio.view && (!modos.sinBarra || studio.monitorStudioOpen) ? Quickshell.screens : []
        SysMonStudioLayer { studio: studio; monitor: monitorStudio }
    }
    Variants {
        id: monitorStudioEditors
        reloadableId: "monitorStudioEditors"
        // Loaded the first time the editor is opened, never before.
        model: monitorStudio.editorUsed ? Quickshell.screens : []
        SysMonStudioEditor { studio: studio; monitor: monitorStudio }
    }
    // Guías, distancias y cuadrícula de la edición común: solo existen mientras se
    // edita sobre el escritorio (sin superficies ni fotogramas el resto del tiempo).
    Variants {
        id: studioGuides
        reloadableId: "studioGuides"
        model: EditBus.editing ? Quickshell.screens : []
        StudioGuideLayer {}
    }
    Variants {
        id: studioLaunchers
        reloadableId: "studioLaunchers"
        model:Quickshell.screens
        StudioLauncher {studio:studio;associations:associations;taskbars:taskbars}
    }
    Variants {
        id: wallpaperPrompts
        reloadableId: "wallpaperPrompts"
        model:Quickshell.screens
        StudioWallpaperPrompt {associations:associations;studio:studio}
    }
    // The clock is always part of the desktop, so keep one shared coverage
    // detector alive whether or not the audio visualizer is enabled.
    WindowCoverage { id: windowCoverage; monitoring: true }

    Variants {
        id: bars
        reloadableId: "bars"
        // Rory Bar Studio: RoryBar (diseño original) solo existe si la barra principal
        // está encendida y la dibuja su motor original; si no, nada (sin trabajo).
        model: taskbars.mainOriginalShown && !modos.sinBarra ? Quickshell.screens : []
        RoryBar { services: systemState; wallpaperSettings: wallpaperSettings; crimson:crimson; crimsonConfig:studio.effectiveRoryCrimson;theme:studio.roryBarTheme
            sakuraStudio:studio;sakuraConfig:studio.sakuraDecoration;style:studio.roryBarStyle;coverage:windowCoverage
            notificationOptions:studio.notificationOptions;notificationSource:notifications }
    }

    Variants {
        id: wallpapers
        reloadableId: "wallpapers"
        model: Quickshell.screens
        WallpaperDisplay {
            settings: wallpaperSettings
            windowCoverage: windowCoverage
            history: visualizerHistory
        }
    }

    Variants {
        id: audioEditors
        reloadableId: "audioEditors"
        model: Quickshell.screens
        VisualizerEditor { settings: wallpaperSettings;profileManager:studioProfiles;studio:studio }
    }

    Variants {
        id: desktopClocks
        reloadableId: "desktopClocks"
        model: Quickshell.screens
        ClockWidget {
            settings: clockSettings
            displayEnabled:associations.clockVisible && !modos.sinReloj
            externalWallpaper:wallpaperSettings.externalWallpaper
            windowCoverage: windowCoverage
            audioSpectrum: wallpaperSettings.spectrum
        }
    }

    Variants {
        id: clockEditors
        reloadableId: "clockEditors"
        model: Quickshell.screens
        ClockEditor { settings: clockSettings;profileManager:clockProfiles;studio:studio;associations:associations }
    }

    IpcHandler {
        target: "flotantes"
        function buscador(): void { buscador.alternar(false) }
        function modos(): void { buscador.alternar(true) }
        function portapapeles(): void { portapapeles.alternar() }
        function modo(): string { return modos.actual }
        function touchpad(activo: bool): void { osd.mostrar(activo ? "tactil" : "tactil-no", "Panel táctil", -1, activo ? "Activado" : "Desactivado", !activo) }
    }
    IpcHandler {
        target: "rory"
        function clockCount(): int { return desktopClocks.instances.length }
        // Rory Update Center: abrir la página y leer el estado (solo lectura; nunca instala nada).
        function openAiMonitor(): void { studio.open("aiMonitor") }
        function aiMonitorStatus(): string {
            return JSON.stringify({ready:aiService.config.enabled!==undefined, enabled:aiService.active,
                show:aiService.config.show, alerts:Object.keys(aiService.names).filter(k=>aiService.config[k+"On"]).length,
                history:aiService.config.history,sessions:aiService.sessions.length,error:!!aiService.failure})
        }
        function notificationStatus(): string { return JSON.stringify({receiver: notifications.receiverStatus, quiet: studio.notificationOptions.quiet,
            count: notifications.notifications.length, popups: agentToast.popups, sounds: agentToast.sounds}) }
        function openUpdates(): void { studio.open("updates") }
        function updateStatus(): string { return JSON.stringify({status: updateService.status, count: updateService.count, label: updateService.statusLabel,
            tx: updateService.tx ? updateService.tx.state : null, service: updateService.serviceInstalled, auth: updateService.authMode}) }
        function studioEditStatus(): string {
            const output = EditBus.screen
            const audio = wallpapers.instances.find(w => w.modelData === output)
            const clock = desktopClocks.instances.find(c => c.modelData === output)
            const monitor = monitorStudioLayers.instances.find(m => m.modelData === output)
            const counts = {}
            for (const item of EditBus.items(output)) counts[item.component] = (counts[item.component] || 0) + 1
            return JSON.stringify({
                connected: !!EditBus.studio && !!EditBus.store && !!EditBus.barStore,
                component: EditBus.component, ready: EditBus.desktopReady, editing: EditBus.editing,
                output: output ? output.name : "", tool: EditBus.tool, items: counts,
                clockRegions: clock ? clock.deskRegions.length : 0,
                audioRegions: audio ? audio.deskRegions.length : 0,
                monitorRegions: monitor ? monitor.hitRegions.length : 0,
                audioRendering: !!audio && !!audio.spectrum && audio.spectrum.visible,
                selectionCount: EditBus.selection.ids.length, guideLayers: studioGuides.instances.length
            })
        }
        function stop(): void { Qt.quit() }
        function toggleAudioEditor(): void {
            if(studio.centralShortcut)studio.toggle()
            else if (wallpaperSettings.visualizerEditorOpen) closeAudioEditor()
            else openAudioEditor()
        }
        function openStudio(): void { studio.home(null) }
        function toggleStudio(): void { studio.toggle() }
        function closeStudio(): void { studio.close() }
        function openStudioWallpapers(): void { studio.open("wallpapers",null) }
        function openStudioPhone(): void { studio.open("phone",null) }
        function openAudioEditor(): void { studio.open("audio",null) }
        function closeAudioEditor(): void {
            studio.finishInputs()
            wallpaperSettings.visualizerPointerEditMode = false
            wallpaperSettings.visualizerEditorOpen = false
        }
        function openClockEditor(): void { studio.open("clock",null) }
        function closeClockEditor(): void { clockSettings.editorOpen = false; clockSettings.pointerEditMode = false }
        function toggleMonitor(): void { studio.toggleMonitor(null) }
        function openMonitor(): void { studio.openMonitor(null, "") }
        function openMonitorCompact(): void { studio.openMonitor(null, "compact") }
        function closeMonitor(): void { studio.closeMonitor() }
        function setMonitorMode(mode: string): void { studio.monitorMode(mode) }
        function toggleMonitorOverlay(): void { sysmon.settings.overlayEnabled = !sysmon.settings.overlayEnabled }
        function openStudioDecorations(): void { studio.open("decorations",null) }
        function openStudioPerformance(): void { studio.open("performance",null) }
        function setPerformanceProfile(profile: string): string {
            if (!["saver","balanced","quality","custom"].includes(profile)) return "perfil desconocido"
            DecorBus.edit(d => d.performance.profile = profile)
            return profile
        }
        function decorStatus(): string { return JSON.stringify({profile: DecorBus.perf.profile, reasons: DecorBus.perf.reasons, instrument: DecorBus.instrument, framesSinceLastSample: DecorBus.frames, stats: DecorBus.snapshot()}) }
    }
}
