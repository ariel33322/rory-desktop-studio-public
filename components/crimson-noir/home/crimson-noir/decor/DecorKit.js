.pragma library
// Rory Decor Kit: the universal decoration model shared by every Rory Desktop
// Studio component (and copied verbatim into ~/crimson-noir/decor for the phone).
//
// A component (RoryBar, the phone, a panel...) owns an ordered list of layers.
// Each layer draws one motif (a vector drawing generated here, or an imported
// SVG/PNG) repeated with a distribution, and carries its own entry, exit,
// ambient, interaction and reactive animations. Nothing here touches files or
// QML objects: it is pure data and geometry, so it is easy to test.
//
// Every component starts with no layers, so a missing or empty document leaves
// the desktop exactly as it was.

const version = 1

// ── Small helpers ─────────────────────────────────────────────────────────
function copy(value) { return JSON.parse(JSON.stringify(value)) }
function clamp(value, low, high) { return Math.max(low, Math.min(high, value)) }
function r2(n) { return Math.round(n * 100) / 100 }
function isColor(value) { return value === "" || /^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(String(value)) }

// Deterministic random numbers, so a layer always draws the same scatter.
function rng(seed) {
    let a = (Math.floor(seed) * 2654435761) >>> 0
    return function () {
        a = (a + 0x6D2B79F5) >>> 0
        let t = a
        t = Math.imul(t ^ (t >>> 15), t | 1)
        t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296
    }
}

function Path() {
    let s = ""
    const self = {
        M(x, y) { s += "M " + r2(x) + " " + r2(y) + " "; return self },
        L(x, y) { s += "L " + r2(x) + " " + r2(y) + " "; return self },
        Q(x1, y1, x, y) { s += "Q " + r2(x1) + " " + r2(y1) + " " + r2(x) + " " + r2(y) + " "; return self },
        C(x1, y1, x2, y2, x, y) { s += "C " + r2(x1) + " " + r2(y1) + " " + r2(x2) + " " + r2(y2) + " " + r2(x) + " " + r2(y) + " "; return self },
        A(rx, ry, rot, large, sweep, x, y) { s += "A " + r2(rx) + " " + r2(ry) + " " + rot + " " + large + " " + sweep + " " + r2(x) + " " + r2(y) + " "; return self },
        Z() { s += "Z "; return self },
        poly(points, closed) {
            points.forEach((p, i) => i ? self.L(p[0], p[1]) : self.M(p[0], p[1]))
            if (closed) self.Z()
            return self
        },
        circle(cx, cy, r) {
            self.M(cx - r, cy).A(r, r, 0, 1, 0, cx + r, cy).A(r, r, 0, 1, 0, cx - r, cy).Z()
            return self
        },
        raw(text) { s += text + " "; return self },
        str() { return s.trim() }
    }
    return self
}

function rot(px, py, cx, cy, deg) {
    const a = deg * Math.PI / 180, c = Math.cos(a), sn = Math.sin(a)
    const dx = px - cx, dy = py - cy
    return [cx + dx * c - dy * sn, cy + dx * sn + dy * c]
}

// Teardrop / leaf with its base at (x, y), pointing at angle (degrees, 0 = up).
function leafPath(p, x, y, length, width, angle) {
    const tip = rot(x, y - length, x, y, angle)
    const c1 = rot(x + width, y - length * .35, x, y, angle)
    const c2 = rot(x + width * .55, y - length * .85, x, y, angle)
    const c3 = rot(x - width * .55, y - length * .85, x, y, angle)
    const c4 = rot(x - width, y - length * .35, x, y, angle)
    return p.M(x, y).C(c1[0], c1[1], c2[0], c2[1], tip[0], tip[1]).C(c3[0], c3[1], c4[0], c4[1], x, y).Z()
}
function veinPath(p, x, y, length, angle) {
    const tip = rot(x, y - length * .82, x, y, angle)
    const mid = rot(x + length * .05, y - length * .45, x, y, angle)
    return p.M(x, y).Q(mid[0], mid[1], tip[0], tip[1])
}

// Polyline of a logarithmic spiral, used by filigree curls and tendrils.
function spiral(cx, cy, r0, r1, turns, start, dir, steps) {
    const points = []
    const n = steps || Math.max(16, Math.round(turns * 28))
    for (let i = 0; i <= n; i++) {
        const t = i / n
        const r = r0 * Math.pow(r1 / r0, t)
        const a = (start + dir * t * turns * 360) * Math.PI / 180
        points.push([cx + r * Math.cos(a), cy + r * Math.sin(a)])
    }
    return points
}

function smooth(p, points) {
    // Catmull-Rom through the points, emitted as cubic segments.
    if (points.length < 2) return p
    p.M(points[0][0], points[0][1])
    for (let i = 0; i < points.length - 1; i++) {
        const p0 = points[Math.max(0, i - 1)], p1 = points[i], p2 = points[i + 1], p3 = points[Math.min(points.length - 1, i + 2)]
        p.C(p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6,
            p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6, p2[0], p2[1])
    }
    return p
}

function starPoints(cx, cy, outer, inner, points, start) {
    const result = []
    for (let i = 0; i < points * 2; i++) {
        const r = i % 2 ? inner : outer
        const a = ((start ?? -90) + i * 180 / points) * Math.PI / 180
        result.push([cx + r * Math.cos(a), cy + r * Math.sin(a)])
    }
    return result
}

// Variable-width brush stroke along a centre line: returns a closed outline.
function brush(p, points, width, taperIn, taperOut, wobble, random) {
    const left = [], right = []
    for (let i = 0; i < points.length; i++) {
        const a = points[Math.max(0, i - 1)], b = points[Math.min(points.length - 1, i + 1)]
        const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy) || 1
        const t = i / (points.length - 1)
        const taper = Math.min(1, t / Math.max(.01, taperIn), (1 - t) / Math.max(.01, taperOut))
        const w = width * Math.pow(Math.max(0, taper), .7) * (1 + (random ? (random() - .5) * wobble : 0))
        left.push([points[i][0] - dy / len * w, points[i][1] + dx / len * w])
        right.push([points[i][0] + dy / len * w, points[i][1] - dx / len * w])
    }
    smooth(p, left)
    const back = right.reverse()
    p.L(back[0][0], back[0][1])
    for (let i = 1; i < back.length; i++) p.L(back[i][0], back[i][1])
    return p.Z()
}

function sample(fn, steps) {
    const points = []
    for (let i = 0; i <= steps; i++) points.push(fn(i / steps))
    return points
}

// ── Motifs ────────────────────────────────────────────────────────────────
// Each generator returns {w, h, parts}. A part is {d, kind: "fill"|"stroke",
// role, width, order}. Roles map to the layer colours; "order" (0-1) is when
// the part appears during a progressive "draw" entry.
// Generators receive {aspect, seed, detail}; edge motifs stretch with aspect.

function part(d, kind, role, width, order, opacity) {
    return {d: d, kind: kind, role: role, width: width || 1, order: order || 0, opacity: opacity ?? 1}
}

const G = {}

// Gothic ------------------------------------------------------------------
G["gothic.arch"] = function () {
    const outer = Path().M(10, 100).L(10, 52).Q(10, 18, 50, 2).Q(90, 18, 90, 52).L(90, 100)
    const inner = Path().M(18, 100).L(18, 54).Q(18, 27, 50, 12).Q(82, 27, 82, 54).L(82, 100)
    const tref = Path().circle(50, 42, 7).circle(42, 52, 7).circle(58, 52, 7)
    const cusp = Path().M(18, 70).Q(30, 64, 30, 54).M(82, 70).Q(70, 64, 70, 54)
    return {w: 100, h: 100, parts: [
        part(outer.str(), "stroke", "primary", 3, 0), part(inner.str(), "stroke", "secondary", 1.4, .25),
        part(tref.str(), "stroke", "accent", 1.6, .55), part(cusp.str(), "stroke", "secondary", 1.2, .7),
        part(Path().circle(50, 2, 3).str(), "fill", "accent", 1, .9)]}
}
G["gothic.fleur"] = function () {
    const center = Path().M(50, 4).C(62, 22, 62, 44, 50, 60).C(38, 44, 38, 22, 50, 4).Z()
    const left = Path().M(46, 58).C(30, 56, 14, 44, 16, 30).C(18, 20, 30, 20, 30, 30).C(30, 38, 22, 38, 22, 32)
        .M(46, 58).C(36, 50, 32, 40, 30, 30)
    const right = Path().M(54, 58).C(70, 56, 86, 44, 84, 30).C(82, 20, 70, 20, 70, 30).C(70, 38, 78, 38, 78, 32)
        .M(54, 58).C(64, 50, 68, 40, 70, 30)
    const band = Path().M(34, 60).L(66, 60).L(66, 68).L(34, 68).Z()
    const foot = Path().M(50, 68).C(48, 80, 40, 88, 30, 92).M(50, 68).C(52, 80, 60, 88, 70, 92).M(50, 68).L(50, 96)
    return {w: 100, h: 100, parts: [
        part(center.str(), "fill", "primary", 1, 0), part(center.str(), "stroke", "shade", 1.2, .1),
        part(left.str(), "stroke", "primary", 3.2, .2), part(right.str(), "stroke", "primary", 3.2, .2),
        part(band.str(), "fill", "secondary", 1, .5), part(band.str(), "stroke", "accent", 1, .55),
        part(foot.str(), "stroke", "primary", 2.4, .7)]}
}
G["gothic.trefoil"] = function () {
    const ring = Path().circle(50, 50, 46)
    const lobes = Path().circle(50, 32, 18).circle(34.4, 59, 18).circle(65.6, 59, 18)
    const core = Path().circle(50, 50, 7)
    const spokes = Path()
    for (let i = 0; i < 3; i++) {
        const a = rot(50, 4, 50, 50, 60 + i * 120)
        spokes.M(50, 50).L(a[0], a[1])
    }
    return {w: 100, h: 100, parts: [
        part(ring.str(), "stroke", "primary", 3, 0), part(lobes.str(), "stroke", "secondary", 2, .3),
        part(spokes.str(), "stroke", "secondary", 1.2, .55), part(core.str(), "fill", "accent", 1, .8)]}
}
G["gothic.quatrefoil"] = function () {
    const lobes = Path().circle(50, 28, 20).circle(72, 50, 20).circle(50, 72, 20).circle(28, 50, 20)
    const diamond = Path().poly([[50, 8], [92, 50], [50, 92], [8, 50]], true)
    return {w: 100, h: 100, parts: [
        part(diamond.str(), "stroke", "secondary", 1.4, 0), part(lobes.str(), "stroke", "primary", 2.6, .25),
        part(Path().circle(50, 50, 9).str(), "fill", "accent", 1, .7),
        part(Path().circle(50, 50, 14).str(), "stroke", "primary", 1.2, .8)]}
}
G["gothic.spire"] = function () {
    const body = Path().M(50, 2).L(62, 70).L(38, 70).Z()
    const crockets = Path()
    for (let i = 0; i < 4; i++) {
        const y = 20 + i * 13, half = 4 + i * 2.6
        crockets.M(50 + half, y).C(58 + half, y - 4, 60 + half, y - 10, 54 + half, y - 12)
        crockets.M(50 - half, y).C(42 - half, y - 4, 40 - half, y - 10, 46 - half, y - 12)
    }
    const base = Path().M(30, 70).L(70, 70).L(66, 80).L(34, 80).Z().M(36, 80).L(36, 98).M(64, 80).L(64, 98)
    return {w: 100, h: 100, parts: [
        part(body.str(), "fill", "secondary", 1, 0), part(body.str(), "stroke", "primary", 1.8, .1),
        part(crockets.str(), "stroke", "primary", 1.8, .4), part(base.str(), "stroke", "primary", 2, .6),
        part(Path().circle(50, 4, 3.2).str(), "fill", "accent", 1, .9)]}
}
G["gothic.corner"] = function () {
    const bracket = Path().M(4, 96).L(4, 22).Q(4, 4, 22, 4).L(96, 4)
    const inner = Path().M(12, 96).L(12, 28).Q(12, 12, 28, 12).L(96, 12)
    const cusps = Path()
    for (let i = 0; i < 3; i++) {
        const t = 34 + i * 22
        cusps.M(t, 12).Q(t + 5, 22, t + 11, 12).M(12, t).Q(22, t + 5, 12, t + 11)
    }
    const fleur = Path().M(16, 16).C(30, 18, 34, 30, 26, 34).C(20, 36, 18, 28, 24, 26)
    return {w: 100, h: 100, parts: [
        part(bracket.str(), "stroke", "primary", 3, 0), part(inner.str(), "stroke", "secondary", 1.3, .25),
        part(cusps.str(), "stroke", "secondary", 1.2, .5), part(fleur.str(), "stroke", "accent", 1.8, .75),
        part(Path().circle(22, 22, 3).str(), "fill", "accent", 1, .9)]}
}

