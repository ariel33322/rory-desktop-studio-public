#version 300 es
// Modo noche: baja el azul y un poco el verde, como una luz cálida.
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
layout(location = 0) out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    fragColor = vec4(c.rgb * vec3(1.0, 0.84, 0.62), c.a);
}
