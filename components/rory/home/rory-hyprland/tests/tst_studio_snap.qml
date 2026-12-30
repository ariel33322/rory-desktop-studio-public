import QtQuick
import Quickshell
import "StudioSnap.js" as Snap

// Núcleo compartido de edición: ajuste, histéresis, espaciado, distancias,
// redimensionado, alinear/distribuir, superpuestos y categorías. Sin interfaz.
ShellRoot {
    id: t
    property int checks: 0
    function check(v, m) { checks++; if (!v) throw new Error(m) }
    function near(a, b) { return Math.abs(a - b) < 0.51 }
    Component.onCompleted: {
        try {
            const scr = {w: 1920, h: 1080}
            // Preferencias: valores inválidos → predeterminados; guías saneadas.
            const p0 = Snap.prefs({threshold: "x", grid: {size: 2, color: "rojo"}, guides: [{axis: "z", pos: 3}, {id: "a b", axis: "x", pos: 100}, {axis: "y", pos: "40", locked: true}], snap: false})
            check(p0.threshold === 8 && p0.grid.size === 4 && p0.grid.color === "#ff4f7d" && p0.snap === false, "prefs sanitised")
            check(p0.guides.length === 2 && p0.guides[0].axis === "x" && p0.guides[1].pos === 40 && p0.guides[1].locked, "manual guides sanitised")
            const p = Snap.prefs({})
            // Ajuste al centro de la pantalla (centro del elemento).
            const r = {x: 100, y: 100, w: 200, h: 100}
            let m = Snap.move({rect: r, dx: 855, dy: 0, items: [], screen: scr, prefs: p, component: "clock"})
            check(m.dx === 860 && m.guides.some(g => g.axis === "x" && g.kind === "screen-center" && g.pos === 960), "snaps centre to screen centre: " + m.dx)
            // Sin ajuste con la tecla modificadora.
            m = Snap.move({rect: r, dx: 855, dy: 0, items: [], screen: scr, prefs: p, component: "clock", free: true})
            check(m.dx === 855 && m.guides.length === 0, "free drag")
            // Borde con un elemento de OTRO componente (guía entre componentes).
            const other = {key: "monitor:a", component: "monitor", id: "a", x: 600, y: 500, w: 80, h: 40}
            m = Snap.move({rect: r, dx: 497, dy: 0, items: [other], screen: scr, prefs: p, component: "clock"})
            check(m.dx === 500 && m.guides[0].kind === "component", "left edge to another component's left edge: " + m.dx + " " + JSON.stringify(m.guides))
            check(m.guides[0].from <= 100 && m.guides[0].to >= 540, "guide spans both boxes")
            // Sin guías entre componentes si se desactivan.
            const pc = Snap.prefs({crossGuides: false, screenGuides: false})
            m = Snap.move({rect: r, dx: 497, dy: 0, items: [other], screen: scr, prefs: pc, component: "clock"})
            check(m.dx === 497, "cross-component guides can be disabled")
            // Elementos ocultos no cuentan.
            m = Snap.move({rect: r, dx: 497, dy: 0, items: [Object.assign({}, other, {hidden: true})], screen: scr, prefs: pc, component: "clock"})
            check(m.dx === 497, "hidden items ignored")
            // Histéresis: entre dos referencias a 3 px no salta de una a otra.
            const a = {key: "c:a", component: "clock", x: 400, y: 0, w: 10, h: 10}, b = {key: "c:b", component: "clock", x: 404, y: 0, w: 10, h: 10}
            const pn = Snap.prefs({screenGuides: false})
            let s1 = Snap.move({rect: {x: 0, y: 300, w: 50, h: 50}, dx: 399, dy: 0, items: [a, b], screen: scr, prefs: pn, component: "clock"})
            check(s1.dx === 400, "first snap to the nearest line: " + s1.dx)
            let s2 = Snap.move({rect: {x: 0, y: 300, w: 50, h: 50}, dx: 402.4, dy: 0, items: [a, b], screen: scr, prefs: pn, component: "clock", sticky: s1.sticky})
            check(s2.dx === 400, "hysteresis keeps the previous line: " + s2.dx)
            let s3 = Snap.move({rect: {x: 0, y: 300, w: 50, h: 50}, dx: 420, dy: 0, items: [a, b], screen: scr, prefs: pn, component: "clock", sticky: s2.sticky})
            check(s3.dx !== 400, "leaves it once clearly away")
            // Cuadrícula.
            const pg = Snap.prefs({snap: false, grid: {snap: true, size: 20}})
            m = Snap.move({rect: {x: 0, y: 0, w: 30, h: 30}, dx: 47, dy: 33, items: [], screen: scr, prefs: pg})
            check(m.dx === 40 && m.dy === 40, "grid snap: " + m.dx + "," + m.dy)
            // Separaciones iguales: A [0..100], B [150..250] → C de 100 px se coloca a 300.
            const A = {key: "x:A", component: "bars", x: 0, y: 0, w: 100, h: 40}, B = {key: "x:B", component: "bars", x: 150, y: 0, w: 100, h: 40}
            const ps = Snap.prefs({screenGuides: false, itemGuides: false, crossGuides: false})
            m = Snap.move({rect: {x: 500, y: 0, w: 100, h: 40}, dx: -197, dy: 0, items: [A, B], screen: scr, prefs: ps, component: "bars"})
            check(m.dx === -200 && m.guides.filter(g => g.kind === "spacing").length === 2 && m.guides[0].gap === 50, "equal spacing: " + m.dx + " " + JSON.stringify(m.guides))
            // Centrado entre dos vecinos.
            m = Snap.move({rect: {x: 700, y: 0, w: 20, h: 40}, dx: -533, dy: 0, items: [A, {key: "x:D", component: "bars", x: 250, y: 0, w: 10, h: 40}], screen: scr, prefs: ps, component: "bars"})
            check(m.dx === -535, "centred between neighbours (x = 165): " + m.dx)
            // Distancias.
            const ds = Snap.distances({x: 300, y: 0, w: 50, h: 40}, [A, B], scr)
            check(ds.some(d => d.axis === "x" && d.value === 50 && !d.edge) && ds.some(d => d.axis === "x" && d.value === 1570 && d.edge), "distances to neighbour and screen edge")
            // Redimensionar: borde derecho a una guía manual, con y sin proporción.
            const pm = Snap.prefs({guides: [{id: "g1", axis: "x", pos: 500}], screenGuides: false})
            let z = Snap.resize({rect: {x: 300, y: 100, w: 100, h: 50}, edges: {r: true, b: true}, dx: 96, dy: 0, items: [], screen: scr, prefs: pm})
            check(z.rect.w === 200 && z.rect.h === 50 && z.guides[0].kind === "manual", "resize edge snaps to a manual guide: " + JSON.stringify(z.rect))
            z = Snap.resize({rect: {x: 300, y: 100, w: 100, h: 50}, edges: {r: true, b: true}, dx: 96, dy: 0, items: [], screen: scr, prefs: pm, keepRatio: true})
            check(z.rect.w === 200 && z.rect.h === 100, "keep proportions: " + JSON.stringify(z.rect))
            z = Snap.resize({rect: {x: 300, y: 100, w: 100, h: 50}, edges: {l: true}, dx: 200, dy: 0, items: [], screen: scr, prefs: Snap.prefs({snap: false}), min: 10})
            check(z.rect.w === 10 && z.rect.x === 390, "minimum size")
            // Alinear y distribuir.
            const L = [{key: "a", x: 10, y: 0, w: 20, h: 10}, {key: "b", x: 50, y: 30, w: 40, h: 10}, {key: "c", x: 200, y: 60, w: 10, h: 10}]
            const al = Snap.align(L, "left", "selection")
            check(al.a.dx === 0 && al.b.dx === -40 && al.c.dx === -190, "align left")
            const ac = Snap.align(L, "hcenter", "screen", scr)
            check(ac.a.dx === 960 - 20, "align centre to screen")
            const di = Snap.distribute(L, "x")
            // total 70, span 200 → gap 65: a 10, b 95, c 200.
            check(di.a.dx === 0 && di.b.dx === 45 && di.c.dx === 0, "distribute: " + JSON.stringify(di))
            check(Object.keys(Snap.distribute(L.slice(0, 2), "x")).length === 0, "distribute needs three")
            // Superpuestos: del superior al inferior.
            const H = Snap.hits([{key: "bajo", x: 0, y: 0, w: 100, h: 100}, {key: "alto", x: 50, y: 50, w: 100, h: 100}], 60, 60)
            check(H.length === 2 && H[0].key === "alto", "overlapping items, top first")
            // Caja de un elemento girado.
            const rb = Snap.rotatedBox(0, 0, 100, 20, 90)
            check(near(rb.w, 20) && near(rb.h, 100) && near(rb.x, 40), "rotated box")
            // Categorías: mismo grupo, recordada, cercana.
            const cats = [{id: "Elementos", group: "content"}, {id: "Transformación", group: "transform"}, {id: "Apariencia", group: "appearance"}]
            check(Snap.pickCategory(cats, "appearance", "") === "Apariencia", "same group kept")
            check(Snap.pickCategory(cats, "behaviors", "Transformación") === "Transformación", "remembered when no match")
            check(Snap.pickCategory(cats, "shapes", "") === "Apariencia", "nearest group")
            // Escala y giro desde el puntero.
            check(Snap.scaleFrom({x: 0, y: 0}, {x: 10, y: 0}, {x: 20, y: 0}, 1) === 2, "scale from corner")
            check(Snap.scaleFrom({x: 0, y: 0}, {x: 10, y: 0}, {x: 0.1, y: 0}, 1, 0.25) === 0.25, "scale clamped")
            check(Snap.angleFrom({x: 0, y: 0}, {x: 10, y: 0}) === 90, "angle right = 90")
            check(Snap.angleFrom({x: 0, y: 0}, {x: 0, y: -10}) === 0, "angle up = 0")
            check(Snap.angleFrom({x: 0, y: 0}, {x: 10, y: -9}, 15) === 45, "angle step 15")
            check(Snap.angleFrom({x: 0, y: 0}, {x: 10, y: 0.3}) === 90, "small magnet to 90")
            // Sesión de transformación.
            const fr = {ox: 100, oy: 100, w: 200, h: 100, angle: 0, cx: 200, cy: 150}
            check(Snap.transform({kind: "scale", frame: fr, start: {x: 300, y: 200}, s0: 1, pivot: "origin"}, {x: 500, y: 300}, 0).scale === 2, "scale from origin")
            check(Snap.transform({kind: "rotate", frame: fr, start: {x: 200, y: 50}, r0: 10}, {x: 300, y: 150}, 0).rotation === 100, "rotate relative")
            check(Snap.transform({kind: "rotate", frame: fr, start: {x: 200, y: 50}, r0: 0}, {x: 300, y: 140}, Qt.ShiftModifier).rotation === 90, "rotate step with Shift")
            let tz = Snap.transform({kind: "resize", edges: {r: true}, frame: fr, start: {x: 300, y: 150}, w0: 100, h0: 50}, {x: 340, y: 150}, 0)
            check(tz.w === 120 && tz.h === 50 && tz.dx === 0, "resize right edge, 2x visual scale: " + JSON.stringify(tz))
            tz = Snap.transform({kind: "resize", edges: {l: true}, frame: fr, start: {x: 100, y: 150}, w0: 100, h0: 50}, {x: 140, y: 150}, 0)
            check(tz.w === 80 && tz.dx === 40, "resize left edge moves the origin: " + JSON.stringify(tz))
            const fr90 = {ox: 100, oy: 100, w: 100, h: 50, angle: 90, cx: 75, cy: 150}
            tz = Snap.transform({kind: "resize", edges: {r: true}, frame: fr90, start: {x: 0, y: 0}, w0: 100, h0: 50}, {x: 0, y: 30}, 0)
            check(tz.w === 130, "resize follows rotation: " + JSON.stringify(tz))
            console.log("STUDIO_SNAP_PASS (" + checks + " comprobaciones)")
        } catch (e) { console.log("STUDIO_SNAP_FAIL " + e.message) }
        Qt.callLater(Qt.quit)
    }
}
