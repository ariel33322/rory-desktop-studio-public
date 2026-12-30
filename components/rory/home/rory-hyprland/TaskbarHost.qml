pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// Rory Bar Studio · una superficie por barra visible y pantalla. Las barras
// ocultas o de otro monitor no existen (sin trabajo ni memoria).
Scope {
    id: host
    required property var store
    required property var studio
    required property var services
    required property var coverage
    property bool oculto: false                  // modo cine: ninguna barra
    // Fase 5: una superficie por menú personalizado ABIERTO (en el monitor de lo
    // que lo abrió). Al terminar su cierre desaparece: un menú cerrado no existe.
    Variants {
        model: host.store.menuManager ? host.store.menuManager.instances.map(i => i.id + "|" + i.key) : []
        Scope {
            id: menuInstance
            required property string modelData
            readonly property string menuId: modelData.split("|")[0]
            readonly property var inst: host.store.menuManager.instance(menuId)
            readonly property var screenObj: Quickshell.screens.find(s => inst && s.name === inst.output) ?? Quickshell.screens.find(s => s === Quickshell.screens[0]) ?? null
            BarSurface {
                // Fase 6: «|blur» también en los menús (antes nunca recibían el desenfoque real).
                barKey: menuInstance.menuId + ((host.store.docOf(menuInstance.menuId) || {backdrop: {}}).backdrop.blur ? "|blur" : "")
                menuId: menuInstance.menuId
                output: menuInstance.screenObj
                store: host.store
                studio: host.studio
                services: host.services
                coverage: host.coverage
            }
        }
    }
    Variants {
        reloadableId: "taskbarScreens"
        // Integración de RoryBar: «drawnBars» = barras modulares y, si la dibuja el
        // motor modular, la barra principal.
        model: !host.oculto && (host.store.drawnBars ?? host.store.bars).some(b => b.enabled) ? Quickshell.screens : []
        Scope {
            id: outputBars
            required property ShellScreen modelData
            Variants {
                // Clave = id (+ «|blur»): el espacio de nombres del desenfoque real solo
                // se fija al crear la superficie, así que cambiarlo la vuelve a crear.
                model: (host.store.drawnBars ?? host.store.bars).filter(b => b.enabled && host.store.hiddenBars.indexOf(b.id) < 0 && (!b.output || b.output === outputBars.modelData.name)).map(b => b.id + (b.backdrop.blur ? "|blur" : ""))
                Scope {
                    id: instance
                    required property string modelData
                    BarSurface {
                        barKey: instance.modelData
                        output: outputBars.modelData
                        store: host.store
                        studio: host.studio
                        services: host.services
                        coverage: host.coverage
                    }
                }
            }
        }
    }
}
