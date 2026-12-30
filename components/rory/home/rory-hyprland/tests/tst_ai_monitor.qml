pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

// Monitoreo de IA (v2) · pruebas fuera de pantalla con HOME, XDG_* y una CLI de Codex falsos (run-ai-monitor-tests.sh).
// El lector real (ai-monitor/monitor.py) corre de verdad; nada toca los datos del usuario.
ShellRoot {
    id: t
    property int checks: 0
    property int step: 0
    property var seenAlerts: []
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        if (item.contentItem && item.contentItem !== item && (item.contentItem.children ?? []).length && !(item.children ?? []).includes(item.contentItem)) findAll(item.contentItem, pred, out)
        return out
    }
    function named(root, name) { return findAll(root, x => x.objectName === name)[0] || null }
    function texts(root) { return findAll(root, x => x.visible !== false && typeof x.text === "string" && x.text !== "" && x.hasOwnProperty("font")).map(x => x.text) }
    function fail(e) { console.log("AIMON_TEST_FAIL " + (e && e.message ? e.message : e)); Qt.exit(1) }

    AiMonitorService {
        id: svc
        onAlertsChanged: if (alerts.length) { t.seenAlerts = t.seenAlerts.concat(alerts); alerts = [] }
    }
    QtObject { id: studioStub; property var aiMonitor: svc }

    FloatingWindow {
        id: win
        implicitWidth: 760; implicitHeight: 1400
        visible: true
        color: "#111"
        Column {
            id: col
            width: parent.width
            spacing: 6
            Row { id: barRow; height: 30; AiMonitorBadge { id: badge; service: svc } }
            AiMonitorCard { id: panel; service: svc; width: 584 }
        }
        Loader { id: editorLoader; active: false; width: 740; y: 700; sourceComponent: AiMonitorStudio { studio: studioStub } }
    }

    Timer {
        id: driver
        interval: 300; repeat: true; running: true
        property real started: Date.now()
        onTriggered: {
            try { t.run() } catch (e) { running = false; t.fail(e) }
            if (Date.now() - started > 90000) { running = false; t.fail("timeout at step " + t.step) }
        }
    }
    function run() {
        const C = svc.info("claude"), X = svc.info("codex")
        switch (step) {
        case 0:   // settings read + first poll (fake codex answers, statusLine events seeded by the runner)
            if (!svc.active || !C || !X || !X.limits.length || !C.limits.length) return
            check(svc.claude.session === 62 && svc.claude.week === 14, "Claude last reading: " + JSON.stringify(svc.claude))
            check(svc.codex.session === 45 && svc.codex.week === 7, "Codex query reading: " + svc.codex.session)
            check(X.conn.state === "ok" && X.plan === "plus", "Codex connection ok: " + JSON.stringify(X.conn))
            check(X.limits.some(q => q.kind === "model"), "per-model Codex quota present")
            // Claude reading is 40 min old (session closed with Ctrl+C before the test): kept, out of date
            check(C.limits[0].fresh === false && svc.claude.stale === true, "old Claude reading is kept and marked out of date")
            step = 1; return
        case 1: {  // compact indicator: icon + bars, no text, no percentages
            const bars = findAll(badge, x => typeof x.objectName === "string" && x.objectName.indexOf("aiBar-") === 0)
            const ids = bars.map(b => b.objectName).sort()
            check(JSON.stringify(ids) === JSON.stringify(["aiBar-claude-session","aiBar-claude-week","aiBar-codex-session","aiBar-codex-week"]), "four bars: " + ids)
            const shownText = texts(badge).filter(s => s !== "✳" && s !== "›_")
            check(shownText.length === 0, "no text in the bar: " + shownText)
            const cs = bars.find(b => b.objectName === "aiBar-claude-session"), xs = bars.find(b => b.objectName === "aiBar-codex-session")
            check(Math.abs(cs.opacity - 0.45) < .01 && xs.opacity === 1, "stale bar dimmed, fresh bar opaque: " + cs.opacity + " / " + xs.opacity)
            const fillOf = b => findAll(b, x => x !== b && x.visible && x.height > 0 && x.y > 0 && x.width === b.width)[0]
            const f = fillOf(xs)
            check(!!f && Math.abs(f.height - 16 * .45) < 1.01, "codex 5 h bar fill = 45 %: " + (f ? f.height : "none"))
            check(cs.height === 16 && cs.width === 4 && badge.implicitHeight <= 20, "compact size")
            step = 2; return
        }
        case 2: {  // panel: two equal compact cards side by side, theme colours, Spanish dates, sessions folded
            const all = texts(panel).join("\n")
            for (const s of ["5 horas", "Semanal", "45 %", "↻ ", "en ", "Plus", "Sesiones abiertas", "desactualizada",
                             "no son tokens", "claude-opus-5-5", "Datos hace", "Configurar"])
                check(all.indexOf(s) >= 0, "panel shows «" + s + "»")
            check(all.indexOf("GPT-5.3-Codex-Spark") >= 0, "panel shows the per-model quota")
            check(!/SECRET/.test(all), "no account identifiers")
            check(!/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun|Dec|Jan)\b/.test(all), "dates in Spanish: " + all.match(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun|Dec|Jan)\b/))
            check(!/Cuota de 5 horas|Última lectura de Claude Code|Se restablece:/.test(all), "repetitive texts removed")
            const a = named(panel, "aiPanelCard-claude"), b = named(panel, "aiPanelCard-codex")
            check(!!a && !!b && Math.abs(a.width - b.width) < 1 && Math.abs(a.height - b.height) < 1, "cards of the same size: " + (a ? a.width + "x" + a.height : "-") + " / " + (b ? b.width + "x" + b.height : "-"))
            check(!!a && !!b && Math.abs(a.y - b.y) < 1 && b.x > a.x + a.width - 1, "side by side")
            check(!!a && String(a.color) === "#1a1014", "crimson theme card colour (no bluish background): " + (a ? a.color : ""))
            check(all.indexOf("• ") < 0, "session details folded by default")
            named(panel, "aiPanelCard-codex").sessionsOpen = true
            step = 21; return
        }
        case 21: {
            check(texts(named(panel, "aiPanelCard-codex")).join("\n").indexOf("Ninguna sesión abierta.") >= 0 || texts(panel).join("\n").indexOf("• ") >= 0, "sessions unfold")
            svc.setLook("panelLayout", "stack"); step = 22; return
        }
        case 22: {
            if (svc.look.panelLayout !== "stack") return
            const a = named(panel, "aiPanelCard-claude"), b = named(panel, "aiPanelCard-codex")
            check(b.y > a.y + a.height - 1 && Math.abs(a.width - b.width) < 1, "stacked layout")
            svc.setLook("panelColors", "custom"); step = 23; return
        }
        case 23: {
            if (svc.look.panelColors !== "custom") return
            check(String(named(panel, "aiPanelCard-claude").color) === String(svc.look.panelCard), "custom card colour")
            svc.setLook("panelColors", "theme"); svc.setLook("panelLayout", "side")
            step = 3; svc.setLook("orientation", "horizontal"); return
        }
        case 3: {  // appearance persisted and applied
            if (svc.look.orientation !== "horizontal") return
            const cs = named(badge, "aiBar-claude-session")
            check(cs.width === 16 && cs.height === 4, "horizontal bars: " + cs.width + "x" + cs.height)
            svc.setLook("showWeek", false); step = 4; return
        }
        case 4: {
            if (svc.look.showWeek !== false) return
            check(!named(badge, "aiBar-claude-week") && !!named(badge, "aiBar-claude-session"), "per-bar visibility")
            svc.setLook("colorMode", "fixed"); step = 5; return
        }
        case 5: {
            if (svc.look.colorMode !== "fixed") return
            check(String(svc.usageColor(95, "claude")) === String(svc.look.claudeColor), "fixed colour per provider")
            svc.setLook("colorMode", "usage")
            check(true, "")
            editorLoader.active = true; step = 6; return
        }
        case 6: {  // Studio section loads, five tabs, toggles bound to settings
            const ed = editorLoader.item
            if (!ed) return
            check(!!named(ed, "aiMonitorEnabled") && named(ed, "aiMonitorEnabled").checked, "enabled toggle")
            ed.tab = 1
            check(!!named(ed, "aiClaudeLink"), "Claude Code link button present")
            ed.tab = 3
            check(!!named(ed, "aiAlerts-claude") && !!named(ed, "aiAlerts-codex"), "per-provider alerts")
            ed.tab = 4; ed.tab = 2
            check(!!named(ed, "aiLookPreview"), "live preview in the indicator tab")
            svc.setAlert("codex", "threshold", true); step = 7; return
        }
        case 7: {
            if (!svc.config.alerts || !svc.config.alerts.codex.threshold) return
            check(JSON.stringify(svc.config.alerts.codex.levels) === "[50,75,90,100]", "suggested thresholds")
            svc.enqueue(["poll"]); step = 8; return
        }
        case 8:   // codex 45 % → threshold 50 not reached: nothing; then the runner's fake reports 92 % on refresh
            if (svc.current.length || svc.pending.length) return
            check(!seenAlerts.some(a => a.kind === "threshold"), "no alert below the first threshold")
            svc.refresh(); step = 9; return
        case 9: {
            if (svc.current.length || svc.pending.length) return
            const X2 = svc.info("codex")
            if (!X2 || X2.limits.find(q => q.id === "session").used !== 92) return
            check(seenAlerts.filter(a => a.kind === "threshold").length === 1 && seenAlerts.some(a => a.title === "Consumo al 90 %"), "one alert, highest level: " + JSON.stringify(seenAlerts))
            panel.width = 980
            svc.setLook("panelLayout", "side")
            svc.set("antigravityInterval", 420)
            svc.set("antigravity", true); step = 11; return
        }
        case 11: {
            if (!svc.info("antigravity") || svc.current.length || svc.pending.length) return
            check(svc.providers.join(",") === "claude,codex,antigravity", "provider order")
            check(!!named(editorLoader.item, "aiSectionAntigravity") && !!named(editorLoader.item, "aiAlerts-antigravity"), "provider settings and alerts")
            const c = named(panel, "aiPanelCard-antigravity"), b = named(panel, "aiPanelCard-codex")
            check(c.x >= b.x + b.width && c.y === b.y && c.x + c.width <= panel.width + 1, "three columns " + [panel.width,b.x,b.width,b.y,c.x,c.width,c.y])
            check(svc.antigravity.weekLeft === 0.19 && svc.antigravity.used === 40 && svc.limits("antigravity").length === 4 && svc.summary("antigravity").length === 2, "most used of each window")
            const said = texts(c).join(" "); check(said.includes("40 %") && said.includes("99 %") && !said.includes("100 %") && said.includes("Modelos Claude y GPT · sin usar"), "used, not left: " + said)
            panel.width = 584; svc.enqueue(["get"]); step = 12; return
        }
        case 12: {
            if (svc.current.length || svc.pending.length) return
            const c = named(panel, "aiPanelCard-antigravity"), b = named(panel, "aiPanelCard-codex")
            check(c.y >= b.y + b.height && c.width > 570, "wrap third card " + [panel.width,b.y,b.height,c.y,c.width])
            check(svc.config.antigravity && svc.config.antigravityInterval === 420, "read settings again")
            panel.width = 340; step = 13; return
        }
        case 13: {
            check(named(panel, "aiPanelGrid").columns === 1, "narrow panel")
            svc.set("enabled", false); step = 10; return
        }
        case 10:
            if (svc.active) return
            check(!svc.info("codex") && svc.sessions.length === 0, "disabled monitor shows nothing and stops reading")
            console.log("AIMON_TEST_PASS " + checks + " comprobaciones")
            driver.running = false
            Qt.exit(0)
        }
    }
}
