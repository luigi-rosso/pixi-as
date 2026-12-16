/******************************************************************************
 * Spine Runtimes License Agreement
 * Last updated April 5, 2025. Replaces all prior versions.
 *
 * Copyright (c) 2013-2025, Esoteric Software LLC
 *
 * Integration of the Spine Runtimes into software or otherwise creating
 * derivative works of the Spine Runtimes is permitted under the terms and
 * conditions of Section 2 of the Spine Editor License Agreement:
 * http://esotericsoftware.com/spine-editor-license
 *
 * Otherwise, it is permitted to integrate the Spine Runtimes into software
 * or otherwise create derivative works of the Spine Runtimes (collectively,
 * "Products"), provided that each user of the Products must obtain their own
 * Spine Editor license and redistribution of the Products in any form must
 * include this license and copyright notice.
 *
 * THE SPINE RUNTIMES ARE PROVIDED BY ESOTERIC SOFTWARE LLC "AS IS" AND ANY
 * EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 * WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 * DISCLAIMED. IN NO EVENT SHALL ESOTERIC SOFTWARE LLC BE LIABLE FOR ANY
 * DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 * (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES,
 * BUSINESS INTERRUPTION, OR LOSS OF USE, DATA, OR PROFITS) HOWEVER CAUSED AND
 * ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
 * THE SPINE RUNTIMES, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 *****************************************************************************/
import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { TriangleBuffer, VertexBuffer } from "rive/image";
import { Vector } from "rive/vector";
import { Assets, at, Bounds, Container, ContainerOptions, drawMesh, Json, Matrix, Point, Runtime, Texture as PixiTexture, Ticker, TickerCallback, toRiveColor } from "../lib/pixi";
import { AnimationState } from "./core/AnimationState";
import { AnimationStateData } from "./core/AnimationStateData";
import { AtlasAttachmentLoader } from "./core/AtlasAttachmentLoader";
import { ClippingAttachment } from "./core/attachments/ClippingAttachment";
import { MeshAttachment } from "./core/attachments/MeshAttachment";
import { RegionAttachment } from "./core/attachments/RegionAttachment";
import { Physics, Skeleton } from "./core/Skeleton";
import { SkeletonBinary } from "./core/SkeletonBinary";
import { SkeletonClipping } from "./core/SkeletonClipping";
import { SkeletonData } from "./core/SkeletonData";
import { SkeletonJson } from "./core/SkeletonJson";
import { Slot } from "./core/Slot";
import { BlendMode as SlotBlend } from "./core/SlotData";
import { TextureRegion } from "./core/Texture";
import { TextureAtlas } from "./core/TextureAtlas";
import { Color } from "./core/Utils";
import { SpineTexture } from "./SpineTexture";

// Not honoured: a skeleton's bounds are those of what its pose draws.
export interface SpineBoundsProvider {}

export class SpineOptions extends ContainerOptions {
    skeletonData!: SkeletonData;
    autoUpdate: bool = true;
    darkTint: bool = false;
    boundsProvider: SpineBoundsProvider? = null;
    ticker: Ticker? = null;
}

export class SpineFromOptions {
    // The asset names of the skeleton's .json or .skel file and of its .atlas file.
    skeleton: string = "";
    atlas: string = "";
    scale: f64 = 1;
    autoUpdate: bool = true;
    darkTint: bool = false;
    boundsProvider: SpineBoundsProvider? = null;
    ticker: Ticker? = null;
}

export class SlotObjectOptions {
    followAttachmentTimeline: bool = false;
    followSlotColor: bool = true;
}

class SlotObject {
    slot: Slot;
    container: Container;
    options: SlotObjectOptions;

    constructor(slot: Slot, container: Container, options: SlotObjectOptions) {
        this.slot = slot;
        this.container = container;
        this.options = options;
    }
}

// What one slot draws: its attachment's triangles in the skeleton's space, then the object kept on it.
class SlotDraw {
    hasTriangles: bool = false;
    object: Container? = null;
    vertices: VertexBuffer = new VertexBuffer();
    uvs: VertexBuffer = new VertexBuffer();
    triangles: TriangleBuffer = new TriangleBuffer();
    positions: Array<f64> = [];
    texture: PixiTexture = PixiTexture.EMPTY;
    tint: f64 = 0xffffff;
    alpha: f64 = 1;
    blend: SlotBlend = SlotBlend.Normal;
}

const QUAD: Array<f64> = [0, 1, 2, 2, 3, 0];

