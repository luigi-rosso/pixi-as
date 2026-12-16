import { Canvas } from "rive/canvas";
import {
    GPUBindGroup, GPUBindGroupSampler, GPUBindGroupTexture, GPUBindGroupUBO, GPUBuffer, GPUCanvas,
    GPUColorAttachment, GPUColorTargetDesc, GPUPassDesc, GPUPipeline, GPUPipelineDesc, GPURenderPass,
    GPUSampler, GPUShaderModule, GPUTextureView,
} from "rive/gpu";
import { BufferUsage, Filter as SampleFilter, LoadOp, TextureFormat, WrapMode } from "rive/gpu_enums";
import { Image, ImageSampler, TriangleBuffer, VertexBuffer } from "rive/image";
import { BlendMode } from "rive/paint";
import { Renderer } from "rive/renderer";
import { Vector } from "rive/vector";
import { blendModeOf, Container } from "./container";
import { Bounds, Matrix, Point } from "./math";
import { Runtime } from "./runtime";
import { Sprite } from "./sprite";
import { drawMesh, TextureSource } from "./texture";

const SHADERS = "lib/filters/";
// Every pass's uniform block opens with the input's size and clamp, as
// PixiJS's does, and its own values follow.
const PARAMS: i32 = 8;
const UNIFORM_FLOATS: i32 = 32;
// Textures grow in steps so a frame that changes size seldom reallocates.
const SIZE_STEP: u32 = 64;
const MAX_SIZE: f64 = 4096;

function shaderNamed(name: string): GPUShaderModule? {
    let context = Runtime.context;
    if (context == null) return null;
    let shader = context.shader(SHADERS + name);
    // A project that keeps the library elsewhere still finds it by bare name.
    return shader != null ? shader : context.shader(name);
}

export class FilterProgram {
    private file: string;
    private entry: string;
    private pipeline: GPUPipeline? = null;
    private tried: bool = false;

    private static vertex: GPUShaderModule? = null;

    constructor(file: string, entry: string = "") {
        this.file = file;
        this.entry = entry;
    }

    get(format: u32): GPUPipeline? {
        if (this.tried) return this.pipeline;
        this.tried = true;
        if (FilterProgram.vertex == null) FilterProgram.vertex = shaderNamed("fullscreen");
        let fragment = shaderNamed(this.file);
        if (FilterProgram.vertex == null || fragment == null) {
            Runtime.unsupported("a filter whose shader is not in " + SHADERS);
            return null;
        }
        let color = new GPUColorTargetDesc();
        color.format = <TextureFormat>format;
        let desc = new GPUPipelineDesc();
        desc.vertexModule = FilterProgram.vertex;
        desc.fragmentModule = fragment;
        desc.fragmentEntryPoint = this.entry;
        desc.colorTargets = [color];
        this.pipeline = new GPUPipeline(desc);
        return this.pipeline;
    }
}

const samplers: Array<GPUSampler?> = [null, null, null, null, null, null];

// The sampler a texture source asks for; linear and clamped without one.
function samplerFor(source: TextureSource? = null): GPUSampler {
    let wrap = source == null ? WrapMode.clampToEdge
        : source.addressMode == "repeat" ? WrapMode.repeat
        : source.addressMode == "mirror-repeat" ? WrapMode.mirrorRepeat
        : WrapMode.clampToEdge;
    let filter = source != null && source.scaleMode == "nearest" ? SampleFilter.nearest : SampleFilter.linear;
    let index = <i32>wrap * 2 + <i32>filter;
    let existing = samplers[index];
    if (existing != null) return existing;
    let sampler = new GPUSampler(filter, filter, SampleFilter.nearest, wrap, wrap);
    samplers[index] = sampler;
    return sampler;
}

class PassSlot {
    buffer: GPUBuffer = new GPUBuffer(BufferUsage.uniform, <u32>UNIFORM_FLOATS * 4);
    group: GPUBindGroup? = null;
    program: FilterProgram? = null;
    input: i32 = -1;
    other: Image? = null;
    otherSampler: GPUSampler? = null;
}

// Where drawing lands: how world coordinates map into the target, and the
// target's size, which filters clip to.
export class RenderSpace {
    matrix: Matrix? = null;
    width: f64 = 0;
    height: f64 = 0;

    static current: RenderSpace = new RenderSpace();

    static of(root: Container, width: f64, height: f64): RenderSpace {
        let space = new RenderSpace();
        let parent = root.parent;
        if (parent != null) space.matrix = parent.worldTransform.invert();
        space.width = width;
        space.height = height;
        return space;
    }
}

// The textures one container's filters draw through: a canvas the container
// is drawn into, then GPU targets each pass writes in turn.
export class FilterChain {
    uniforms: Float32Array = new Float32Array(UNIFORM_FLOATS);
    x: f64 = 0;
    y: f64 = 0;
    resolution: f64 = 1;
    space: Matrix? = null;

