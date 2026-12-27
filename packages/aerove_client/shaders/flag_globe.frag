#version 460 core

precision highp float;

#include <flutter/runtime_effect.glsl>

uniform float uSize;
uniform float uTurn;
uniform float uSwell;
uniform sampler2D uFront;
uniform sampler2D uBack;

out vec4 fragColor;

vec2 rotate(vec2 p, float angle) {
  return mat2(cos(angle), sin(angle), -sin(angle), cos(angle)) * p;
}

void main() {
  const float edge = 0.41;
  float tilt = 0.27925268 * uSwell;
  vec2 p = (FlutterFragCoord().xy / uSize - 0.5) / (edge * (1.0 + 0.08 * uSwell));
  float radius = length(p);
  p /= max(radius, 1.0);
  vec2 q = rotate(p, -tilt);
  float z = sqrt(max(0.0, 1.0 - dot(q, q)));
  float c = cos(uTurn);
  float s = sin(uTurn);
  float longitude = q.x * c + z * s;
  float face = -q.x * s + z * c;
  vec2 front = 0.5 + edge * rotate(vec2(longitude, q.y), tilt);
  vec2 back = 0.5 + edge * rotate(vec2(-longitude, q.y), tilt);
  float blend = 1.0 - smoothstep(-0.012, 0.012, face);
  vec4 ink = mix(texture(uFront, front), texture(uBack, back), blend);
  vec3 normal = vec3(p, z);
  vec3 light = normalize(vec3(-0.55, -0.65, 0.75));
  float diffuse = max(dot(normal, light), 0.0);
  float gloss = pow(max(dot(normal, normalize(light + vec3(0.0, 0.0, 1.0))), 0.0), 50.0);
  ink.rgb = min(ink.rgb * mix(1.0, 0.53 + 0.62 * diffuse, uSwell) +
                vec3(ink.a * 0.44 * uSwell * gloss), vec3(ink.a));
  fragColor = ink * (1.0 - smoothstep(0.94, 1.0, radius));
}