// Sakura -----------------------------------------------------------------
function blossom(p, cx, cy, r, turn) {
    for (let i = 0; i < 5; i++) {
        const a = turn + i * 72
        const base = rot(cx, cy - r * .18, cx, cy, a)
        const tipL = rot(cx - r * .16, cy - r, cx, cy, a), tipR = rot(cx + r * .16, cy - r, cx, cy, a)
        const notch = rot(cx, cy - r * .86, cx, cy, a)
        const c1 = rot(cx - r * .58, cy - r * .45, cx, cy, a), c2 = rot(cx - r * .5, cy - r * .98, cx, cy, a)
        const c3 = rot(cx + r * .5, cy - r * .98, cx, cy, a), c4 = rot(cx + r * .58, cy - r * .45, cx, cy, a)
        p.M(base[0], base[1]).C(c1[0], c1[1], c2[0], c2[1], tipL[0], tipL[1]).L(notch[0], notch[1])
            .L(tipR[0], tipR[1]).C(c3[0], c3[1], c4[0], c4[1], base[0], base[1]).Z()
    }
    return p
}
function stamens(p, cx, cy, r, turn) {
    for (let i = 0; i < 10; i++) {
        const e = rot(cx, cy - r * (i % 2 ? .42 : .55), cx, cy, turn + i * 36 + 18)
        p.M(cx, cy).L(e[0], e[1])
    }
    return p
}
G["sakura.blossom"] = function () {
    const petals = blossom(Path(), 50, 52, 46, 0)
    const inner = blossom(Path(), 50, 52, 20, 36)
    const dots = Path()
    for (let i = 0; i < 10; i++) { const e = rot(50, 52 - (i % 2 ? 19 : 25), 50, 52, i * 36 + 18); dots.circle(e[0], e[1], 1.8) }
    return {w: 100, h: 100, parts: [
        part(petals.str(), "fill", "primary", 1, 0), part(petals.str(), "stroke", "secondary", 1, .1, .6),
        part(inner.str(), "fill", "secondary", 1, .35, .55), part(stamens(Path(), 50, 52, 46, 0).str(), "stroke", "accent", 1, .6),
        part(dots.str(), "fill", "light", 1, .75), part(Path().circle(50, 52, 4.5).str(), "fill", "accent", 1, .85)]}
}
G["sakura.petal"] = function () {
    const p = Path().M(50, 96).C(14, 74, 14, 26, 38, 6).L(50, 16).L(62, 6).C(86, 26, 86, 74, 50, 96).Z()
    const vein = Path().M(50, 92).Q(48, 56, 50, 22)
    return {w: 100, h: 100, parts: [part(p.str(), "fill", "primary", 1, 0), part(p.str(), "stroke", "secondary", 1, .3, .5),
        part(vein.str(), "stroke", "secondary", 1, .6, .5)]}
}
G["sakura.bud"] = function () {
    const bud = Path().M(50, 30).C(70, 40, 66, 72, 50, 80).C(34, 72, 30, 40, 50, 30).Z()
    const sepal = Path().M(50, 96).L(50, 78).M(50, 82).C(40, 80, 34, 70, 36, 62).M(50, 82).C(60, 80, 66, 70, 64, 62)
    return {w: 100, h: 100, parts: [part(sepal.str(), "stroke", "shade", 3, 0), part(bud.str(), "fill", "primary", 1, .3),
        part(Path().M(50, 34).Q(56, 56, 50, 78).str(), "stroke", "secondary", 1.2, .6)]}
}
G["sakura.branch"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 2.2)), h = 100, random = rng(o.seed || 3)
    const main = sample(t => [t * w, 18 + Math.sin(t * Math.PI * 1.2) * 22 + t * 40], 14)
    const twigs = Path(), flowers = Path(), centers = Path(), buds = Path()
    const count = Math.max(3, Math.round(w / 34))
    for (let i = 0; i < count; i++) {
        const t = (i + .5) / count, base = main[Math.round(t * 14)]
        const up = i % 2 ? -1 : 1, len = 16 + random() * 16
        const end = [base[0] + (random() - .3) * 22, base[1] + up * len]
        twigs.M(base[0], base[1]).Q(base[0] + 6, (base[1] + end[1]) / 2, end[0], end[1])
        const r = 8 + random() * 6
        if (random() > .25) { blossom(flowers, end[0], end[1], r, random() * 72); centers.circle(end[0], end[1], r * .2) }
        else leafPath(buds, end[0], end[1], 9, 3.5, random() * 60 - 30)
    }
    return {w: w, h: h, parts: [part(smooth(Path(), main).str(), "stroke", "shade", 3.4, 0),
        part(twigs.str(), "stroke", "shade", 1.6, .3), part(buds.str(), "fill", "secondary", 1, .55),
        part(flowers.str(), "fill", "primary", 1, .6), part(centers.str(), "fill", "accent", 1, .85)]}
}

// Roses -------------------------------------------------------------------
G["roses.rose"] = function () {
    const outer = Path()
    for (let i = 0; i < 6; i++) {
        const a0 = i * 60, a1 = a0 + 60
        const s = rot(50, 12, 50, 50, a0), e = rot(50, 12, 50, 50, a1)
        const c1 = rot(50, -6, 50, 50, a0 + 18), c2 = rot(50, -6, 50, 50, a1 - 18)
        if (i === 0) outer.M(s[0], s[1])
        outer.C(c1[0], c1[1], c2[0], c2[1], e[0], e[1])
    }
    outer.Z()
    const cup = Path()
    for (let i = 0; i < 5; i++) {
        const a0 = i * 72 + 20, a1 = a0 + 72
        const s = rot(50, 25, 50, 50, a0), e = rot(50, 25, 50, 50, a1)
        const c1 = rot(50, 14, 50, 50, a0 + 22), c2 = rot(50, 14, 50, 50, a1 - 22)
        if (i === 0) cup.M(s[0], s[1])
        cup.C(c1[0], c1[1], c2[0], c2[1], e[0], e[1])
    }
    cup.Z()
    const swirl = smooth(Path(), spiral(50, 50, 2.5, 22, 2.3, 200, 1, 40))
    const folds = Path()
    for (let i = 0; i < 6; i++) {
        const s = rot(50, 14, 50, 50, i * 60 + 30), e = rot(50, 30, 50, 50, i * 60 + 48)
        folds.M(s[0], s[1]).Q((s[0] + e[0]) / 2 + 3, (s[1] + e[1]) / 2, e[0], e[1])
    }
    return {w: 100, h: 100, parts: [
        part(outer.str(), "fill", "primary", 1, 0), part(outer.str(), "stroke", "shade", 1.2, .1, .8),
        part(folds.str(), "stroke", "shade", 1, .3, .6), part(cup.str(), "fill", "secondary", 1, .45),
        part(swirl.str(), "stroke", "shade", 1.6, .6), part(swirl.str(), "stroke", "light", .5, .8, .45)]}
}
G["roses.bud"] = function () {
    const head = Path().M(50, 12).C(74, 18, 76, 52, 50, 62).C(24, 52, 26, 18, 50, 12).Z()
    const wrap = Path().M(30, 40).C(36, 58, 64, 58, 70, 40).C(62, 66, 38, 66, 30, 40).Z()
    const stem = Path().M(50, 62).C(52, 74, 46, 86, 50, 98)
    const leaves = leafPath(leafPath(Path(), 49, 80, 18, 6, -60), 50, 88, 16, 5, 64)
    return {w: 100, h: 100, parts: [part(stem.str(), "stroke", "leaf", 2.4, 0), part(leaves.str(), "fill", "leaf", 1, .25),
        part(head.str(), "fill", "primary", 1, .4), part(Path().M(50, 16).Q(40, 34, 52, 54).str(), "stroke", "shade", 1.2, .6),
        part(wrap.str(), "fill", "secondary", 1, .7)]}
}
G["roses.stem"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 3)), h = 60, random = rng(o.seed || 5)
    const pts = sample(t => [t * w, 30 + Math.sin(t * Math.PI * 2.4 + 1) * 10], Math.max(10, Math.round(w / 14)))
    const thorns = Path(), leaves = Path(), veins = Path()
    for (let i = 1; i < pts.length - 1; i++) {
        const [x, y] = pts[i], side = i % 2 ? -1 : 1
        if (i % 3 === 0) {
            leafPath(leaves, x, y, 15 + random() * 6, 5.5, side > 0 ? 130 + random() * 20 : -50 - random() * 20)
            veinPath(veins, x, y, 15, side > 0 ? 140 : -60)
        } else thorns.M(x - 2.5, y).L(x + 3 * side * .3, y + side * 8).L(x + 2.5, y).Z()
    }
    return {w: w, h: h, parts: [part(smooth(Path(), pts).str(), "stroke", "leaf", 2.6, 0), part(thorns.str(), "fill", "shade", 1, .4),
        part(leaves.str(), "fill", "leaf", 1, .55), part(veins.str(), "stroke", "shade", .7, .8, .6)]}
}
G["roses.bouquet"] = function () {
    const r = G["roses.rose"]()
    const stem = Path().M(30, 70).C(20, 82, 12, 90, 2, 98).M(60, 64).C(70, 80, 76, 90, 84, 98)
    const leaves = leafPath(leafPath(leafPath(Path(), 22, 82, 18, 7, -70), 72, 82, 16, 6, 70), 14, 72, 14, 5, -30)
    // Scale the rose head into the upper area of the corner.
    const head = r.parts.map(p => Object.assign({}, p, {d: scalePath(p.d, .62, 18, 2), order: .35 + p.order * .6}))
    return {w: 100, h: 100, parts: [part(stem.str(), "stroke", "leaf", 2.4, 0), part(leaves.str(), "fill", "leaf", 1, .2)].concat(head)}
}
G["roses.thorns"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 4)), h = 40
    const a = sample(t => [t * w, 20 + Math.sin(t * Math.PI * 6) * 9], Math.max(16, Math.round(w / 8)))
    const b = sample(t => [t * w, 20 - Math.sin(t * Math.PI * 6 + .8) * 7], Math.max(16, Math.round(w / 8)))
    const thorns = Path()
    for (let i = 2; i < a.length - 1; i += 2) {
        const [x, y] = a[i], s = i % 4 ? 1 : -1
        thorns.M(x - 2, y).L(x + 2.5, y + s * 7).L(x + 2, y).Z()
    }
    return {w: w, h: h, parts: [part(smooth(Path(), a).str(), "stroke", "shade", 2.2, 0), part(smooth(Path(), b).str(), "stroke", "leaf", 1.4, .2),
        part(thorns.str(), "fill", "shade", 1, .5)]}
}

// Simple affine transform of an SVG path string made by this kit.
function scalePath(d, k, dx, dy) {
    // Arc flags and rotation (A rx ry rot large sweep x y) are kept as they are.
    return d.replace(/([MLCQA])([^MLCQAZ]*)/g, (all, cmd, args) => {
        const n = args.trim().split(/\s+/).filter(x => x.length).map(Number)
        if (!n.length) return all
        if (cmd === "A") {
            const out = []
            for (let i = 0; i + 6 < n.length + 1; i += 7)
                out.push(r2(n[i] * k), r2(n[i + 1] * k), n[i + 2], n[i + 3], n[i + 4], r2(n[i + 5] * k + dx), r2(n[i + 6] * k + dy))
            return "A " + out.join(" ") + " "
        }
        return cmd + " " + n.map((v, i) => r2(v * k + (i % 2 ? dy : dx))).join(" ") + " "
    })
}