    private source: Canvas = new Canvas();
    private targets: Array<GPUCanvas> = [];
    private images: Array<Image> = [];
    private views: Array<GPUTextureView?> = [null];
    private slots: Array<PassSlot> = [];
    private used: i32 = 0;
    private current: i32 = 0;
    private held: i32 = -1;
    private textureWidth: u32 = 0;
    private textureHeight: u32 = 0;
    private frameWidth: u32 = 0;
    private frameHeight: u32 = 0;
    private vertices: VertexBuffer = new VertexBuffer();
    private uvs: VertexBuffer = new VertexBuffer();
    private meshKey: f64 = -1;

    private static pass: GPUPassDesc = new GPUPassDesc();
    private static renderPass: GPURenderPass? = null;
    private static triangles: TriangleBuffer = new TriangleBuffer();

    constructor() {
        this.images.push(this.source.image);
    }

    begin(width: u32, height: u32): Renderer? {
        let textureWidth = (width + SIZE_STEP - 1) / SIZE_STEP * SIZE_STEP;
        let textureHeight = (height + SIZE_STEP - 1) / SIZE_STEP * SIZE_STEP;
        if (textureWidth != this.textureWidth || textureHeight != this.textureHeight) {
            this.resize(textureWidth, textureHeight);
        }
        this.frameWidth = width;
        this.frameHeight = height;
        this.used = 0;
        this.current = 0;
        this.held = -1;
        let u = this.uniforms;
        let w = <f32>textureWidth;
        let h = <f32>textureHeight;
        let resolution = <f32>this.resolution;
        u[0] = w / resolution;
        u[1] = h / resolution;
        u[2] = resolution / w;
        u[3] = resolution / h;
        u[4] = 0.5 / w;
        u[5] = 0.5 / h;
        u[6] = (<f32>width - 0.5) / w;
        u[7] = (<f32>height - 0.5) / h;
        return this.source.beginFrame(0);
    }

    end(): void {
        this.source.endFrame();
    }

    private resize(width: u32, height: u32): void {
        this.source.resize(width, height);
        for (let i = 0; i < this.targets.length; i++) this.targets[i].resize(width, height);
        // A view and the bind groups made from it do not outlive a resize.
        for (let i = 0; i < this.views.length; i++) this.views[i] = null;
        for (let i = 0; i < this.slots.length; i++) this.dropGroup(this.slots[i]);
        this.textureWidth = width;
        this.textureHeight = height;
    }

    private dropGroup(slot: PassSlot): void {
        let group = slot.group;
        if (group != null) group.release();
        slot.group = null;
    }

    private viewOf(index: i32): GPUTextureView? {
        let view = this.views[index];
        if (view == null) {
            view = this.images[index].view();
            this.views[index] = view;
        }
        return view;
    }

    private nextTarget(): i32 {
        let index = 1;
        while (index == this.current || index == this.held) index++;
        if (index > this.targets.length) {
            let canvas = new GPUCanvas(this.textureWidth, this.textureHeight);
            this.targets.push(canvas);
            this.images.push(canvas.image);
            this.views.push(null);
        }
        return index;
    }