export class Spine extends Container {
    skeleton: Skeleton;
    state: AnimationState;
    beforeUpdateWorldTransforms: ((object: Spine) => void)? = null;
    afterUpdateWorldTransforms: ((object: Spine) => void)? = null;

    private static skeletons: Map<string, SkeletonData> = new Map<string, SkeletonData>();
    private static atlases: Map<string, TextureAtlas> = new Map<string, TextureAtlas>();

    private autoUpdateValue: bool = false;
    private ticker: Ticker;
    private onTick: TickerCallback;
    private hasNeverUpdated: bool = true;
    private stateChanged: bool = true;
    private clipper: SkeletonClipping = new SkeletonClipping();
    // One for each slot, by the slot's index, and the ones this pose draws, back to front.
    private draws: Array<SlotDraw> = [];
    private drawn: Array<SlotDraw> = [];
    private world: Array<f64> = [];
    private slotObjects: Array<SlotObject> = [];

    constructor(options: SpineOptions) {
        super(options);
        Skeleton.yDown = true;
        let skeletonData = options.skeletonData;
        this.skeleton = new Skeleton(skeletonData);
        this.state = new AnimationState(new AnimationStateData(skeletonData));
        if (options.darkTint) Runtime.unsupported("Spine dark tint");
        if (options.boundsProvider != null) Runtime.unsupported("Spine boundsProvider");
        for (let i = 0; i < this.skeleton.slots.length; i++) {
            this.draws.push(new SlotDraw());
            if (this.skeleton.slots[i].data.darkColor != null) Runtime.unsupported("Spine dark tint");
        }
        let given = options.ticker;
        this.ticker = given != null ? given : Ticker.shared;
        this.onTick = (ticker: Ticker): void => {
            if (this.destroyed) this.autoUpdate = false;
            else this.update(ticker.deltaMS / 1000);
        };
        this.autoUpdate = options.autoUpdate;
    }

    // Makes a skeleton from a .json or .skel asset and its .atlas asset; the parsed data is shared by every call that names them.
    static from(options: SpineFromOptions): Spine {
        let key = options.skeleton + "-" + options.atlas + "-" + options.scale.toString();
        if (!Spine.skeletons.has(key)) Spine.skeletons.set(key, Spine.read(options.skeleton, options.atlas, options.scale));
        return new Spine({
            skeletonData: Spine.skeletons.get(key), autoUpdate: options.autoUpdate, darkTint: options.darkTint,
            boundsProvider: options.boundsProvider, ticker: options.ticker,
        });
    }

    private static atlas(source: string): TextureAtlas {
        let name = Assets.nameOf(source) + ".atlas";
        if (Spine.atlases.has(name)) return Spine.atlases.get(name);
        let text = Assets.text(name);
        if (text == null) Runtime.log("pixi: no Spine atlas asset named '" + name + "' for " + source);
        let atlas = new TextureAtlas(text != null ? text : "");
        for (let i = 0; i < atlas.pages.length; i++) {
            let page = atlas.pages[i];
            if (page.pma) Runtime.unsupported("Spine premultiplied alpha (" + page.name + " draws with darker edges)");
            page.setTexture(new SpineTexture(Assets.get(page.name)));
        }
        Spine.atlases.set(name, atlas);
        return atlas;
    }

    private static read(skeleton: string, atlas: string, scale: f64): SkeletonData {
        let loader = new AtlasAttachmentLoader(Spine.atlas(atlas));
        let name = Assets.nameOf(skeleton);
        if (Assets.resolve(skeleton).endsWith(".skel")) {
            let bytes = Assets.bytes(name + ".skel");
            if (bytes != null) {
                let binary = new SkeletonBinary(loader);
                binary.scale = scale;
                return binary.readSkeletonData(Uint8Array.wrap(bytes));
            }
        } else {
            let text = Assets.text(name);
            if (text != null) {
                let json = new SkeletonJson(loader);
                json.scale = scale;
                return json.readSkeletonData(Json.of(text));
            }
        }
        Runtime.log("pixi: no Spine skeleton asset named '" + name + "' for " + skeleton);
        return new SkeletonData();
    }

    get autoUpdate(): bool { return this.autoUpdateValue; }
    set autoUpdate(value: bool) {
        if (value && !this.autoUpdateValue) this.ticker.add(this.onTick);
        else if (!value && this.autoUpdateValue) this.ticker.remove(this.onTick);
        this.autoUpdateValue = value;
    }