// Vines -------------------------------------------------------------------
G["vines.vine"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 4)), h = 50, random = rng(o.seed || 7)
    const steps = Math.max(12, Math.round(w / 10))
    const pts = sample(t => [t * w, 25 + Math.sin(t * Math.PI * w / 60) * 11], steps)
    const leaves = Path(), veins = Path(), curls = Path()
    for (let i = 2; i < pts.length - 1; i += 2) {
        const [x, y] = pts[i], side = (i / 2) % 2 ? 1 : -1
        const ang = side > 0 ? 150 + random() * 30 : -30 + random() * 30
        leafPath(leaves, x, y, 15 + random() * 5, 6.5, ang)
        veinPath(veins, x, y, 15, ang)
        if (i % 6 === 4) smooth(curls, spiral(x + 6, y - side * 8, 7, 1.6, 1.2, side > 0 ? 90 : 270, side, 18))
    }
    return {w: w, h: h, parts: [part(smooth(Path(), pts).str(), "stroke", "leaf", 2, 0), part(curls.str(), "stroke", "leaf", 1, .4),
        part(leaves.str(), "fill", "leaf", 1, .5), part(veins.str(), "stroke", "shade", .6, .8, .55)]}
}
G["vines.tendril"] = function () {
    const curl = smooth(Path(), spiral(56, 46, 40, 3, 1.9, 160, 1, 40))
    const leaves = leafPath(leafPath(Path(), 24, 66, 16, 6, -40), 50, 84, 14, 5, 30)
    return {w: 100, h: 100, parts: [part(curl.str(), "stroke", "leaf", 2.2, 0), part(leaves.str(), "fill", "leaf", 1, .5),
        part(Path().circle(56, 46, 2.4).str(), "fill", "accent", 1, .9)]}
}
G["vines.ivy"] = function () {
    const leaf = Path().M(50, 92).C(40, 80, 22, 82, 10, 70).C(22, 64, 24, 52, 14, 40).C(30, 42, 36, 32, 34, 18)
        .C(44, 24, 48, 14, 50, 4).C(52, 14, 56, 24, 66, 18).C(64, 32, 70, 42, 86, 40).C(76, 52, 78, 64, 90, 70)
        .C(78, 82, 60, 80, 50, 92).Z()
    const veins = Path().M(50, 92).L(50, 10).M(50, 60).L(20, 44).M(50, 60).L(80, 44).M(50, 74).L(18, 70).M(50, 74).L(82, 70)
    return {w: 100, h: 100, parts: [part(leaf.str(), "fill", "leaf", 1, 0), part(leaf.str(), "stroke", "shade", 1, .2, .7),
        part(veins.str(), "stroke", "light", .9, .5, .55)]}
}
G["vines.corner"] = function () {
    const stem = smooth(Path(), [[2, 98], [8, 60], [20, 30], [44, 12], [80, 6], [98, 4]])
    const branch = smooth(Path(), [[10, 52], [24, 50], [34, 58]]).M(52, 10).Q(58, 22, 70, 22)
    const leaves = Path(), random = rng(11)
    const spots = [[6, 76, -40], [12, 44, 30], [26, 26, -80], [44, 12, 80], [66, 7, -120], [86, 5, 100], [34, 58, 160], [70, 22, 150]]
    for (const s of spots) leafPath(leaves, s[0], s[1], 12 + random() * 4, 4.6, s[2])
    const curl = smooth(Path(), spiral(30, 34, 9, 2, 1.4, 0, 1, 20))
    return {w: 100, h: 100, parts: [part(stem.str(), "stroke", "leaf", 2.4, 0), part(branch.str(), "stroke", "leaf", 1.4, .3),
        part(curl.str(), "stroke", "leaf", 1, .45), part(leaves.str(), "fill", "leaf", 1, .55)]}
}

// Butterflies -------------------------------------------------------------
G["butterflies.butterfly"] = function () {
    const upperL = Path().M(48, 46).C(36, 18, 10, 4, 4, 18).C(0, 32, 14, 46, 46, 52).Z()
    const lowerL = Path().M(47, 54).C(24, 56, 12, 70, 20, 84).C(28, 94, 42, 80, 48, 60).Z()
    const upperR = Path().M(52, 46).C(64, 18, 90, 4, 96, 18).C(100, 32, 86, 46, 54, 52).Z()
    const lowerR = Path().M(53, 54).C(76, 56, 88, 70, 80, 84).C(72, 94, 58, 80, 52, 60).Z()
    const spots = Path().circle(18, 22, 4).circle(82, 22, 4).circle(26, 74, 3).circle(74, 74, 3)
    const veins = Path().M(46, 50).L(14, 20).M(46, 50).L(8, 34).M(54, 50).L(86, 20).M(54, 50).L(92, 34)
        .M(47, 56).L(24, 80).M(53, 56).L(76, 80)
    const body = Path().M(50, 36).C(54, 44, 54, 66, 50, 76).C(46, 66, 46, 44, 50, 36).Z()
    const antennae = Path().M(49, 38).C(46, 26, 40, 18, 36, 14).M(51, 38).C(54, 26, 60, 18, 64, 14)
    return {w: 100, h: 100, wings: true, parts: [
        part(upperL.str() + " " + upperR.str(), "fill", "primary", 1, 0), part(lowerL.str() + " " + lowerR.str(), "fill", "secondary", 1, .15),
        part(veins.str(), "stroke", "shade", .8, .4, .6), part(spots.str(), "fill", "accent", 1, .55),
        part(upperL.str() + " " + upperR.str() + " " + lowerL.str() + " " + lowerR.str(), "stroke", "shade", 1, .2, .8),
        part(body.str(), "fill", "shade", 1, .7), part(antennae.str(), "stroke", "shade", 1, .85),
        part(Path().circle(36, 14, 1.6).circle(64, 14, 1.6).str(), "fill", "accent", 1, .95)]}
}
G["butterflies.moth"] = function () {
    const wings = Path().M(50, 40).C(30, 22, 6, 30, 4, 50).C(6, 66, 30, 70, 50, 58).Z()
        .M(50, 40).C(70, 22, 94, 30, 96, 50).C(94, 66, 70, 70, 50, 58).Z()
    const eyes = Path().circle(24, 48, 7).circle(76, 48, 7)
    const pupils = Path().circle(24, 48, 3).circle(76, 48, 3)
    const body = Path().M(50, 34).C(55, 44, 55, 64, 50, 72).C(45, 64, 45, 44, 50, 34).Z()
    const ant = Path().M(49, 36).Q(40, 24, 34, 24).M(51, 36).Q(60, 24, 66, 24)
    return {w: 100, h: 100, wings: true, parts: [part(wings.str(), "fill", "secondary", 1, 0), part(wings.str(), "stroke", "primary", 1.2, .2),
        part(eyes.str(), "stroke", "accent", 1.2, .45), part(pupils.str(), "fill", "accent", 1, .6),
        part(body.str(), "fill", "shade", 1, .7), part(ant.str(), "stroke", "shade", 1, .85)]}
}

// Stars and constellations -----------------------------------------------
G["stars.sparkle"] = function () {
    const s = Path().M(50, 2).C(54, 38, 62, 46, 98, 50).C(62, 54, 54, 62, 50, 98).C(46, 62, 38, 54, 2, 50).C(38, 46, 46, 38, 50, 2).Z()
    const small = Path().M(50, 30).C(52, 46, 54, 48, 70, 50).C(54, 52, 52, 54, 50, 70).C(48, 54, 46, 52, 30, 50).C(46, 48, 48, 46, 50, 30).Z()
    return {w: 100, h: 100, parts: [part(s.str(), "fill", "primary", 1, 0), part(small.str(), "fill", "light", 1, .5)]}
}
G["stars.star"] = function () {
    const s = Path().poly(starPoints(50, 52, 46, 19, 5), true)
    return {w: 100, h: 100, parts: [part(s.str(), "fill", "primary", 1, 0), part(s.str(), "stroke", "accent", 1.4, .4),
        part(Path().poly(starPoints(50, 52, 22, 9, 5), true).str(), "fill", "light", 1, .7, .6)]}
}
G["stars.constellation"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 1.6)), h = 100, random = rng(o.seed || 21)
    const n = clamp(Math.round(w / 22), 5, 16), stars = []
    for (let i = 0; i < n; i++) stars.push([8 + random() * (w - 16), 10 + random() * 80, random()])
    const used = [0], lines = Path()
    while (used.length < n) {
        let best = null
        for (const a of used) for (let b = 0; b < n; b++) {
            if (used.includes(b)) continue
            const d = Math.hypot(stars[a][0] - stars[b][0], stars[a][1] - stars[b][1])
            if (!best || d < best[2]) best = [a, b, d]
        }
        used.push(best[1])
        lines.M(stars[best[0]][0], stars[best[0]][1]).L(stars[best[1]][0], stars[best[1]][1])
    }
    const dots = Path(), sparkles = Path()
    for (const s of stars) {
        if (s[2] > .72) sparkles.poly(starPoints(s[0], s[1], 6, 1.4, 4, -90), true)
        dots.circle(s[0], s[1], 1.4 + s[2] * 1.8)
    }
    return {w: w, h: h, parts: [part(lines.str(), "stroke", "secondary", .9, 0, .7), part(dots.str(), "fill", "primary", 1, .4),
        part(sparkles.str(), "fill", "light", 1, .7)]}
}
G["stars.field"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 3)), h = 100, random = rng(o.seed || 31)
    const dots = Path(), big = Path()
    const n = Math.round(w / 6)
    for (let i = 0; i < n; i++) {
        const x = random() * w, y = random() * h, s = random()
        if (s > .9) big.poly(starPoints(x, y, 4.5, 1, 4, -90), true)
        else dots.circle(x, y, .6 + s * 1.3)
    }
    return {w: w, h: h, parts: [part(dots.str(), "fill", "primary", 1, 0, .85), part(big.str(), "fill", "light", 1, .5)]}
}

// Moon and celestial -----------------------------------------------------
G["celestial.crescent"] = function () {
    const moon = Path().M(58, 6).A(44, 44, 0, 1, 0, 94, 72).A(36, 36, 0, 1, 1, 58, 6).Z()
    const stars = Path().poly(starPoints(78, 22, 7, 1.8, 4), true).poly(starPoints(88, 44, 4, 1, 4), true)
    const craters = Path().circle(30, 56, 4).circle(40, 76, 2.6).circle(22, 40, 2.2)
    return {w: 100, h: 100, parts: [part(moon.str(), "fill", "primary", 1, 0), part(moon.str(), "stroke", "light", 1, .2, .6),
        part(craters.str(), "fill", "secondary", 1, .5, .5), part(stars.str(), "fill", "accent", 1, .75)]}
}
G["celestial.phases"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 4)), h = 40, n = 5
    const parts = [], gap = w / n
    const full = Path(), dark = Path(), rings = Path()
    for (let i = 0; i < n; i++) {
        const cx = gap * (i + .5), r = 12, k = (i - 2) / 2
        rings.circle(cx, 20, r)
        if (i === 2) full.circle(cx, 20, r)
        else {
            const sweep = k < 0 ? 0 : 1, rx = Math.abs(r * (1 - Math.abs(k) * 1.6))
            full.M(cx, 8).A(r, r, 0, 0, sweep, cx, 32).A(Math.max(.5, rx), r, 0, 0, Math.abs(k) > .5 ? 1 - sweep : sweep, cx, 8).Z()
        }
    }
    return {w: w, h: h, parts: [part(rings.str(), "stroke", "secondary", 1, 0, .7), part(full.str(), "fill", "primary", 1, .4)]}
}
G["celestial.sun"] = function () {
    const rays = Path()
    for (let i = 0; i < 16; i++) {
        const long = i % 2 === 0, a = i * 22.5
        const t = rot(50, long ? 2 : 12, 50, 50, a), l = rot(46, 26, 50, 50, a), r = rot(54, 26, 50, 50, a)
        rays.M(l[0], l[1]).L(t[0], t[1]).L(r[0], r[1]).Z()
    }
    return {w: 100, h: 100, parts: [part(rays.str(), "fill", "secondary", 1, 0), part(Path().circle(50, 50, 22).str(), "fill", "primary", 1, .35),
        part(Path().circle(50, 50, 16).str(), "stroke", "light", 1.2, .6, .7), part(Path().circle(50, 50, 26).str(), "stroke", "accent", 1, .8)]}
}
G["celestial.orbit"] = function () {
    const ring = Path().M(6, 58).C(10, 74, 90, 62, 94, 44).C(96, 36, 80, 34, 70, 38)
    const back = Path().M(30, 40).C(16, 44, 4, 50, 6, 58)
    return {w: 100, h: 100, parts: [part(back.str(), "stroke", "secondary", 2, 0), part(Path().circle(50, 50, 24).str(), "fill", "primary", 1, .2),
        part(Path().M(32, 40).Q(50, 30, 68, 38).str(), "stroke", "light", 1, .4, .5), part(ring.str(), "stroke", "accent", 2.4, .6),
        part(Path().circle(86, 20, 3).circle(14, 84, 2).str(), "fill", "light", 1, .85)]}
}