    pass(program: FilterProgram, other: Image? = null, otherSampler: GPUSampler? = null): void {
        let output = this.nextTarget();
        let canvas = this.targets[output - 1];
        let pipeline = program.get(canvas.format);
        if (pipeline == null) return;
        if (this.used == this.slots.length) this.slots.push(new PassSlot());
        let slot = this.slots[this.used++];
        if (slot.group == null || slot.program != program || slot.input != this.current
            || slot.other != other || slot.otherSampler != otherSampler) {
            this.dropGroup(slot);
            let view = this.viewOf(this.current);
            if (view == null) return;
            let textures = [new GPUBindGroupTexture(1, view)];
            let samplers = [new GPUBindGroupSampler(2, samplerFor())];
            if (other != null && otherSampler != null) {
                let otherView = other.view();
                if (otherView == null) return;
                textures.push(new GPUBindGroupTexture(3, otherView));
                samplers.push(new GPUBindGroupSampler(4, otherSampler));
            }
            slot.group = new GPUBindGroup(
                pipeline.getBindGroupLayout(0), [new GPUBindGroupUBO(0, slot.buffer)], textures, samplers);
            slot.program = program;
            slot.input = this.current;
            slot.other = other;
            slot.otherSampler = otherSampler;
        }
        slot.buffer.update(0, this.uniforms.buffer);
        let desc = FilterChain.pass;
        if (desc.color.length == 0) {
            let attachment = new GPUColorAttachment();
            attachment.loadOp = LoadOp.clear;
            attachment.clearA = 0;
            desc.color = [attachment];
        }
        let pass = canvas.beginRenderPass(desc, FilterChain.renderPass);
        FilterChain.renderPass = pass;
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, slot.group!);
        pass.draw(3);
        pass.finish();
        this.current = output;
    }

    hold(): Image {
        this.held = this.current;
        return this.images[this.current];
    }

    release(): void {
        this.held = -1;
    }

    // Writes at `at` what takes this texture's uv to the uv of the sprite's
    // texture, as PixiJS's calculateSpriteMatrix does.
    spriteMatrix(sprite: Sprite, at: i32): void {
        let u = this.uniforms;
        let mapped = new Matrix(<f64>u[0], 0, 0, <f64>u[1], this.x, this.y);
        let world = sprite.worldTransform;
        let space = this.space;
        if (space != null) world.prepend(space);
        mapped.prepend(world.invert());
        let orig = sprite.texture.orig;
        mapped.scale(1 / orig.width, 1 / orig.height);
        mapped.translate(sprite.anchor.x, sprite.anchor.y);
        let frame = sprite.texture.frame;
        let source = sprite.texture.source;
        mapped.scale(frame.width / source.width, frame.height / source.height);
        mapped.translate(frame.x / source.width, frame.y / source.height);
        u[at] = <f32>mapped.a;
        u[at + 1] = <f32>mapped.b;
        u[at + 2] = <f32>mapped.c;
        u[at + 3] = <f32>mapped.d;
        u[at + 4] = <f32>mapped.tx;
        u[at + 5] = <f32>mapped.ty;
    }

    draw(renderer: Renderer, blend: BlendMode): void {
        let width = <f32>this.frameWidth;
        let height = <f32>this.frameHeight;
        let key = <f64>this.frameWidth + <f64>this.frameHeight * 65536 + <f64>this.textureWidth * 4294967296;
        if (key != this.meshKey || this.uvs.length == 0) {
            this.meshKey = key;
            let u = width / <f32>this.textureWidth;
            let v = height / <f32>this.textureHeight;
            this.vertices.reset();
            this.vertices.add2(Vector.xy(0, 0), Vector.xy(width, 0));
            this.vertices.add2(Vector.xy(width, height), Vector.xy(0, height));
            this.uvs.reset();
            this.uvs.add2(Vector.xy(0, 0), Vector.xy(u, 0));
            this.uvs.add2(Vector.xy(u, v), Vector.xy(0, v));
        }
        let triangles = FilterChain.triangles;
        if (triangles.length == 0) {
            triangles.add(0, 1, 2);
            triangles.add(0, 2, 3);
        }
        drawMesh(renderer, this.images[this.current], ImageSampler(), this.vertices, this.uvs, triangles, blend);
    }

    destroy(): void {
        for (let i = 0; i < this.slots.length; i++) {
            this.dropGroup(this.slots[i]);
            this.slots[i].buffer.release();
        }
        for (let i = 0; i < this.targets.length; i++) this.targets[i].release();
        this.source.release();
    }
}

export class FilterOptions {
    blendMode: string = "normal";
    resolution: f64 = 1;
    padding: f64 = 0;
    antialias: string = "off";
    clipToViewport: bool = true;
}

export class Filter {
    enabled: bool = true;
    blendMode: string = "normal";
    resolution: f64 = 1;
    padding: f64 = 0;
    antialias: string = "off";
    clipToViewport: bool = true;

    protected applyOptions(options: FilterOptions?): void {
        if (options == null) return;
        this.blendMode = options.blendMode;
        this.resolution = options.resolution;
        this.padding = options.padding;
        this.antialias = options.antialias;
        this.clipToViewport = options.clipToViewport;
    }

    apply(chain: FilterChain): void {}
}

export class FilterEffect {
    filters: Array<Filter>;

    private chain: FilterChain = new FilterChain();
    private bounds: Bounds = new Bounds();
    private inner: RenderSpace = new RenderSpace();

    constructor(filters: Array<Filter>) {
        this.filters = filters;
        this.inner.matrix = new Matrix();
    }

