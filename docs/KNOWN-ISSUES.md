# Problemas conocidos / Known issues

Para resolver fallos / To fix problems: [Problemas y soluciones](es/PROBLEMAS.md) · [Troubleshooting](en/TROUBLESHOOTING.md)

- Thermal Control solo se ha medido en un Dell G5 15 SE. La ventilación automática necesita `k10temp` y `alienware_wmi`. Los límites de los avisos son los de ese equipo.
  Thermal Control was only measured on a Dell G5 15 SE. Automatic cooling needs `k10temp` and `alienware_wmi`. Alert limits are those of that machine.
- La voz Kokoro solo está preparada para x86_64. Voice Studio no abre hasta ejecutar `rory-setup-dora`.
  The Kokoro voice targets x86_64 only. Voice Studio does not open until you run `rory-setup-dora`.
- La biblioteca de diseños de barras no trae miniaturas, y los diseños con imágenes se instalan sin ellas.
  The bar design library ships without thumbnails, and designs that use images install without them.
- El centro de actualizaciones solo informa: el servicio que instala paquetes no se distribuye.
  The update center is informational: the service that installs packages is not distributed.
- Super+M, Super+V y Alt+Tab se omiten con un aviso si ya están asignados.
  Super+M, Super+V and Alt+Tab are skipped with a notice when already assigned.

- Alpha. Se verificó la instalación aislada y se necesitan pruebas gráficas en más sistemas. El entorno de auditoría restringió sockets y GPU.
  Alpha. Isolated installation was checked; graphics require testing on additional systems. The audit environment restricted sockets and GPU access.
- Los paquetes fijados de IA son binarios x86_64 y requieren bibliotecas compatibles y namespaces de usuario permitidos. Otros equipos pueden compilar el motor b12681 y colocar el árbol en `runtime/llama-cpu` dentro de la instalación.
  Pinned AI binaries target x86_64 and require compatible libraries and user namespaces. Other systems can build b12681 and place it in `runtime/llama-cpu` inside the installation.
- El reconocimiento por nombre está apagado inicialmente y su precisión varía con micrófono, acento y ruido. Mantén un acceso manual.
  Wake-word recognition is off by default and varies with microphone, accent and noise. Keep the manual control available.
- ElevenLabs puede cobrar frases ya aceptadas aunque se interrumpan. Los modelos y la cuota cambian.
  ElevenLabs can charge for accepted phrases even when interrupted. Models and quotas can change.
- Los VRM con expresiones incompletas pueden tener sincronización limitada. Una importación sin VRMA utiliza la pose genérica de reposo.
  VRM files with limited expressions may show limited lip sync. Imports without VRMA use the generic resting pose.