// Crystals ----------------------------------------------------------------
function shard(p, f, x, y, w, h, angle) {
    const pts = [[x, y - h], [x + w / 2, y - h * .78], [x + w / 2, y - h * .1], [x, y], [x - w / 2, y - h * .1], [x - w / 2, y - h * .78]]
    p.poly(pts.map(q => rot(q[0], q[1], x, y, angle)), true)
    const a = rot(x, y - h, x, y, angle), b = rot(x, y, x, y, angle), c = rot(x + w / 2, y - h * .78, x, y, angle), d = rot(x - w / 2, y - h * .78, x, y, angle)
    const m = rot(x, y - h * .7, x, y, angle)
    f.M(a[0], a[1]).L(m[0], m[1]).L(b[0], b[1]).M(c[0], c[1]).L(m[0], m[1]).L(d[0], d[1])
}
G["crystals.shard"] = function () {
    const p = Path(), f = Path()
    shard(p, f, 50, 98, 34, 94, 0)
    return {w: 100, h: 100, parts: [part(p.str(), "fill", "primary", 1, 0, .85), part(f.str(), "stroke", "light", 1, .4, .8),
        part(p.str(), "stroke", "accent", 1.4, .6)]}
}
G["crystals.cluster"] = function () {
    const p = Path(), f = Path()
    for (const s of [[50, 96, 22, 84, 0], [34, 96, 16, 58, -24], [66, 96, 16, 62, 22], [22, 96, 11, 36, -44], [80, 96, 11, 40, 42]]) shard(p, f, s[0], s[1], s[2], s[3], s[4])
    return {w: 100, h: 100, parts: [part(p.str(), "fill", "primary", 1, 0, .82), part(f.str(), "stroke", "light", .8, .4, .75),
        part(p.str(), "stroke", "accent", 1.2, .6)]}
}
G["crystals.gem"] = function () {
    const outline = Path().poly([[30, 10], [70, 10], [96, 38], [50, 96], [4, 38]], true)
    const facets = Path().M(4, 38).L(96, 38).M(30, 10).L(22, 38).L(50, 96).L(78, 38).L(70, 10).M(50, 10).L(36, 38).L(50, 96)
        .M(50, 10).L(64, 38)
    return {w: 100, h: 100, parts: [part(outline.str(), "fill", "primary", 1, 0, .85), part(facets.str(), "stroke", "light", 1, .35, .7),
        part(outline.str(), "stroke", "accent", 1.6, .6), part(Path().poly([[30, 12], [40, 12], [30, 30]], true).str(), "fill", "light", 1, .85, .6)]}
}
G["crystals.snowflake"] = function () {
    const arms = Path()
    for (let i = 0; i < 6; i++) {
        const a = i * 60, tip = rot(50, 4, 50, 50, a)
        arms.M(50, 50).L(tip[0], tip[1])
        for (const [d, l] of [[22, 12], [34, 9], [14, 6]]) {
            const b = rot(50, 50 - d, 50, 50, a), l1 = rot(50 - l, 50 - d - l, 50, 50, a), l2 = rot(50 + l, 50 - d - l, 50, 50, a)
            arms.M(b[0], b[1]).L(l1[0], l1[1]).M(b[0], b[1]).L(l2[0], l2[1])
        }
    }
    return {w: 100, h: 100, parts: [part(arms.str(), "stroke", "primary", 2.2, 0), part(Path().poly(starPoints(50, 50, 9, 4, 6, -90), true).str(), "fill", "accent", 1, .7)]}
}

// Filigree ----------------------------------------------------------------
function scroll(p, x, y, size, dir, flip) {
    const pts = spiral(x, y, size, size * .14, 1.5, flip ? 90 : 270, dir, 32)
    return smooth(p, pts)
}
G["filigree.scroll"] = function () {
    const stem = Path().M(14, 70).C(30, 96, 70, 96, 84, 66).C(96, 40, 70, 22, 56, 36)
    const curlA = smooth(Path(), spiral(62, 44, 10, 2, 1.4, 200, -1, 24))
    const curlB = smooth(Path(), spiral(20, 56, 14, 2.4, 1.6, 90, 1, 28))
    const leaves = leafPath(leafPath(Path(), 48, 90, 14, 4.6, 30), 74, 82, 12, 4, 80)
    return {w: 100, h: 100, parts: [part(stem.str(), "stroke", "primary", 2.4, 0), part(curlA.str(), "stroke", "primary", 2, .3),
        part(curlB.str(), "stroke", "primary", 2, .35), part(leaves.str(), "fill", "secondary", 1, .65),
        part(Path().circle(62, 44, 2.2).circle(20, 56, 2.2).str(), "fill", "accent", 1, .9)]}
}
G["filigree.flourish"] = function () {
    const s = Path().M(4, 50).C(20, 22, 40, 22, 50, 50).C(60, 78, 80, 78, 96, 50)
    const c1 = smooth(Path(), spiral(26, 40, 11, 1.8, 1.6, 90, -1, 26)), c2 = smooth(Path(), spiral(74, 60, 11, 1.8, 1.6, 270, -1, 26))
    const drops = leafPath(leafPath(Path(), 50, 50, 14, 4, 0), 50, 50, 14, 4, 180)
    const dots = Path().circle(4, 50, 2.2).circle(96, 50, 2.2)
    return {w: 100, h: 100, parts: [part(s.str(), "stroke", "primary", 2.2, 0), part(c1.str() + " " + c2.str(), "stroke", "primary", 1.8, .35),
        part(drops.str(), "fill", "secondary", 1, .6), part(dots.str(), "fill", "accent", 1, .85)]}
}
G["filigree.divider"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 5)), h = 30, c = w / 2
    const lines = Path().M(4, 15).L(c - 30, 15).M(c + 30, 15).L(w - 4, 15)
    const thin = Path().M(16, 19).L(c - 34, 19).M(c + 34, 19).L(w - 16, 19)
    const curls = Path().M(c - 30, 15).C(c - 22, 4, c - 10, 6, c - 8, 13).M(c + 30, 15).C(c + 22, 4, c + 10, 6, c + 8, 13)
    smooth(curls, spiral(c - 14, 10, 5, 1, 1.2, 0, 1, 14))
    smooth(curls, spiral(c + 14, 10, 5, 1, 1.2, 180, -1, 14))
    const gem = Path().poly([[c, 5], [c + 7, 15], [c, 25], [c - 7, 15]], true)
    const ends = Path().poly([[2, 15], [7, 12], [12, 15], [7, 18]], true).poly([[w - 2, 15], [w - 7, 12], [w - 12, 15], [w - 7, 18]], true)
    return {w: w, h: h, parts: [part(lines.str(), "stroke", "primary", 1.6, 0), part(thin.str(), "stroke", "secondary", .8, .2, .7),
        part(curls.str(), "stroke", "primary", 1.5, .4), part(gem.str(), "fill", "accent", 1, .7), part(ends.str(), "fill", "accent", 1, .85)]}
}
G["filigree.corner"] = function () {
    const frame = Path().M(4, 96).L(4, 4).L(96, 4)
    const sweep = Path().M(4, 60).C(10, 30, 30, 10, 60, 4)
    const c1 = smooth(Path(), spiral(22, 22, 13, 2, 1.7, 225, 1, 30))
    const c2 = smooth(Path(), spiral(46, 14, 7, 1.4, 1.3, 90, -1, 18)), c3 = smooth(Path(), spiral(14, 46, 7, 1.4, 1.3, 0, 1, 18))
    const leaves = leafPath(leafPath(Path(), 60, 4, 12, 3.5, 100), 4, 60, 12, 3.5, 170)
    return {w: 100, h: 100, parts: [part(frame.str(), "stroke", "secondary", 1.2, 0, .8), part(sweep.str(), "stroke", "primary", 2, .2),
        part(c1.str() + " " + c2.str() + " " + c3.str(), "stroke", "primary", 1.6, .45), part(leaves.str(), "fill", "secondary", 1, .7),
        part(Path().circle(22, 22, 2.4).str(), "fill", "accent", 1, .9)]}
}

// Minimal geometry --------------------------------------------------------
G["geometric.line"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 6)), h = 12
    return {w: w, h: h, parts: [part(Path().M(10, 6).L(w - 10, 6).str(), "stroke", "primary", 1.2, 0),
        part(Path().poly([[2, 6], [6, 2], [10, 6], [6, 10]], true).poly([[w - 2, 6], [w - 6, 2], [w - 10, 6], [w - 6, 10]], true).str(), "fill", "accent", 1, .7)]}
}
G["geometric.diamond"] = function () {
    return {w: 100, h: 100, parts: [part(Path().poly([[50, 2], [98, 50], [50, 98], [2, 50]], true).str(), "stroke", "primary", 1.6, 0),
        part(Path().poly([[50, 18], [82, 50], [50, 82], [18, 50]], true).str(), "stroke", "secondary", 1, .35),
        part(Path().poly([[50, 36], [64, 50], [50, 64], [36, 50]], true).str(), "fill", "accent", 1, .7)]}
}
G["geometric.dots"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 6)), h = 12, p = Path(), small = Path()
    const n = Math.max(3, Math.round(w / 14))
    for (let i = 0; i <= n; i++) (i % 3 === 0 ? p : small).circle(6 + i * (w - 12) / n, 6, i % 3 === 0 ? 2.6 : 1.4)
    return {w: w, h: h, parts: [part(small.str(), "fill", "secondary", 1, 0), part(p.str(), "fill", "primary", 1, .4)]}
}
G["geometric.chevrons"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 5)), h = 20, p = Path()
    const n = Math.max(3, Math.round(w / 16))
    for (let i = 0; i < n; i++) { const x = 4 + i * (w - 8) / n; p.M(x, 4).L(x + 6, 10).L(x, 16) }
    return {w: w, h: h, parts: [part(p.str(), "stroke", "primary", 1.4, 0)]}
}
G["geometric.hex"] = function () {
    const hex = (cx, cy, r) => Path().poly(Array.from({length: 6}, (_, i) => rot(cx, cy - r, cx, cy, i * 60)), true).str()
    return {w: 100, h: 100, parts: [part(hex(50, 50, 46), "stroke", "primary", 1.6, 0), part(hex(50, 50, 30), "stroke", "secondary", 1, .35),
        part(hex(50, 50, 12), "fill", "accent", 1, .7)]}
}
G["geometric.rings"] = function () {
    return {w: 100, h: 100, parts: [part(Path().circle(50, 50, 46).str(), "stroke", "primary", 1.4, 0),
        part(Path().circle(50, 50, 34).str(), "stroke", "secondary", .9, .3, .8), part(Path().circle(50, 50, 20).str(), "stroke", "primary", 1.2, .55),
        part(Path().circle(50, 4, 3).circle(96, 50, 2).str(), "fill", "accent", 1, .85)]}
}
G["geometric.bracket"] = function () {
    return {w: 100, h: 100, parts: [part(Path().M(4, 70).L(4, 4).L(70, 4).str(), "stroke", "primary", 2, 0),
        part(Path().M(14, 46).L(14, 14).L(46, 14).str(), "stroke", "secondary", 1, .4),
        part(Path().poly([[4, 4], [10, 4], [4, 10]], true).str(), "fill", "accent", 1, .8)]}
}

