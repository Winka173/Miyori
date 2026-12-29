#version 460 core
// A picture painted on by a wide brush.
// uMap says when the brush reaches each point (red) and how thick the paint
// lies there (green); fresh paint is darker and catches light on its ridges.
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform vec4 uFit;
uniform sampler2D uPicture;
uniform sampler2D uMap;

out vec4 fragColor;

void main() {
  vec2 at = FlutterFragCoord().xy / uSize;
  vec4 stroke = texture(uMap, at);
  float age = uTime * 1.06 - stroke.r;
  float on = smoothstep(0.0, 0.016, age);
  vec4 c = texture(uPicture, uFit.xy + at * uFit.zw);
  float wet = 1.0 - smoothstep(0.0, 0.22, age);
  float ridge = stroke.g - 0.5;
  vec3 paint = c.rgb * (1.0 - 0.16 * wet) + vec3(ridge * 0.42 * wet);
  fragColor = vec4(clamp(paint, 0.0, 1.0) * c.a, c.a) * on;
}
