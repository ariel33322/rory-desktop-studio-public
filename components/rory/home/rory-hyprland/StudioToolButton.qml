import QtQuick
import "StudioStyle.js" as S

// Compact square button. Former Unicode labels (×, ⋯, ↶, ↷, +, ↑, ↓, ◉, ○…)
// become vector icons on Studio surfaces; the text stays as the accessible label.
StudioButton {
    implicitWidth: 34
    leftPadding: 7
    rightPadding: 7
    symbol: S.iconForGlyph(text)
    iconOnly: symbol !== ""
    kind: "ghost"
}
