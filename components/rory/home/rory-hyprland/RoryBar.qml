pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Wayland
import "RoryTheme.js" as Theme
import "SakuraDecoration.js" as Sakura
import "RoryBarStyle.js" as Style
import "BarPanelOwnership.js" as PanelOwnership
import "decor"
import "edit"

PanelWindow {
    id: bar
    required property ShellScreen modelData
    required property SystemState services
    required property WallpaperSettings wallpaperSettings
    property string theme:"crimson"
    property var sakuraConfig:Sakura.defaults()
    property var sakuraStudio:null
    // Customization from Studio › Barras (defaults reproduce the original bar).
    property var style:Style.defaults()
    property var coverage:null
    readonly property var customColors:style.colors?.[theme] ?? ({})
    function paint(key,original,pink) {return customColors[key] || Theme.tone(theme,original,pink)}
    function ms(value) {return style.animate ? Math.round(value/Math.max(.1,style.speed)) : 0}
    readonly property int easeOut:({cubic:Easing.OutCubic,quint:Easing.OutQuint,sine:Easing.OutSine,back:Easing.OutBack,linear:Easing.Linear})[style.easing] ?? Easing.OutCubic
    readonly property int easeIn:({cubic:Easing.InCubic,quint:Easing.InQuint,sine:Easing.InSine,back:Easing.InBack,linear:Easing.Linear})[style.easing] ?? Easing.InCubic
    readonly property var backgroundStops:Style.stops(theme,customColors.background ?? "",style.opacity)
    // Always visible (autohide off), unless a fullscreen or maximized window covers the output.
    readonly property bool pinned:!style.autohide && !(style.hideFullscreen && !!coverage && coverage.isCovered(modelData?.name ?? "","rorybar"))
    // Studio keeps the bar shown while it is being edited on this output.
    readonly property bool previewing:(!!sakuraStudio?.roryBarPreview || sakuraStudio?.decorPreview==="rorybar") && sakuraStudio.targetScreen===modelData
    readonly property var registeredPanel: services.panelOwner
    readonly property bool registeredPanelOpen: PanelOwnership.belongsToMainBar(registeredPanel?.visible, registeredPanel?.sourceOutput, registeredPanel?.sourceMainBar, modelData)
    readonly property bool internalPanelOpen: controls.visible || registeredPanelOpen
    readonly property bool holdOpen:pinned || previewing || deskHere || internalPanelOpen
    onHoldOpenChanged:holdOpen ? showBar(false) : scheduleHide()
    onRegisteredPanelOpenChanged: registeredPanelOpen ? showBar(false) : scheduleHide()
    Connections {
        target: bar.registeredPanel
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (PanelOwnership.belongsToMainBar(bar.registeredPanel?.visible, bar.registeredPanel?.sourceOutput, bar.registeredPanel?.sourceMainBar, bar.modelData)) bar.showBar(false)
            else bar.scheduleHide()
        }
    }
    Component.onCompleted:{ if(holdOpen)showBar(false); if(deskHere)EditBus.register(deskAdapter) }
    // Rory Bar Studio · edición común sobre el escritorio. Con otro editor abierto
    // (reloj, monitor, barras…), RoryBar se mantiene visible y un clic sobre ella o
    // sobre una de sus partes abre la barra principal en Rory Bar Studio con esa
    // parte seleccionada (ningún indicador ejecuta su acción mientras tanto). Sus
    // partes también sirven de referencia para las guías y el ajuste magnético.
    readonly property bool deskHere: EditBus.editing && EditBus.sameScreen(EditBus.screen, modelData)
    onDeskHereChanged: if (deskHere) EditBus.register(deskAdapter); else EditBus.unregister(deskAdapter)
    readonly property var deskParts: ({workspaces: workspaceStrip, separator: workspaceSeparator, windowIcon: activeIcon, title: windowTitle,
        ornament: identity, network: networkButton, bluetooth: bluetoothButton, audio: audioButton, battery: batteryButton,
        notifications: notificationButton, assistant: roryButton, updates: updatesButton, statusSeparator: statusSeparator, clock: clockBox, power: powerButton})
    function deskRect(item) { const p = item.mapToItem(bar.contentItem, 0, 0); return {x: p.x, y: p.y, w: item.width, h: item.height} }
    function deskPartAt(x, y) {
        for (const part in deskParts) {
            const it = deskParts[part]
            if (!it || !it.visible || it.opacity <= 0 || it.width <= 0) continue
            const p = it.mapFromItem(bar.contentItem, x, y)
            if (p.x >= 0 && p.y >= 0 && p.x <= it.width && p.y <= it.height) return "rorybar-" + part
        }
        return "rorybar"
    }
    QtObject {
        id: deskAdapter
        readonly property string component: "mainbar"
        readonly property var screen: bar.modelData
        readonly property bool current: true
        function editItems() {
            if (!bar.visible || bar.bodyProgress <= 0) return []
            const f = bar.deskRect(frame)
            const out = [{key: "mainbar:rorybar", component: "mainbar", id: "rorybar", name: "Barra principal (RoryBar)", x: f.x, y: f.y, w: f.w, h: f.h, locked: false, hidden: false}]
            for (const part in bar.deskParts) {
                const it = bar.deskParts[part]
                if (!it || !it.visible || it.opacity <= 0 || it.width <= 0) continue
                const r = bar.deskRect(it)
                out.push({key: "mainbar:rorybar-" + part, component: "mainbar", id: "rorybar-" + part, name: part, x: r.x, y: r.y, w: r.w, h: r.h, locked: false, hidden: false})
            }
            return out
        }
        function selectIds(ids, additive) { if (EditBus.barStore) EditBus.barStore.select("rorybar", ids) }
        function selectedIds() { const s = EditBus.barStore; return s && s.bar && s.bar.main ? s.selection.slice() : [] }
        function canDo(action, ids) { return false }
    }
    // Positions of the status items following style.order. Items keep their
    // parent (reparenting would drop the Canvas texture of hidden glyphs).
    readonly property real statusSpacing:narrow ? Math.round(style.statusSpacing * 3 / 8) : style.statusSpacing
    readonly property var statusLayout: {
        const items={network:networkButton,bluetooth:bluetoothButton,audio:audioButton,battery:batteryButton,
            notifications:notificationButton,clock:clockBox,power:powerButton}
        const order=(style.order ?? Style.statusModules).filter(id=>items[id])
        for(const id of Style.statusModules) if(!order.includes(id))order.push(id)
        // Icono permanente de Rory Assistant: siempre junto a la campana (fuera del orden configurable de módulos)
        items.rory=roryButton
        order.splice(order.indexOf("notifications")+1,0,"rory")
        // Rory Update Center (opcional): justo antes de la campana
        items.aiMonitor=aiButton
        order.splice(order.indexOf("notifications"),0,"aiMonitor")
        items.updates=updatesButton
        order.splice(order.indexOf("notifications"),0,"updates")
        const clockAt=order.indexOf("clock")
        order.splice(clockAt>0 ? clockAt : 1,0,"separator")
        items.separator=statusSeparator
        const positions={}
        let x=0, height=0
        for(const id of order) {
            const item=items[id]
            positions[id]=x
            if(!item.visible)continue
            x+=item.width+statusSpacing
            height=Math.max(height,item.height)
        }
        return {positions:positions,width:Math.max(0,x-statusSpacing),height:height}
    }
    // Staggered entrance of the status icons, measured in milliseconds.
    property real iconWave:1e6
    readonly property int iconDuration:ms(220)
    function appearAt(slot) {
        if(style.icons==="none" || iconDuration<=0)return 1
        return Math.max(0,Math.min(1,(iconWave-slot*style.iconStagger)/iconDuration))
    }
    function slotOf(id) {return Math.max(0,(style.order ?? Style.statusModules).indexOf(id))}
    NumberAnimation {id:iconIntro;target:bar;property:"iconWave";from:0;to:bar.iconDuration+bar.style.iconStagger*8;duration:bar.iconDuration+bar.style.iconStagger*8}
    function replayIcons() {
        if(style.icons==="none" || iconDuration<=0){iconWave=1e6;return}
        iconWave=0
        iconIntro.restart()
    }
    // Studio › Barras › "Probar animación".
    function replayReveal() {
        if(controls.visible)closePanel()
        reveal.stop();conceal.stop();hideDelay.stop()
        sakuraMotion.stop()
        bodyProgress=0;gardenProgress=0;requestedVisible=false
        replayTimer.restart()
    }
    Timer {id:replayTimer;interval:180;onTriggered:{bar.showBar();bar.scheduleHide()}}
    Connections {
        target:bar.sakuraStudio
        ignoreUnknownSignals:true
        function onRoryBarReplayRequested(output) {if(output===bar.modelData)bar.replayReveal()}
    }
    Connections {
        target:bar.monitor
        ignoreUnknownSignals:true
        function onActiveWorkspaceChanged() {
            if(!bar.style.flashOnWorkspace || bar.holdOpen || bar.pointerInBar)return
            bar.showBar(false)
            previewHold.interval=1100
            previewHold.restart()
        }
    }
    property var notificationOptions: null
    property var notificationSource: null
    readonly property bool notificationPage: activePage === "notifications"
    onNotificationOptionsChanged: if (notificationPage && !(notificationOptions?.showIcon ?? true)) closePanel()
    Connections {
        target: bar.notificationOptions
        function onShowIconChanged() { if (!bar.notificationOptions.showIcon && bar.notificationPage) bar.closePanel() }
    }
    readonly property bool useSakura:theme==="sakura" && sakuraConfig.enabled
    readonly property real branchGrowth:requestedVisible
        ? (sakuraConfig.animation ? Math.min(sakuraMotion.unfold,Math.max(bodyProgress*.34,gardenProgress)) : Number(bodyProgress>0))
        : gardenProgress
    onUseSakuraChanged: if(!useSakura)sakuraMotion?.stop()
    onSakuraConfigChanged:if(!sakuraConfig.animation)sakuraMotion?.stop()
    Connections {
        target:bar.sakuraStudio
        function onSakuraPreviewRequested(output) {
            if(output===bar.modelData && bar.useSakura)bar.previewSakura()
        }
    }
    function previewSakura() {
        showBar(false)
        sakuraMotion.start()
        previewHold.interval=sakuraConfig.animation ? 1000+sakuraConfig.fall : 950
        previewHold.restart()
    }
    function petalOrigins() {
        const points=[]
        for(let index=0;index<10;index++) {
            for(const [branch,side] of [[leftSakura,-1],[rightSakura,1]]) {
                const point=branch.spawningPoint(index)
                const origin=branch.mapToItem(bar.contentItem,point.x,point.y)
                points.push({x:origin.x,y:origin.y,side:side})
            }
        }
        return points
    }
    function branchScale(item,drop) {
        const room=Math.max(0,decorationHeight-drop)
        return Math.max(0,Math.min(narrow ? .71*sakuraConfig.size : .88*sakuraConfig.size,
            width*.46/item.width,room/item.height))
    }
    // Performance profiles may lower the number of falling petals at runtime;
    // the saved Sakura settings are never modified.
    readonly property var effectiveSakura: DecorBus.perf.legacyPetals >= 1 && !DecorBus.perf.pauseAll ? sakuraConfig
        : Object.assign({},sakuraConfig,{count:Math.round(sakuraConfig.count*DecorBus.perf.legacyPetals),
            animation:sakuraConfig.animation && !DecorBus.perf.pauseAll})
    SakuraMotion {id:sakuraMotion;config:bar.effectiveSakura;origins:()=>bar.petalOrigins()}
    Loader {
        active:bar.useSakura && sakuraMotion.particles.length>0
        Component.onCompleted:setSource("SakuraPetalLayer.qml",{output:Qt.binding(()=>bar.modelData),motion:sakuraMotion,
            intensity:Qt.binding(()=>bar.sakuraConfig.intensity ?? 1)})
    }
    Timer {id:previewHold;onTriggered:bar.scheduleHide()}
    function tone(original,pink) {return Theme.tone(theme,original,pink)}
    property CrimsonCoordinator crimson: null
    property var crimsonConfig: null
    readonly property var crimsonOutput: modelData
    readonly property real crimsonAnchorY: Math.max(0,frame.y+frame.height)
    readonly property real crimsonRightInset: frame.x
    readonly property bool crimsonOnOutput: !!crimson?.visible && crimson.output===modelData
    onCrimsonOnOutputChanged: if(crimsonOnOutput)showBar(false);else scheduleHide()
    onCrimsonConfigChanged: if(!crimsonConfig?.enabled)crimson?.release(bar)
    Component.onDestruction: { EditBus.unregister(deskAdapter); crimson?.release(bar) }
    function openCrimson() {
        if(!crimsonConfig?.enabled || !crimson)return
        if(crimsonOnOutput)crimson.close()
        else crimson.openFor(bar)
    }


    function openCrimsonDetail(page) {
        const indicators={network:networkButton,bluetooth:bluetoothButton,audio:audioButton,battery:batteryButton}
        if(indicators[page])showPage(page,indicators[page])
    }

    screen: modelData
    anchors { top: true; left: true; right: true }
    implicitHeight: bodyHeight + 12 + decorationHeight
    exclusiveZone: pinned && style.reserveSpace ? bodyHeight + 14 : 0
    color: "transparent"
    WlrLayershell.namespace: "rory-bar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: controls.visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: Region {
        width: bar.width
        height: bar.style.sensor
        Region {
            x: frame.x
            y: 0
            width: frame.width
            height: Math.max(0, Math.ceil(frame.y + frame.height))
        }
    }

    readonly property int bodyHeight: narrow ? style.height - 4 : style.height
    readonly property real sideMargin: narrow ? Math.round(style.sideMargin * 14 / 24) : style.sideMargin
    readonly property real contentPadding: narrow ? Math.round(style.padding * 30 / 42) : style.padding
    readonly property real vineScale: narrow ? 0.55 : 0.72
    readonly property int decorationHeight: Math.ceil(182 * vineScale)
    property real bodyProgress: 0
    property real gardenProgress: 0
    property bool requestedVisible: false
    readonly property bool pointerInBar: edgeHover.hovered || bodyHover.hovered
        || [networkButton, bluetoothButton, audioButton, batteryButton, notificationButton, roryButton, aiButton, updatesButton, powerButton]
            .some(button => button.hovered || button.pressed)

    onPointerInBarChanged: {
        if (pointerInBar) {
            if (requestedVisible || style.revealDelay <= 0) showBar()
            else revealDelay.restart()
        } else {
            revealDelay.stop()
            scheduleHide()
        }
    }
    Timer { id: revealDelay; interval: bar.style.revealDelay; onTriggered: if (bar.pointerInBar) bar.showBar() }

    function showBar(animate) {
        hideDelay.stop()
        if (requestedVisible && !conceal.running) return
        const fromHidden=bodyProgress<=.001
        requestedVisible = true
        conceal.stop()
        reveal.restart()
        if(fromHidden && animate!==false)replayIcons()
        if(useSakura && fromHidden && animate!==false)sakuraMotion.start()
    }

    function scheduleHide() {
        if (!pointerInBar && !internalPanelOpen && !crimsonOnOutput && !previewHold.running && !holdOpen) hideDelay.restart()
        else hideDelay.stop()
    }

    function hideBar() {
        if (internalPanelOpen || crimsonOnOutput || previewHold.running || holdOpen) return
        sakuraMotion.stop()
        requestedVisible = false
        reveal.stop()
        conceal.restart()
    }

    HoverHandler {
        id: edgeHover
        parent: edgeSensor
        blocking: false
    }

    Item {
        id: edgeSensor
        width: bar.width
        height: bar.style.sensor
    }

    Timer {
        id: hideDelay
        interval: bar.style.hideDelay
        onTriggered: {
            if (!bar.pointerInBar && !bar.internalPanelOpen && !bar.crimsonOnOutput && !bar.holdOpen) bar.hideBar()
        }
    }

    ParallelAnimation {
        id: reveal
        NumberAnimation {
            target: bar
            property: "bodyProgress"
            to: 1
            duration: bar.ms(bar.style.openMs)
            easing.type: bar.easeOut
        }
        SequentialAnimation {
            PauseAnimation { duration: bar.ms(85) }
            NumberAnimation {
                target: bar
                property: "gardenProgress"
                to: 1
                duration: bar.style.ornamentGrowth ? bar.ms(bar.style.ornamentMs) : 0
                easing.type: Easing.InOutSine
            }
        }
    }

    SequentialAnimation {
        id: conceal
        NumberAnimation {
            target: bar
            property: "gardenProgress"
            to: 0
            duration: bar.style.ornamentGrowth ? bar.ms(bar.style.ornamentMs * 250 / 390) : 0
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: bar
            property: "bodyProgress"
            to: 0
            duration: bar.ms(bar.style.closeMs)
            easing.type: bar.easeIn
        }
    }

    readonly property var monitor: Hyprland.monitorFor(modelData)
    readonly property var workspaces: Hyprland.workspaces.values
        .filter(workspace => workspace.id > 0 && monitor && workspace.monitor?.id === monitor.id)
        .sort((a, b) => a.id - b.id)
    readonly property bool narrow: width < 850
    readonly property var activeWindow: monitor === Hyprland.focusedMonitor ? Hyprland.activeToplevel : null
    readonly property bool networkConnected: services.interfaces.some(device => device.connected)
    readonly property bool wiredConnection: services.interfaces.some(device => device.connected && device.type === DeviceType.Wired)
    readonly property string windowIcon: {
        const info = activeWindow?.lastIpcObject
        const appId = activeWindow?.wayland?.appId || info?.class || info?.initialClass
        const icon = appId ? DesktopEntries.heuristicLookup(appId)?.icon || appId : ""
        if (icon.startsWith("/")) return "file://" + icon.split("/").map(encodeURIComponent).join("/")
        return Quickshell.iconPath(icon, true) || Quickshell.iconPath("application-x-executable", true)
    }
    readonly property var locale: Qt.locale("es_MX")
    property string activePage: ""
    property Item popupAnchor: null

    function showPage(page, item) {
        crimson?.close()
        if (services.panelOwner && services.panelOwner !== bar) services.panelOwner.closePanel()
        services.panelOwner = bar
        if (controls.visible && !panelClose.running && activePage === page) {
            closePanel()
            return
        }
        showBar()
        popupAnchor = item
        activePage = page
        panelClose.stop()
        if (!controls.visible) { controls.visible = true; panelProgress = 0 }
        panelOpen.restart()
        Qt.callLater(() => { if (controls.backingWindowVisible) { panelGrab.active = true; panelFocus.forceActiveFocus() } })
    }

    Rectangle {
        id: frame
        x: Math.min(bar.sideMargin, Math.max(0, (bar.width - 240) / 2))
        y: 10 - (height + 14) * bar.style.offset * (1 - bar.bodyProgress)
        width: bar.width - 2 * x
        height: bar.bodyHeight
        visible: bar.bodyProgress > 0
        opacity: 1 - bar.style.fade * (1 - bar.bodyProgress)

        HoverHandler {
            id: bodyHover
            margin: bar.style.keepMargin
            blocking: false
            enabled: bar.bodyProgress > 0
        }
        // Studio › Decoraciones: layers behind the bar content.
        DecorHost {
            id: decorBack
            anchors.fill: parent
            component: "rorybar"
            placement: "back"
            theme: bar.theme
            open: bar.requestedVisible
            panelPulse: bar.panelProgress
        }
        radius: bar.style.radius
        border.width: bar.style.borderWidth
        border.color: bar.paint("border","#b1162e","#FF5B9A")
        gradient: Gradient {
            GradientStop { position: 0; color: bar.backgroundStops[0] }
            GradientStop { position: 0.5; color: bar.backgroundStops[1] }
            GradientStop { position: 1; color: bar.backgroundStops[2] }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: Math.max(0, bar.style.radius - 3)
            color: "transparent"
            visible: bar.style.innerBorder
            border.color: bar.paint("innerBorder","#810f25","#F02F7E")
        }

        Image {
            visible: bar.style.corners
            opacity: bar.style.ornaments
            x: -12
            y: -6
            height: parent.height + 12
            width: height * 86 / 108
            source: Theme.art(bar.theme,"floral-corner")
            enabled: false
        }

        Image {
            anchors.right: parent.right
            anchors.rightMargin: -12
            y: -6
            height: parent.height + 12
            width: height * 86 / 108
            source: Theme.art(bar.theme,"floral-corner")
            mirror: true
            visible: bar.style.corners
            opacity: bar.style.ornaments
            enabled: false
        }

        Item {
            anchors.fill: parent
            anchors.leftMargin: bar.contentPadding
            anchors.rightMargin: anchors.leftMargin
            enabled: bar.bodyProgress >= 0.99 && bar.requestedVisible

            RowLayout {
                anchors.left: parent.left
                anchors.right: identity.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 9

                Rectangle {
                    visible: bar.services.screenRecording
                    implicitWidth: 48
                    implicitHeight: 20
                    radius: 10
                    color: "#a10b30"
                    Accessible.name: "Grabando pantalla"
                    Text {
                        anchors.centerIn: parent
                        text: "● REC"
                        color: "white"
                        font.pixelSize: 11
                        font.bold: true
                    }
                }
                Flickable {
                    id: workspaceStrip
                    visible: bar.style.showWorkspaces
                    Layout.preferredWidth: Math.min(parent.width, workspaceRow.width)
                    Layout.maximumWidth: Math.max(50, Math.min(280, bar.width * 0.24))
                    Layout.minimumWidth: Math.min(workspaceRow.width, 44)
                    Layout.preferredHeight: bar.style.workspaceSize
                    contentWidth: workspaceRow.width
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentWidth > width
                    clip: true

                    Row {
                        id: workspaceRow
                        spacing: bar.style.workspaceSpacing
                        Repeater {
                            model: bar.workspaces
                            RoryButton {
                                theme:bar.theme
                                required property var modelData
                                text: modelData.name
                                workspaceStyle: true
                                height: bar.style.workspaceSize
                                width: Math.max(implicitWidth, bar.style.workspaceSize + 8)
                                textSize: bar.style.workspaceText
                                hoverFill: bar.paint("hover","#34212a","#422238")
                                workspaceSelectedFill: bar.paint("selected","#a4142a","#9D215B")
                                accentBorder: bar.paint("selectedBorder","#ba4255","#FF5B9A")
                                colorMs: bar.style.hoverAnimation ? bar.style.hoverMs : 0
                                hoverScale: bar.style.hoverScale
                                selected: modelData.active
                                hint: "Espacio " + modelData.name
                                ink: modelData.urgent ? bar.tone("#ff94ab","#FF9DC3") : bar.paint("text","#f4e8eb","#F7C7DA")
                                onClicked: modelData.activate()
                            }
                        }
                    }
                }

                Rectangle {
                    id: workspaceSeparator
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 18
                    visible: bar.style.showSeparators && bar.style.showWorkspaces && bar.workspaces.length > 0 && bar.width >= 560
                    color: bar.tone("#532332","#873556")
                }

                Image {
                    id: activeIcon
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    visible: bar.style.showWindowIcon && !!bar.activeWindow && bar.width >= 560 && status === Image.Ready
                    source: bar.activeWindow ? bar.windowIcon : ""
                    sourceSize.width: 24
                    sourceSize.height: 24
                    fillMode: Image.PreserveAspectFit
                }

                Text {
                    id: windowTitle
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    opacity: bar.style.showWindowTitle ? 1 : 0
                    text: !bar.monitor?.activeWorkspace && !bar.workspaces.length ? "Espacios no disponibles"
                        : bar.activeWindow?.title || "Escritorio"
                    color: bar.activeWindow ? bar.paint("text","#f4edef","#F7C7DA") : bar.tone("#a9949c","#C694AF")
                    textFormat: Text.PlainText
                    font.pixelSize: bar.style.titleSize
                    elide: Text.ElideRight
                }
            }

            Image {
                id: identity
                objectName:"roryBarOrnament"
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(0, Math.min(600, parent.width * 0.40,
                    parent.width - 2 * (statusRow.width + 12)))
                height: width * 126 / 1000
                y: (frame.height - height) / 2 + (bar.narrow ? 3 : 7)
                source: Theme.art(bar.theme,"floral-center")
                fillMode: Image.PreserveAspectFit
                sourceSize.width: Math.max(1, Math.ceil(width))
                visible: bar.style.showOrnament && width >= 54
                opacity: bar.style.ornaments
                enabled: false
            }

            Item {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: statusRow.width
                height: statusRow.height

                MouseArea {
                    readonly property var span: {
                        const items=[networkButton,bluetoothButton,audioButton]
                            .filter(item=>item.visible && ["auto","center"].includes(bar.style.actions[item.page]))
                        if(!items.length)return Qt.rect(0,0,0,0)
                        const left=Math.min(...items.map(item=>item.x)), right=Math.max(...items.map(item=>item.x+item.width))
                        return Qt.rect(left,0,right-left,0)
                    }
                    x:statusRow.x+span.x
                    y:statusRow.y
                    width:span.width
                    height:statusRow.height
                    enabled:span.width>0 && !!bar.crimsonConfig?.enabled && !!bar.crimson && !bar.crimsonOnOutput
                    acceptedButtons:Qt.LeftButton
                    onClicked:bar.openCrimson()
                }

                Item {
                    id: statusRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: bar.statusLayout.width
                    height: bar.statusLayout.height

                    component StatusButton: RoryButton {
                        id: statusButton
                        required property string module
                        readonly property real appear: bar.appearAt(bar.slotOf(module))
                        theme:bar.theme
                        flat: true
                        x: bar.statusLayout.positions[module] ?? 0
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: bar.style.buttonSize
                        implicitHeight: Math.max(32, bar.style.iconSize + 11)
                        glyphSize: bar.style.iconSize
                        glyphInk: glyphOff ? bar.tone("#88606b","#97637F") : bar.paint("icon","#ff6676","#FF9DC3")
                        hoverFill: bar.paint("hover","#34212a","#422238")
                        selectedFill: bar.paint("selected","#421725","#5A2142")
                        accentBorder: bar.paint("selectedBorder","#ba4255","#FF5B9A")
                        colorMs: bar.style.hoverAnimation ? bar.style.hoverMs : 0
                        hoverScale: bar.style.hoverScale
                        opacity: appear
                        transform: [
                            Translate { y: bar.style.icons === "rise" ? (1 - statusButton.appear) * 8 : 0 },
                            Scale {
                                origin.x: statusButton.width / 2; origin.y: statusButton.height / 2
                                xScale: bar.style.icons === "pop" ? .55 + .45 * statusButton.appear : 1
                                yScale: xScale
                            }
                        ]
                        onClicked: bar.activate(module, statusButton)
                        onHoveredChanged: bar.hoverIntent(statusButton, hovered)
                    }

                    component SystemIndicator: StatusButton {
                        required property string page
                        module: page
                        opacity:(bar.crimsonOnOutput ? 0 : 1) * appear
                        enabled:!bar.crimsonOnOutput
                    }

                    SystemIndicator {
                        id: networkButton
                        page:"network"
                        visible: bar.style.showNetwork
                        glyph: bar.wiredConnection ? "ethernet" : "network"
                        glyphOff: !bar.networkConnected
                        hint: "Red: " + bar.services.networkLabel + (bar.crimsonConfig?.enabled ? " · Clic: Centro de control" : "")
                        selected: controls.visible && bar.activePage === "network"
                    }

                    SystemIndicator {
                        id: bluetoothButton
                        page:"bluetooth"
                        visible: bar.style.showBluetooth
                        glyph: "bluetooth"
                        glyphOff: !bar.services.adapter?.enabled
                        glyphInk: glyphOff ? bar.tone("#88606b","#97637F") : bar.customColors.icon
                            ? bar.customColors.icon
                            : bar.services.bluetoothConnections.length ? bar.tone("#f0788b","#FF5B9A") : bar.tone("#e44e62","#F02F7E")
                        hint: bar.services.bluetoothLabel + (bar.crimsonConfig?.enabled ? " · Clic: Centro de control" : "")
                        selected: controls.visible && bar.activePage === "bluetooth"
                    }

                    SystemIndicator {
                        id: audioButton
                        page:"audio"
                        visible: bar.style.showAudio
                        objectName:"roryBarAudioIndicator"
                        WheelHandler {
                            enabled: bar.style.audioWheel && !!bar.services.audio
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const audio = bar.services.audio
                                if (audio && event.angleDelta.y !== 0)
                                    audio.volume = Math.max(0, Math.min(1, audio.volume + Math.sign(event.angleDelta.y) * .05))
                            }
                        }
                        glyph: "audio"
                        glyphLevel: bar.services.audio?.volume ?? 0
                        glyphOff: !bar.services.audio || bar.services.audio.muted
                        hint: (!bar.services.audio ? "Audio no disponible" : bar.services.audio.muted
                            ? "Volumen silenciado" : "Volumen " + Math.round(glyphLevel * 100) + " %") + (bar.crimsonConfig?.enabled ? " · Clic: Centro de control" : "")
                        selected: controls.visible && bar.activePage === "audio"
                    }

                    StatusButton {
                        id: batteryButton
                        module: "battery"
                        visible: bar.style.showBattery
                        objectName: "roryBarBatteryIndicator"
                        glyph: "battery"
                        glyphLevel: bar.services.charge / 100
                        glyphOff: bar.services.charge < 0
                        glyphCharging: bar.services.batteryState === "Cargando"
                        glyphInk: glyphOff ? bar.tone("#88606b","#97637F") : bar.services.charge <= 20 ? bar.tone("#f68e9e","#FFC3DD") : bar.paint("icon","#ff6676","#FF9DC3")
                        hint: bar.services.batteryState + (bar.services.charge >= 0 ? ", " + bar.services.charge + " %" : "")
                        selected: controls.visible && bar.activePage === "battery"
                    }

                    StatusButton {
                        id: notificationButton
                        module: "notifications"
                        objectName: "roryBarNotificationIndicator"
                        visible: !!bar.notificationOptions && bar.notificationOptions.showIcon
                        selected: controls.visible && bar.notificationPage
                        tooltipEnabled: false
                        hint: bar.notificationOptions?.quiet ? "Notificaciones, No molestar activo" : "Notificaciones"
                        contentItem: Item {
                            SakuraIcon {
                                anchors.centerIn: parent
                                width: bar.style.iconSize; height: bar.style.iconSize
                                kind: "dnd"
                                usable: !bar.notificationOptions?.quiet
                                selected: notificationButton.selected
                            }
                            Rectangle {
                                width: 6; height: 6; radius: 3
                                x: parent.width / 2 + 6; y: parent.height / 2 - 10
                                color: bar.tone("#ff6676","#FF5B9A")
                                visible: !bar.notificationOptions?.quiet && (bar.notificationSource?.notifications.length ?? 0) > 0
                            }
                        }
                    }

                    StatusButton {
                        id: aiButton
                        module: "aiMonitor"
                        objectName: "roryBarAiIndicator"
                        readonly property var svc: bar.services ? bar.services.aiMonitor : null
                        visible: !!svc && !!svc.config.show
                        selected: controls.visible && bar.activePage === "aiMonitor"
                        hint: ""   // sin textos hasta el clic (Monitoreo de IA)
                        Accessible.name: "Monitoreo de IA"
                        implicitWidth: Math.max(bar.style.buttonSize,aiBadge.implicitWidth+10)
                        contentItem: Item {
                            AiMonitorBadge {id:aiBadge; anchors.centerIn:parent; service:aiButton.svc}
                        }
                    }
                    StatusButton {
                        id: updatesButton
                        module: "updates"
                        objectName: "roryBarUpdatesIndicator"
                        readonly property var svc: bar.services ? bar.services.updates : null
                        visible: bar.style.showUpdates && !!svc
                        selected: controls.visible && bar.activePage === "updates"
                        hint: svc ? svc.statusLabel : "Actualizaciones"
                        contentItem: Item {
                            UpdateIcon {
                                anchors.centerIn: parent
                                size: bar.style.iconSize
                                status: updatesButton.svc ? updatesButton.svc.status : "unknown"
                                count: updatesButton.svc ? updatesButton.svc.count : 0
                                ink: bar.paint("icon","#ff6676","#FF9DC3")
                                badgeColor: bar.tone("#ff6676","#FF5B9A")
                                animate: bar.style.icons !== "none"
                            }
                        }
                    }

                    StatusButton {
                        id: roryButton
                        module: "rory"
                        objectName: "roryBarRoryIndicator"
                        readonly property var link: bar.notificationSource?.rory ?? null
                        readonly property var opts: bar.notificationSource?.roryOptions ?? null
                        visible: !!link && (opts?.show ?? true)
                        selected: controls.visible && bar.activePage === "rory"
                        tooltipEnabled: false
                        hint: "Rory" + ((link?.unread ?? 0) > 0 ? ", " + link.unread + " sin leer" : "")
                        contentItem: RoryAssistantBarIcon {
                            link: roryButton.link
                            options: roryButton.opts
                            size: bar.style.iconSize
                            barQuiet: bar.notificationOptions?.quiet ?? false
                            fullscreen: bar.monitor?.activeWorkspace?.hasFullscreen ?? false
                            idleInk: bar.paint("icon","#ff6676","#FF9DC3")
                            badgeColor: bar.tone("#ff6676","#FF5B9A")
                        }
                    }

                    Rectangle {
                        id: statusSeparator
                        x: bar.statusLayout.positions.separator ?? 0
                        width: 1
                        height: 27
                        visible: bar.style.showSeparators && bar.style.showClock
                        anchors.verticalCenter: parent.verticalCenter
                        color: bar.paint("innerBorder","#a01a30","#F02F7E")
                    }

                    Item {
                        id: clockBox
                        x: bar.statusLayout.positions.clock ?? 0
                        readonly property real appear: bar.appearAt(bar.slotOf("clock"))
                        visible: bar.style.showClock
                        opacity: appear
                        anchors.verticalCenter: parent.verticalCenter
                        width: clockColumn.width
                        height: clockColumn.height
                        transform: Translate { y: bar.style.icons === "rise" ? (1 - clockBox.appear) * 8 : 0 }
                        Column {
                            id: clockColumn
                            width: Math.max(dateLabel.visible ? dateLabel.implicitWidth : 0, timeLabel.implicitWidth) + (bar.narrow ? 6 : 25)
                            Text {
                                id: timeLabel
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Qt.formatTime(bar.services.now, "h:mm AP")
                                color: bar.paint("text","#f4e8eb","#F7C7DA")
                                font.pixelSize: bar.style.clockSize
                                font.weight: Font.Medium
                            }
                            Text {
                                id: dateLabel
                                visible: bar.style.showDate
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: bar.locale.toString(bar.services.now, "ddd d MMM")
                                color: bar.tone("#c5aeb8","#E8A9C6")
                                font.pixelSize: bar.style.dateSize
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: bar.style.actions.clock !== "none" && !!bar.crimsonConfig?.enabled && !!bar.crimson
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: bar.activate("clock", clockBox)
                        }
                    }

                    StatusButton {
                        id: powerButton
                        module: "power"
                        visible: bar.style.showPower
                        glyph: "power"
                        hint: "Menú de energía"
                        glyphInk: bar.customColors.icon || bar.tone("#ff566b","#FF5B9A")
                        selected: controls.visible && bar.activePage === "power"
                    }
                }
            }
        }
        // Studio › Decoraciones: layers above the bar content (clicks pass through).
        DecorHost {
            id: decorFront
            anchors.fill: parent
            z: 10
            component: "rorybar"
            placement: "front"
            theme: bar.theme
            open: bar.requestedVisible
            panelPulse: bar.panelProgress
        }
        FrameProbe { surface: "rory-bar" }
        // Captura del modo «elegir» de la edición común: por encima de todo.
        MouseArea {
            objectName: "roryBarPickArea"
            anchors.fill: parent
            z: 100
            visible: bar.deskHere
            enabled: bar.deskHere
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (mouse.button !== Qt.LeftButton) return
                const p = mapToItem(bar.contentItem, mouse.x, mouse.y)
                EditBus.select("mainbar", [bar.deskPartAt(p.x, p.y)], false, bar.modelData, deskAdapter)
            }
            onWheel: wheel => wheel.accepted = true
        }
    }

    // Click actions per module (Studio › Barras › Iconos y módulos).
    function activate(module, item) {
        hoverOpen.stop()
        if (module === "aiMonitor" || module === "rory" || module === "updates") { showPage(module, item); return }   // centros propios (Rory y actualizaciones)
        const action = style.actions[module] ?? "auto"
        const centerReady = !!crimsonConfig?.enabled && !!crimson
        if (action === "none") return
        if (action === "monitor") {
            if (sakuraStudio && sakuraStudio.toggleMonitor) sakuraStudio.toggleMonitor(modelData)
            return
        }
        if (action === "mute") {
            if (services.audio) services.audio.muted = !services.audio.muted
            return
        }
        if (action === "center" || (action === "auto" && centerReady)) {
            if (centerReady) openCrimson()
            else if (module !== "clock") showPage(module, item)
            return
        }
        if (module !== "clock") showPage(module, item)
    }
    property var hoverTarget: null
    function hoverIntent(item, hovered) {
        if (!style.hoverOpen || !hovered) { if (hoverTarget === item) hoverOpen.stop(); return }
        hoverTarget = item
        hoverOpen.restart()
    }
    Timer {
        id: hoverOpen
        interval: bar.style.hoverOpenDelay
        onTriggered: {
            const item = bar.hoverTarget
            if (!item || !item.hovered || !item.visible || !item.enabled) return
            const action = bar.style.actions[item.module] ?? "auto"
            if (action === "none" || action === "mute" || action === "monitor") return
            if (controls.visible && bar.activePage === item.module) return
            bar.activate(item.module, item)
        }
    }

    FloralVine {
        id: leftVine
        theme:bar.theme
        x: frame.x + 14
        y: frame.y + frame.height - 2
        growth: bar.useSakura ? 0 : bar.gardenProgress
        opacity: bar.style.ornaments
        scale: bar.vineScale
        transformOrigin: Item.TopLeft
    }

    FloralVine {
        id: rightVine
        theme:bar.theme
        x: frame.x + frame.width - width - 14
        y: frame.y + frame.height - 2
        reflected: true
        growth: bar.useSakura ? 0 : Math.max(0, Math.min(1, (bar.gardenProgress - 0.10) / 0.90))
        opacity: bar.style.ornaments
        scale: bar.vineScale
        transformOrigin: Item.TopRight
    }

    SakuraBranch {
        id:leftSakura
        rightBranch:false
        density:bar.sakuraConfig.flowers ?? 1
        intensity:bar.sakuraConfig.intensity ?? 1
        growth:bar.useSakura ? bar.branchGrowth : 0
        sway:sakuraMotion.shake*bar.sakuraConfig.shake*.92
        scale:bar.branchScale(leftSakura,bar.sakuraConfig.leftY)
        transformOrigin:Item.TopLeft
        x:Math.max(0,Math.min(bar.width*.5-width*scale,frame.x+14+bar.sakuraConfig.leftX))
        y:frame.y+frame.height+1+bar.sakuraConfig.leftY
        opacity:bar.sakuraConfig.opacity*Math.min(1,bar.bodyProgress*2)
    }
    SakuraBranch {
        id:rightSakura
        rightBranch:true
        density:bar.sakuraConfig.flowers ?? 1
        intensity:bar.sakuraConfig.intensity ?? 1
        growth:bar.useSakura ? bar.branchGrowth : 0
        sway:-sakuraMotion.shake*bar.sakuraConfig.shake*.65
        scale:bar.branchScale(rightSakura,bar.sakuraConfig.rightY)
        transformOrigin:Item.TopRight
        x:Math.min(bar.width,Math.max(bar.width*.5+width*scale,frame.x+frame.width-14+bar.sakuraConfig.rightX))-width
        y:frame.y+frame.height+1+bar.sakuraConfig.rightY
        opacity:bar.sakuraConfig.opacity*Math.min(1,bar.bodyProgress*2)
    }

    function panelDuration(opening) {
        if (!notificationPage) return opening ? style.panelOpenMs : style.panelCloseMs
        if (notificationOptions?.animate === false) return 0
        return Math.min(500,Math.max(0,opening ? (notificationOptions?.openMs ?? 170) : (notificationOptions?.closeMs ?? 140)))
    }
    property real panelProgress: 0
    function closePanel() {
        if (!controls.visible || panelClose.running) return
        panelOpen.stop()
        panelGrab.active = false
        panelClose.restart()
    }
    NumberAnimation {
        id: panelOpen
        target: bar; property: "panelProgress"; to: 1; duration: bar.panelDuration(true); easing.type: Easing.OutCubic
    }
    SequentialAnimation {
        id: panelClose
        NumberAnimation { target: bar; property: "panelProgress"; to: 0; duration: bar.panelDuration(false); easing.type: Easing.InCubic }
        ScriptAction { script: controls.visible = false }
    }
    HyprlandFocusGrab {
        id: panelGrab
        windows: [bar, controls]
        onCleared: bar.closePanel()
    }
    PanelWindow {
        id: controls
        visible: false
        screen: bar.screen
        anchors { top: true; right: true }
        exclusiveZone: 0
        WlrLayershell.namespace: "rory-controls"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        margins.top: Math.max(0, Math.round(frame.y + frame.height + 9))
        margins.right: {
            if (!bar.popupAnchor) return 8
            const point = bar.popupAnchor.mapToItem(bar.contentItem, bar.popupAnchor.width, 0)
            return Math.round(Math.max(8,Math.min(bar.width-implicitWidth-8,bar.width-point.x-(bar.notificationPage ? (bar.notificationOptions?.offset ?? 0) : 0))))
        }
        onVisibleChanged: {
            if (visible) bar.showBar()
            else {
                panelGrab.active = false
                if (bar.style.afterPanel === "immediate" && !bar.pointerInBar && !bar.holdOpen && !bar.crimsonOnOutput) bar.hideBar()
                else bar.scheduleHide()
            }
        }
        onBackingWindowVisibleChanged: {
            if (backingWindowVisible) Qt.callLater(() => {
                if (controls.visible && !panelClose.running) { panelGrab.active = true; panelFocus.forceActiveFocus() }
            })
        }
        mask: Region { x: 0; y: Math.max(0,controlCard.y); width: controlCard.width; height: panelClose.running ? 0 : Math.max(0,controlCard.height+Math.min(0,controlCard.y)) }
        implicitWidth: controlCard.implicitWidth
        implicitHeight: controlCard.implicitHeight + 8
        color: "transparent"

        FocusScope {
            id: panelFocus
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: event => { event.accepted = true; bar.closePanel() }
            Shortcut { sequence: "Escape"; context: Qt.ApplicationShortcut; enabled: controls.visible; onActivated: bar.closePanel() }
            ControlCard {
                id: controlCard
                width: parent.width
                height: implicitHeight
                y: -8 * (1-bar.panelProgress)
                opacity: bar.panelProgress
                opening: bar.panelProgress
                maximumHeight: bar.notificationPage || bar.activePage === "battery" || bar.activePage === "rory"
                    ? Math.min(bar.notificationPage ? (bar.notificationOptions?.maxHeight ?? 650) : 740,
                        Math.max(1,(bar.modelData?.height ?? bar.height) - Math.max(0,frame.y+frame.height) - 28))
                    : Math.max(160,(bar.modelData?.height ?? bar.height)-100)
                availablePanelWidth: Math.max(1,bar.width-16)
                theme: bar.theme
                notificationSource: bar.notificationSource
                notificationOptions: bar.notificationOptions
                page: controls.visible ? bar.activePage : ""
                services: bar.services
                wallpaperSettings: bar.wallpaperSettings
                onDismissed: bar.closePanel()
            }
        }
    }
}