// Ink and brush -----------------------------------------------------------
G["ink.stroke"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 3)), h = 40, random = rng(o.seed || 41)
    const pts = sample(t => [6 + t * (w - 12), 22 + Math.sin(t * Math.PI) * -6 + Math.sin(t * 9) * 1.2], 30)
    const main = brush(Path(), pts, 7, .08, .45, .35, random)
    const dry = Path()
    for (let k = 0; k < 3; k++) {
        const off = (k - 1) * 3.4
        smooth(dry, sample(t => [w * .45 + t * w * .5, 22 + off + Math.sin((.45 + t * .5) * Math.PI) * -6], 10))
    }
    return {w: w, h: h, parts: [part(main.str(), "fill", "primary", 1, 0), part(dry.str(), "stroke", "secondary", .7, .5, .45)]}
}
G["ink.splash"] = function (o) {
    const random = rng(o.seed || 43), blob = []
    for (let i = 0; i < 18; i++) {
        const a = i / 18 * Math.PI * 2, r = 24 + random() * 14
        blob.push([50 + Math.cos(a) * r, 50 + Math.sin(a) * r])
    }
    blob.push(blob[0])
    const drops = Path()
    for (let i = 0; i < 9; i++) {
        const a = random() * Math.PI * 2, d = 40 + random() * 10
        drops.circle(50 + Math.cos(a) * d, 50 + Math.sin(a) * d, 1.2 + random() * 3)
    }
    return {w: 100, h: 100, parts: [part(smooth(Path(), blob).Z().str(), "fill", "primary", 1, 0, .92), part(drops.str(), "fill", "primary", 1, .5, .85)]}
}
G["ink.enso"] = function (o) {
    const random = rng(o.seed || 47)
    const pts = sample(t => { const a = (-100 + t * 330) * Math.PI / 180; return [50 + Math.cos(a) * 40, 50 + Math.sin(a) * 40] }, 40)
    return {w: 100, h: 100, parts: [part(brush(Path(), pts, 5.5, .05, .35, .5, random).str(), "fill", "primary", 1, 0)]}
}
G["ink.plum"] = function (o) {
    const random = rng(o.seed || 49)
    const trunk = brush(Path(), sample(t => [4 + t * 70, 96 - t * 70 + Math.sin(t * 5) * 6], 16), 4.5, .02, .6, .5, random)
    const twig = brush(Path(), sample(t => [40 + t * 40, 62 - t * 30 - Math.sin(t * 3) * 6], 10), 2.4, .02, .7, .4, random)
    const flowers = Path()
    for (const f of [[72, 28, 7], [82, 34, 5], [56, 44, 6], [66, 56, 4], [30, 70, 5]]) blossom(flowers, f[0], f[1], f[2], random() * 72)
    return {w: 100, h: 100, parts: [part(trunk.str() + " " + twig.str(), "fill", "shade", 1, 0), part(flowers.str(), "fill", "primary", 1, .55),
        part(Path().circle(72, 28, 1.4).circle(56, 44, 1.2).str(), "fill", "accent", 1, .85)]}
}

// Runes and magic circles -------------------------------------------------
const RUNES = [
    [[0, 0, 0, 4], [0, 0, 2, 1], [0, 2, 2, 3]], [[0, 0, 0, 4], [2, 0, 2, 4], [0, 1, 2, 3]], [[0, 0, 0, 4], [0, 1, 2, 0], [0, 1, 2, 2]],
    [[1, 0, 1, 4], [0, 1, 1, 0], [1, 0, 2, 1]], [[0, 0, 2, 4], [2, 0, 0, 4]], [[1, 0, 1, 4], [0, 2, 2, 2]], [[0, 4, 1, 0], [1, 0, 2, 4], [0.5, 2, 1.5, 2]],
    [[0, 0, 0, 4], [0, 0, 2, 2], [2, 2, 0, 4]], [[1, 0, 1, 4], [1, 1, 2, 0], [1, 1, 0, 0], [1, 3, 0, 4], [1, 3, 2, 4]],
    [[0, 0, 2, 2], [2, 2, 0, 4], [2, 0, 0, 2], [0, 2, 2, 4]], [[0, 0, 0, 4], [0, 4, 2, 3]], [[1, 0, 1, 4], [0, 4, 1, 3], [2, 4, 1, 3]]
]
function rune(p, index, x, y, size, angle) {
    const g = RUNES[index % RUNES.length], k = size / 4
    for (const s of g) {
        const a = rot(x + (s[0] - 1) * k, y + (s[1] - 2) * k, x, y, angle), b = rot(x + (s[2] - 1) * k, y + (s[3] - 2) * k, x, y, angle)
        p.M(a[0], a[1]).L(b[0], b[1])
    }
    return p
}
G["runes.circle"] = function (o) {
    const random = rng(o.seed || 51)
    const rings = Path().circle(50, 50, 47).circle(50, 50, 38).circle(50, 50, 24)
    const star = Path().poly(Array.from({length: 7}, (_, i) => rot(50, 26, 50, 50, i * 3 * 360 / 7)), true)
    const runes = Path()
    for (let i = 0; i < 12; i++) {
        const a = i * 30 + 15, c = rot(50, 7.5, 50, 50, a)
        rune(runes, Math.floor(random() * RUNES.length), c[0], c[1], 6.5, a)
    }
    const nodes = Path()
    for (let i = 0; i < 7; i++) { const c = rot(50, 26, 50, 50, i * 360 / 7); nodes.circle(c[0], c[1], 1.8) }
    return {w: 100, h: 100, parts: [part(rings.str(), "stroke", "primary", 1.2, 0), part(runes.str(), "stroke", "accent", 1, .3),
        part(star.str(), "stroke", "secondary", 1, .55), part(nodes.str(), "fill", "accent", 1, .8), part(Path().circle(50, 50, 4).str(), "fill", "light", 1, .9)]}
}
G["runes.rune"] = function (o) {
    const p = rune(Path(), Math.floor(rng(o.seed || 53)() * RUNES.length), 50, 50, 52, 0)
    return {w: 100, h: 100, parts: [part(Path().circle(50, 50, 46).str(), "stroke", "secondary", 1.2, 0), part(p.str(), "stroke", "primary", 4, .3),
        part(p.str(), "stroke", "light", 1, .7, .7)]}
}
G["runes.sigil"] = function () {
    const hexa = Path().poly([rot(50, 6, 50, 50, 0), rot(50, 6, 50, 50, 120), rot(50, 6, 50, 50, 240)], true)
        .poly([rot(50, 6, 50, 50, 60), rot(50, 6, 50, 50, 180), rot(50, 6, 50, 50, 300)], true)
    const nodes = Path()
    for (let i = 0; i < 6; i++) { const c = rot(50, 6, 50, 50, i * 60); nodes.circle(c[0], c[1], 3) }
    return {w: 100, h: 100, parts: [part(Path().circle(50, 50, 44).str(), "stroke", "secondary", 1, 0), part(hexa.str(), "stroke", "primary", 1.6, .3),
        part(Path().circle(50, 50, 14).str(), "stroke", "accent", 1.2, .6), part(nodes.str(), "fill", "accent", 1, .8)]}
}

// Victorian lace (extra family) -------------------------------------------
G["lace.scallop"] = function (o) {
    const w = Math.max(100, 100 * (o.aspect || 6)), h = 24, n = Math.max(3, Math.round(w / 18)), step = w / n
    const edge = Path().M(0, 4), holes = Path(), stitch = Path()
    for (let i = 0; i < n; i++) {
        const x = i * step
        edge.L(x, 4).Q(x + step / 2, 30, x + step, 4)
        holes.circle(x + step / 2, 12, 2.2)
    }
    for (let x = 3; x < w; x += 6) stitch.M(x, 4).L(x + 3, 4)
    return {w: w, h: h, parts: [part(edge.str(), "stroke", "primary", 1.4, 0), part(holes.str(), "stroke", "secondary", 1, .5),
        part(stitch.str(), "stroke", "light", .8, .7, .7)]}
}
G["lace.doily"] = function () {
    const scallops = Path(), holes = Path(), petals = Path()
    for (let i = 0; i < 16; i++) {
        const a0 = rot(50, 4, 50, 50, i * 22.5), a1 = rot(50, 4, 50, 50, (i + 1) * 22.5), c = rot(50, -4, 50, 50, i * 22.5 + 11.25)
        if (i === 0) scallops.M(a0[0], a0[1])
        scallops.Q(c[0], c[1], a1[0], a1[1])
        const h = rot(50, 14, 50, 50, i * 22.5 + 11.25)
        holes.circle(h[0], h[1], 2)
    }
    for (let i = 0; i < 8; i++) leafPath(petals, 50, 50, 26, 6, i * 45)
    return {w: 100, h: 100, parts: [part(scallops.Z().str(), "stroke", "primary", 1.4, 0), part(holes.str(), "stroke", "secondary", 1, .3),
        part(petals.str(), "stroke", "primary", 1, .55), part(Path().circle(50, 50, 30).circle(50, 50, 6).str(), "stroke", "light", .8, .8, .7)]}
}

// Feathers (extra family) -------------------------------------------------
G["feathers.feather"] = function () {
    const shaft = Path().M(50, 98).C(50, 70, 52, 30, 60, 4)
    const vane = Path().M(50, 80).C(24, 66, 26, 26, 60, 4).C(80, 26, 76, 62, 50, 80).Z()
    const barbs = Path()
    for (let i = 0; i < 12; i++) {
        const t = .12 + i * .06, y = 80 - t * 76, x = 50 + t * 10
        barbs.M(x, y).Q(x - 12, y - 2, x - 18 + t * 8, y - 8).M(x, y).Q(x + 12, y - 2, x + 16 - t * 6, y - 8)
    }
    const notch = Path().M(32, 52).L(40, 50).M(70, 40).L(64, 40)
    return {w: 100, h: 100, parts: [part(vane.str(), "fill", "primary", 1, 0, .8), part(barbs.str(), "stroke", "secondary", .7, .3, .7),
        part(notch.str(), "stroke", "shade", 1.4, .5), part(shaft.str(), "stroke", "light", 1.6, .6)]}
}

// Particle sprites --------------------------------------------------------
G["particles.dot"] = function () { return {w: 10, h: 10, parts: [part(Path().circle(5, 5, 4).str(), "fill", "primary", 1, 0)]} }
G["particles.ember"] = function () {
    return {w: 20, h: 20, parts: [part(Path().circle(10, 10, 9).str(), "fill", "secondary", 1, 0, .35),
        part(Path().circle(10, 10, 4).str(), "fill", "accent", 1, 0)]}
}

// ── Catalog ───────────────────────────────────────────────────────────────
const families = [
    {id: "gothic", label: "Gótico ornamental", symbol: "star", description: "Arcos apuntados, flor de lis, tréboles y pináculos.",
        motifs: [["arch", "Arco apuntado"], ["fleur", "Flor de lis"], ["trefoil", "Trébol"], ["quatrefoil", "Cuadrifolio"], ["spire", "Pináculo"], ["corner", "Esquina gótica"]]},
    {id: "sakura", label: "Flores de cerezo", symbol: "petal", description: "Flores, capullos, pétalos y ramas que crecen.",
        motifs: [["blossom", "Flor"], ["petal", "Pétalo"], ["bud", "Capullo"], ["branch", "Rama florecida"]]},
    {id: "roses", label: "Rosas y espinas", symbol: "petal", description: "Rosas abiertas, capullos, tallos y espinas.",
        motifs: [["rose", "Rosa"], ["bud", "Capullo de rosa"], ["bouquet", "Ramo en esquina"], ["stem", "Tallo con hojas"], ["thorns", "Espinas entrelazadas"]]},
    {id: "vines", label: "Enredaderas", symbol: "leaf", description: "Tallos ondulantes, zarcillos y hiedra.",
        motifs: [["vine", "Enredadera"], ["tendril", "Zarcillo"], ["ivy", "Hoja de hiedra"], ["corner", "Esquina de hiedra"]]},
    {id: "butterflies", label: "Mariposas", symbol: "sparkle", description: "Mariposas y polillas que aletean.",
        motifs: [["butterfly", "Mariposa"], ["moth", "Polilla"]]},
    {id: "stars", label: "Constelaciones y estrellas", symbol: "star", description: "Destellos, estrellas y constelaciones generadas.",
        motifs: [["sparkle", "Destello"], ["star", "Estrella"], ["constellation", "Constelación"], ["field", "Campo de estrellas"]]},
    {id: "celestial", label: "Luna y cielo", symbol: "sparkle", description: "Lunas, fases, sol y órbitas.",
        motifs: [["crescent", "Luna creciente"], ["phases", "Fases lunares"], ["sun", "Sol"], ["orbit", "Planeta con anillo"]]},
    {id: "crystals", label: "Cristales", symbol: "shape", description: "Fragmentos, gemas, drusas y copos.",
        motifs: [["shard", "Fragmento"], ["cluster", "Drusa"], ["gem", "Gema tallada"], ["snowflake", "Copo de nieve"]]},
    {id: "filigree", label: "Filigrana", symbol: "waves", description: "Volutas, florituras, separadores y esquinas.",
        motifs: [["scroll", "Voluta"], ["flourish", "Floritura"], ["divider", "Separador"], ["corner", "Esquina de filigrana"]]},
    {id: "geometric", label: "Geometría mínima", symbol: "grid", description: "Líneas, rombos, puntos y anillos sobrios.",
        motifs: [["line", "Línea"], ["diamond", "Rombos"], ["dots", "Puntos"], ["chevrons", "Cheurones"], ["hex", "Hexágono"], ["rings", "Anillos"], ["bracket", "Escuadra"]]},
    {id: "ink", label: "Tinta y pincel", symbol: "palette", description: "Pinceladas, salpicaduras, ensō y ciruelo en tinta.",
        motifs: [["stroke", "Pincelada"], ["splash", "Salpicadura"], ["enso", "Ensō"], ["plum", "Ciruelo en tinta"]]},
    {id: "runes", label: "Runas y círculos mágicos", symbol: "sparkle", description: "Círculos arcanos, runas y sellos.",
        motifs: [["circle", "Círculo mágico"], ["rune", "Runa"], ["sigil", "Sello"]]},
    {id: "lace", label: "Encaje victoriano", symbol: "waves", description: "Bordes festoneados y blondas.",
        motifs: [["scallop", "Festón"], ["doily", "Blonda"]]},
    {id: "feathers", label: "Plumas", symbol: "leaf", description: "Plumas ligeras que flotan.",
        motifs: [["feather", "Pluma"]]},
    {id: "image", label: "Imagen propia", symbol: "image", description: "SVG o PNG importados desde tus archivos.", motifs: []}
]
const familyIds = families.map(f => f.id)
function family(id) { return families.find(f => f.id === id) || null }
function motifIds() {
    const ids = []
    for (const f of families) for (const m of f.motifs) ids.push(f.id + "." + m[0])
    return ids
}
function motifLabel(id) {
    const [fid, mid] = String(id).split(".")
    const f = family(fid)
    const m = f ? f.motifs.find(x => x[0] === mid) : null
    return m ? m[1] : fid === "image" ? "Imagen propia" : id
}
// Motifs that are drawn along a length (their width follows the layer aspect).
const stretchable = ["sakura.branch", "roses.stem", "roses.thorns", "vines.vine", "stars.constellation", "stars.field",
    "celestial.phases", "filigree.divider", "geometric.line", "geometric.dots", "geometric.chevrons", "ink.stroke", "lace.scallop"]

