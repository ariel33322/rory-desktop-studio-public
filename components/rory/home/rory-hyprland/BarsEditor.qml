pragma ComponentBehavior: Bound
import QtQuick
import "edit"
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "StudioStyle.js" as S
import "BarDock.js" as Dock

// Studio › Barras: one place to customize RoryBar (the main top bar) and the
// modular taskbar. Both share this layout; each keeps its own settings.
ColumnLayout {
    id: bars
    objectName: "barsEditor"
    required property var studio
    required property var store
    required property var associations
    readonly property var ui: S.of(palette)
    readonly property bool menus: studio.barsTarget === "menus"
    readonly property bool rory: studio.barsTarget !== "modular" && !menus
    readonly property string memoryKey: menus ? "bars.menuCategory" : rory ? "bars.category" : "bars.modularCategory"
    readonly property string firstCategory: menus ? "menus" : rory ? "main" : "bars"
    // Categorías del diseño original de RoryBar (su editor de siempre, dentro de «Diseño original»).
    readonly property var classicIds: ["general", "modules", "animation", "decoration", "behavior", "advanced"]
    readonly property var classicTabs: [
        {id: "general", title: "General", symbol: "home"},
        {id: "modules", title: "Iconos y módulos", symbol: "layers"},
        {id: "classic-appearance", title: "Apariencia", symbol: "palette"},
        {id: "animation", title: "Animaciones", symbol: "motion"},
        {id: "decoration", title: "Decoración", symbol: "petal"},
        {id: "behavior", title: "Comportamiento", symbol: "pointer"},
        {id: "advanced", title: "Avanzado", symbol: "settings"}
    ]
    readonly property string classicCategory: classicIds.indexOf(category) >= 0 ? category : category === "classic-appearance" ? "appearance"
        : (S.remembered("bars.classicCategory") ?? "general")
    // Se fija al crearse (memoria de la sesión, después la guardada en disco).
    property string category: ""
    onCategoryChanged: { S.remember(memoryKey, category); Qt.callLater(rememberCategory); if (classicIds.indexOf(category) >= 0 || category === "classic-appearance") S.remember("bars.classicCategory", category === "classic-appearance" ? "appearance" : category); EditBus.categoryShown(editComponent, shownCategory, groupOf(shownCategory)) }
    // Categorías compartidas entre editores (Transformación ↔ Transformación…).
    // «mainbar» = la barra principal (RoryBar), integrada con las mismas herramientas.
    readonly property string editComponent: menus ? "menus" : rory ? "mainbar" : "bars"
    function groupOf(id) {
        return ({transform: "transform", shapes: "shapes", cuts: "shapes", appearance: "appearance", resources: "resources", texts: "content",
            layers: "layers", content: "content", library: "content", module: "content", bars: "general", menus: "general", "menu-general": "general",
            "menu-controls": "content", "menu-dynamic": "content", "menu-pages": "layers", "fx-states": "behaviors", "fx-visibility": "behaviors",
            "fx-zones": "behaviors", "fx-behaviors": "behaviors", "fx-anims": "animations", "fx-timeline": "animations", "fx-rules": "behaviors",
            windows: "general", profiles: "profiles", main: "general", classic: "general"})[id] || "general"
    }
    function showCategory(id) { category = id }
    function registerEditCategories() {
        EditBus.unregisterCategories("bars", showCategory); EditBus.unregisterCategories("menus", showCategory); EditBus.unregisterCategories("mainbar", showCategory)
        EditBus.registerCategories(editComponent, categories.map(c => ({id: c.id, group: groupOf(c.id)})), showCategory)
    }
    onEditComponentChanged: registerEditCategories()
    Component.onDestruction: { EditBus.unregisterCategories("bars", showCategory); EditBus.unregisterCategories("menus", showCategory); EditBus.unregisterCategories("mainbar", showCategory) }
    // La memoria en disco ([RoryBarStudioNav]) puede no estar leída aún al crearse el
    // editor: la categoría inicial se fija un instante después y hasta entonces no se
    // guarda nada (si no, «Barra principal» pisaba la última categoría tras reiniciar).
    property bool navReady: false
    function initCategory() { category = S.remembered(memoryKey) || savedCategory() || firstCategory; navReady = true; rememberCategory() }
    Component.onCompleted: { registerEditCategories(); Qt.callLater(initCategory) }

    // ------------------------------------------------------------ navegación (menú lateral)
    // Memoria persistente: última categoría de cada destino y menú lateral plegado.
    // Solo navegación: ninguna clave de diseños ni de perfiles.
    Settings {
        id: navStore
        location: bars.studio && bars.studio.storagePath ? bars.studio.storagePath : ""
        category: "RoryBarStudioNav"
        property string last: ""
        property bool collapsed: false
    }
    readonly property string targetKey: menus ? "menus" : rory ? "rory" : "modular"
    property bool navCollapsed: navStore.collapsed
    onNavCollapsedChanged: if (navStore.collapsed !== navCollapsed) navStore.collapsed = navCollapsed
    function savedMap() { try { return JSON.parse(navStore.last || "{}") || {} } catch (e) { return {} } }
    function savedCategory() { const id = savedMap()[targetKey]; return typeof id === "string" && id !== "" ? id : undefined }
    function rememberCategory() {
        if (!navReady) return
        if (!categories.some(c => c.id === category) && !(rory && (classicIds.indexOf(category) >= 0 || category === "classic-appearance"))) return
        const m = savedMap()
        if (m[targetKey] === category) return
        m[targetKey] = category
        navStore.last = JSON.stringify(m)
        navStore.sync()     // al disco ya: se conserva aunque Rory se cierre de golpe
    }
    // Secciones del menú lateral. Cada subcategoría abre exactamente la misma
    // categoría (y las mismas herramientas) que antes; «target» cambia de destino.
    function navItem(id, title, symbol, target, hint) { return {id: id, title: title, symbol: symbol, target: target || "", hint: hint || ""} }
    readonly property var navSections: {
        const m = menus
        const s = []
        s.push({id: "structure", title: "Estructura", symbol: "taskbar", items: [
            navItem("main", "Barra principal", "topbar", "rory", "RoryBar: encender, motor, restaurar o sustituir"),
            navItem("maindock", "Propiedades del dock", "sliders", "rory", "Tu barra superior: iconos, escala, márgenes, posición, fondo, ocultación y animaciones"),
            navItem("classic", "Diseño original", "home", "rory", "El editor de siempre de RoryBar"),
            navItem("bars", "Barras modulares", "taskbar", "modular", "Crear, elegir, ordenar y bloquear barras"),
            navItem("dock", "Docks modulares", "grid", "modular", "Docks creados como barras modulares (abajo, con aplicaciones)"),
            navItem("menus", "Menús", "list", "menus", "Menús, paneles emergentes y centros de control")]
            .concat(m ? [navItem("menu-general", "Opciones del menú", "settings"), navItem("menu-controls", "Controles", "sliders"), navItem("menu-dynamic", "Contenido dinámico", "history")]
                      : [navItem("library", "Módulos", "grid", "", "Biblioteca de módulos funcionales"), navItem("module", "Editar módulo", "sliders")])})
        s.push({id: "transform", title: "Transformación", symbol: "resize", items: [navItem("transform", "Posición y tamaño", "resize", "", "Posición, tamaño, orientación, borde y distribución")]
            .concat(m ? [navItem("content", "Distribución", "grid")] : [])})
        s.push({id: "appearance", title: "Apariencia", symbol: "palette", items: [
            navItem("appearance", "Colores y efectos", "palette"), navItem("shapes", "Formas", "shape"), navItem("cuts", "Recortes", "brush"),
            navItem("texts", "Textos", "list"), navItem("resources", "Recursos gráficos", "image")]})
        s.push({id: "layers", title: "Capas", symbol: "layers", items: (m ? [] : [navItem("content", "Contenido", "grid", "", "Elementos y grupos de la barra")])
            .concat([navItem("layers", "Capas y orden", "layers")]).concat(m ? [navItem("menu-pages", "Páginas y pestañas", "layers")] : [])})
        s.push({id: "interaction", title: "Interacción", symbol: "pointer", items: (m ? [] : [navItem("windows", "Ventanas", "window")])
            .concat([navItem("fx-states", "Estados", "sparkle")])
            .concat(m ? [] : [navItem("fx-visibility", "Visibilidad", "eye"), navItem("fx-zones", "Zonas de activación", "overlay"), navItem("fx-behaviors", "Comportamientos", "pointer")])})
        s.push({id: "animations", title: "Animaciones", symbol: "motion", items: [navItem("fx-anims", "Efectos", "motion")]
            .concat(m ? [] : [navItem("fx-timeline", "Línea de tiempo", "history")]).concat([navItem("fx-rules", "Eventos y reglas", "link")])})
        s.push({id: "profiles", title: "Perfiles", symbol: "save", items: [navItem("profiles", "Perfiles y diseños", "save", "", "Importar, exportar, diseños y demostraciones")]})
        return s
    }
    function sectionOf(id) {
        for (const sec of navSections) if (sec.items.some(i => i.id === id && (!i.target || i.target === targetKey))) return sec.id
        return "structure"
    }
    function navigate(entry) {
        if (!entry) return
        if (studio && studio.finishInputs) studio.finishInputs()
        if (entry.target && entry.target !== targetKey) { store.dragging = false; studio.barsTarget = entry.target }
        category = entry.id
    }
    // Selección sobre el escritorio: si la categoría actual no muestra propiedades del
    // elemento (estructura, perfiles…), se abren las suyas; con el dock, «Dock».
    readonly property var structuralCategories: ["main", "classic", "bars", "menus", "dock", "profiles", "library"]
    function openSelected() {
        const b = store.bar, n = store.node
        if (!b) return
        const cur = shownCategory
        if (structuralCategories.indexOf(cur) < 0) return
        if (!menus && Dock.isDockBar(b)) { category = "dock"; return }
        // La barra principal (tu barra superior): sus propiedades de dock.
        if (rory && b.main) { category = "maindock"; return }
        if (menus) category = !n ? "menu-general" : store.widget ? "menu-controls" : "content"
        else if (!n) category = "transform"
        else if (store.widget) category = "module"
        else if (n.type === "layer" || n.type === "cut") category = "transform"
        else category = "content"
    }
    Timer { id: openTimer; interval: 40; onTriggered: { if (EditBus.pendingCategory !== "") { restart(); return } bars.openSelected() } }
    Connections {
        target: bars.store
        function onMainDockRequested() { if (bars.rory) bars.category = "maindock" }
    }
    Connections {
        target: EditBus
        function onSelected(component, ids) { if (component === "bars" || component === "menus" || component === "mainbar") openTimer.restart() }
    }
    // Rory Menu Studio (fase 5): menús, paneles emergentes y centros de control.
    readonly property var menuCategories: [
        {id: "menus", title: "Menús", symbol: "list"},
        {id: "menu-general", title: "General", symbol: "settings"},
        {id: "transform", title: "Transformación", symbol: "resize"},
        {id: "content", title: "Distribución", symbol: "grid"},
        {id: "shapes", title: "Formas", symbol: "shape"},
        {id: "cuts", title: "Recortes", symbol: "brush"},
        {id: "appearance", title: "Apariencia", symbol: "palette"},
        {id: "resources", title: "Recursos gráficos", symbol: "image"},
        {id: "texts", title: "Textos", symbol: "list"},
        {id: "menu-controls", title: "Controles", symbol: "sliders"},
        {id: "menu-dynamic", title: "Contenido dinámico", symbol: "history"},
        {id: "layers", title: "Capas", symbol: "layers"},
        {id: "menu-pages", title: "Páginas y pestañas", symbol: "layers"},
        {id: "fx-states", title: "Estados", symbol: "sparkle"},
        {id: "fx-anims", title: "Animaciones", symbol: "motion"},
        {id: "fx-rules", title: "Eventos y reglas", symbol: "link"},
        {id: "profiles", title: "Perfiles", symbol: "save"}
    ]
    // Rory Bar Studio (barras modulares): sus propias categorías.
    readonly property var modularCategories: [
        {id: "bars", title: "Barras", symbol: "taskbar"},
        {id: "dock", title: "Dock", symbol: "grid"},
        {id: "transform", title: "Transformación", symbol: "resize"},
        {id: "shapes", title: "Formas", symbol: "shape"},
        {id: "cuts", title: "Recortes", symbol: "brush"},
        {id: "appearance", title: "Apariencia", symbol: "palette"},
        {id: "resources", title: "Recursos gráficos", symbol: "image"},
        {id: "texts", title: "Textos", symbol: "list"},
        {id: "layers", title: "Capas", symbol: "layers"},
        {id: "content", title: "Contenido", symbol: "grid"},
        {id: "library", title: "Módulos", symbol: "grid"},
        {id: "module", title: "Editar módulo", symbol: "sliders"},
        {id: "windows", title: "Ventanas", symbol: "window"},
        {id: "fx-states", title: "Estados", symbol: "sparkle"},
        {id: "fx-visibility", title: "Visibilidad", symbol: "eye"},
        {id: "fx-zones", title: "Zonas de activación", symbol: "overlay"},
        {id: "fx-behaviors", title: "Comportamientos", symbol: "pointer"},
        {id: "fx-anims", title: "Animaciones", symbol: "motion"},
        {id: "fx-timeline", title: "Línea de tiempo", symbol: "history"},
        {id: "fx-rules", title: "Eventos y reglas", symbol: "link"},
        {id: "profiles", title: "Perfiles", symbol: "save"}
    ]
    // Barra principal (RoryBar): las mismas categorías que una barra modular, más su
    // estado («Barra principal») y su editor de siempre («Diseño original»).
    readonly property var mainCategories: [{id: "main", title: "Barra principal", symbol: "topbar"}, {id: "maindock", title: "Propiedades del dock", symbol: "sliders"}, {id: "classic", title: "Diseño original", symbol: "home"}]
        .concat(modularCategories.filter(c => c.id !== "bars" && c.id !== "dock"))
    readonly property var categories: menus ? menuCategories : !rory ? modularCategories : mainCategories
    readonly property string shownCategory: categories.some(entry => entry.id === category) ? category
        : rory && (classicIds.indexOf(category) >= 0 || category === "classic-appearance") ? "classic"
        : category === "position" ? "transform" : category === "style" ? "appearance" : firstCategory
    readonly property var descriptions: ({
        bars: "Crea, duplica, ordena, muestra, oculta y bloquea barras; elige cuál editar.",
        maindock: "Tu barra superior (la barra principal) en un solo lugar: tamaño de iconos, escala, separación, márgenes, posición, orientación, fondo, visibilidad, ocultación, animaciones y comportamiento. Los cambios se ven al momento y se conservan al reiniciar.",
        dock: "El dock es una barra modular: aquí lo encuentras, lo creas si falta y abres sus aplicaciones, posición, apariencia, ampliación y visibilidad.",
        main: "Enciende o apaga la barra principal, mira qué motor la dibuja, restaura el diseño original o sustitúyela por una barra modular.",
        classic: "El editor de siempre de RoryBar: tema, iconos, colores, animaciones, decoración Sakura, comportamiento y centro de control.",
        transform: "Posición, tamaño, rotación, escala, origen y volteo; de la barra: borde, anclaje, monitor y distribución.",
        shapes: "Rectángulo, cápsula, círculo, polígonos, línea, forma libre por puntos o importada de SVG; esquinas una a una.",
        cuts: "Uniones, sustracciones, intersecciones y exclusiones no destructivas: cortes, agujeros y siluetas.",
        resources: "Biblioteca local de imágenes, GIF y stickers; ajuste, recorte, tinte y animación.",
        texts: "Textos y separadores decorativos independientes.",
        content: "Contenedores, grupos, módulos y elementos visuales de la barra seleccionada.",
        library: "Biblioteca de módulos funcionales por categorías y tus plantillas propias: busca, previsualiza, añade o arrastra.",
        module: "Elementos internos del módulo elegido: datos, textos dinámicos, iconos por estado, indicadores, umbrales y acciones.",
        windows: "Reservar espacio, delante o detrás de las ventanas, siempre visible u oculta.",
        layers: "Orden, grupos, visibilidad, bloqueo y qué sobresale de la barra. Arriba = delante.",
        "fx-states": "Estados con nombre (Normal, Compacto, Expandido, Hover…) del elemento elegido: qué cambia en cada uno y qué se muestra.",
        "fx-visibility": "Cuándo se ve la barra: siempre, autoocultar, proximidad, inteligente, por aplicación, espacio, monitor, eventos o reglas.",
        "fx-zones": "Bordes, esquinas, regiones y proximidad que hacen aparecer la barra. Se dibujan mientras editas esta categoría.",
        "fx-behaviors": "Transiciones entre estados, hover y presionado, ampliación tipo dock, reacción al audio y plantillas.",
        "fx-anims": "Deslizar, desvanecer, escalar, rebotar, pulsar, neón, revelar… con duración, curva, repeticiones y escalonado.",
        "fx-timeline": "Pistas y fotogramas clave con cursor de reproducción y vista previa sobre la barra real.",
        "fx-rules": "CUANDO ocurre algo, SI se cumple, ENTONCES cambia estados, muestra barras o envía señales. Con simulación de eventos.",

        profiles: "Importar y exportar composiciones completas con sus recursos; perfiles de demostración.",
        general: "Tema, ocultación y una prueba rápida de la barra.",
        menus: "Crea, elige, prueba y comparte menús, paneles emergentes y centros de control; biblioteca y demostraciones.",
        "menu-general": "Dónde aparece, tamaño, cierre (Esc, clic fuera, al retirar el puntero), retrasos, modal y teclado.",
        "menu-controls": "Botones, interruptores, deslizadores, perillas, segmentados, desplegables, pestañas, búsqueda… conectados a los datos compartidos.",
        "menu-dynamic": "Listas con plantilla (redes, dispositivos, reproductores, aplicaciones, ventanas, notificaciones…), calendario y paneles existentes.",
        "menu-pages": "Páginas, pestañas, «volver» y secciones plegables.",
        modules: rory ? "Muestra, oculta y ordena los indicadores; elige qué hace cada clic." : "Qué módulos muestra la barra, en qué orden y sus opciones.",
        appearance: rory ? "Colores, transparencia, bordes, tamaño y ornamentos." : "Relleno y degradados, contorno, efectos, desenfoque real y estilos copiables.",
        animation: "Cómo aparece, se oculta y reacciona al cursor.",
        decoration: "Ramas de cerezo y pétalos del tema Sakura Pink.",
        behavior: "Ocultación automática, sensibilidad y paneles.",
        advanced: rory ? "Centro de control y restauración completa." : "Orientación, pantalla, medidas exactas y centro de control."
    })
    spacing: 12

    // Cabecera de la categoría elegida (el selector de barra y el menú lateral están
    // en la cabecera fija y a la izquierda de Studio: BarTargetPicker y BarStudioNav).
    RowLayout {
        objectName: "barsCategoryTitle"
        Layout.fillWidth: true
        spacing: 8
        readonly property var entry: {
            for (const sec of bars.navSections) for (const i of sec.items) if (i.id === bars.shownCategory && (!i.target || i.target === bars.targetKey)) return {section: sec.title, title: i.title, symbol: i.symbol}
            return {section: "", title: "", symbol: "sliders"}
        }
        StudioIcon { name: parent.entry.symbol; size: 18; color: bars.ui.accent }
        Text {
            Layout.fillWidth: true
            text: (parent.entry.section ? parent.entry.section + "  ›  " : "") + parent.entry.title
            color: bars.ui.strong
            font.pixelSize: S.type.section
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
    }
    Label {
        Layout.fillWidth: true
        text: bars.descriptions[bars.shownCategory] ?? ""
        color: bars.ui.muted
        font.pixelSize: S.type.body
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        id: content
        Layout.fillWidth: true
        spacing: 0
        opacity: swap.running ? swap.fade : 1
        MainBarPanel {
            Layout.fillWidth: true
            visible: bars.rory && bars.shownCategory === "main"
            store: bars.store
            studio: bars.studio
            onCategoryRequested: id => bars.category = id
        }
        StudioTabs {
            objectName: "classicCategories"
            Layout.fillWidth: true
            Layout.bottomMargin: 8
            visible: bars.rory && bars.shownCategory === "classic"
            model: bars.classicTabs
            currentIndex: Math.max(0, bars.classicTabs.findIndex(t => t.id === (bars.classicCategory === "appearance" ? "classic-appearance" : bars.classicCategory)))
            compactName: "classicCategorySelector"
            compactWidth: 600
            onActivated: index => bars.category = bars.classicTabs[index].id
        }
        RoryBarEditor {
            Layout.fillWidth: true
            visible: bars.rory && bars.shownCategory === "classic"
            studio: bars.studio
            associations: bars.associations
            category: bars.classicCategory
            onCategoryRequested: id => bars.category = (id === "appearance" ? "classic-appearance" : id)
        }
        BarStudioEditor {
            Layout.fillWidth: true
            visible: !bars.rory || (bars.shownCategory !== "main" && bars.shownCategory !== "classic")
            store: bars.store
            studio: bars.studio
            category: bars.shownCategory
            onCategoryRequested: id => bars.category = id
        }
    }
    SequentialAnimation {
        id: swap
        property real fade: 1
        NumberAnimation { target: swap; property: "fade"; from: 0; to: 1; duration: S.normal; easing.type: Easing.OutCubic }
    }
    onShownCategoryChanged: { swap.restart(); Qt.callLater(rememberCategory) }
    onMenusChanged: { if (!navReady) return; category = S.remembered(memoryKey) ?? savedCategory() ?? firstCategory; rememberCategory(); swap.restart() }
    onRoryChanged: {
        if (!navReady) { registerEditCategories(); return }     // initCategory fija la categoría
        category = S.remembered(memoryKey) ?? savedCategory() ?? firstCategory
        // Si la categoría no cambia de valor, se guarda igualmente para el nuevo destino.
        rememberCategory()
        registerEditCategories()
        swap.restart()
    }
}
