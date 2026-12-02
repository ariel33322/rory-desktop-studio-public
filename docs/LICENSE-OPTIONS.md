# Opciones para el código original / Original code license options

La licencia MIT que ya acompaña Studio y Crimson Noir sigue aplicándose al código cubierto por esos avisos. Para Assistant y Avatar Desktop se necesita la aprobación expresa del titular. Esta tabla es una comparación técnica.

| Opción | Implicación práctica |
|---|---|
| MIT | Permite usar, modificar y redistribuir, incluso en productos cerrados. Conserva aviso y licencia. Es la opción más parecida a Studio y al bundle de three.js/three-vrm. |
| Apache-2.0 | Permisiva, con concesión explícita de patentes y condiciones asociadas. Exige conservar avisos aplicables y señalar archivos modificados en las condiciones previstas por el texto. |
| GPL-3.0 | Si se distribuye código cubierto o una obra derivada, exige el código fuente correspondiente y conservar los términos. Puede adecuarse a un objetivo de reciprocidad. |

**English.** MIT is permissive and matches the existing Studio license. Apache-2.0 adds explicit patent terms and notice obligations. GPL-3.0 provides source and reciprocal terms on redistribution of covered works. The choice for the original Assistant and Avatar Desktop code is pending maintainer approval.

Las bibliotecas MIT que se redistribuyen conservan sus propios avisos. Las fuentes siguen bajo SIL OFL. GTK, WebKitGTK y otros paquetes del sistema los instala el usuario. Piper se obtiene por separado y se ejecuta como worker, y sus obligaciones GPL siguen aplicándose a la copia de Piper. Si cambia el empaquetado o se incorpora código de una dependencia GPL, vuelve a evaluar el conjunto. Licenciar el código original no extiende la autorización a fuentes, pesos, avatares, animaciones o servicios externos. [Avisos del candidato](../LICENCIAS.md) · [MIT](https://opensource.org/license/mit) · [Apache-2.0](https://opensource.org/license/apache-2-0) · [GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)

## Compatibilidad por grupo / Compatibility by group

| Grupo | Licencia y alcance | Implicación de las tres opciones |
|---|---|---|
| Studio y Crimson existentes, Infinite Desktop, three.js/three-vrm, SVG originales autorizados | MIT en los archivos y alcance cubiertos por sus avisos. Hyprland y ejemplos BSD-3-Clause. | MIT, Apache-2.0 o GPL-3.0 para el nuevo código propio pueden coexistir conservando estos avisos. Una licencia nueva no revoca permisos ya concedidos. Las revisiones locales nuevas requieren confirmación de titularidad y alcance antes de publicar. |
| Quickshell y Qt del sistema | Quickshell 0.3.2 se declara LGPL-3.0-only en Manjaro. Qt 6 Declarative/SVG tiene alternativas LGPL-3.0, GPL-3.0 y comercial. No se incluyen paquetes Qt. | La vía LGPL permite aplicaciones bajo MIT o Apache-2.0 si se cumplen sus condiciones. GPL-3.0 permite integrar código compatible. Los módulos GPL-only pueden cambiar la evaluación si pasan a formar parte de una obra combinada. |
| GTK, PyGObject, gtk-layer-shell, WebKitGTK y demás utilidades del sistema | GTK 3 y PyGObject se declaran LGPL-2.1-or-later; gtk-layer-shell LGPL-3.0-or-later; WebKitGTK lleva varios avisos. CAVA, PipeWire, playerctl y auxiliares se instalan separadamente. | Los paquetes conservan sus licencias. El candidato distribuye código que usa sus interfaces o ejecutables. Si se incluyen binarios o se modifica una biblioteca, revisa los avisos y condiciones de esa combinación concreta. |
| Fuentes del chat | Cinzel y Cormorant Garamond, SIL OFL. | Conserva los avisos SIL OFL junto a las fuentes. Ninguna de las tres licencias del código relicencia las fuentes. |
| Ejecutables descargados | llama.cpp y Whisper MIT; Piper GPL-3.0; sherpa-onnx Apache-2.0; Vosk Apache-2.0. Skwd aporta avisos con sus paquetes opcionales. | Son descargas adicionales. Si se pasan a alojar o integrar sus binarios, revisa obligaciones por paquete. Apache-2.0 es compatible en dirección hacia GPL-3.0 para una combinación cubierta por GPLv3. Una copia de Piper no puede redistribuirse bajo MIT o Apache-2.0 en sustitución de sus términos. |
| Pesos GGUF, ASR y voces | Qwen3.5-2B GGUF declara Apache-2.0. Otras variantes y familias, incluidas Gemma y LFM, tienen términos de su proveedor. Las tarjetas de Piper, Kroko, NeMo, Supertonic y Vosk se evalúan por activo. | Los pesos se obtienen por separado desde el proveedor. Ninguna opción para el código cubre pesos, corpus ni réplicas. Las obligaciones de atribución y las restricciones de los modelos siguen aplicando. |
| VRM, fondos, símbolos comerciales y servicios en línea | Recursos aportados por el usuario o regidos por los derechos y términos del proveedor. | Las tres opciones dejan esos permisos por separado. El candidato excluye activos sin permiso de redistribución verificado. |

**English.** The existing MIT and BSD notices, SIL OFL font licenses and terms for optional models and services remain independent. Qt and Quickshell are system packages. Their license configuration matters if a future release bundles or incorporates them. This source archive keeps its original code, system dependencies, downloaded binaries and model artifacts separate. Publishing the new code still requires approval from the applicable rights holders.

[Qt Licensing](https://doc.qt.io/qt-6/licensing.html) · [gtk-layer-shell](https://github.com/wmww/gtk-layer-shell#license) · [Hyprland BSD-3-Clause](https://github.com/hyprwm/Hyprland/blob/main/LICENSE) · [Qwen3.5 GGUF model card](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF) · [Piper](https://github.com/OHF-Voice/piper1-gpl) · [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/blob/master/LICENSE)