const cache = ({})
function motif(id, options) {
    const o = options || {}
    const aspect = stretchable.includes(id) ? Math.round(clamp(o.aspect || 0, 0, 40) * 4) / 4 : 0
    const key = id + "|" + aspect + "|" + (o.seed || 0)
    if (cache[key]) return cache[key]
    const gen = G[id]
    if (!gen) return null
    const result = gen({aspect: aspect || undefined, seed: o.seed})
    result.stretch = stretchable.includes(id)
    cache[key] = result
    return result
}

// ── Theme palettes ─────────────────────────────────────────────────────────
const palettes = {
    crimson: {primary: "#c91933", secondary: "#8a1430", accent: "#ff6676", leaf: "#9a2f45", shade: "#6e1a2c", light: "#ffc2cc"},
    sakura: {primary: "#ff8fbf", secondary: "#e24995", accent: "#ffd0e1", leaf: "#b8558a", shade: "#8a3b63", light: "#fff2f7"}
}
const roles = ["primary", "secondary", "accent", "leaf", "shade", "light"]
const roleLabels = {primary: "Principal", secondary: "Secundario", accent: "Acento", leaf: "Hojas y tallos", shade: "Contorno", light: "Brillo"}
function colorsFor(theme, custom) {
    const base = palettes[theme] || palettes.crimson
    const result = {}
    for (const role of roles) result[role] = (custom && custom[role]) || base[role]
    return result
}

// ── Components that accept decorations ────────────────────────────────────
const components = [
    {id: "rorybar", label: "RoryBar", symbol: "topbar", shape: "bar", description: "Barra principal: cuerpo, esquinas y espacio inferior."},
    {id: "taskbar", label: "Barra modular", symbol: "taskbar", shape: "bar", description: "Cada barra modular visible."},
    {id: "phone", label: "Teléfono", symbol: "phone", shape: "phone", description: "Carcasa y pantalla de inicio del teléfono."},
    {id: "phoneLock", label: "Bloqueo del teléfono", symbol: "phone", shape: "phone", description: "Pantalla de bloqueo del teléfono."},
    {id: "control", label: "Centro de control", symbol: "control", shape: "panel", description: "Centro de control Crimson."},
    {id: "notifications", label: "Notificaciones", symbol: "bell", shape: "panel", description: "Centro de notificaciones."},
    {id: "panels", label: "Paneles emergentes", symbol: "layers", shape: "panel", description: "Red, Bluetooth, audio, batería y energía."},
    {id: "monitor", label: "Monitor del sistema", symbol: "chart", shape: "window", description: "Rory System Monitor y su modo compacto."},
    {id: "studio", label: "Super+P y editores", symbol: "settings", shape: "window", description: "Ventanas de Studio, reloj y visualizador."},
    {id: "clock", label: "Reloj del escritorio", symbol: "clock", shape: "clock", description: "Marco del reloj sobre el escritorio."},
    {id: "visualizer", label: "Visualizadores de audio", symbol: "wave", shape: "ring", description: "Alrededor del visualizador; puede reaccionar al audio."}
]
const componentIds = components.map(c => c.id)
function component(id) { return components.find(c => c.id === id) || null }

// ── Layer model ───────────────────────────────────────────────────────────
const anchors = ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"]
const anchorLabels = ["Arriba a la izquierda", "Arriba", "Arriba a la derecha", "Izquierda", "Centro", "Derecha", "Abajo a la izquierda", "Abajo", "Abajo a la derecha"]
const distributions = ["single", "corners", "row", "column", "edge", "scatter", "ring", "frame"]
const distributionLabels = ["Una sola pieza", "En las esquinas", "Fila", "Columna", "A lo largo del borde", "Dispersas", "En anillo", "Alrededor del marco"]
const symmetries = ["none", "mirror-x", "mirror-y", "both"]
const symmetryLabels = ["Sin simetría", "Espejo horizontal", "Espejo vertical", "Espejo en ambos ejes"]
const placements = ["front", "back"]
const placementLabels = ["Delante del contenido", "Detrás del contenido"]
const easings = ["outCubic", "inOutSine", "outBack", "outElastic", "outQuint", "linear", "inCubic", "outBounce"]
const easingLabels = ["Suave", "Senoidal", "Con rebote suave", "Elástica", "Muy suave", "Lineal", "Acelerada", "Rebote"]
const entryTypes = ["none", "fade", "draw", "grow", "bloom", "slide", "spin", "stagger"]
const entryLabels = ["Sin animación", "Desvanecer", "Trazado progresivo", "Crecer", "Florecer", "Deslizar", "Girar", "Escalonado"]
const exitTypes = ["none", "fade", "undraw", "shrink", "slide", "spin"]
const exitLabels = ["Sin animación", "Desvanecer", "Borrar el trazo", "Encoger", "Deslizar", "Girar"]
const directions = ["up", "down", "left", "right", "center"]
const directionLabels = ["Hacia arriba", "Hacia abajo", "Hacia la izquierda", "Hacia la derecha", "Desde el centro"]
const ambientTypes = ["none", "sway", "pulse", "float", "spin", "twinkle", "breathe", "flutter", "shimmer"]
const ambientLabels = ["Ninguna", "Balanceo", "Pulsación suave", "Flotar", "Rotación lenta", "Titilar", "Respirar", "Aletear", "Brillo que recorre"]
const interactionTypes = ["none", "glow", "lift", "parallax", "spin", "repel"]
const interactionLabels = ["Ninguna", "Brillar al pasar el cursor", "Elevarse", "Paralaje con el cursor", "Girar con el cursor", "Apartarse del cursor"]
const reactiveSources = ["none", "audio", "music", "panel"]
const reactiveSourceLabels = ["Ninguna", "Audio (CAVA)", "Música en reproducción", "Apertura y cierre del panel"]
const reactiveTypes = ["pulse", "scale", "glow", "bloom", "shake"]
const reactiveLabels = ["Pulso", "Escala", "Brillo", "Florecer", "Sacudida"]
const particleModes = ["burst", "ambient", "reactive"]
const particleModeLabels = ["Al abrir", "Continuas", "Con el audio"]
const particleFlows = ["fall", "rise", "drift", "radial", "orbit"]
const particleFlowLabels = ["Caer", "Ascender", "Flotar a la deriva", "Desde el centro", "Orbitar"]
const particleAreas = ["below", "inside", "around", "above"]
const particleAreaLabels = ["Debajo del componente", "Dentro", "Alrededor", "Encima"]

const limits = {
    count: [1, 24], spacing: [-40, 200], x: [-400, 400], y: [-400, 400], size: [4, 260], scale: [.1, 4],
    rotation: [-360, 360], rotationStep: [-180, 180], jitter: [0, 1], seed: [1, 9999], opacity: [0, 1],
    intensity: [.2, 3], glow: [0, 1], strokeScale: [.2, 4], aspect: [0, 40], inset: [-80, 80],
    duration: [0, 4000], delay: [0, 4000], stagger: [0, 600], speed: [.1, 4], amount: [0, 1],
    pCount: [1, 120], pLife: [400, 12000], pSpeed: [.1, 4], pSize: [2, 64], pWind: [-2, 2], pSpin: [0, 3], pSpread: [0, 1]
}

let idCounter = 0
function newId() { idCounter++; return "l" + Date.now().toString(36) + idCounter.toString(36) }

function defaultLayer(motifId) {
    const id = motifId || "filigree.flourish"
    return {
        id: newId(), name: motifLabel(id), motif: id, image: "", enabled: true, kind: id === "particles" ? "particles" : "motif",
        placement: "front", anchor: "center", distribution: "single", count: 1, spacing: 12, inset: 0,
        x: 0, y: 0, size: 36, scale: 1, rotation: 0, rotationStep: 0, aspect: 0, jitter: 0, seed: 7,
        symmetry: "none", clip: false, colors: {}, opacity: 1, intensity: 1, glow: 0, strokeScale: 1,
        entry: {type: "fade", duration: 420, delay: 0, stagger: 50, easing: "outCubic", direction: "up"},
        exit: {type: "fade", duration: 260, easing: "inCubic"},
        ambient: {type: "none", speed: 1, amount: .4},
        interaction: {type: "none", amount: .5},
        reactive: {source: "none", type: "pulse", amount: .5},
        particle: {sprite: "sakura.petal", mode: "burst", flow: "fall", area: "below", count: 10, life: 2600,
            speed: 1, size: 10, wind: .4, spin: 1, spread: .8}
    }
}
function particleLayer(sprite) {
    const layer = defaultLayer("particles")
    layer.kind = "particles"
    layer.motif = "particles"
    layer.name = "Partículas"
    layer.particle.sprite = sprite || "sakura.petal"
    layer.entry.type = "none"
    return layer
}

function num(value, key, fallback) {
    const range = limits[key]
    const n = Number(value)
    if (!Number.isFinite(n)) return fallback
    return range ? clamp(n, range[0], range[1]) : n
}
function pick(value, list, fallback) { return list.includes(value) ? value : fallback }

