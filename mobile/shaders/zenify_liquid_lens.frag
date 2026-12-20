#include <flutter/runtime_effect.glsl>

// ImageFilter.shader supplies the first vec2 and sampler automatically.
uniform vec2 uInputSize;
uniform vec2 uSurfaceSize;
uniform float uRadius;
uniform float uStrength;
uniform float uDiffusion;
uniform float uSaturation;
uniform sampler2D uBackdrop;
out vec4 fragColor;

float roundedDistance(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + radius;
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

vec4 sampleBackdrop(vec2 p) {
    vec2 uv = clamp(p / uInputSize, 0.5 / uInputSize,
                    vec2(1.0) - 0.5 / uInputSize);
    return texture(uBackdrop, uv);
}

void main() {
    vec2 size = max(uInputSize, vec2(1.0));
    vec2 surface = max(uSurfaceSize, vec2(1.0));
    vec2 scale = size / surface;
    vec2 pixel = FlutterFragCoord().xy;
    vec2 p = (pixel / size - 0.5) * surface;
    vec2 halfSize = surface * 0.5;
    float radius = clamp(uRadius, 0.0, min(halfSize.x, halfSize.y));
    float d = roundedDistance(p, halfSize, radius);

    // Outward surface normal for the rounded rectangle SDF.
    vec2 q = abs(p) - halfSize + radius;
    vec2 outside = max(q, vec2(0.0));
    vec2 signP = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    vec2 normal = length(outside) > 0.0001
        ? outside / max(length(outside), 0.0001) * signP
        : (q.x > q.y ? vec2(signP.x, 0.0) : vec2(0.0, signP.y));

    float height = clamp(min(surface.x, surface.y) * 0.28, 6.0, 18.0);
    float innerDist = max(-d, 0.0);
    vec2 source = pixel;
    if (innerDist < height) {
        float x = clamp(1.0 - innerDist / height, 0.0, 1.0);
        float curve = 1.0 - sqrt(max(0.0, 1.0 - x * x));
        float amount = uStrength * 22.0;
        source = pixel - normal * (amount * curve) * scale;
    }

    vec4 col = sampleBackdrop(source);
    vec3 rgb = col.rgb / max(col.a, 0.0001);
    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    rgb = clamp(mix(vec3(luma), rgb, uSaturation), 0.0, 1.0);
    fragColor = vec4(rgb * col.a, col.a);
}
