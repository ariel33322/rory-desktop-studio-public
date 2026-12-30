pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M
import "BarMenu.js" as Menu
import "StudioStyle.js" as S

// Rory Bar Studio · fase 5 · Rory Menu Studio: lo propio de los menús dentro
// del editor de barras (que aporta el resto: transformación, formas, recortes,
// apariencia, recursos, textos, capas, módulos, estados, animaciones y reglas).
//   Menús               lista, crear, biblioteca, demostraciones, probar, editar en el escritorio, dónde se abre
//   General             colocación, tamaño, cierre, retrasos, modal, teclado
//   Distribución        apilado del menú y distribución avanzada del contenedor elegido
//   Páginas y pestañas  páginas, página inicial, página que se edita, plegables
//   Controles           control elegido: tipo, dato, lo que cambia, opciones, aspecto por estado
//   Contenido dinámico  lista con plantilla, calendario, panel existente
//   Animaciones         apertura y cierre (además de las del motor de la fase 4)
ColumnLayout {
    id: me
    required property var ed
    readonly property var store: ed.store
    readonly property var ui: ed.ui
    readonly property var bar: ed.bar
    readonly property bool isMenu: !!bar && !!bar.menu
    readonly property var menu: isMenu ? bar.menu : null
    readonly property string cat: ed.category
    readonly property bool locked: ed.barLocked
    readonly property var node: ed.node
    readonly property var box: node && (node.type === "container" || node.type === "group") ? node : null
    readonly property var el: node && node.type === "layer" && store.widget ? node : null
    readonly property var ctlEl: el && el.kind === "control" ? el : (store.widget && !el ? store.widget.elements.find(e => e.kind === "control") ?? null : null)
    readonly property var repEl: el && el.kind === "repeat" ? el : (store.widget && !el ? store.widget.elements.find(e => e.kind === "repeat") ?? null : null)
    readonly property var calEl: el && el.kind === "calendar" ? el : (store.widget && !el ? store.widget.elements.find(e => e.kind === "calendar") ?? null : null)
    readonly property var panEl: el && el.kind === "panel" ? el : null
    visible: store.target === "menus"
    Layout.fillWidth: true
    spacing: 12
    function set(target, path, value) { ed.set(target, path, value, "") }
    function setMenu(path, value) { if (bar) store.setPath(bar.id, "menu." + path, value, "") }
    function show(id) { return cat === id }
    property string confirmRemove: ""
    property string librarySearch: ""
    property string libraryCategory: ""
    property string renaming: ""
    property string scenario: "normal"

    FileDialog {
        id: exporter
        property string what: ""
        title: "Exportar el menú con sus recursos"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "rorymenu"
        nameFilters: ["Menú portátil de Rory Bar Studio (*.rorymenu)"]
        onAccepted: me.store.exportMenuTemplate(what, me.ed.path(selectedFile))
    }
    FileDialog {
        id: importer
        title: "Importar un menú"
        nameFilters: ["Menús de Rory Bar Studio (*.rorymenu)"]
        onAccepted: me.store.importMenuTemplate(me.ed.path(selectedFile))
    }

    // Miniatura esquemática de un menú: su fondo, sus secciones y su forma.
    component Thumb: Item {
        id: th
        required property var doc
        implicitWidth: 64; implicitHeight: 48
        readonly property var a: doc ? doc.appearance : null
        Rectangle {
            anchors.fill: parent
            radius: th.a ? Math.min(12, th.a.shape.corners[0] / 2) : 6
            color: th.a && th.a.fill.type !== "none" ? G.hex(th.a.fill.color, G.palette()) : "transparent"
            opacity: th.a ? Math.max(.25, th.a.fill.opacity) : 1
            border.width: th.a && th.a.stroke.enabled ? 1 : 0; border.color: th.a ? G.hex(th.a.stroke.color, G.palette()) : "transparent"
        }
        Column {
            anchors.fill: parent; anchors.margins: 6; spacing: 3
            Repeater {
                model: visible ? (th.doc ? th.doc.children.slice(0, 5) : []) : []   // fase 6: oculto = sin delegados
                delegate: Rectangle { required property var modelData; required property int index; width: (th.width - 12) * (index % 2 ? .7 : 1); height: Math.max(3, (th.height - 12) / Math.max(4, th.doc.children.length) - 3); radius: 2; color: "#e94978"; opacity: .55 }
            }
        }
    }

    // =========================================================== Menús
    StudioSection {
        objectName: "menusManager"
        visible: me.show("menus")
        title: "Menús personalizados"
        summary: me.store.menus.length === 0 ? "Ninguno todavía" : me.store.menus.length + (me.store.menus.length === 1 ? " menú" : " menús")
        symbol: "list"
        StudioHint { text: "Menús, paneles emergentes y centros de control propios. Se abren desde los módulos de las barras (acción «Abrir un menú personalizado»), desde otros menús o con reglas. Los menús originales de los módulos (Wi-Fi, audio, calendario…) siguen igual: solo cambian si eliges otro." }
        Repeater {
            model: visible ? (me.store.menus) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: row
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 4
                Thumb { doc: row.modelData; implicitWidth: 40; implicitHeight: 30 }
                StudioButton {
                    objectName: "menuPick_" + row.index
                    Layout.fillWidth: true; alignLeft: true
                    text: row.modelData.name + (row.modelData.locked ? " · bloqueado" : "") + (me.store.menuManager.isOpen(row.modelData.id) ? " · abierto" : "")
                    kind: me.bar && me.bar.id === row.modelData.id ? "primary" : "normal"
                    onClicked: { me.ed.finish(); me.store.select(row.modelData.id, []) }
                }
                StudioToolButton { text: row.modelData.locked ? "🔒" : "🔓"; Accessible.name: row.modelData.locked ? "Desbloquear" : "Bloquear"; onClicked: me.store.setBarLocked(row.modelData.id, !row.modelData.locked) }
            }
        }
        StudioField {
            Layout.fillWidth: true
            visible: me.isMenu
            enabled: !me.locked
            text: me.bar ? me.bar.name : ""
            placeholderText: "Nombre del menú"
            onEditingFinished: if (me.bar && text.trim() && text !== me.bar.name) me.store.renameBar(me.bar.id, text)
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            visible: me.isMenu
            StudioButton { objectName: "menuDuplicate"; text: "Duplicar"; symbol: "copy"; onClicked: me.store.duplicateMenu(me.bar.id) }
            StudioButton { objectName: "menuSaveTemplate"; text: "Guardar como plantilla"; symbol: "save"; onClicked: me.store.saveMenuAsTemplate(me.bar.id) }
            StudioButton { objectName: "menuExport"; text: "Exportar…"; symbol: "save"; onClicked: { exporter.what = me.bar.id; exporter.open() } }
            StudioButton { objectName: "menuRemove"; text: "Eliminar"; symbol: "trash"; kind: "danger"; enabled: !me.locked; onClicked: me.confirmRemove = me.bar.id }
        }
        StudioNotice {
            visible: me.confirmRemove !== "" && !!me.bar && me.confirmRemove === me.bar.id
            symbol: "trash"
            title: "Eliminar menú"
            text: "¿Eliminar «" + (me.bar ? me.bar.name : "") + "»? Los módulos que lo abrían dejarán de hacerlo (se avisa en ellos). Se puede deshacer."
            StudioButton { text: "Eliminar"; kind: "danger"; onClicked: { me.store.removeBar(me.confirmRemove); me.confirmRemove = "" } }
            StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: me.confirmRemove = "" }
        }
        Repeater {
            model: visible ? (me.isMenu ? Menu.warnings(me.bar, me.store.allBars) : []) : []   // fase 6: oculto = sin delegados
            delegate: StudioNotice { required property string modelData; symbol: "info"; title: "Aviso"; text: modelData }
        }
    }
    StudioSection {
        objectName: "menusTest"
        visible: me.show("menus") && me.isMenu
        title: "Probar y editar"
        summary: me.store.menuManager.isOpen(me.bar ? me.bar.id : "") ? "Abierto" : "Cerrado"
        symbol: "play"
        StudioToggle {
            objectName: "menuPointerEdit"
            text: "Editar en el escritorio (clic = seleccionar, arrastrar = mover; las acciones reales no se ejecutan)"
            enabled: !me.locked
            checked: me.store.dragging
            onToggled: me.store.dragging = checked
        }
        StudioHint { text: "Modo de prueba: los controles funcionan, las animaciones y reglas se ejecutan. Con servicios SIMULADOS nada toca el sistema (red, audio, brillo, multimedia, notificaciones, sesión); puedes elegir situaciones como batería baja, errores o servicios no disponibles." }
        StudioChoiceRow {
            title: "Situación simulada"
            ids: me.store.menuSim.scenarios.map(x => x.id)
            labels: me.store.menuSim.scenarios.map(x => x.name)
            current: me.scenario
            onChosen: v => { me.scenario = v; me.store.menuSim.reset(v) }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "menuTestSim"; text: "Probar (servicios simulados)"; symbol: "play"; kind: "primary"; onClicked: { me.store.dragging = false; me.store.menuSim.reset(me.scenario); me.store.previewMenu(me.bar.id, true) } }
            StudioButton { objectName: "menuTestReal"; text: "Probar con los servicios reales"; symbol: "play"; onClicked: { me.store.dragging = false; me.store.previewMenu(me.bar.id, false) } }
            StudioButton { objectName: "menuTestClose"; text: "Cerrar"; symbol: "close"; kind: "ghost"; onClicked: me.store.menuManager.closeAll(false) }
        }
        StudioHint { visible: true; text: "Con los servicios reales, los controles cambian el sistema de verdad (las acciones de sesión siguen pidiendo confirmación)." }
        Label { Layout.fillWidth: true; visible: me.store.menuSim.log.length > 0; text: "Últimas órdenes simuladas: " + me.store.menuSim.log.slice(-4).join(" · "); color: me.ui.muted; wrapMode: Text.WordWrap; font.pixelSize: S.type.caption }
        Label { Layout.fillWidth: true; visible: me.store.menuManager.lastNote !== ""; text: me.store.menuManager.lastNote; color: me.ui.muted; wrapMode: Text.WordWrap; font.pixelSize: S.type.caption }
    }
    StudioSection {
        id: whereSec
        objectName: "menusWhere"
        visible: me.show("menus") && me.isMenu
        title: "Desde dónde se abre"
        symbol: "link"
        readonly property var users: me.isMenu ? me.store.allBars.filter(b => b.id !== me.bar.id && Menu.menuRefs(b).indexOf(me.bar.id) >= 0) : []
        StudioHint { text: whereSec.users.length ? "Lo abren: " + whereSec.users.map(b => (b.menu ? "menú «" : "barra «") + b.name + "»").join(", ") + "." : "Todavía no lo abre ningún módulo. Elige un módulo de una barra y, en Controles (o Editar módulo › Acciones), «Abrir un menú personalizado» → este menú. También puedes hacerlo aquí:" }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo {
                id: barPick
                Layout.fillWidth: true
                readonly property var list: me.store.bars
                model: ["Elige una barra"].concat(list.map(b => b.name))
            }
            StudioCombo {
                id: modPick
                Layout.fillWidth: true
                readonly property var b: barPick.currentIndex > 0 ? barPick.list[barPick.currentIndex - 1] : null
                readonly property var mods: { const out = []; if (b) E.walk(b, n => { if (n.type === "widget") out.push(n) }); return out }
                model: ["Elige un módulo"].concat(mods.map(n => n.name))
            }
        }
        StudioChoiceRow {
            id: modeRow
            title: "Qué abre su clic"
            ids: ["shared", "copy", "toggle", "original", "none"]
            labels: ["Este menú (compartido)", "Una copia independiente", "Este menú (abrir o cerrar)", "Su menú original / nada propio", "Nada"]
            current: "shared"
            onChosen: v => current = v
        }
        StudioButton {
            text: "Asignar"
            symbol: "link"
            enabled: modPick.currentIndex > 0
            onClicked: {
                const b = modPick.b, n = modPick.mods[modPick.currentIndex - 1], id = me.bar.id
                if (!b || !n) return
                const mode = modeRow.current
                if (mode === "copy") {
                    const copy = E.reidentify(me.bar)
                    copy.name = me.bar.name + " (copia de " + b.name + ")"
                    me.store.editWorking(list => { list.push(copy); const t = E.find(list.find(x => x.id === b.id), n.id); t.actions.left = {do: "menu:open", arg: copy.id} }, "")
                } else me.store.editWorking(list => {
                    const t = E.find(list.find(x => x.id === b.id), n.id)
                    t.actions.left = mode === "shared" ? {do: "menu:open", arg: id} : mode === "toggle" ? {do: "menu:toggle", arg: id} : {do: "none", arg: ""}
                }, "")
            }
        }
    }
    StudioSection {
        objectName: "menusCreate"
        visible: me.show("menus")
        title: "Crear menú"
        symbol: "plus"
        StudioHint { text: "Un menú vacío (un fondo y una sección). Añade controles, listas, calendario y módulos desde Controles y Contenido dinámico. No se abre solo: asígnalo a un módulo." }
        StudioButton { objectName: "menuCreateEmpty"; text: "Menú vacío"; symbol: "plus"; kind: "primary"; onClicked: { me.ed.finish(); me.store.createMenu("") } }
    }
    StudioSection {
        objectName: "menusLibrary"
        visible: me.show("menus")
        title: "Biblioteca de menús"
        summary: me.store.menuTemplates.length + (me.store.menuTemplates.length === 1 ? " plantilla" : " plantillas")
        symbol: "grid"
        StudioHint { text: "Plantillas de menús completos, secciones, tarjetas y controles. Usar una crea una copia independiente: borrar la plantilla nunca quita sus copias. Las imágenes se comparten con la biblioteca de recursos (sin duplicarlas)." }
        RowLayout {
            Layout.fillWidth: true
            StudioField { Layout.fillWidth: true; placeholderText: "Buscar…"; text: me.librarySearch; onTextEdited: me.librarySearch = text }
            StudioCombo {
                Layout.preferredWidth: 170
                model: ["Todas"].concat(Menu.categories.map(c => c.name))
                onActivated: i => me.libraryCategory = i === 0 ? "" : Menu.categories[i - 1].id
            }
        }
        Repeater {
            model: visible ? (me.store.menuTemplates.filter(t => (!me.libraryCategory || t.category === me.libraryCategory) && (!me.librarySearch || (t.name + " " + t.description).toLowerCase().indexOf(me.librarySearch.toLowerCase()) >= 0))) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: tr
                required property var modelData
                Layout.fillWidth: true
                spacing: 6
                Thumb { doc: tr.modelData.kind === "menu" ? tr.modelData.data : null; visible: tr.modelData.kind === "menu" }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    StudioField {
                        Layout.fillWidth: true
                        visible: me.renaming === tr.modelData.id
                        text: tr.modelData.name
                        onEditingFinished: { me.store.renameMenuTemplate(tr.modelData.id, text); me.renaming = "" }
                    }
                    Label { Layout.fillWidth: true; visible: me.renaming !== tr.modelData.id; text: tr.modelData.name + (tr.modelData.demo ? " · demostración" : "") + " · " + ({menu: "menú", section: "sección", card: "tarjeta", control: "control"})[tr.modelData.kind]; color: me.ui.text; elide: Text.ElideRight }
                    Label { Layout.fillWidth: true; text: tr.modelData.description; color: me.ui.faint; font.pixelSize: S.type.caption; elide: Text.ElideRight; visible: text !== "" }
                }
                StudioToolButton { text: "＋"; Accessible.name: tr.modelData.kind === "menu" ? "Crear un menú con esta plantilla" : "Añadir al menú elegido"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: me.store.useMenuTemplate(tr.modelData.id) }
                StudioToolButton { text: "✎"; Accessible.name: "Renombrar"; onClicked: me.renaming = tr.modelData.id }
                StudioToolButton { text: "⧉"; Accessible.name: "Duplicar"; onClicked: me.store.duplicateMenuTemplate(tr.modelData.id) }
                StudioToolButton { text: "⇪"; Accessible.name: "Exportar"; onClicked: { exporter.what = tr.modelData.id; exporter.open() } }
                StudioToolButton { text: "🗑"; Accessible.name: "Eliminar la plantilla (sus copias no cambian)"; onClicked: me.store.removeMenuTemplate(tr.modelData.id) }
            }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "menuImport"; text: "Importar…"; symbol: "import"; onClicked: importer.open() }
            StudioButton { objectName: "menuSaveSection"; text: "Guardar lo elegido como plantilla"; symbol: "save"; enabled: !!me.node && me.node.type !== "layer"; onClicked: me.store.saveSectionTemplate(me.node.id) }
            StudioButton { objectName: "menuInstallDemos"; text: "Añadir las 12 demostraciones"; symbol: "star"; onClicked: me.store.installMenuDemos() }
        }
        Label { Layout.fillWidth: true; visible: me.store.menuInfo !== ""; text: me.store.menuInfo; color: me.ui.muted; wrapMode: Text.WordWrap }
    }
    StudioNotice {
        visible: !me.isMenu && !me.show("menus")
        symbol: "info"
        title: "Ningún menú elegido"
        text: "Crea o elige un menú en la categoría Menús."
    }

    // =========================================================== General
    StudioSection {
        objectName: "menuGeneralOpen"
        visible: me.show("menu-general") && me.isMenu
        title: "Dónde aparece"
        symbol: "pointer"
        StudioHint { text: "Respecto a lo que lo abre (módulo, elemento o menú). Siempre dentro de la pantalla y sin tapar los espacios reservados; si no cabe, se da la vuelta o se desplaza por dentro. Wayland no permite que un menú siga a una ventana ajena." }
        BarPick { ctx: me.ed; target: me.bar; path: "menu.open.place"; title: "Colocación"; ids: Menu.places; labels: Menu.places.map(p => Menu.placeNames[p]) }
        BarPick { ctx: me.ed; target: me.bar; path: "menu.open.align"; title: "Alineación"; ids: Menu.aligns; labels: Menu.aligns.map(p => Menu.alignNames[p]); visible: me.isMenu && ["below", "above", "left", "right"].indexOf(me.menu.open.place) >= 0 }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.open.gap"; label: "Separación"; from: -100; to: 120; suffix: " px" }
        BarPick { ctx: me.ed; target: me.bar; path: "anchor"; title: "Anclaje en la pantalla"; ids: E.anchors; labels: ["Arriba izquierda", "Arriba", "Arriba derecha", "Izquierda", "Centro", "Derecha", "Abajo izquierda", "Abajo", "Abajo derecha"]; visible: !!me.menu && me.menu.open.place === "custom" }
        BarNum { ctx: me.ed; target: me.bar; path: "x"; label: "Desplazamiento X"; from: -1920; to: 1920; suffix: " px" }
        BarNum { ctx: me.ed; target: me.bar; path: "y"; label: "Desplazamiento Y"; from: -1080; to: 1080; suffix: " px" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.open.flip"; text: "Darse la vuelta si no cabe" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.open.follow"; text: "Recolocarse si la barra se mueve (si no, se queda donde se abrió)" }
    }
    StudioSection {
        objectName: "menuGeneralSize"
        visible: me.show("menu-general") && me.isMenu
        title: "Tamaño"
        symbol: "resize"
        BarPick { ctx: me.ed; target: me.bar; path: "menu.size.mode"; title: "Tamaño"; ids: Menu.sizeModes; labels: Menu.sizeModes.map(p => Menu.sizeModeNames[p]) }
        BarNum { ctx: me.ed; target: me.bar; path: "width"; label: !!me.menu && me.menu.size.mode === "content" ? "Ancho mínimo" : "Ancho"; from: 16; to: 1920; suffix: " px" }
        BarNum { ctx: me.ed; target: me.bar; path: "height"; label: !!me.menu && me.menu.size.mode === "content" ? "Alto mínimo" : "Alto"; from: 16; to: 1080; suffix: " px"; visible: !!me.menu && me.menu.size.mode === "fixed" }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.size.maxWidth"; label: "Ancho máximo (0 = la pantalla)"; from: 0; to: 1920; suffix: " px" }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.size.maxHeight"; label: "Alto máximo (0 = la pantalla)"; from: 0; to: 1080; suffix: " px" }
    }
    StudioSection {
        objectName: "menuGeneralClose"
        visible: me.show("menu-general") && me.isMenu
        title: "Cierre y comportamiento"
        symbol: "close"
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.close.escape"; text: "Cerrar con Esc" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.close.outside"; text: "Cerrar al hacer clic fuera" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.close.leave"; text: "Cerrar al retirar el puntero (con margen para ir del módulo al menú)" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.close.afterAction"; text: "Cerrar tras una acción (abrir una app, conectar…)" }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.close.timeout"; label: "Cerrar solo tras (0 = nunca)"; from: 0; to: 60000; suffix: " ms" }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.delays.open"; label: "Retraso al abrir con el puntero"; from: 0; to: 2000; suffix: " ms" }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.delays.close"; label: "Margen antes de cerrar al retirar el puntero"; from: 0; to: 3000; suffix: " ms" }
        BarPick { ctx: me.ed; target: me.bar; path: "menu.exclusive"; title: "Otros menús"; ids: Menu.exclusives; labels: Menu.exclusives.map(p => Menu.exclusiveNames[p]) }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.keyboard"; text: "Recibe el teclado mientras está abierto (Tab, flechas, Intro, Esc)" }
        BarFlag { ctx: me.ed; target: me.bar; path: "menu.modal"; text: "Modal: oscurece la pantalla" }
        StudioHint { visible: !!me.menu && me.menu.modal; text: "Un menú modal crea una superficie VISIBLE a pantalla completa (oscurecida) que recibe todos los clics mientras está abierto. Sin «modal», el clic exterior se detecta con la captura de foco de Hyprland, sin superficies invisibles." }
        StudioHint { text: "Fijar un menú (acción «Fijar o soltar el menú») lo mantiene abierto hasta soltarlo." }
    }
    StudioSection {
        objectName: "menuGeneralInfo"
        visible: me.show("menu-general") && me.isMenu
        title: "Descripción"
        symbol: "info"
        BarPick { ctx: me.ed; target: me.bar; path: "menu.category"; title: "Categoría"; ids: [""].concat(Menu.categoryIds); labels: ["Sin categoría"].concat(Menu.categories.map(c => c.name)) }
        StudioField {
            Layout.fillWidth: true
            enabled: !me.locked
            placeholderText: "Descripción (opcional)"
            text: me.menu ? me.menu.description : ""
            onEditingFinished: if (me.isMenu && text !== me.menu.description) me.setMenu("description", text.slice(0, 200))
        }
    }

    // =========================================================== Distribución
    StudioSection {
        objectName: "menuLayout"
        visible: me.show("content") && me.isMenu
        title: "Distribución del menú"
        symbol: "grid"
        BarPick { ctx: me.ed; target: me.bar; path: "distribution"; title: "Secciones"; ids: ["stack", "manual"]; labels: ["Apiladas (columna o fila, con desplazamiento)", "Libres (cada una en su X/Y)"] }
        BarPick { ctx: me.ed; target: me.bar; path: "orientation"; title: "Dirección"; ids: ["vertical", "horizontal"]; labels: ["Columna", "Fila"] }
        BarNum { ctx: me.ed; target: me.bar; path: "spacing"; label: "Separación entre secciones"; from: 0; to: 80; suffix: " px" }
        BarNum { ctx: me.ed; target: me.bar; path: "padding"; label: "Margen interior"; from: 0; to: 80; suffix: " px" }
        StudioButton { text: "Añadir sección"; symbol: "plus"; enabled: !me.locked; onClicked: me.store.addNode(me.bar.id, E.container("start", {name: "Sección", orientation: "vertical", align: "start", spacing: 8, padding: 0})) }
    }
    StudioSection {
        objectName: "menuArrange"
        visible: me.show("content") && !!me.box
        title: "Distribución de «" + (me.box ? me.box.name : "") + "»"
        symbol: "grid"
        StudioToggle {
            text: "Distribución avanzada (cuadrícula, adaptable, superpuesta, radial, desplazamiento, tamaños mínimos y máximos)"
            enabled: !me.locked
            checked: !!me.box && !!me.box.arrange
            onToggled: { if (checked) me.store.setPath(me.box.id, "arrange", Menu.arrangeDefaults(), ""); else me.store.editWorking(list => { delete E.find(list.find(b => b.id === me.bar.id), me.box.id).arrange }, "") }
        }
        BarPick { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.mode"; title: "Modo"; ids: Menu.arrangeModes; labels: Menu.arrangeModes.map(m => Menu.arrangeNames[m]) }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange && me.box.arrange.mode === "grid" ? me.box : null; path: "arrange.columns"; label: "Columnas"; from: 1; to: 12 }
        BarPick { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.scroll"; title: "Desplazamiento interno"; ids: Menu.scrolls; labels: ["Sin desplazamiento", "Vertical", "Horizontal"] }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.maxHeight"; label: "Alto máximo (0 = sin límite)"; from: 0; to: 1080; suffix: " px" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.maxWidth"; label: "Ancho máximo (0 = sin límite)"; from: 0; to: 1920; suffix: " px" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.minWidth"; label: "Ancho mínimo"; from: 0; to: 1920; suffix: " px" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.minHeight"; label: "Alto mínimo"; from: 0; to: 1080; suffix: " px" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange && me.box.arrange.mode === "radial" ? me.box : null; path: "arrange.radius"; label: "Radio"; from: 10; to: 600; suffix: " px" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange && me.box.arrange.mode === "radial" ? me.box : null; path: "arrange.startAngle"; label: "Ángulo inicial"; from: -360; to: 360; suffix: "°" }
        BarNum { ctx: me.ed; target: me.box && me.box.arrange && me.box.arrange.mode === "radial" ? me.box : null; path: "arrange.sweep"; label: "Recorrido"; from: 10; to: 360; suffix: "°" }
        BarFlag { ctx: me.ed; target: me.box && me.box.arrange ? me.box : null; path: "arrange.stretch"; text: "Estirar los elementos (reparto proporcional)" }
        Repeater {
            model: me.box && me.box.arrange ? [0, 1, 2, 3] : []
            delegate: BarNum { required property int modelData; ctx: me.ed; target: me.box; path: "arrange.margins." + modelData; label: ["Margen superior", "Margen derecho", "Margen inferior", "Margen izquierdo"][modelData]; from: 0; to: 120; suffix: " px" }
        }
        StudioHint { text: "Dirección, alineación, separación, margen y tamaño fijo: en Contenido (arriba). Los espacios flexibles y separadores se añaden como elementos visuales." }
    }

    // =========================================================== Páginas y pestañas
    StudioSection {
        objectName: "menuPages"
        visible: me.show("menu-pages") && me.isMenu
        title: "Páginas"
        summary: me.menu ? me.menu.pages.length + (me.menu.pages.length === 1 ? " página" : " páginas") : ""
        symbol: "layers"
        StudioHint { text: "Cada sección se ve en todas las páginas o solo en una. Cambia de página con un control «Pestañas», con la acción «Ir a la página…» o «Volver». La página que eliges aquí es la que se muestra mientras editas en el escritorio." }
        Repeater {
            model: visible ? (me.menu ? me.menu.pages : []) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: pg
                required property var modelData
                required property int index
                Layout.fillWidth: true
                StudioButton {
                    Layout.fillWidth: true; alignLeft: true
                    text: pg.modelData.name + (me.menu.start === pg.modelData.id ? " · inicial" : "")
                    kind: (me.store.menuEditPage || me.menu.start) === pg.modelData.id ? "primary" : "normal"
                    onClicked: me.store.menuEditPage = pg.modelData.id
                }
                StudioToolButton { text: "★"; Accessible.name: "Página inicial"; onClicked: me.setMenu("start", pg.modelData.id) }
                StudioToolButton { text: "↑"; enabled: pg.index > 0; Accessible.name: "Subir"; onClicked: me.store.moveMenuPage(pg.modelData.id, -1) }
                StudioToolButton { text: "↓"; enabled: pg.index < me.menu.pages.length - 1; Accessible.name: "Bajar"; onClicked: me.store.moveMenuPage(pg.modelData.id, 1) }
                StudioToolButton { text: "🗑"; enabled: me.menu.pages.length > 1; Accessible.name: "Eliminar la página (sus secciones pasan a verse en todas)"; onClicked: me.store.removeMenuPage(pg.modelData.id) }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioField { id: pageName; Layout.fillWidth: true; placeholderText: "Nombre de la página nueva" }
            StudioButton { text: "Añadir"; symbol: "plus"; enabled: !me.locked; onClicked: { me.store.addMenuPage(pageName.text); pageName.text = "" } }
        }
        StudioField {
            Layout.fillWidth: true
            visible: me.isMenu && !!me.store.menuEditPage
            placeholderText: "Renombrar la página elegida"
            onEditingFinished: if (text.trim()) { me.store.renameMenuPage(me.store.menuEditPage, text); text = "" }
        }
    }
    StudioSection {
        objectName: "menuNodePage"
        visible: me.show("menu-pages") && !!me.box
        title: "«" + (me.box ? me.box.name : "") + "» en las páginas"
        symbol: "layers"
        StudioChoiceRow {
            title: "Se ve en"
            ids: [""].concat(me.menu ? me.menu.pages.map(p => p.id) : [])
            labels: ["Todas las páginas"].concat(me.menu ? me.menu.pages.map(p => p.name) : [])
            current: me.box && me.box.page ? me.box.page : ""
            onChosen: v => me.store.setPath(me.box.id, "page", v, "")
        }
        StudioChoiceRow {
            title: "Sección plegable"
            ids: Menu.folds
            labels: Menu.folds.map(f => Menu.foldNames[f])
            current: me.box && me.box.fold ? me.box.fold : "none"
            onChosen: v => me.store.setPath(me.box.id, "fold", v, "")
        }
        StudioHint { text: "Plegada, la sección muestra solo su primer elemento (su encabezado). Pliega o despliega con la acción «Plegar o desplegar una sección…» (p. ej. el módulo «Encabezado plegable»)." }
    }

    // =========================================================== Controles
    StudioSection {
        id: ctlSec
        objectName: "menuControl"
        visible: me.show("menu-controls") && !!me.ctlEl
        title: "Control «" + (me.ctlEl ? me.ctlEl.name : "") + "»"
        symbol: "sliders"
        readonly property var c: me.ctlEl ? me.ctlEl.control : null
        readonly property var setter: c && c.target ? D.setters[c.target] : null
        BarPick { ctx: me.ed; target: me.ctlEl; path: "control.type"; title: "Tipo"; ids: M.controlTypes; labels: M.controlTypes.map(t => M.controlNames[t]) }
        StudioField {
            Layout.fillWidth: true; enabled: !me.locked
            placeholderText: "Texto (admite variables: {wifi.ssid}, {item.name}…)"
            text: ctlSec.c ? ctlSec.c.label : ""
            onEditingFinished: if (me.ctlEl && text !== me.ctlEl.control.label) me.set(me.ctlEl, "control.label", text.slice(0, 120))
        }
        StudioChoiceRow { title: "Icono"; ids: [""].concat(M.iconNames); labels: ["Ninguno"].concat(M.iconNames); current: ctlSec.c ? ctlSec.c.icon : ""; onChosen: v => me.set(me.ctlEl, "control.icon", v) }
        BarResourcePick { ctx: me.ed; target: me.ctlEl; path: "control.iconRes"; label: "Icono propio (imagen de la biblioteca)" }
        StudioChoiceRow {
            title: "Qué cambia"
            ids: [""].concat(D.setterIds)
            labels: ["Nada (solo sus acciones)"].concat(D.setterIds.map(k => D.setters[k].name))
            current: ctlSec.c ? ctlSec.c.target : ""
            onChosen: v => { me.set(me.ctlEl, "control.target", v); const st = D.setters[v]; if (st && st.value) me.set(me.ctlEl, "control.value", st.value) }
        }
        StudioChoiceRow {
            title: "Qué muestra (dato compartido)"
            ids: [""].concat(D.keys(false, true))
            labels: ["Nada"].concat(D.keys(false, true).map(k => D.keyLabel(k)))
            current: ctlSec.c ? ctlSec.c.value : ""
            onChosen: v => me.set(me.ctlEl, "control.value", v)
        }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.min"; label: "Mínimo"; from: -100; to: 1000; visible: !!ctlSec.c && ["slider", "knob", "progress"].indexOf(ctlSec.c.type) >= 0 }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.max"; label: "Máximo"; from: 1; to: 1000; visible: !!ctlSec.c && ["slider", "knob", "progress"].indexOf(ctlSec.c.type) >= 0 }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.step"; label: "Paso (teclado y rueda)"; from: 0; to: 50; visible: !!ctlSec.c && ["slider", "knob", "progress"].indexOf(ctlSec.c.type) >= 0 }
        BarPick { ctx: me.ed; target: me.ctlEl; path: "control.orientation"; title: "Orientación"; ids: ["horizontal", "vertical"]; labels: ["Horizontal", "Vertical"]; visible: !!ctlSec.c && ["slider", "separator"].indexOf(ctlSec.c.type) >= 0 }
        BarFlag { ctx: me.ed; target: me.ctlEl; path: "control.showValue"; text: "Mostrar el valor"; visible: !!ctlSec.c && ["slider", "knob"].indexOf(ctlSec.c.type) >= 0 }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.pendingMs"; label: "Espera máxima de confirmación del servicio"; from: 500; to: 30000; suffix: " ms" }
        StudioHint { text: "El control muestra «pendiente» hasta que el servicio confirma el cambio y «error» si no lo hace a tiempo: nunca da por hecho algo que el servicio no confirmó. Sin dato disponible, el control aparece desactivado." }
        Label { text: "Opciones (segmentado, desplegable, pestañas; vacío = las del servicio)"; color: me.ui.label; visible: !!ctlSec.c && ["segmented", "select", "tabs"].indexOf(ctlSec.c.type) >= 0 }
        Repeater {
            model: visible ? (ctlSec.c && ["segmented", "select", "tabs"].indexOf(ctlSec.c.type) >= 0 ? ctlSec.c.options : []) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: opt
                required property var modelData
                required property int index
                Layout.fillWidth: true
                StudioField { Layout.fillWidth: true; placeholderText: "Valor"; text: opt.modelData.value; onEditingFinished: me.set(me.ctlEl, "control.options." + opt.index + ".value", text.slice(0, 80)) }
                StudioField { Layout.fillWidth: true; placeholderText: "Texto"; text: opt.modelData.label; onEditingFinished: me.set(me.ctlEl, "control.options." + opt.index + ".label", text.slice(0, 60)) }
                StudioToolButton { text: "🗑"; Accessible.name: "Quitar"; onClicked: me.set(me.ctlEl, "control.options", me.ctlEl.control.options.filter((x, i) => i !== opt.index)) }
            }
        }
        StudioButton { text: "Añadir opción"; symbol: "plus"; visible: !!ctlSec.c && ["segmented", "select", "tabs"].indexOf(ctlSec.c.type) >= 0; onClicked: me.set(me.ctlEl, "control.options", me.ctlEl.control.options.concat([M.optionDefaults()])) }
    }
    StudioSection {
        objectName: "menuControlLook"
        visible: me.show("menu-controls") && !!me.ctlEl
        title: "Aspecto del control"
        symbol: "palette"
        expanded: false
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.fill"; label: "Relleno / valor" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.track"; opacityPath: "control.look.trackOpacity"; label: "Pista" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.thumb"; label: "Tirador" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.text"; label: "Texto e icono" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.activeFill"; label: "Fondo activo" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.activeText"; label: "Texto activo" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.inactiveFill"; label: "Fondo inactivo" }
        BarColor { ctx: me.ed; target: me.ctlEl; path: "control.look.focus"; label: "Anillo del foco del teclado" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.thickness"; label: "Grosor"; from: 1; to: 120; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.thumbSize"; label: "Tirador"; from: 0; to: 60; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.radius"; label: "Redondeo"; from: 0; to: 60; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.textSize"; label: "Tamaño del texto"; from: 6; to: 48; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.iconSize"; label: "Tamaño del icono"; from: 6; to: 64; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.gap"; label: "Separación icono–texto"; from: 0; to: 40; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.focusWidth"; label: "Grosor del anillo del foco"; from: 0; to: 6; suffix: " px" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.disabledOpacity"; label: "Opacidad desactivado"; from: 0; to: 1; decimals: 2 }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.startAngle"; label: "Ángulo inicial (circular)"; from: -360; to: 360; suffix: "°"; visible: !!me.ctlEl && me.ctlEl.control.type === "knob" }
        BarNum { ctx: me.ed; target: me.ctlEl; path: "control.look.sweep"; label: "Recorrido (circular)"; from: 30; to: 360; suffix: "°"; visible: !!me.ctlEl && me.ctlEl.control.type === "knob" }
        BarPick { ctx: me.ed; target: me.ctlEl; path: "control.look.align"; title: "Alineación del contenido"; ids: ["start", "center", "end"]; labels: ["Inicio", "Centro", "Final"] }
    }
    StudioSection {
        objectName: "menuControlStates"
        visible: me.show("menu-controls") && !!me.ctlEl
        title: "Fondo por estado"
        symbol: "sparkle"
        expanded: false
        StudioHint { text: "El fondo, contorno y efectos del control se editan en Apariencia. Aquí, el color y la opacidad del fondo en cada estado (vacío = el normal). Para animarlos usa Estados y Animaciones." }
        Repeater {
            model: M.controlStates
            delegate: RowLayout {
                id: cs
                required property string modelData
                readonly property var over: me.ctlEl && me.ctlEl.states[modelData] ? me.ctlEl.states[modelData] : null
                Layout.fillWidth: true
                Label { Layout.preferredWidth: 150; text: M.controlStateNames[cs.modelData]; color: me.ui.label }
                BarColorField {
                    Layout.fillWidth: true
                    store: me.store; controller: me.ed.inputs; colors: me.ed.colors
                    contextKey: "menu-state/" + (me.ctlEl ? me.ctlEl.id : "") + "/" + cs.modelData
                    value: cs.over && cs.over["fill.color"] ? cs.over["fill.color"] : ""
                    showOpacity: true
                    opacityValue: cs.over && cs.over["fill.opacity"] !== undefined ? cs.over["fill.opacity"] : 1
                    onPicked: v => { const s = Object.assign({}, me.ctlEl.states); s[cs.modelData] = Object.assign({}, s[cs.modelData] || {}, {"fill.color": v, "fill.type": "solid"}); me.set(me.ctlEl, "states", s) }
                    onOpacityPicked: v => { const s = Object.assign({}, me.ctlEl.states); s[cs.modelData] = Object.assign({}, s[cs.modelData] || {}, {"fill.opacity": v}); me.set(me.ctlEl, "states", s) }
                }
                StudioToolButton { text: "↺"; enabled: !!cs.over; Accessible.name: "Quitar"; onClicked: { const s = Object.assign({}, me.ctlEl.states); delete s[cs.modelData]; me.set(me.ctlEl, "states", s) } }
            }
        }
    }
    StudioNotice {
        visible: me.show("menu-controls") && !me.ctlEl
        symbol: "info"
        title: "Elige un control"
        text: "Añade un control desde la biblioteca de abajo (grupo «Controles de menú») o elige uno en el menú (o en Capas)."
    }

    // =========================================================== Contenido dinámico
    StudioSection {
        id: repSec
        objectName: "menuRepeat"
        visible: me.show("menu-dynamic") && !!me.repEl
        title: "Lista «" + (me.repEl ? me.repEl.name : "") + "»"
        symbol: "list"
        readonly property var r: me.repEl ? me.repEl.repeat : null
        BarPick { ctx: me.ed; target: me.repEl; path: "repeat.source"; title: "Elementos"; ids: D.listIds; labels: D.listIds.map(k => D.lists[k].name) }
        StudioHint { text: repSec.r ? "Clic en un elemento: " + D.lists[repSec.r.source].activate + (D.lists[repSec.r.source].secondary ? " · acción secundaria: " + D.lists[repSec.r.source].secondary : "") + ". La plantilla (lo que se repite) se edita como cualquier módulo: elige sus elementos en Capas o en Editar módulo; usa variables {item.name}, {item.signal}…" : "" }
        BarPick { ctx: me.ed; target: me.repEl; path: "repeat.direction"; title: "Disposición"; ids: ["column", "row", "grid"]; labels: ["Lista vertical", "Fila", "Cuadrícula"] }
        BarNum { ctx: me.ed; target: me.repEl; path: "repeat.itemWidth"; label: "Ancho de cada elemento (0 = todo)"; from: 0; to: 800; suffix: " px" }
        BarNum { ctx: me.ed; target: me.repEl; path: "repeat.itemHeight"; label: "Alto de cada elemento"; from: 8; to: 400; suffix: " px" }
        BarNum { ctx: me.ed; target: me.repEl; path: "repeat.spacing"; label: "Separación"; from: 0; to: 60; suffix: " px" }
        BarNum { ctx: me.ed; target: me.repEl; path: "repeat.max"; label: "Cantidad visible (0 = todos)"; from: 0; to: 200 }
        BarPick { ctx: me.ed; target: me.repEl; path: "repeat.sort"; title: "Orden"; ids: M.repeatSorts; labels: M.repeatSorts.map(k => M.repeatSortNames[k]) }
        BarFlag { ctx: me.ed; target: me.repEl; path: "repeat.reverse"; text: "Invertir el orden" }
        BarPick { ctx: me.ed; target: me.repEl; path: "repeat.group"; title: "Agrupar por"; ids: M.repeatGroups; labels: ["Sin grupos", "Aplicación", "Categoría", "Espacio de trabajo"] }
        BarFlag { ctx: me.ed; target: me.repEl; path: "repeat.search"; text: "Filtrar con el campo de búsqueda del menú" }
        StudioChoiceRow {
            title: "Mostrar solo si"
            readonly property var keys: D.keys(false, true).filter(k => k.indexOf("item.") === 0)
            ids: [""].concat(keys)
            labels: ["Todos"].concat(keys.map(k => D.keyLabel(k)))
            current: repSec.r ? repSec.r.filter.key : ""
            onChosen: v => me.set(me.repEl, "repeat.filter", {key: v, op: "truthy", value: ""})
        }
        StudioField {
            Layout.fillWidth: true
            placeholderText: "Favoritos primero (identificadores separados por comas)"
            text: repSec.r ? repSec.r.pinned.join(", ") : ""
            onEditingFinished: { const list = text.split(",").map(x => x.trim()).filter(x => /^[A-Za-z0-9._+-]{1,120}$/.test(x)).slice(0, 64); me.set(me.repEl, "repeat.pinned", list) }
        }
        BarFlag { ctx: me.ed; target: me.repEl; path: "repeat.pinnedOnly"; text: "Solo los favoritos" }
        StudioField {
            Layout.fillWidth: true
            placeholderText: "Texto cuando no hay elementos"
            text: repSec.r ? repSec.r.empty : ""
            onEditingFinished: me.set(me.repEl, "repeat.empty", text.slice(0, 120))
        }
        StudioHint { text: "Las filas tienen identificadores estables (cambiar una red no rehace las demás) y solo se crean las visibles." }
    }
    StudioSection {
        objectName: "menuCalendar"
        visible: me.show("menu-dynamic") && !!me.calEl
        title: "Calendario"
        symbol: "calendar"
        StudioChoiceRow { title: "La semana empieza el"; ids: ["1", "0", "6"]; labels: ["Lunes", "Domingo", "Sábado"]; enabled: !me.locked
            current: me.calEl ? String(me.calEl.calendar.firstDay) : "1"; onChosen: v => me.set(me.calEl, "calendar.firstDay", Number(v)) }
        BarPick { ctx: me.ed; target: me.calEl; path: "calendar.dayNames"; title: "Nombres de los días"; ids: ["short", "letter", "long", "none"]; labels: ["Cortos (Lu)", "Inicial (L)", "Completos", "Sin nombres"] }
        BarPick { ctx: me.ed; target: me.calEl; path: "calendar.monthStyle"; title: "Mes"; ids: ["long", "short", "number"]; labels: ["Diciembre", "Dic", "12"] }
        BarPick { ctx: me.ed; target: me.calEl; path: "calendar.yearStyle"; title: "Año"; ids: ["long", "short", "none"]; labels: ["2026", "26", "Sin año"] }
        BarPick { ctx: me.ed; target: me.calEl; path: "calendar.shape"; title: "Forma de los días"; ids: M.calendarShapes; labels: ["Círculo", "Redondeado", "Cuadrado", "Sin forma"] }
        BarNum { ctx: me.ed; target: me.calEl; path: "calendar.cell"; label: "Tamaño de celda"; from: 12; to: 80; suffix: " px" }
        BarNum { ctx: me.ed; target: me.calEl; path: "calendar.gap"; label: "Separación"; from: 0; to: 20; suffix: " px" }
        BarNum { ctx: me.ed; target: me.calEl; path: "calendar.size"; label: "Tamaño del número"; from: 8; to: 40; suffix: " px" }
        BarNum { ctx: me.ed; target: me.calEl; path: "calendar.headerSize"; label: "Tamaño del mes"; from: 8; to: 48; suffix: " px" }
        BarFlag { ctx: me.ed; target: me.calEl; path: "calendar.header"; text: "Mostrar mes y año" }
        BarFlag { ctx: me.ed; target: me.calEl; path: "calendar.nav"; text: "Botones de navegación" }
        BarFlag { ctx: me.ed; target: me.calEl; path: "calendar.todayButton"; text: "Botón «hoy»" }
        BarFlag { ctx: me.ed; target: me.calEl; path: "calendar.selectable"; text: "Seleccionar días (solo marca el día; no hay eventos)" }
        Repeater {
            model: M.calendarLooks
            delegate: BarColor { required property string modelData; ctx: me.ed; target: me.calEl; path: "calendar.looks." + modelData + ".color"; label: "Texto · " + M.calendarLookNames[modelData] }
        }
        Repeater {
            model: ["today", "selected", "hover", "nav"]
            delegate: BarColor { required property string modelData; ctx: me.ed; target: me.calEl; path: "calendar.looks." + modelData + ".fill"; opacityPath: "calendar.looks." + modelData + ".fillOpacity"; label: "Fondo · " + M.calendarLookNames[modelData] }
        }
    }
    StudioSection {
        objectName: "menuPanel"
        visible: me.show("menu-dynamic") && !!me.panEl
        title: "Panel existente"
        symbol: "window"
        BarPick { ctx: me.ed; target: me.panEl; path: "panel.page"; title: "Panel"; ids: M.panelPages; labels: M.panelPages.map(p => M.panelNames[p]) }
        StudioHint { text: "El panel original tal cual (incluido el ecualizador de audio). Para rediseñarlo, usa los controles y listas del menú." }
    }
    StudioNotice {
        visible: me.show("menu-dynamic") && !me.repEl && !me.calEl && !me.panEl
        symbol: "info"
        title: "Elige una lista, un calendario o un panel"
        text: "Añádelos desde la biblioteca de abajo (grupo «Contenido dinámico y calendario»)."
    }

    // =========================================================== Animaciones del menú
    StudioSection {
        objectName: "menuAnim"
        visible: me.show("fx-anims") && me.isMenu
        title: "Apertura y cierre del menú"
        symbol: "motion"
        StudioHint { text: "Con el motor de la fase 4: interrumpible (abrir mientras se cierra sigue desde donde está, sin saltos). «Surgir de la cápsula» crece desde lo que lo abre en ancho, alto y radio, y el contenido aparece después. Las animaciones de hover, controles, páginas y tarjetas se editan abajo y en Estados." }
        BarPick { ctx: me.ed; target: me.bar; path: "menu.anim.preset"; title: "Animación"; ids: Menu.animPresets; labels: Menu.animPresets.map(p => Menu.animNames[p]) }
        BarNum { ctx: me.ed; target: me.bar; path: "menu.anim.duration"; label: "Duración"; from: 0; to: 1500; suffix: " ms" }
        BarPick { ctx: me.ed; target: me.bar; path: "menu.anim.easing.type"; title: "Curva"; ids: ["out", "in-out", "in", "linear", "back", "elastic", "bounce"]; labels: ["Suave al final", "Suave", "Suave al inicio", "Lineal", "Con retroceso", "Elástica", "Rebote"] }
    }
}