// Normalizes one layer: unknown keys are dropped, invalid values fall back.
function normalizeLayer(raw) {
    const base = defaultLayer(raw && raw.motif)
    if (!raw || typeof raw !== "object") return base
    const kind = raw.kind === "particles" || raw.motif === "particles" ? "particles" : "motif"
    const motifOk = kind === "particles" || motifIds().includes(raw.motif) || raw.motif === "image"
    const l = {
        id: typeof raw.id === "string" && raw.id ? raw.id.slice(0, 40) : base.id,
        name: typeof raw.name === "string" ? raw.name.slice(0, 60) : base.name,
        motif: kind === "particles" ? "particles" : motifOk ? raw.motif : "filigree.flourish",
        image: typeof raw.image === "string" ? raw.image.slice(0, 120) : "",
        enabled: raw.enabled !== false, kind: kind,
        placement: pick(raw.placement, placements, "front"), anchor: pick(raw.anchor, anchors, "center"),
        distribution: pick(raw.distribution, distributions, "single"),
        count: Math.round(num(raw.count, "count", 1)), spacing: num(raw.spacing, "spacing", 12), inset: num(raw.inset, "inset", 0),
        x: num(raw.x, "x", 0), y: num(raw.y, "y", 0), size: num(raw.size, "size", 36), scale: num(raw.scale, "scale", 1),
        rotation: num(raw.rotation, "rotation", 0), rotationStep: num(raw.rotationStep, "rotationStep", 0),
        aspect: num(raw.aspect, "aspect", 0), jitter: num(raw.jitter, "jitter", 0), seed: Math.round(num(raw.seed, "seed", 7)),
        symmetry: pick(raw.symmetry, symmetries, "none"), clip: raw.clip === true,
        colors: {}, opacity: num(raw.opacity, "opacity", 1), intensity: num(raw.intensity, "intensity", 1),
        glow: num(raw.glow, "glow", 0), strokeScale: num(raw.strokeScale, "strokeScale", 1)
    }
    if (raw.colors && typeof raw.colors === "object")
        for (const role of roles) if (raw.colors[role] && isColor(raw.colors[role])) l.colors[role] = String(raw.colors[role]).toLowerCase()
    const e = raw.entry || {}, x = raw.exit || {}, a = raw.ambient || {}, i = raw.interaction || {}, r = raw.reactive || {}, p = raw.particle || {}
    l.entry = {type: pick(e.type, entryTypes, base.entry.type), duration: num(e.duration, "duration", 420), delay: num(e.delay, "delay", 0),
        stagger: num(e.stagger, "stagger", 50), easing: pick(e.easing, easings, "outCubic"), direction: pick(e.direction, directions, "up")}
    l.exit = {type: pick(x.type, exitTypes, "fade"), duration: num(x.duration, "duration", 260), easing: pick(x.easing, easings, "inCubic")}
    l.ambient = {type: pick(a.type, ambientTypes, "none"), speed: num(a.speed, "speed", 1), amount: num(a.amount, "amount", .4)}
    l.interaction = {type: pick(i.type, interactionTypes, "none"), amount: num(i.amount, "amount", .5)}
    l.reactive = {source: pick(r.source, reactiveSources, "none"), type: pick(r.type, reactiveTypes, "pulse"), amount: num(r.amount, "amount", .5)}
    l.particle = {sprite: motifIds().includes(p.sprite) || ["particles.dot", "particles.ember"].includes(p.sprite) ? p.sprite : base.particle.sprite,
        mode: pick(p.mode, particleModes, "burst"), flow: pick(p.flow, particleFlows, "fall"), area: pick(p.area, particleAreas, "below"),
        count: Math.round(num(p.count, "pCount", 10)), life: num(p.life, "pLife", 2600), speed: num(p.speed, "pSpeed", 1),
        size: num(p.size, "pSize", 10), wind: num(p.wind, "pWind", .4), spin: num(p.spin, "pSpin", 1), spread: num(p.spread, "pSpread", .8)}
    return l
}

function emptyComponent() { return {enabled: true, layers: []} }
function normalizeComponent(raw) {
    const result = emptyComponent()
    if (!raw || typeof raw !== "object") return result
    result.enabled = raw.enabled !== false
    if (Array.isArray(raw.layers)) result.layers = raw.layers.slice(0, 24).map(normalizeLayer)
    const seen = {}
    for (const layer of result.layers) { if (seen[layer.id]) layer.id = newId(); seen[layer.id] = true }
    return result
}

// ── Performance profiles ──────────────────────────────────────────────────
const profileIds = ["saver", "balanced", "quality", "custom"]
const profileLabels = ["Ahorro", "Equilibrado", "Calidad", "Personalizado"]
const profileDescriptions = {
    saver: "Efectos mínimos: sin animaciones ambientales, pocas partículas y gráficas cada 2 s.",
    balanced: "Buena apariencia con consumo moderado: partículas limitadas y sin brillo costoso.",
    quality: "Todos los efectos visuales. Es el comportamiento original de Rory.",
    custom: "Tú decides cada límite."
}
const qualityIds = ["low", "medium", "high"]
const qualityLabels = ["Baja (sin brillos ni capas)", "Media", "Alta"]
const perfPresets = {
    saver: {graphInterval: 2000, particleLimit: 8, quality: "low", ambient: false, shadows: false, audioReactive: false,
        suspendHidden: true, legacyPetals: .5, frameCap: 30},
    balanced: {graphInterval: 1000, particleLimit: 28, quality: "medium", ambient: true, shadows: true, audioReactive: true,
        suspendHidden: true, legacyPetals: 1, frameCap: 60},
    quality: {graphInterval: 1000, particleLimit: 120, quality: "high", ambient: true, shadows: true, audioReactive: true,
        suspendHidden: true, legacyPetals: 1, frameCap: 0}
}
const autoBatteryIds = ["none", "balanced", "saver"]
const autoBatteryLabels = ["No cambiar nada", "Pasar a Equilibrado", "Pasar a Ahorro"]
const autoFullscreenIds = ["none", "ambient", "saver", "all"]
const autoFullscreenLabels = ["No cambiar nada", "Pausar animaciones ambientales", "Pasar a Ahorro", "Pausar todas las decoraciones"]
function defaultPerformance() {
    return {profile: "quality", custom: copy(perfPresets.quality),
        auto: {battery: "none", fullscreen: "ambient", hidden: true}}
}
function normalizePerformance(raw) {
    const result = defaultPerformance()
    if (!raw || typeof raw !== "object") return result
    result.profile = pick(raw.profile, profileIds, "quality")
    const c = raw.custom || {}, q = perfPresets.quality
    result.custom = {graphInterval: clamp(Math.round(Number(c.graphInterval) || q.graphInterval), 250, 10000),
        particleLimit: clamp(Math.round(Number(c.particleLimit ?? q.particleLimit)), 0, 120), quality: pick(c.quality, qualityIds, "high"),
        ambient: c.ambient !== false, shadows: c.shadows !== false, audioReactive: c.audioReactive !== false,
        suspendHidden: c.suspendHidden !== false, legacyPetals: clamp(Number(c.legacyPetals ?? 1), 0, 1),
        frameCap: [0, 30, 60].includes(c.frameCap) ? c.frameCap : 0}
    const a = raw.auto || {}
    result.auto = {battery: pick(a.battery, autoBatteryIds, "none"), fullscreen: pick(a.fullscreen, autoFullscreenIds, "ambient"),
        hidden: a.hidden !== false}
    return result
}
// Effective limits right now. Automatic changes are computed here, at runtime,
// and never written back to the saved preferences.
function effectivePerformance(perf, state) {
    const s = state || {}
    let id = perf.profile
    const reasons = []
    if (s.onBattery && perf.auto.battery !== "none") {
        const target = perf.auto.battery
        if (profileIds.indexOf(target) < profileIds.indexOf(id === "custom" ? "quality" : id)) { id = target; reasons.push("en batería") }
    }
    let values = copy(id === "custom" ? perf.custom : perfPresets[id])
    let pauseAll = false
    if (s.fullscreen && perf.auto.fullscreen !== "none") {
        if (perf.auto.fullscreen === "ambient") values.ambient = false
        else if (perf.auto.fullscreen === "saver") { values = copy(perfPresets.saver); id = "saver" }
        else if (perf.auto.fullscreen === "all") pauseAll = true
        reasons.push("pantalla completa")
    }
    return Object.assign(values, {profile: id, chosen: perf.profile, pauseAll: pauseAll, reasons: reasons,
        suspendHidden: values.suspendHidden !== false && perf.auto.hidden !== false})
}

// ── Document ──────────────────────────────────────────────────────────────
function emptyDocument() {
    const components = {}
    for (const id of componentIds) components[id] = emptyComponent()
    return {version: version, enabled: true, components: components, profiles: {}, activeProfile: "",
        imports: [], performance: defaultPerformance()}
}
function normalizeImport(raw) {
    if (!raw || typeof raw !== "object") return null
    const id = String(raw.id || "").replace(/[^a-z0-9_-]/gi, "").slice(0, 40)
    const file = String(raw.file || "")
    if (!id || !/^[a-z0-9_.-]+\.(svg|png)$/i.test(file)) return null
    return {id: id, name: String(raw.name || id).slice(0, 60), file: file, kind: /\.svg$/i.test(file) ? "svg" : "png",
        width: Math.max(1, Math.round(Number(raw.width) || 100)), height: Math.max(1, Math.round(Number(raw.height) || 100))}
}
function normalizeDocument(raw) {
    const result = emptyDocument()
    let value = raw
    if (typeof raw === "string") {
        if (!raw.trim()) return result
        value = JSON.parse(raw)
    }
    if (!value || typeof value !== "object" || Array.isArray(value)) return result
    result.enabled = value.enabled !== false
    if (value.components && typeof value.components === "object")
        for (const id of componentIds) result.components[id] = normalizeComponent(value.components[id])
    if (value.profiles && typeof value.profiles === "object") {
        for (const name of Object.keys(value.profiles).slice(0, 64)) {
            const p = value.profiles[name]
            if (!p || typeof p !== "object") continue
            const components = {}
            for (const id of componentIds) if (p.components && p.components[id]) components[id] = normalizeComponent(p.components[id])
            result.profiles[String(name).slice(0, 60)] = {components: components, created: Number(p.created) || 0}
        }
    }
    result.activeProfile = typeof value.activeProfile === "string" && result.profiles[value.activeProfile] ? value.activeProfile : ""
    if (Array.isArray(value.imports)) result.imports = value.imports.map(normalizeImport).filter(x => x).slice(0, 64)
    result.performance = normalizePerformance(value.performance)
    return result
}
function serialize(doc) { return JSON.stringify(doc, null, 1) + "\n" }

