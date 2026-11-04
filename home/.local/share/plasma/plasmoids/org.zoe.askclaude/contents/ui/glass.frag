#version 440
// Liquid glass: blurred wallpaper seen through a rounded slab whose bevelled edge refracts

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;          // glass size, px
    vec4 srcRect;       // glass rect inside the wallpaper texture, normalised (x, y, w, h)
    float radius;       // corner radius, px
    float bevel;        // width of the refracting edge band, px
    float refraction;   // displacement at the very rim, px
    float dispersion;   // 0..1, colour split at the rim
    float tint;         // white veil, 0..1
    float saturation;
    float brightness;
    float rim;          // specular rim strength, 0..1
};

layout(binding = 1) uniform sampler2D source;

float roundedRect(vec2 p, vec2 halfSize, float r)
{
    vec2 q = abs(p) - halfSize + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec3 sampleAt(vec2 px)
{
    return texture(source, srcRect.xy + clamp(px / size, 0.0, 1.0) * srcRect.zw).rgb;
}

void main()
{
    vec2 halfSize = size * 0.5;
    vec2 px = qt_TexCoord0 * size;
    vec2 p = px - halfSize;
    float r = min(radius, min(halfSize.x, halfSize.y));
    float d = roundedRect(p, halfSize, r);      // < 0 inside

    const float h = 1.0;
    vec2 grad = vec2(roundedRect(p + vec2(h, 0.0), halfSize, r) - roundedRect(p - vec2(h, 0.0), halfSize, r),
                     roundedRect(p + vec2(0.0, h), halfSize, r) - roundedRect(p - vec2(0.0, h), halfSize, r));
    vec2 n = length(grad) > 0.0 ? normalize(grad) : vec2(0.0, -1.0);   // outward

    // circular bevel: flat in the middle, steepening towards the rim
    float t = clamp(1.0 + d / bevel, 0.0, 1.0);
    float lens = 1.0 - sqrt(1.0 - t * t);

    // the bevel bends light inwards, so the rim shows the backdrop from further in
    vec2 shift = -n * lens * refraction;
    vec3 c = vec3(sampleAt(px + shift * (1.0 + dispersion)).r,
                  sampleAt(px + shift).g,
                  sampleAt(px + shift * (1.0 - dispersion)).b);

    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(l), c, saturation) * brightness;
    // dim the glass over bright backdrops so white text stays legible, as macOS does
    c *= 1.0 - 0.22 * smoothstep(0.5, 0.85, l);
    c = mix(c, vec3(1.0), tint);

    // light gathered in the bevel
    c += lens * 0.12;

    // thin specular rim, brightest where the light hits: top-left and bottom-right
    float facing = pow(abs(dot(n, vec2(0.7071, 0.7071))), 2.0);
    float rimLine = 1.0 - smoothstep(0.0, 1.6, -d);
    float rimGlow = 1.0 - smoothstep(0.0, 7.0, -d);
    c = mix(c, vec3(1.0), clamp(rim * (rimLine * (0.35 + 0.65 * facing) + rimGlow * 0.12 * facing), 0.0, 1.0));

    float alpha = clamp(0.5 - d, 0.0, 1.0);
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * alpha * qt_Opacity;
}
