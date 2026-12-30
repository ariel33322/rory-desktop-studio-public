.pragma library

// Explicit arguments keep QML bindings reactive to visible/output/role changes.
function belongsToMainBar(visible, sourceOutput, sourceMainBar, output) {
    return visible === true && sourceMainBar === true && sourceOutput === output
}

// True only while a panel belongs to this exact source surface/output.
// Custom menus retain their origin through the closing animation.
function ownsOpenPanel(menuMode, ownerVisible, ownerSurface, sourceSurface, menus, barId, outputName, calendarOpen, centerOpen, popupCount) {
    if (menuMode) return false
    if (calendarOpen || centerOpen || popupCount > 0) return true
    if (ownerVisible === true && ownerSurface === sourceSurface) return true
    return Array.isArray(menus) && menus.some(m => m && m.fromBar === barId && m.output === outputName)
}

// Visibility ownership outranks pointer, app/window exceptions, and base mode.
function panelHoldClaim(open) {
    return open ? {show: true, prio: 110, seq: 100000} : null
}