// ── Built-in combinations ──────────────────────────────────────────────────
// Ready-made multi-layer looks. Each returns layers adapted to a component shape.
const combos = [
    {id: "gothic-garden", label: "Jardín gótico", description: "Rosas en las esquinas, filigrana central y pétalos al abrir.", families: ["roses", "filigree"]},
    {id: "starry-night", label: "Noche estrellada", description: "Constelación titilante con luna creciente.", families: ["stars", "celestial"]},
    {id: "sakura-breeze", label: "Brisa de cerezo", description: "Ramas que crecen y pétalos que caen.", families: ["sakura"]},
    {id: "crystal", label: "Cámara de cristal", description: "Drusas en las esquinas con destellos.", families: ["crystals", "stars"]},
    {id: "ink", label: "Caligrafía", description: "Pincelada y ensō trazados al abrir.", families: ["ink"]},
    {id: "arcane", label: "Arcano", description: "Círculo mágico que gira lento y runas.", families: ["runes"]},
    {id: "butterfly", label: "Vuelo de mariposas", description: "Mariposas que aletean junto a enredaderas.", families: ["butterflies", "vines"]},
    {id: "minimal", label: "Mínimo elegante", description: "Líneas finas y escuadras sobrias.", families: ["geometric"]}
]
function layerWith(motifId, props) {
    const l = defaultLayer(motifId)
    for (const k of Object.keys(props || {})) {
        if (props[k] && typeof props[k] === "object" && !Array.isArray(props[k]) && typeof l[k] === "object") l[k] = Object.assign({}, l[k], props[k])
        else l[k] = props[k]
    }
    return normalizeLayer(l)
}
function comboLayers(comboId, componentId) {
    const shape = (component(componentId) || {shape: "panel"}).shape
    const bar = shape === "bar", small = shape === "bar" ? .7 : 1
    switch (comboId) {
    case "gothic-garden": return [
        layerWith("roses.bouquet", {name: "Rosas en las esquinas", anchor: bar ? "bottom" : "top-left", distribution: "corners", count: bar ? 2 : 4,
            size: bar ? 40 : 54, x: -10, y: -10,
            symmetry: "none", entry: {type: "bloom", duration: 620, stagger: 80}, ambient: {type: "breathe", speed: .6, amount: .25}}),
        layerWith("filigree.divider", {name: "Filigrana central", anchor: bar ? "bottom" : "top", size: bar ? 14 : 18, aspect: 8, y: bar ? 10 : -6,
            entry: {type: "draw", duration: 800, delay: 120}, opacity: .9}),
        Object.assign(particleLayer("sakura.petal"), {name: "Pétalos al abrir", particle: Object.assign(defaultLayer().particle,
            {sprite: "roses.bud", mode: "burst", count: 8, size: 9, flow: "fall", area: bar ? "below" : "inside"})})
    ]
    case "starry-night": return [
        layerWith("stars.constellation", {name: "Constelación", anchor: "center", distribution: "single", size: bar ? 30 : 120, aspect: bar ? 10 : 2,
            opacity: .7, placement: "back", entry: {type: "draw", duration: 1200}, ambient: {type: "twinkle", speed: .8, amount: .6}}),
        layerWith("celestial.crescent", {name: "Luna", anchor: "top-right", size: bar ? 26 : 46, x: bar ? -60 : -16, y: bar ? 6 : 12,
            entry: {type: "spin", duration: 700}, ambient: {type: "float", speed: .5, amount: .3}, interaction: {type: "parallax", amount: .5}})
    ]
    case "sakura-breeze": return [
        layerWith("sakura.branch", {name: "Ramas", anchor: bar ? "bottom" : "top-left", distribution: "corners", count: bar ? 2 : 4,
            size: bar ? 50 : 70, aspect: 2.2, y: bar ? -34 : -12, entry: {type: "draw", duration: 900, stagger: 120}, ambient: {type: "sway", speed: .5, amount: .3}}),
        Object.assign(particleLayer("sakura.petal"), {name: "Pétalos", particle: Object.assign(defaultLayer().particle,
            {sprite: "sakura.petal", mode: "burst", count: 12, area: bar ? "below" : "inside"})})
    ]
    case "crystal": return [
        layerWith("crystals.cluster", {name: "Drusas", anchor: "bottom", distribution: "corners", count: 2, size: bar ? 30 : 48, y: 8,
            entry: {type: "grow", duration: 520, stagger: 90, easing: "outBack"}, ambient: {type: "shimmer", speed: .6, amount: .5}}),
        layerWith("stars.sparkle", {name: "Destellos", anchor: "center", distribution: "scatter", count: 6, size: 10, jitter: 1,
            opacity: .85, ambient: {type: "twinkle", speed: 1.2, amount: .8}})
    ]
    case "ink": return [
        layerWith("ink.stroke", {name: "Pincelada", anchor: bar ? "bottom" : "top", size: bar ? 18 : 26, aspect: 7, y: bar ? 12 : -4, opacity: .85,
            entry: {type: "draw", duration: 900}}),
        layerWith("ink.enso", {name: "Ensō", anchor: "top-right", size: bar ? 30 : 52, x: -14, y: 8, opacity: .7, entry: {type: "draw", duration: 1100, delay: 200}})
    ]
    case "arcane": return [
        layerWith("runes.circle", {name: "Círculo mágico", anchor: "center", size: bar ? 40 : 150, opacity: .35, placement: "back",
            entry: {type: "draw", duration: 1400}, ambient: {type: "spin", speed: .25, amount: 1}, reactive: {source: "audio", type: "glow", amount: .5}}),
        layerWith("runes.rune", {name: "Runas", anchor: "left", distribution: bar ? "row" : "column", count: 3, size: bar ? 12 : 14, spacing: 10,
            x: bar ? 40 : 8, opacity: .7,
            symmetry: "mirror-x", entry: {type: "stagger", duration: 400, stagger: 120}, ambient: {type: "twinkle", speed: .5, amount: .5}})
    ]
    case "butterfly": return [
        layerWith("vines.vine", {name: "Enredadera", anchor: "bottom", size: bar ? 24 : 30, aspect: 7, y: bar ? 14 : 4,
            entry: {type: "draw", duration: 900}}),
        layerWith("butterflies.butterfly", {name: "Mariposas", anchor: "top", distribution: "scatter", count: 3, size: bar ? 18 : 26, jitter: 1, seed: 17,
            entry: {type: "grow", duration: 500, stagger: 160}, ambient: {type: "flutter", speed: 1, amount: .7}, interaction: {type: "repel", amount: .6}})
    ]
    case "minimal": return [
        layerWith("geometric.bracket", {name: "Escuadras", anchor: "top-left", distribution: "corners", count: 4, size: bar ? 14 : 22, x: -14, y: -14, opacity: .8,
            entry: {type: "draw", duration: 500}}),
        layerWith("geometric.line", {name: "Línea", anchor: "bottom", size: 8, aspect: 12, y: -4, opacity: .6, entry: {type: "draw", duration: 600}})
    ]
    }
    return []
}

// ── Geometry of a layer inside a host rectangle ────────────────────────────
// Returns the instances to draw: {x, y, w, h, rotation, mirrorX, mirrorY, index}.
// Coordinates are relative to the host's top-left corner.
function anchorPoint(anchor, w, h, inset) {
    const ix = inset, iy = inset
    const map = {
        "top-left": [ix, iy], "top": [w / 2, iy], "top-right": [w - ix, iy],
        "left": [ix, h / 2], "center": [w / 2, h / 2], "right": [w - ix, h / 2],
        "bottom-left": [ix, h - iy], "bottom": [w / 2, h - iy], "bottom-right": [w - ix, h - iy]
    }
    return map[anchor] || map.center
}
function instances(layer, hostW, hostH, motifW, motifH) {
    const size = layer.size * layer.scale
    const aspect = layer.aspect > 0 ? layer.aspect : motifW / Math.max(1, motifH)
    const w = size * aspect, h = size
    const out = []
    const random = rng(layer.seed)
    const push = (cx, cy, rotation, mx, my, index) => {
        const j = layer.jitter
        out.push({x: cx - w / 2 + layer.x + (j ? (random() - .5) * j * size : 0), y: cy - h / 2 + layer.y + (j ? (random() - .5) * j * size : 0),
            w: w, h: h, rotation: rotation + (j ? (random() - .5) * j * 40 : 0), mirrorX: mx, mirrorY: my, index: index})
    }
    const n = layer.count
    const anchorAt = anchorPoint(layer.anchor, hostW, hostH, layer.inset)
    switch (layer.distribution) {
    case "corners": {
        const c = [[0, 0, false, false], [hostW, 0, true, false], [0, hostH, false, true], [hostW, hostH, true, true]]
        // Two corners follow the anchor: bottom (or top) pair, left or right side.
        const a = layer.anchor
        const pair = a.startsWith("bottom") ? [c[2], c[3]] : a === "left" ? [c[0], c[2]] : a === "right" ? [c[1], c[3]] : [c[0], c[1]]
        const picked = n >= 4 || n === 1 ? c : n === 3 ? c.slice(0, 3) : pair
        picked.forEach((k, i) => {
            const ox = (k[2] ? -1 : 1) * (w / 2 + layer.inset), oy = (k[3] ? -1 : 1) * (h / 2 + layer.inset)
            out.push({x: k[0] + ox - w / 2 + (k[2] ? -layer.x : layer.x), y: k[1] + oy - h / 2 + (k[3] ? -layer.y : layer.y),
                w: w, h: h, rotation: layer.rotation * (k[2] !== k[3] ? -1 : 1), mirrorX: k[2], mirrorY: k[3], index: i})
        })
        return out
    }
    case "row": case "column": {
        const horizontal = layer.distribution === "row"
        const span = (n - 1) * ((horizontal ? w : h) + layer.spacing)
        for (let i = 0; i < n; i++) {
            const off = -span / 2 + i * ((horizontal ? w : h) + layer.spacing)
            push(anchorAt[0] + (horizontal ? off : 0), anchorAt[1] + (horizontal ? 0 : off), layer.rotation + i * layer.rotationStep, false, false, i)
        }
        break
    }
    case "edge": {
        const top = !layer.anchor.startsWith("bottom")
        const vertical = layer.anchor === "left" || layer.anchor === "right"
        const length = (vertical ? hostH : hostW) - 2 * layer.inset
        const count = Math.max(1, n)
        const each = (length - (count - 1) * layer.spacing) / count
        for (let i = 0; i < count; i++) {
            const start = layer.inset + i * (each + layer.spacing)
            if (vertical) {
                const cx = layer.anchor === "left" ? 0 : hostW
                out.push({x: cx - each / 2 + layer.x, y: start + each / 2 - h / 2 + layer.y, w: each, h: h, rotation: 90 + layer.rotation,
                    mirrorX: false, mirrorY: layer.anchor === "right", index: i, stretch: true})
            } else out.push({x: start + layer.x, y: (top ? 0 : hostH) - h / 2 + layer.y, w: each, h: h, rotation: layer.rotation,
                mirrorX: false, mirrorY: !top, index: i, stretch: true})
        }
        return out
    }
    case "scatter": {
        const s = rng(layer.seed * 7 + 3)
        for (let i = 0; i < n; i++)
            out.push({x: layer.inset + s() * Math.max(0, hostW - w - 2 * layer.inset) + layer.x, y: layer.inset + s() * Math.max(0, hostH - h - 2 * layer.inset) + layer.y,
                w: w, h: h, rotation: layer.rotation + (s() - .5) * 60 * (layer.jitter || .5), mirrorX: s() > .5, mirrorY: false, index: i})
        return out
    }
    case "ring": {
        const radius = Math.min(hostW, hostH) / 2 + layer.inset
        for (let i = 0; i < n; i++) {
            const a = (layer.rotation + i * 360 / n - 90) * Math.PI / 180
            push(hostW / 2 + Math.cos(a) * radius, hostH / 2 + Math.sin(a) * radius, layer.rotation + i * 360 / n + layer.rotationStep * i, false, false, i)
        }
        break
    }
    case "frame": {
        const per = Math.max(1, n)
        const sides = [[0, 0, hostW, 0], [hostW, 0, hostW, hostH], [hostW, hostH, 0, hostH], [0, hostH, 0, 0]]
        let index = 0
        sides.forEach((s, k) => {
            for (let i = 0; i < per; i++) {
                const t = (i + .5) / per
                push(s[0] + (s[2] - s[0]) * t, s[1] + (s[3] - s[1]) * t, layer.rotation + k * 90, false, false, index++)
            }
        })
        break
    }
    default:
        push(anchorAt[0], anchorAt[1], layer.rotation, false, false, 0)
    }
    // Symmetry duplicates the instances mirrored around the host centre.
    if (layer.symmetry !== "none" && layer.distribution !== "corners") {
        const base = out.slice()
        const add = (fx, fy) => base.forEach(b => out.push({x: fx ? hostW - b.x - b.w : b.x, y: fy ? hostH - b.y - b.h : b.y, w: b.w, h: b.h,
            rotation: (fx !== fy) ? -b.rotation : b.rotation, mirrorX: fx ? !b.mirrorX : b.mirrorX, mirrorY: fy ? !b.mirrorY : b.mirrorY,
            index: b.index + base.length * ((fx ? 1 : 0) + (fy ? 2 : 0)), stretch: b.stretch}))
        if (layer.symmetry === "mirror-x" || layer.symmetry === "both") add(true, false)
        if (layer.symmetry === "mirror-y" || layer.symmetry === "both") add(false, true)
        if (layer.symmetry === "both") add(true, true)
    }
    return out
}

// Easing functions used by DecorLayer's own progress mapping.
function ease(name, t) {
    const x = clamp(t, 0, 1)
    switch (name) {
    case "linear": return x
    case "inCubic": return x * x * x
    case "inOutSine": return -(Math.cos(Math.PI * x) - 1) / 2
    case "outQuint": return 1 - Math.pow(1 - x, 5)
    case "outBack": { const c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2) }
    case "outElastic": return x === 0 || x === 1 ? x : Math.pow(2, -10 * x) * Math.sin((x * 10 - .75) * (2 * Math.PI) / 3) + 1
    case "outBounce": {
        const n1 = 7.5625, d1 = 2.75
        let v = x
        if (v < 1 / d1) return n1 * v * v
        if (v < 2 / d1) { v -= 1.5 / d1; return n1 * v * v + .75 }
        if (v < 2.5 / d1) { v -= 2.25 / d1; return n1 * v * v + .9375 }
        v -= 2.625 / d1; return n1 * v * v + .984375
    }
    default: return 1 - Math.pow(1 - x, 3)
    }
}

// Progress of one instance during the entry (or exit) given the host reveal.
// Staggered instances start later; the total keeps the configured duration.
function instanceProgress(layer, index, total, reveal, exiting) {
    if (exiting) {
        if (layer.exit.type === "none") return reveal > 0 ? 1 : 0
        return ease(layer.exit.easing, reveal)
    }
    if (layer.entry.type === "none") return reveal > 0 ? 1 : 0
    const duration = Math.max(1, layer.entry.duration)
    const stagger = layer.entry.type === "stagger" || total > 1 ? layer.entry.stagger : 0
    const span = duration + layer.entry.delay + stagger * Math.max(0, total - 1)
    const start = (layer.entry.delay + stagger * index) / span
    const local = (reveal - start) / (duration / span)
    return ease(layer.entry.easing, local)
}
function entrySpan(layer, total) {
    if (layer.entry.type === "none") return 0
    const stagger = layer.entry.type === "stagger" || total > 1 ? layer.entry.stagger : 0
    return layer.entry.duration + layer.entry.delay + stagger * Math.max(0, total - 1)
}

// Validation of an imported decoration's reported metadata (the file itself is
// checked by scripts/decor-import.py before it is copied into decor-assets/).
function validImportName(file) { return /^[^/\\\0]+\.(svg|png)$/i.test(String(file)) }
