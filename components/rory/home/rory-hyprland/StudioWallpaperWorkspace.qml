pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S
ColumnLayout {
    id:workspace
    required property WallpaperSettings settings
    required property var manager
    property bool showAssociations:true
    property int initialPage:0
    property int page:initialPage
    readonly property var ui:S.of(palette)
    spacing:12
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:tabsRow.implicitHeight+8
        radius:12
        color:workspace.ui.legacy ? "transparent" : workspace.ui.field
        border.color:workspace.ui.legacy ? "transparent" : workspace.ui.border
        RowLayout {id:tabsRow;anchors.fill:parent;anchors.margins:workspace.ui.legacy ? 0 : 4;spacing:6
            StudioButton {objectName:"wallpaperApplyTab";Layout.fillWidth:true;text:"Aplicar fondo";symbol:"image";kind:checked ? "normal" : "ghost";checkable:true;checked:workspace.page===0;onClicked:workspace.page=0}
            StudioButton {objectName:"wallpaperConfigureTab";Layout.fillWidth:true;text:"Configurar";symbol:"sliders";kind:checked ? "normal" : "ghost";checkable:true;checked:workspace.page===1;onClicked:workspace.page=1}
            StudioButton {objectName:"wallpaperAssociationsTab";visible:workspace.showAssociations;Layout.fillWidth:true;text:"Vincular perfiles";symbol:"link";kind:checked ? "normal" : "ghost";checkable:true;checked:workspace.page===2;onClicked:workspace.page=2}
        }
    }
    // Keep the association form alive while switching pages, preserving its unsubmitted fields.
    Loader {Layout.fillWidth:true;visible:workspace.page===0;sourceComponent:WallpaperPanel {settings:workspace.settings;showStudioActions:false;studioLayout:true}}
    Loader {Layout.fillWidth:true;visible:workspace.page===1;sourceComponent:WallpaperConfigurationPanel {settings:workspace.settings}}
    Loader {
        Layout.fillWidth:true
        active:workspace.showAssociations
        visible:active && workspace.page===2
        sourceComponent:StudioAssociationsPanel {manager:workspace.manager}
    }
}