    // False when there is nothing to draw the container through, and it
    // draws as usual.
    draw(target: Container, renderer: Renderer, blend: BlendMode, mask: Sprite?): bool {
        let filters = this.filters;
        let padding: f64 = 0;
        let resolution: f64 = Infinity;
        let clip = true;
        let last: Filter? = null;
        for (let i = 0; i < filters.length; i++) {
            let filter = filters[i];
            if (!filter.enabled) continue;
            padding += filter.padding;
            resolution = Math.min(resolution, filter.resolution);
            clip = clip && filter.clipToViewport;
            last = filter;
        }
        if (last == null) {
            if (mask == null) return false;
            resolution = 1;
        }

        let outer = RenderSpace.current;
        let parent = target.parent;
        let base = parent != null ? parent.worldTransform : new Matrix();
        if (outer.matrix != null) base.prepend(outer.matrix!);
        if (base.a * base.d - base.b * base.c == 0) return true;
        let bounds = this.bounds.clear();
        let world = target.localTransform.prepend(base);
        let area = target.filterArea;
        if (area != null) {
            bounds.addFrame(area.x, area.y, area.right, area.bottom, world);
        } else {
            target.collectBounds(bounds, world);
        }
        if (clip) {
            bounds.minX = Math.max(bounds.minX, 0);
            bounds.minY = Math.max(bounds.minY, 0);
            bounds.maxX = Math.min(bounds.maxX, outer.width > 0 ? outer.width : Runtime.width);
            bounds.maxY = Math.min(bounds.maxY, outer.height > 0 ? outer.height : Runtime.height);
        }
        padding = Math.trunc(padding);
        let x = Math.floor(bounds.minX * resolution) / resolution - padding;
        let y = Math.floor(bounds.minY * resolution) / resolution - padding;
        let width = Math.ceil(bounds.maxX * resolution) / resolution + padding - x;
        let height = Math.ceil(bounds.maxY * resolution) / resolution + padding - y;
        if (!(width > 0 && height > 0)) return true;
        let most = Math.max(width, height) * resolution;
        if (most > MAX_SIZE) resolution *= MAX_SIZE / most;

        let chain = this.chain;
        chain.x = x;
        chain.y = y;
        chain.resolution = resolution;
        chain.space = outer.matrix;
        let frame = chain.begin(<u32>Math.ceil(width * resolution), <u32>Math.ceil(height * resolution));
        if (frame == null) return false;
        let inner = this.inner;
        let space = inner.matrix!;
        if (outer.matrix != null) space.copyFrom(outer.matrix!); else space.identity();
        space.translate(-x, -y).scale(resolution, resolution);
        inner.width = width * resolution;
        inner.height = height * resolution;
        RenderSpace.current = inner;
        frame.transform(base.clone().translate(-x, -y).scale(resolution, resolution).toMat2D());
        target.renderContent(frame, blend);
        RenderSpace.current = outer;
        chain.end();
        for (let i = 0; i < filters.length; i++) {
            if (filters[i].enabled) filters[i].apply(chain);
        }
        if (mask != null) maskPass(chain, mask, target.maskInverse, target.maskChannel);

        let back = new Matrix(1 / resolution, 0, 0, 1 / resolution, x, y);
        renderer.transform(back.prepend(base.invert()).toMat2D());
        chain.draw(renderer, last == null || last.blendMode == "normal" ? blend : blendModeOf(last.blendMode, blend));
        return true;
    }

    destroy(): void {
        this.chain.destroy();
    }
}

// The sprite whose texture masks, as PixiJS has it; any other mask clips
// to its geometry.
export function alphaMaskOf(mask: Container?): Sprite? {
    return mask != null && mask instanceof Sprite ? changetype<Sprite>(mask) : null;
}

// Draws a container through its filters and, when its mask is a sprite, the
// mask's texture. False when it has neither and draws as usual.
export function drawFiltered(target: Container, renderer: Renderer, blend: BlendMode): bool {
    let effect = target.filterEffect;
    let sprite = alphaMaskOf(target.mask);
    if (effect == null) {
        if (sprite == null) return false;
        effect = new FilterEffect([]);
        target.filterEffect = effect;
    }
    return effect.draw(target, renderer, blend, sprite);
}

// PixiJS's MaskFilter: multiplies the last result by the sprite's texture.
function maskPass(chain: FilterChain, sprite: Sprite, inverse: bool, channel: string): void {
    let texture = sprite.texture;
    let source = texture.source;
    let image = source.image;
    if (image == null || image.width == 0) return;
    let u = chain.uniforms;
    chain.spriteMatrix(sprite, PARAMS);
    let frame = texture.frame;
    let margin = (texture.width < 10 ? 0 : 0.5) / source.resolution;
    u[PARAMS + 8] = <f32>((frame.x + margin) / source.width);
    u[PARAMS + 9] = <f32>((frame.y + margin) / source.height);
    u[PARAMS + 10] = <f32>((frame.x + frame.width - margin) / source.width);
    u[PARAMS + 11] = <f32>((frame.y + frame.height - margin) / source.height);
    u[PARAMS + 12] = inverse ? 1 : 0;
    u[PARAMS + 13] = channel == "alpha" ? 1 : 0;
    chain.pass(MASK, image, samplerFor(source));
}

const BLUR: Array<FilterProgram> = [
    new FilterProgram("blur", "fs_blur5"), new FilterProgram("blur", "fs_blur7"),
    new FilterProgram("blur", "fs_blur9"), new FilterProgram("blur", "fs_blur11"),
    new FilterProgram("blur", "fs_blur13"), new FilterProgram("blur", "fs_blur15"),
];
const KAWASE = new FilterProgram("blur", "fs_kawase");
const COLOR_MATRIX = new FilterProgram("color", "fs_color_matrix");
const ALPHA = new FilterProgram("color", "fs_alpha");
const NOISE = new FilterProgram("color", "fs_noise");
const SHADOW = new FilterProgram("color", "fs_shadow");
const SHOCKWAVE = new FilterProgram("color", "fs_shockwave");
const DISPLACEMENT = new FilterProgram("displacement");
const OVER = new FilterProgram("composite", "fs_over");
const MASK = new FilterProgram("composite", "fs_mask");