    // Advances the animation state and poses the skeleton; call it each frame when autoUpdate is off.
    update(seconds: f64): void {
        this.hasNeverUpdated = false;
        this.state.update(seconds);
        this.skeleton.update(seconds);
        this.state.apply(this.skeleton);
        let before = this.beforeUpdateWorldTransforms;
        if (before != null) before(this);
        this.skeleton.updateWorldTransform(Physics.update);
        let after = this.afterUpdateWorldTransforms;
        if (after != null) after(this);
        for (let i = 0; i < this.slotObjects.length; i++) this.updateSlotObject(this.slotObjects[i]);
        this.stateChanged = true;
    }

    // Keeps a container on a slot's bone, drawn at the slot's place in the draw order.
    addSlotObject<T>(slot: T, container: Container, options: SlotObjectOptions? = null): void {
        let found = this.slotOf<T>(slot);
        if (found == null) {
            Runtime.log("pixi: Spine.addSlotObject found no such slot");
            return;
        }
        this.removeSlotObject<Slot>(found);
        this.addChild(container);
        container.includeInBuild = false;
        this.draws[<i32>found.data.index].object = container;
        this.stateChanged = true;
        let object = new SlotObject(found, container, options != null ? options : new SlotObjectOptions());
        this.slotObjects.push(object);
        this.updateSlotObject(object);
    }

    removeSlotObject<T>(slot: T): void {
        let found = this.slotOf<T>(slot);
        for (let i = this.slotObjects.length - 1; i >= 0; i--) {
            let object = this.slotObjects[i];
            if (object.slot != found) continue;
            this.removeChild(object.container);
            object.container.includeInBuild = true;
            this.draws[<i32>object.slot.data.index].object = null;
            this.stateChanged = true;
            this.slotObjects.splice(i, 1);
        }
    }

    getSlotObject<T>(slot: T): Container? {
        let found = this.slotOf<T>(slot);
        for (let i = 0; i < this.slotObjects.length; i++) {
            if (this.slotObjects[i].slot == found) return this.slotObjects[i].container;
        }
        return null;
    }

    // A slot by its name, its index or itself.
    private slotOf<T>(slot: T): Slot? {
        if (isString<T>()) return this.skeleton.findSlot(changetype<string>(slot));
        if (isFloat<T>() || isInteger<T>()) return at(this.skeleton.slots, <f64>slot);
        return changetype<Slot>(slot);
    }

    private updateSlotObject(object: SlotObject): void {
        let slot = object.slot;
        let container = object.container;
        let color = this.skeleton.color;
        let alpha = color.a * slot.color.a;
        container.visible = this.skeleton.drawOrder.includes(slot) && this.alpha > 0 && alpha > 0
            && (!object.options.followAttachmentTimeline || slot.getAttachment() != null);
        if (!container.visible) return;
        let bone = slot.bone;
        let a = bone.a;
        let b = bone.c;
        let c = -bone.b;
        let d = -bone.d;
        // How Pixi reads a rotation, a skew and a scale back out of a matrix.
        let skewX = -Math.atan2(-c, d);
        let skewY = Math.atan2(b, a);
        let delta = Math.abs(skewX + skewY);
        let plain = delta < 0.00001 || Math.abs(Math.PI * 2 - delta) < 0.00001;
        container.rotation = plain ? skewY : 0;
        container.skew.set(plain ? 0 : skewX, plain ? 0 : skewY);
        container.scale.set(Math.sqrt(a * a + b * b), Math.sqrt(c * c + d * d));
        container.position.set(bone.worldX, bone.worldY);
        container.alpha = alpha;
        if (object.options.followSlotColor) container.tint = tintOf(color.r * slot.color.r, color.g * slot.color.g, color.b * slot.color.b);
    }

