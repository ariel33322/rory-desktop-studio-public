# Problemas conocidos / Known issues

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
