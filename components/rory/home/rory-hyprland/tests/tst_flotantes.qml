import QtQuick
import QtTest
import "Escritorio.js" as E

TestCase {
    name: "Flotantes"
    function v(id, at, ws, extra) { return {address: id, lastIpcObject: Object.assign({floating: true, at: at, size: [200, 100], workspace: {id: ws}, focusHistoryID: 5}, extra || {})} }
    function test_cuentas_data() {
        return [{t: "2+2*3", r: "8"}, {t: "(2+2)*3", r: "12"}, {t: "2^3^2", r: "512"}, {t: "-2^2", r: "-4"}, {t: "0,1+0,2", r: "0.3"}, {t: "10%4", r: "2"},
                {t: "=8÷2", r: "4"}, {t: "2024", r: null}, {t: "1/0", r: null}, {t: "2+", r: null}, {t: "(2+3", r: null}, {t: "1+a", r: null}, {t: "alert(1)", r: null}]
    }
    function test_cuentas(d) { compare(E.cuenta(d.t), d.r, d.t) }
    function test_puntos() {
        verify(E.puntos("camara", "Cámara", "") === 100)
        verify(E.puntos("bra", "Brave", "") > E.puntos("bra", "Abrazo", ""))
        verify(E.puntos("pelicula", "Modo Cine", "pelicula video") > 0)
        compare(E.puntos("xyz", "Brave", "navegador"), 0)
        compare(E.puntos("", "Brave", ""), 0)
    }
    function test_patron() { compare(E.patron("a.b (c)"), "a\\.b.*\\(c\\)") }
    function test_orden() { compare(E.ordenar([v("a", [0, 0], 1), v("b", [0, 0], 1), v("c", [0, 0], 1, {focusHistoryID: 1})], ["0xb"]).map(t => t.address).join(""), "bca") }
    function test_irA() {
        const p = {x: 0, y: 0, width: 1920, height: 1080}
        const a = v("aa", [3000, 300], 1), b = v("bb", [100, 100], 1), c = v("cc", [100, 100], 2)
        compare(E.irA(b, [a, b, c], p).length, 1)                       // visible: solo enfoca
        const r = E.irA(a, [a, b, c], p)
        compare(r.length, 3)                                            // mueve las dos de su escritorio, no la otra
        verify(r[0].includes("x = 860, y = 490"))
        verify(r[2].includes("focus"))
        compare(E.irA({address: "x\"; mal"}, [], p).length, 0)
    }
}