    // Brings what each slot draws up to the skeleton's pose.
    private pose(): void {
        if (this.hasNeverUpdated) this.update(0);
        if (!this.stateChanged) return;
        this.stateChanged = false;
        let skeleton = this.skeleton;
        let clipper = this.clipper;
        let order = skeleton.drawOrder;
        this.drawn.length = 0;
        for (let i = 0; i < order.length; i++) {
            let slot = order[i];
            let attachment = slot.getAttachment();
            let draw = this.draws[<i32>slot.data.index];
            draw.hasTriangles = false;
            if (draw.object != null) this.drawn.push(draw);
            if (attachment instanceof ClippingAttachment) {
                clipper.clipStart(slot, attachment);
                continue;
            }
            let world = this.world;
            let uvs: Array<f64>? = null;
            let triangles = QUAD;
            let tint: Color? = null;
            let texture: PixiTexture? = null;
            if (attachment instanceof RegionAttachment) {
                world.length = 8;
                attachment.computeWorldVertices(slot, world, 0, 2);
                uvs = attachment.uvs;
                tint = attachment.color;
                texture = textureOf(attachment.region);
            } else if (attachment instanceof MeshAttachment) {
                world.length = <i32>attachment.worldVerticesLength;
                attachment.computeWorldVertices(slot, 0, attachment.worldVerticesLength, world, 0, 2);
                uvs = attachment.uvs;
                triangles = attachment.triangles;
                tint = attachment.color;
                texture = textureOf(attachment.region);
            }
            if (uvs != null && tint != null && texture != null) {
                let alpha = skeleton.color.a * slot.color.a * tint.a;
                if (clipper.isClipping()) {
                    clipper.clipTrianglesUnpacked(world, triangles, triangles.length, uvs);
                    world = clipper.clippedVertices;
                    uvs = clipper.clippedUVs;
                    triangles = clipper.clippedTriangles;
                }
                if (alpha > 0 && triangles.length > 0) {
                    draw.hasTriangles = true;
                    draw.positions = world.slice(0);
                    fill(draw.vertices, world);
                    fill(draw.uvs, uvs);
                    draw.triangles.reset();
                    for (let t = 0; t + 2 < triangles.length; t += 3) {
                        draw.triangles.add(<u32>triangles[t], <u32>triangles[t + 1], <u32>triangles[t + 2]);
                    }
                    draw.texture = texture;
                    draw.tint = tintOf(skeleton.color.r * slot.color.r * tint.r, skeleton.color.g * slot.color.g * tint.g,
                        skeleton.color.b * slot.color.b * tint.b);
                    draw.alpha = alpha;
                    draw.blend = slot.data.blendMode;
                    if (draw.object == null) this.drawn.push(draw);
                }
            }
            clipper.clipEndWithSlot(slot);
        }
        clipper.clipEnd();
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        this.pose();
        for (let i = 0; i < this.drawn.length; i++) {
            let draw = this.drawn[i];
            this.drawTriangles(draw, renderer, blend);
            let object = draw.object;
            if (object != null) object.render(renderer, blend);
        }
    }

    private drawTriangles(draw: SlotDraw, renderer: Renderer, blend: BlendMode): void {
        let source = draw.texture.source;
        let image = source.image;
        if (!draw.hasTriangles || image == null || !source.loaded) return;
        let mode = draw.blend == SlotBlend.Additive ? BlendMode.additive : draw.blend == SlotBlend.Multiply ? BlendMode.multiply
            : draw.blend == SlotBlend.Screen ? BlendMode.screen : blend;
        let tinted = draw.tint != 0xffffff;
        if (tinted) {
            renderer.save();
            renderer.modulateColor(toRiveColor(draw.tint, 1));
        }
        drawMesh(renderer, image, source.sampler, draw.vertices, draw.uvs, draw.triangles, mode, <f32>draw.alpha);
        if (tinted) renderer.restore();
    }

    override addOwnBounds(bounds: Bounds, matrix: Matrix?): void {
        this.pose();
        for (let i = 0; i < this.drawn.length; i++) {
            if (!this.drawn[i].hasTriangles) continue;
            let p = this.drawn[i].positions;
            for (let v = 0; v + 1 < p.length; v += 2) {
                if (matrix != null) bounds.addPoint(matrix.a * p[v] + matrix.c * p[v + 1] + matrix.tx, matrix.b * p[v] + matrix.d * p[v + 1] + matrix.ty);
                else bounds.addPoint(p[v], p[v + 1]);
            }
        }
    }

    override containsPoint(point: Point): bool {
        let bounds = new Bounds();
        this.addOwnBounds(bounds, null);
        return bounds.contains(point.x, point.y);
    }
}

function textureOf(region: TextureRegion?): PixiTexture? {
    let texture = region != null ? region.texture : null;
    return texture != null ? (texture as SpineTexture).texture : null;
}

function tintOf(r: f64, g: f64, b: f64): f64 {
    return (<f64>(<i32>(255 * r) << 16)) + (<f64>(<i32>(255 * g) << 8)) + <f64><i32>(255 * b);
}

function fill(buffer: VertexBuffer, data: Array<f64>): void {
    buffer.reset();
    for (let i = 0; i + 1 < data.length; i += 2) buffer.add(Vector.xy(<f32>data[i], <f32>data[i + 1]));
}