export class BlurFilterOptions extends FilterOptions {
    strength: f64 = 8;
    strengthX: f64 = NaN;
    strengthY: f64 = NaN;
    quality: f64 = 4;
    kernelSize: f64 = 5;
    legacy: bool = false;
}

export class BlurFilter extends Filter {
    quality: f64 = 4;
    kernelSize: f64 = 5;
    legacy: bool = false;

    private x: f64 = 8;
    private y: f64 = 8;
    private repeat: bool = false;

    constructor(options: BlurFilterOptions? = null) {
        super();
        if (options != null) {
            this.applyOptions(options);
            this.quality = options.quality;
            this.kernelSize = options.kernelSize;
            this.legacy = options.legacy;
            this.x = isNaN(options.strengthX) ? options.strength : options.strengthX;
            this.y = isNaN(options.strengthY) ? options.strength : options.strengthY;
        }
        this.updatePadding();
    }

    get strength(): f64 { return this.x; }
    set strength(value: f64) {
        this.x = value;
        this.y = value;
        this.updatePadding();
    }

    get strengthX(): f64 { return this.x; }
    set strengthX(value: f64) {
        this.x = value;
        this.updatePadding();
    }

    get strengthY(): f64 { return this.y; }
    set strengthY(value: f64) {
        this.y = value;
        this.updatePadding();
    }

    // PixiJS's names before 8.3.
    get blur(): f64 { return this.x; }
    set blur(value: f64) { this.strength = value; }
    get blurX(): f64 { return this.x; }
    set blurX(value: f64) { this.strengthX = value; }
    get blurY(): f64 { return this.y; }
    set blurY(value: f64) { this.strengthY = value; }

    get repeatEdgePixels(): bool { return this.repeat; }
    set repeatEdgePixels(value: bool) {
        this.repeat = value;
        this.updatePadding();
    }

    updatePadding(): void {
        this.padding = this.repeat ? 0 : Math.max(Math.abs(this.x), Math.abs(this.y)) * 2;
    }

    override apply(chain: FilterChain): void {
        this.axis(chain, Math.abs(this.x), 2);
        this.axis(chain, Math.abs(this.y), 3);
    }

    // Blurs along one axis; `texel` is where the uniforms hold that axis's texel size.
    private axis(chain: FilterChain, strength: f64, texel: i32): void {
        if (strength == 0) return;
        let passes = <i32>Math.max(1, this.quality);
        let program = BLUR[<i32>Math.min(5, Math.max(0, (this.kernelSize - 5) / 2))];
        let u = chain.uniforms;
        u[PARAMS] = 0;
        u[PARAMS + 1] = 0;
        let step = strength / <f64>passes;
        if (!this.legacy) {
            // Each pass blurs half as far as the one before, and the first
            // is sized so that together they blur as far as was asked.
            let sum: f64 = 1;
            let share: f64 = 0.5;
            for (let i = 1; i < passes; i++) {
                sum += share * share;
                share *= 0.5;
            }
            step = strength / Math.sqrt(sum);
        }
        for (let i = 0; i < passes; i++) {
            u[PARAMS + texel - 2] = <f32>step * u[texel];
            chain.pass(program);
            if (!this.legacy) step *= 0.5;
        }
    }
}

