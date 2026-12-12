struct Uniforms {
    inputSize: vec4<f32>,
    inputClamp: vec4<f32>,
    // Takes this texture's uv to the mask's: a, b, c, d, then tx, ty.
    matrix: vec4<f32>,
    translate: vec4<f32>,
    maskClamp: vec4<f32>,
    // x is 1 for an inverse mask, y is 1 to read the mask's alpha rather than its red.
    options: vec4<f32>,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var source: texture_2d<f32>;
@group(0) @binding(2) var sourceSampler: sampler;
@group(0) @binding(3) var other: texture_2d<f32>;
@group(0) @binding(4) var otherSampler: sampler;

// PixiJS's alpha mask: the source times the mask sprite's texture.
@fragment
fn fs_mask(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let maskUv = u.matrix.xy * uv.x + u.matrix.zw * uv.y + u.translate.xy;
    let inside = step(3.5, step(u.maskClamp.x, maskUv.x) + step(u.maskClamp.y, maskUv.y)
        + step(maskUv.x, u.maskClamp.z) + step(maskUv.y, u.maskClamp.w));
    let mask = textureSample(other, otherSampler, maskUv);
    let amount = mix(mask.a * mask.r, mask.a, u.options.y) * inside;
    return textureSample(source, sourceSampler, uv) * mix(amount, 1.0 - amount, u.options.x);
}

// The other texture drawn over the source.
@fragment
fn fs_over(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32> {
    let at = clamp(uv, u.inputClamp.xy, u.inputClamp.zw);
    let top = textureSample(other, otherSampler, at);
    return top + textureSample(source, sourceSampler, at) * (1.0 - top.a);
}
