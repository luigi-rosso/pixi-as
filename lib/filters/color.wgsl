struct Uniforms {
    inputSize: vec4<f32>,
    inputClamp: vec4<f32>,
    // A color matrix's twenty values in row order, a shadow's color and offset,
    // or a shockwave's center, time, speed and wave.
    m0: vec4<f32>,
    m1: vec4<f32>,
    m2: vec4<f32>,
    m3: vec4<f32>,
    m4: vec4<f32>,
    amount: vec4<f32>,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var source: texture_2d<f32>;
@group(0) @binding(2) var sourceSampler: sampler;

fn straight(c: vec4<f32>) -> vec4<f32> {
    return vec4<f32>(c.rgb / max(c.a, 0.0001), c.a);
}

@fragment
fn fs_color_matrix(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let sample = textureSample(source, sourceSampler, uv);
    if (u.amount.x == 0.0) {
        return sample;
    }
    let c = straight(sample);
    let r = u.m0.x * c.r + u.m0.y * c.g + u.m0.z * c.b + u.m0.w * c.a + u.m1.x;
    let g = u.m1.y * c.r + u.m1.z * c.g + u.m1.w * c.b + u.m2.x * c.a + u.m2.y;
    let b = u.m2.z * c.r + u.m2.w * c.g + u.m3.x * c.b + u.m3.y * c.a + u.m3.z;
    let a = u.m3.w * c.r + u.m4.x * c.g + u.m4.y * c.b + u.m4.z * c.a + u.m4.w;
    return vec4<f32>(mix(c.rgb, vec3<f32>(r, g, b), u.amount.x) * a, a);
}

@fragment
fn fs_alpha(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return textureSample(source, sourceSampler, uv) * u.amount.x;
}

@fragment
fn fs_noise(@builtin(position) position: vec4<f32>, @location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let c = straight(textureSample(source, sourceSampler, uv));
    let random = fract(sin(dot(position.xy * u.amount.y, vec2<f32>(12.9898, 78.233))) * 43758.5453);
    return vec4<f32>((c.rgb + (random - 0.5) * u.amount.x) * c.a, c.a);
}

// A drop shadow before its blur: the source's alpha, moved and colored.
@fragment
fn fs_shadow(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let alpha = textureSample(source, sourceSampler, clamp(uv - u.m1.xy, u.inputClamp.xy, u.inputClamp.zw)).a;
    return vec4<f32>(u.m0.rgb * alpha, alpha) * u.m0.a;
}

// pixi-filters' shockwave: a ring that grows from the center and bends what it crosses.
@fragment
fn fs_shockwave(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let plain = textureSample(source, sourceSampler, uv);
    let halfWavelength = u.m1.y * 0.5 / u.inputSize.x;
    let maxRadius = u.m1.w / u.inputSize.x;
    let currentRadius = u.m0.z * u.m0.w / u.inputSize.x;
    var fade = 1.0;
    if (maxRadius > 0.0) {
        if (currentRadius > maxRadius) {
            return plain;
        }
        fade = 1.0 - pow(currentRadius / maxRadius, 2.0);
    }
    var dir = uv - u.m0.xy / u.inputSize.xy;
    dir.y *= u.inputSize.y / u.inputSize.x;
    let dist = length(dir);
    if (dist <= 0.0 || dist < currentRadius - halfWavelength || dist > currentRadius + halfWavelength) {
        return plain;
    }
    let diff = (dist - currentRadius) / halfWavelength;
    let p = 1.0 - diff * diff;
    let strength = 1.25 * sin(diff * 3.14159) * p * u.m1.x * fade;
    let coord = uv + normalize(dir) * strength / u.inputSize.xy;
    let clamped = clamp(coord, u.inputClamp.xy, u.inputClamp.zw);
    var color = textureSampleLevel(source, sourceSampler, clamped, 0.0);
    color *= max(0.0, 1.0 - length(coord - clamped));
    return vec4<f32>(color.rgb * (1.0 + (u.m1.z - 1.0) * p * fade), color.a);
}
