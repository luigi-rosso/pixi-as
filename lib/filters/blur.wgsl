struct Uniforms {
    inputSize: vec4<f32>,
    inputClamp: vec4<f32>,
    // The uv distance between two taps.
    step: vec4<f32>,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var source: texture_2d<f32>;
@group(0) @binding(2) var sourceSampler: sampler;

fn tap(uv: vec2<f32>, offset: vec2<f32>) -> vec4<f32> {
    return textureSample(source, sourceSampler, clamp(uv + u.step.xy * offset, u.inputClamp.xy, u.inputClamp.zw));
}

fn pair(uv: vec2<f32>, distance: f32, weight: f32) -> vec4<f32> {
    return (tap(uv, vec2<f32>(distance)) + tap(uv, vec2<f32>(-distance))) * weight;
}

// PixiJS's Gaussian kernels, one entry point per kernel size.
@fragment
fn fs_blur5(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.250301 + pair(uv, 1.0, 0.221461) + pair(uv, 2.0, 0.153388);
}

@fragment
fn fs_blur7(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.214607 + pair(uv, 1.0, 0.189879) + pair(uv, 2.0, 0.131514)
        + pair(uv, 3.0, 0.071303);
}

@fragment
fn fs_blur9(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.20236 + pair(uv, 1.0, 0.179044) + pair(uv, 2.0, 0.124009)
        + pair(uv, 3.0, 0.067234) + pair(uv, 4.0, 0.028532);
}

@fragment
fn fs_blur11(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.198596 + pair(uv, 1.0, 0.175713) + pair(uv, 2.0, 0.121703)
        + pair(uv, 3.0, 0.065984) + pair(uv, 4.0, 0.028002) + pair(uv, 5.0, 0.0093);
}

@fragment
fn fs_blur13(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.197641 + pair(uv, 1.0, 0.174868) + pair(uv, 2.0, 0.121117)
        + pair(uv, 3.0, 0.065666) + pair(uv, 4.0, 0.027867) + pair(uv, 5.0, 0.009255)
        + pair(uv, 6.0, 0.002406);
}

@fragment
fn fs_blur15(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return tap(uv, vec2<f32>(0.0)) * 0.197448 + pair(uv, 1.0, 0.174697) + pair(uv, 2.0, 0.120999)
        + pair(uv, 3.0, 0.065602) + pair(uv, 4.0, 0.02784) + pair(uv, 5.0, 0.009246)
        + pair(uv, 6.0, 0.002403) + pair(uv, 7.0, 0.000489);
}

// The Kawase blur of pixi-filters: the four corners around a pixel.
@fragment
fn fs_kawase(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    return (tap(uv, vec2<f32>(-1.0, 1.0)) + tap(uv, vec2<f32>(1.0, 1.0))
        + tap(uv, vec2<f32>(1.0, -1.0)) + tap(uv, vec2<f32>(-1.0, -1.0))) * 0.25;
}
