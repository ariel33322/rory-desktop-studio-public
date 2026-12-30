# Rory Thermal Control

Temperaturas, consumo, límites y ventiladores en una ventana. Funciona con tu usuario normal, sin administrador, y **no escribe en los ventiladores**.

    rory-thermal                                  # abre, muestra u oculta (Super+O si integras los atajos)
    python3 frontend/tests/test_interfaz.py       # pruebas, con sensores falsos

## Equipos
Se desarrolló y midió en un Dell G5 15 SE (Ryzen 7 4800H y Radeon RX 5600M). En otro equipo los sensores que no reconoce salen como «—».
Los límites de los avisos (105 °C procesador, 100 °C gráfica, 105 °C memoria gráfica) son los de ese equipo: revisa los del tuyo y ajústalos en Configuración.

## Ventilación automática
Apagada al instalar. Pide el perfil de rendimiento a `power-profiles-daemon` cuando el procesador lleva tiempo caliente y lo suelta al enfriarse, al quitar el cargador o al cerrar la ventana. Necesita `k10temp` y `alienware_wmi`; si faltan, lo indica y no actúa.
Las curvas y el refuerzo directo son borradores: no se pueden aplicar.

## Datos
Todo es local. Borradores en `~/.config/rory-thermal-control/`, registros en `~/.local/state/rory-thermal-control/`. No abre conexiones de red.

Requisitos: PySide6, Hyprland, `jq`, `flock`, `notify-send` y `power-profiles-daemon`. Protocolos internos en `shared/`.
