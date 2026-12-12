struct Uniforms {
    inputSize: vec4<f32>,
    inputClamp: vec4<f32>,
    // Takes this texture's uv to the map's: a, b, c, d, then tx, ty.
    matrix: vec4<f32>,
    translate: vec4<f32>,
    rotation: vec4<f32>,
    scale: vec4<f32>,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var source: texture_2d<f32>;
@group(0) @binding(2) var sourceSampler: sampler;
@group(0) @binding(3) var map: texture_2d<f32>;
@group(0) @binding(4) var mapSampler: sampler;

@fragment
fn fs_main(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let mapUv = u.matrix.xy * uv.x + u.matrix.zw * uv.y + u.translate.xy;
    let shift = textureSample(map, mapSampler, mapUv).xy - 0.5;
    let offset = u.inputSize.zw * (u.rotation.xy * shift.x + u.rotation.zw * shift.y) * u.scale.xy;
    return textureSample(source, sourceSampler, clamp(uv + offset, u.inputClamp.xy, u.inputClamp.zw));
}
