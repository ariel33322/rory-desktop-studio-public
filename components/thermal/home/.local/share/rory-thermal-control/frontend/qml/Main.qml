import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
ApplicationWindow {
    id: v
    required property var puente
    required property var taller
    required property var auto
    required property var alertas
    property int pagina: 0
    readonly property bool estrecho: width < 1080
    readonly property var d: puente.datos
    readonly property bool hayDatos: puente.error === ""
    readonly property var temps: Object.assign({}, d.temps ?? {}, d.previa?.temps ?? {})
    readonly property bool gpuReposo: d.reposo === true
    readonly property var fans: d.fans ?? ({})
    readonly property bool real: puente.origen === "real"
    readonly property string nota: real ? "lectura real" : "datos simulados"
    readonly property var eq: Object.assign({}, d.equipos ?? {}, d.previa ? { dgpu: d.previa.dgpu } : {})
    readonly property bool gpuDormida: d.dgpu === "suspended"
    // Estados de la gráfica dedicada. Se distinguen por icono, texto y color, nunca solo por color.
    readonly property var gpuFaltan: [["dgpu_junction", "punto más caliente"], ["dgpu_edge", "temperatura general"], ["dgpu_mem", "memoria"]].filter(x => !Tema.hay(temps[x[0]])).map(x => x[1])
    readonly property var gpuEstado: !hayDatos || !Tema.hay(d.dgpu) ? { id: "sin_datos", t: "Sin datos", i: "aviso", c: Tema.critico, m: "No llegan lecturas del equipo." }
        : d.dgpu === "suspended" ? { id: "suspendida", t: "Suspendida", i: "luna", c: Tema.general, m: "Está dormida para ahorrar energía. No se la despierta para medir." }
        : d.dgpu !== "active" ? { id: "sensor", t: "Sensor no disponible", i: "aviso", c: Tema.aviso, m: "La gráfica no da datos ahora mismo. Se vuelve a intentar en cada lectura." }
        : gpuFaltan.length && (!gpuReposo || d.previa) ? { id: "sensor", t: "Sensor no disponible", i: "aviso", c: Tema.aviso, m: "Sin lectura de " + gpuFaltan.join(", ") + ". Se vuelve a intentar en cada lectura." }
        : gpuReposo || eq.dgpu?.uso === 0 ? { id: "reposo", t: "En reposo", i: "pausa", c: Tema.gpu, m: d.previa ? "Encendida pero sin trabajo. Muestreo en pausa para que pueda dormirse: lo que ves es de hace " + d.previa.hace + " s." : "Encendida pero sin trabajo. Se consulta menos a menudo para que pueda dormirse." }
        : { id: "activa", t: "Activa", i: "reglas", c: Tema.bien, m: "" }
    // Avisos de temperatura: solo con lecturas reales. El motor decide; aquí solo se enseñan.
    readonly property var altas: real ? alertas.activos : ({})
    readonly property bool hayAltas: Object.keys(altas).length > 0
    readonly property bool enLimite: real && alertas.criticos.length > 0
    function elevada(k) { return Tema.hay(altas[k]) }
    function marca(k) { return real && taller.ajustes.alertas ? taller.ajustes["alerta_" + k] : null }
    function limite(k) { return real ? alertas.limites[k] : null }
    readonly property var paginas: [
        ["panel", "Panel principal", "Panel"], ["cpu", "Procesador", "Cpu"], ["gpu", "Gráfica", "Gpu"],
        ["ventilador", "Ventiladores", "Ventiladores"], ["curva", "Curvas", "Curvas"], ["perfiles", "Perfiles", "Perfiles"],
        ["reglas", "Automatizaciones", "Automatizaciones"], ["historial", "Historial", "Historial"],
        ["escudo", "Protección", "Proteccion"], ["ajustes", "Configuración", "Configuracion"]]
    // Estado general: el backend decide las alertas; la interfaz no inventa límites
    readonly property var estado: !hayDatos ? { t: "Sin datos", i: "aviso", c: Tema.critico, m: puente.error }
        : d.alerta === "thermal" ? { t: "Alerta térmica", i: "aviso", c: Tema.critico, m: "El backend informa de temperatura alta" }
        : d.alerta === "missing_sensor" ? { t: "Falta un sensor", i: "aviso", c: Tema.aviso, m: "Hay lecturas ausentes: no se tratan como cero" }
        : d.alerta ? { t: "Aviso", i: "aviso", c: Tema.aviso, m: d.alerta }
        : real && enLimite ? { t: "En el límite", i: "aviso", c: Tema.critico, m: "Una temperatura alcanzó el límite del fabricante. AMD y Dell aplican sus propias protecciones" }
        : real && hayAltas ? { t: "Temperatura elevada", i: "aviso", c: Tema.aviso, m: Object.values(altas).join(". ") }
        : real && !taller.ajustes.alertas ? { t: "Avisos apagados", i: "bien", c: Tema.secundario, m: "Los sensores responden, pero apagaste los avisos de temperatura" }
        : real ? { t: "Temperatura normal", i: "bien", c: Tema.bien, m: "Todo está por debajo de los avisos que elegiste" }
        : { t: "Sin alertas", i: "bien", c: Tema.bien, m: "El backend no informa de problemas" }
    width: Math.min(1360, Screen.desktopAvailableWidth || 1360); height: Math.min(860, Screen.desktopAvailableHeight || 860)
    minimumWidth: 720; minimumHeight: 520
    visible: true
    title: "Rory Thermal Control"
    color: Tema.fondo
    font.family: "Noto Sans"
    Binding { target: Tema; property: "acentoId"; value: v.taller.ajustes.acento }
    Binding { target: Tema; property: "animaciones"; value: v.taller.ajustes.animaciones }
    Binding { target: Tema; property: "fahrenheit"; value: v.taller.ajustes.unidad === "F" }
    Binding { target: Tema; property: "compacto"; value: v.taller.ajustes.compacto }
    Connections { target: v.taller; function onAviso(t, bien) { toast.muestra(t, bien) } }
    Component.onCompleted: if (taller.avisoInicial) toast.muestra(taller.avisoInicial, false)
    Shortcut { sequence: "Ctrl+Z"; onActivated: v.taller.deshacer() }
    Repeater {
        model: 9
        Item { required property int index; Shortcut { sequence: "Alt+" + (index + 1); onActivated: v.pagina = index } }
    }

    // Los globos de ayuda siguen el tema en vez de salir claros
    palette.toolTipBase: Tema.elevada; palette.toolTipText: Tema.texto; palette.dark: Tema.bordeControl
    // Marco de los paneles del escritorio: degradado, borde doble y filigrana en las esquinas
    Rectangle {
        visible: Tema.gotico
        anchors.fill: parent; border.color: Tema.marco
        gradient: Gradient {
            GradientStop { position: 0; color: Tema.fondoAlto }
            GradientStop { position: .5; color: Tema.fondo }
            GradientStop { position: 1; color: Tema.fondoAlto }
        }
        Rectangle { anchors.fill: parent; anchors.margins: 4; radius: 9; color: "transparent"; border.color: Tema.bordeInterior }
        Repeater {
            model: 2
            Image {
                required property int index
                source: "filigrana.svg"; sourceSize: Qt.size(76, 96); width: 38; height: 48
                x: parent.width - width - 2; y: index ? parent.height - height - 2 : 2
                mirror: true; mirrorVertically: index === 1
            }
        }
    }
    RowLayout {
        anchors.fill: parent; anchors.margins: Tema.gotico ? 12 : 0; spacing: 0
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: v.estrecho ? 64 : 232
            Behavior on Layout.preferredWidth { NumberAnimation { duration: Tema.ms(200); easing.type: Easing.OutCubic } }
            color: Tema.lateral; clip: true
            radius: Tema.gotico ? Tema.radioTarjeta : 0; border.width: Tema.gotico ? 1 : 0; border.color: Tema.borde
            Rectangle { visible: Tema.gotico; anchors.fill: parent; anchors.margins: 4; radius: 11; color: "transparent"; border.color: Qt.alpha(Tema.bordeInterior, .6) }
            Rectangle { visible: !Tema.gotico; anchors.right: parent.right; width: 1; height: parent.height; color: Tema.borde }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 12; spacing: 3
                RowLayout {
                    Layout.bottomMargin: 16; Layout.topMargin: 6; spacing: 11
                    Image { source: Tema.gotico ? "rosa.svg" : "icono.svg"; sourceSize: Qt.size(80, 80); Layout.preferredWidth: 40; Layout.preferredHeight: 40 }
                    ColumnLayout {
                        visible: !v.estrecho; spacing: 0
                        Text { text: "Rory"; color: Tema.texto; font.family: Tema.letraTitulo; font.pixelSize: Tema.gotico ? 22 : 18; font.weight: Font.Bold }
                        Text { text: "Thermal Control"; color: Tema.secundario; font.pixelSize: 12 }
                    }
                }
                Repeater {
                    model: v.paginas
                    AbstractButton {
                        id: nav
                        required property var modelData
                        required property int index
                        readonly property bool aqui: v.pagina === index
                        Layout.fillWidth: true
                        implicitHeight: v.height < 640 ? 34 : 40
                        hoverEnabled: true
                        text: modelData[1]
                        onClicked: v.pagina = index
                        ToolTip.visible: v.estrecho && hovered; ToolTip.text: text
                        contentItem: Item {
                            Icono { nombre: nav.modelData[0]; x: 10; width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter; color: nav.aqui ? Tema.realce : Tema.secundario }
                            Text { visible: !v.estrecho; x: 42; anchors.verticalCenter: parent.verticalCenter; text: nav.text; color: nav.aqui ? Tema.texto : Tema.secundario; font.pixelSize: 14; font.weight: nav.aqui ? Font.DemiBold : Font.Normal }
                        }
                        background: Corte { corte: 8; radio: 10; doble: false; relleno: nav.aqui ? Tema.elegida : nav.hovered ? Tema.elevada : "transparent"; trazo: nav.visualFocus ? Tema.texto : nav.aqui ? Tema.acento : "transparent" }
                    }
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    spacing: 8; Layout.leftMargin: 10; Layout.bottomMargin: 6
                    Icono { nombre: "candado"; color: Tema.aviso; width: 18; height: 18 }
                    Text { visible: !v.estrecho; text: "Refuerzo directo en pausa"; color: Tema.secundario; font.pixelSize: 12 }
                }
            }
        }
        ColumnLayout {
            spacing: 0
            RowLayout {
                Layout.fillWidth: true; Layout.margins: 20; Layout.bottomMargin: 14; spacing: 10
                Text { text: v.paginas[v.pagina][1]; color: Tema.texto; font.family: Tema.letraTitulo; font.pixelSize: Tema.gotico ? 28 : 24; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                Etiqueta { texto: v.estado.t; icono: v.estado.i; tono: v.estado.c; Accessible.name: v.estado.t + ". " + v.estado.m }
                Etiqueta { texto: v.real ? "LECTURA REAL" : "SIMULACIÓN"; tono: v.real ? Tema.gpu : Tema.realce }
                Lista {
                    id: esc
                    implicitWidth: 184
                    Accessible.name: "Origen de los datos"
                    textRole: "n"; valueRole: "id"
                    model: [{ id: "real", n: "Este equipo" }, { id: "idle", n: "Simular reposo" }, { id: "load", n: "Simular carga" }, { id: "hot", n: "Simular calor" }, { id: "lost", n: "Simular sensor roto" }]
                    currentIndex: model.findIndex(x => x.id === (v.real ? "real" : v.puente.escenario))
                    onActivated: v.puente.elegir(currentValue)
                }
            }
            // Regla con la cresta floral en el centro y filigrana en los extremos, como la de los paneles del escritorio
            Item {
                visible: Tema.gotico
                Layout.fillWidth: true; Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 12
                implicitHeight: 28
                Rectangle { y: 14; width: (parent.width - cresta.width) / 2 + 4; height: 1; color: Tema.borde }
                Rectangle { y: 14; anchors.right: parent.right; width: (parent.width - cresta.width) / 2 + 4; height: 1; color: Tema.borde }
                Image { id: cresta; source: "cresta.svg"; sourceSize: Qt.size(444, 56); width: 222; height: 28; anchors.centerIn: parent }
                Image { source: "filigrana.svg"; sourceSize: Qt.size(48, 60); width: 24; height: 30; y: 10 }
                Image { source: "filigrana.svg"; sourceSize: Qt.size(48, 60); width: 24; height: 30; y: 10; anchors.right: parent.right; mirror: true }
            }
            Rectangle {
                visible: !v.hayDatos
                Layout.fillWidth: true; Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 12
                implicitHeight: 40; radius: Tema.radio; color: Qt.alpha(Tema.critico, .12); border.color: Tema.critico
                Text { anchors.fill: parent; anchors.margins: 11; text: "Datos no disponibles: " + v.puente.error + ". Se reintenta sola."; color: Tema.texto; font.pixelSize: 13; elide: Text.ElideRight }
            }
            Rectangle {
                visible: v.hayDatos && v.hayAltas
                readonly property color tono: v.enLimite ? Tema.critico : Tema.aviso
                Layout.fillWidth: true; Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 12
                implicitHeight: avisos.implicitHeight + 20; radius: Tema.radio; color: Qt.alpha(tono, .12); border.color: tono
                Icono { id: ia; nombre: "aviso"; color: parent.tono; width: 18; height: 18; x: 11; anchors.verticalCenter: parent.verticalCenter }
                Text { id: avisos; anchors.left: ia.right; anchors.right: parent.right; anchors.margins: 11; anchors.verticalCenter: parent.verticalCenter; text: Object.values(v.altas).join("\n"); color: Tema.texto; font.pixelSize: 13; wrapMode: Text.WordWrap }
            }
            Flickable {
                id: hoja
                Layout.fillWidth: true; Layout.fillHeight: true
                contentWidth: width; contentHeight: carga.implicitHeight + 24; clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: hoja.contentHeight > hoja.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff; contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Tema.borde } }
                Loader {
                    id: carga
                    x: 20; width: hoja.width - 40
                    source: "Pagina" + v.paginas[v.pagina][2] + ".qml"
                    onLoaded: { hoja.contentY = 0; entra.restart() }
                    ParallelAnimation {
                        id: entra
                        NumberAnimation { target: carga; property: "opacity"; from: Tema.animaciones ? 0 : 1; to: 1; duration: Tema.ms(180) }
                        NumberAnimation { target: carga; property: "y"; from: Tema.animaciones ? 10 : 0; to: 0; duration: Tema.ms(220); easing.type: Easing.OutCubic }
                    }
                }
            }
        }
    }
    Rectangle {
        id: toast
        function muestra(t, bien) { txt.text = t; bueno = bien; opacity = 1; reloj.restart() }
        property bool bueno: true
        z: 10; opacity: 0; visible: opacity > 0
        anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24
        width: Math.min(tf.implicitWidth + 28, parent.width - 60); height: 42; radius: Tema.radio
        color: Tema.elevada; border.color: bueno ? Tema.bien : Tema.critico
        Behavior on opacity { NumberAnimation { duration: Tema.ms(160) } }
        Row {
            id: tf; anchors.centerIn: parent; spacing: 9
            Icono { nombre: toast.bueno ? "bien" : "aviso"; color: toast.bueno ? Tema.bien : Tema.critico; width: 18; height: 18; anchors.verticalCenter: parent.verticalCenter }
            Text { id: txt; color: Tema.texto; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
        }
        Timer { id: reloj; interval: 4500; onTriggered: toast.opacity = 0 }
    }
}
