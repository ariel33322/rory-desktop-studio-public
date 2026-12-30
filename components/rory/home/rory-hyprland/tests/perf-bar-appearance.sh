#!/bin/sh
# CPU/memory per look: offscreen 1920x1080, full edges, 192 bars, animated synthetic spectrum,
# 10 s per case. Software rasterisation: an upper bound (the desktop paints through the GPU).
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
d=$(mktemp -d "${TMPDIR:-/tmp}/rory-bar-perf.XXXXXX"); trap 'rm -rf "$d"' EXIT
cp "$here/"*.js "$here/RadialSpectrum.qml" "$here/BarSilence.qml" "$d/"
for x in audio-layers audio-particles visualizer-layers; do cp -R "$here/$x" "$d/"; done
printf 'import QtQml\nQtObject { readonly property var values: ({}); readonly property string error: "" }\n' > "$d/visualizer-layers/LegacySettingsReader.qml"
for case in ${CASES:-none original default stroke randomNeon rainbowNeon gradientBar spans}; do
cat > "$d/tst_perf.qml" <<QML
import QtQuick
import QtTest
import "GeometryEngine.js" as Geometry
import "AudioLayers.js" as Layers
import "BarAppearance.js" as Appearance
import "visualizer-layers" as V2
Rectangle { id: stage; width: 1920; height: 1080; color: "black"
 QtObject { id: input
  property var spectrum: Array(96).fill(500); property string visualizerEffect: "linear"
  property var visualizerLinear: Object.assign(Geometry.linearDefaults(), {span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:80, thickness:6, gap:3, count:192})
  property real barSilenceOpacity: 1; property bool effectiveVisualizerEnabled: true; property bool visualizerTestMode: false
  property int visualizerBarCount: 192; property string visualizerGeometry: "circle"; property string visualizerShapeMode: "linked"
  property string visualizerShapeData: "{}"; property string visualizerIndependentVertices: "[]"; property real visualizerOffset: 0
  property real visualizerOrientation: 0; property real visualizerSensitivity: 100; property real visualizerBass: 0
  property real visualizerAttack: 60; property real visualizerSmoothing: 40; property real visualizerIntensity: 100
  property string visualizerColor: "#e73858"; property real visualizerEffectiveRadiusX: 300; property real visualizerEffectiveRadiusY: 300; property real visualizerScale: 1 }
 RadialSpectrum { id: spectrum; settings: input; centerX: 960; centerY: 540; circleRadiusX: 300; circleRadiusY: 300; imageScale: 1 }
 Timer { interval: 16; running: true; repeat: true; property real t: 0
  onTriggered: { t += .016; const v = []; for (let i = 0; i < 96; ++i) v.push(500 + 450 * Math.sin(t * 3 + i * .3) * Math.sin(t * .7 + i * .05)); input.spectrum = v } }
 TestCase { name: "P"; when: windowShown
  function look(c) { const a = Appearance.defaults(); for (const k of Object.keys(c)) Appearance.setPath(a, k, c[k]); return a }
  function test_run() {
   const layer = Layers.layerV2("main"); layer.common.color = "#e73858"; layer.common.opacity = 94; layer.styles.bars = "rounded"
   const c = "$case"
   if (c === "default") layer.appearance = Appearance.defaults()
   if (c === "stroke") layer.appearance = look({"fill.opacity":35, "stroke.enabled":true})
   if (c === "randomNeon") layer.appearance = look({"color.mode":"random", "neon.enabled":true})
   if (c === "rainbowNeon") layer.appearance = look({"color.mode":"rainbow", "color.rainbow.animate":true, "neon.enabled":true})
   if (c === "gradientBar") layer.appearance = look({"color.mode":"gradient", "color.gradient.type":"bar"})
   if (c === "spans") { layer.appearance = look({"neon.enabled":true}); layer.colorSpans = [0,1,2,3].map(k => { const s = Appearance.newSpan(k / 4, .25, "t"); s.overrides = ["color"]; s.appearance.color.mode = ["random","palette","gradient","uniform"][k]; return s }) }
   V2.VisualizerLayersStore.document = c === "none" ? "" : JSON.stringify({version:2, nextId:9, order:["main"], layers:[layer]})
   if (c === "none") input.effectiveVisualizerEnabled = false
   wait(10000); verify(true) } } }
QML
  # CPU time (user+system) and peak RSS of the whole run, read from /proc before it exits.
  env -u WAYLAND_DISPLAY QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software XDG_RUNTIME_DIR="$d" \
     /usr/lib/qt6/bin/qmltestrunner -input "$d/tst_perf.qml" > "$d/log" 2>&1 &
  pid=$!; ticks=0; rss=0
  while kill -0 $pid 2>/dev/null; do
    stat=$(cat /proc/$pid/stat 2>/dev/null) && ticks=$(echo "$stat" | awk '{print $14+$15}')
    r=$(awk '/VmHWM/{print $2}' /proc/$pid/status 2>/dev/null); [ -n "$r" ] && rss=$r
    sleep 0.5
  done
  echo "PERF $case cpu_s=$(echo "scale=2; $ticks / $(getconf CLK_TCK)" | bc) rss_max_kb=$rss fallos=$(grep -c FAIL "$d/log")"
done