function identityMatrix(): Array<f64> {
    return [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
}

function red(color: f64): f64 { return <f64>((<i32>color >> 16) & 255) / 255; }
function green(color: f64): f64 { return <f64>((<i32>color >> 8) & 255) / 255; }
function blue(color: f64): f64 { return <f64>(<i32>color & 255) / 255; }

export class ColorMatrixFilter extends Filter {
    // Four rows of five: what red, green, blue and alpha become.
    matrix: Array<f64> = identityMatrix();
    alpha: f64 = 1;

    constructor(options: FilterOptions? = null) {
        super();
        this.applyOptions(options);
    }

    override apply(chain: FilterChain): void {
        let u = chain.uniforms;
        let m = this.matrix;
        for (let i = 0; i < 20; i++) u[PARAMS + i] = <f32>m[i];
        u[PARAMS + 20] = <f32>this.alpha;
        chain.pass(COLOR_MATRIX);
    }

    private load(m: Array<f64>, multiply: bool): void {
        if (!multiply) {
            this.matrix = m;
            return;
        }
        let a = this.matrix;
        let out = new Array<f64>(20);
        for (let row = 0; row < 20; row += 5) {
            for (let column = 0; column < 5; column++) {
                out[row + column] = a[row] * m[column] + a[row + 1] * m[column + 5]
                    + a[row + 2] * m[column + 10] + a[row + 3] * m[column + 15]
                    + (column == 4 ? a[row + 4] : 0);
            }
        }
        this.matrix = out;
    }

    brightness(b: f64, multiply: bool = false): void {
        this.load([b, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    tint(color: f64, multiply: bool = false): void {
        this.load([red(color), 0, 0, 0, 0, 0, green(color), 0, 0, 0, 0, 0, blue(color), 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    greyscale(scale: f64, multiply: bool = false): void {
        this.load([scale, scale, scale, 0, 0, scale, scale, scale, 0, 0, scale, scale, scale, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    grayscale(scale: f64, multiply: bool = false): void {
        this.greyscale(scale, multiply);
    }

    blackAndWhite(multiply: bool = false): void {
        this.load([0.3, 0.6, 0.1, 0, 0, 0.3, 0.6, 0.1, 0, 0, 0.3, 0.6, 0.1, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    hue(rotation: f64, multiply: bool = false): void {
        let radians = rotation / 180 * Math.PI;
        let cosR = Math.cos(radians);
        let sinR = Math.sin(radians);
        let w: f64 = 1.0 / 3.0;
        let sqrW = Math.sqrt(w);
        let near = cosR + (1 - cosR) * w;
        let minus = w * (1 - cosR) - sqrW * sinR;
        let plus = w * (1 - cosR) + sqrW * sinR;
        this.load([near, minus, plus, 0, 0, plus, near, minus, 0, 0, minus, plus, near, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    contrast(amount: f64, multiply: bool = false): void {
        let v = amount + 1;
        let o = -0.5 * (v - 1);
        this.load([v, 0, 0, 0, o, 0, v, 0, 0, o, 0, 0, v, 0, o, 0, 0, 0, 1, 0], multiply);
    }

    saturate(amount: f64 = 0, multiply: bool = false): void {
        let x = amount * 2 / 3 + 1;
        let y = (x - 1) * -0.5;
        this.load([x, y, y, 0, 0, y, x, y, 0, 0, y, y, x, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    desaturate(): void {
        this.saturate(-1);
    }

    negative(multiply: bool = false): void {
        this.load([-1, 0, 0, 1, 0, 0, -1, 0, 1, 0, 0, 0, -1, 1, 0, 0, 0, 0, 1, 0], multiply);
    }

    sepia(multiply: bool = false): void {
        this.load([
            0.393, 0.7689999, 0.18899999, 0, 0,
            0.349, 0.6859999, 0.16799999, 0, 0,
            0.272, 0.5339999, 0.13099999, 0, 0,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    technicolor(multiply: bool = false): void {
        this.load([
            1.9125277891456083, -0.8545344976951645, -0.09155508482755585, 0, 0.046249425232852304,
            -0.3087833385928097, 1.7658908555458428, -0.10601743074722245, 0, -0.2758903984886823,
            -0.231103377548616, -0.7501899197440212, 1.847597816108189, 0, 0.12137623870388682,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    polaroid(multiply: bool = false): void {
        this.load([
            1.438, -0.062, -0.062, 0, 0,
            -0.122, 1.378, -0.122, 0, 0,
            -0.016, -0.016, 1.483, 0, 0,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    toBGR(multiply: bool = false): void {
        this.load([0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    kodachrome(multiply: bool = false): void {
        this.load([
            1.1285582396593525, -0.3967382283601348, -0.03992559172921793, 0, 0.24991995145868634,
            -0.16404339962244616, 1.0835251566291304, -0.05498805115633132, 0, 0.09698983488904393,
            -0.16786010706155763, -0.5603416277695248, 1.6014850761964943, 0, 0.13972481597886063,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    browni(multiply: bool = false): void {
        this.load([
            0.5997023498159715, 0.34553243048391263, -0.2708298674538042, 0, 0.1860075629647401,
            -0.037703249837783157, 0.8609577587992641, 0.15059552388459913, 0, -0.14497417640467167,
            0.24113635128153335, -0.07441037908422492, 0.44972182064877153, 0, -0.029655197167024642,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    vintage(multiply: bool = false): void {
        this.load([
            0.6279345635605994, 0.3202183420819367, -0.03965408211312453, 0, 0.037848179746251466,
            0.02578397704808868, 0.6441188644374771, 0.03259127616149294, 0, 0.029265996770472907,
            0.0466055556782719, -0.0851232987247891, 0.5241648018700465, 0, 0.020232119953863904,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    // A zero leaves an argument at PixiJS's default.
    colorTone(desaturation: f64 = 0, toned: f64 = 0, lightColor: f64 = 0, darkColor: f64 = 0, multiply: bool = false): void {
        if (desaturation == 0) desaturation = 0.2;
        if (toned == 0) toned = 0.15;
        if (lightColor == 0) lightColor = 0xffe580;
        if (darkColor == 0) darkColor = 0x338000;
        let lR = red(lightColor);
        let lG = green(lightColor);
        let lB = blue(lightColor);
        let dR = red(darkColor);
        let dG = green(darkColor);
        let dB = blue(darkColor);
        this.load([
            0.3, 0.59, 0.11, 0, 0,
            lR, lG, lB, desaturation, 0,
            dR, dG, dB, toned, 0,
            lR - dR, lG - dG, lB - dB, 0, 0,
        ], multiply);
    }

    night(intensity: f64 = 0, multiply: bool = false): void {
        if (intensity == 0) intensity = 0.1;
        this.load([
            intensity * -2, -intensity, 0, 0, 0,
            -intensity, 0, intensity, 0, 0,
            0, intensity, intensity * 2, 0, 0,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    predator(amount: f64, multiply: bool = false): void {
        this.load([
            11.224130630493164 * amount, -4.794486999511719 * amount, -2.8746118545532227 * amount, 0, 0.40342438220977783 * amount,
            -3.6330697536468506 * amount, 9.193157196044922 * amount, -2.951810836791992 * amount, 0, -1.316135048866272 * amount,
            -3.2184197902679443 * amount, -4.2375030517578125 * amount, 7.476448059082031 * amount, 0, 0.8044459223747253 * amount,
            0, 0, 0, 1, 0,
        ], multiply);
    }

    lsd(multiply: bool = false): void {
        this.load([2, -0.4, 0.5, 0, 0, -0.5, 2, -0.4, 0, 0, -0.4, -0.5, 3, 0, 0, 0, 0, 0, 1, 0], multiply);
    }

    reset(): void {
        this.matrix = identityMatrix();
    }
}

export class DisplacementFilterOptions extends FilterOptions {
    sprite: Sprite? = null;
    scale: Point? = null;
}

export class DisplacementFilter extends Filter {
    scale: Point = new Point(20, 20);

    private sprite: Sprite;

    constructor(options: DisplacementFilterOptions) {
        super();
        this.applyOptions(options);
        this.sprite = options.sprite!;
        this.sprite.renderable = false;
        if (options.scale != null) this.scale.copyFrom(options.scale!);
    }

    override apply(chain: FilterChain): void {
        let source = this.sprite.texture.source;
        let image = source.image;
        if (image == null || image.width == 0) return;
        let u = chain.uniforms;
        chain.spriteMatrix(this.sprite, PARAMS);
        let wt = this.sprite.worldTransform;
        let lenX = Math.sqrt(wt.a * wt.a + wt.b * wt.b);
        let lenY = Math.sqrt(wt.c * wt.c + wt.d * wt.d);
        if (lenX == 0 || lenY == 0) return;
        u[PARAMS + 8] = <f32>(wt.a / lenX);
        u[PARAMS + 9] = <f32>(wt.b / lenX);
        u[PARAMS + 10] = <f32>(wt.c / lenY);
        u[PARAMS + 11] = <f32>(wt.d / lenY);
        u[PARAMS + 12] = <f32>this.scale.x;
        u[PARAMS + 13] = <f32>this.scale.y;
        chain.pass(DISPLACEMENT, image, samplerFor(source));
    }
}

export class AlphaFilterOptions extends FilterOptions {
    alpha: f64 = 1;
}

export class AlphaFilter extends Filter {
    alpha: f64 = 1;

    constructor(options: AlphaFilterOptions? = null) {
        super();
        this.applyOptions(options);
        if (options != null) this.alpha = options.alpha;
    }

    override apply(chain: FilterChain): void {
        chain.uniforms[PARAMS + 20] = <f32>this.alpha;
        chain.pass(ALPHA);
    }
}

export class NoiseFilterOptions extends FilterOptions {
    noise: f64 = 0.5;
    seed: f64 = NaN;
}

export class NoiseFilter extends Filter {
    noise: f64 = 0.5;
    seed: f64 = Math.random();

    constructor(options: NoiseFilterOptions? = null) {
        super();
        this.applyOptions(options);
        if (options != null) {
            this.noise = options.noise;
            if (!isNaN(options.seed)) this.seed = options.seed;
        }
    }

    override apply(chain: FilterChain): void {
        chain.uniforms[PARAMS + 20] = <f32>this.noise;
        chain.uniforms[PARAMS + 21] = <f32>this.seed;
        chain.pass(NOISE);
    }
}

export class ShockwaveFilterOptions extends FilterOptions {
    center: Point? = null;
    speed: f64 = 500;
    amplitude: f64 = 30;
    wavelength: f64 = 160;
    brightness: f64 = 1;
    radius: f64 = -1;
    time: f64 = 0;
}

export class ShockwaveFilter extends Filter {
    center: Point = new Point();
    speed: f64 = 500;
    amplitude: f64 = 30;
    wavelength: f64 = 160;
    brightness: f64 = 1;
    radius: f64 = -1;
    time: f64 = 0;

    get centerX(): f64 { return this.center.x; }
    set centerX(value: f64) { this.center.x = value; }
    get centerY(): f64 { return this.center.y; }
    set centerY(value: f64) { this.center.y = value; }

    constructor(options: ShockwaveFilterOptions? = null) {
        super();
        this.applyOptions(options);
        if (options == null) return;
        if (options.center != null) this.center.copyFrom(options.center!);
        this.speed = options.speed;
        this.amplitude = options.amplitude;
        this.wavelength = options.wavelength;
        this.brightness = options.brightness;
        this.radius = options.radius;
        this.time = options.time;
    }

    override apply(chain: FilterChain): void {
        let u = chain.uniforms;
        u[PARAMS] = <f32>this.center.x;
        u[PARAMS + 1] = <f32>this.center.y;
        u[PARAMS + 2] = <f32>this.time;
        u[PARAMS + 3] = <f32>this.speed;
        u[PARAMS + 4] = <f32>this.amplitude;
        u[PARAMS + 5] = <f32>this.wavelength;
        u[PARAMS + 6] = <f32>this.brightness;
        u[PARAMS + 7] = <f32>this.radius;
        chain.pass(SHOCKWAVE);
    }
}

export class DropShadowFilterOptions extends FilterOptions {
    offset: Point? = null;
    color: f64 = 0x000000;
    alpha: f64 = 0.5;
    shadowOnly: bool = false;
    kernels: Array<f64>? = null;
    blur: f64 = 2;
    quality: f64 = 3;
    pixelSize: Point? = null;
}

// The DropShadowFilter of the pixi-filters package.
export class DropShadowFilter extends Filter {
    color: f64 = 0x000000;
    alpha: f64 = 0.5;
    shadowOnly: bool = false;
    pixelSize: Point = new Point(1, 1);

    private offsetValue: Point = new Point(4, 4);
    private blurValue: f64 = 2;
    private qualityValue: f64 = 3;
    private kernelsValue: Array<f64>? = null;

    constructor(options: DropShadowFilterOptions? = null) {
        super();
        if (options != null) {
            this.applyOptions(options);
            if (options.offset != null) this.offsetValue.copyFrom(options.offset!);
            this.color = options.color;
            this.alpha = options.alpha;
            this.shadowOnly = options.shadowOnly;
            this.kernelsValue = options.kernels;
            this.blurValue = options.blur;
            this.qualityValue = options.quality;
            if (options.pixelSize != null) this.pixelSize.copyFrom(options.pixelSize!);
        }
        this.updatePadding();
    }

    get offset(): Point { return this.offsetValue; }
    set offset(value: Point) {
        this.offsetValue.copyFrom(value);
        this.updatePadding();
    }

    get offsetX(): f64 { return this.offsetValue.x; }
    set offsetX(value: f64) {
        this.offsetValue.x = value;
        this.updatePadding();
    }

    get offsetY(): f64 { return this.offsetValue.y; }
    set offsetY(value: f64) {
        this.offsetValue.y = value;
        this.updatePadding();
    }

    get blur(): f64 { return this.blurValue; }
    set blur(value: f64) {
        this.blurValue = value;
        this.updatePadding();
    }

    get quality(): f64 { return this.qualityValue; }
    set quality(value: f64) {
        this.qualityValue = value;
        this.updatePadding();
    }

    get kernels(): Array<f64>? { return this.kernelsValue; }
    set kernels(value: Array<f64>?) { this.kernelsValue = value; }

    updatePadding(): void {
        let offset = Math.max(Math.abs(this.offsetValue.x), Math.abs(this.offsetValue.y));
        this.padding = offset + this.blurValue * 2 + this.qualityValue * 4;
    }

    override apply(chain: FilterChain): void {
        let u = chain.uniforms;
        let original = chain.hold();
        u[PARAMS] = <f32>red(this.color);
        u[PARAMS + 1] = <f32>green(this.color);
        u[PARAMS + 2] = <f32>blue(this.color);
        u[PARAMS + 3] = <f32>this.alpha;
        u[PARAMS + 4] = <f32>this.offsetValue.x * u[2];
        u[PARAMS + 5] = <f32>this.offsetValue.y * u[3];
        chain.pass(SHADOW);
        let kernels = this.kernelsValue;
        let passes = kernels != null ? kernels.length : this.blurValue > 0 ? <i32>Math.max(1, this.qualityValue) : 1;
        // Without kernels each pass reaches less far than the one before, down from the blur.
        let kernel = this.blurValue;
        let step = this.blurValue / <f64>passes;
        for (let i = 0; i < passes; i++) {
            let reach = <f32>((kernels != null ? kernels[i] : kernel) + 0.5);
            u[PARAMS] = reach * <f32>this.pixelSize.x * u[2];
            u[PARAMS + 1] = reach * <f32>this.pixelSize.y * u[3];
            chain.pass(KAWASE);
            kernel -= step;
        }
        if (!this.shadowOnly) chain.pass(OVER, original, samplerFor());
        chain.release();
    }
}
