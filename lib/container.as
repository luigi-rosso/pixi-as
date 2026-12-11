import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { FillRule, Path } from "rive/path";
import { Vector } from "rive/vector";
import { Mat2D } from "rive/mat2d";
import { Bounds, DEG_TO_RAD, HitArea, Matrix, Point, RAD_TO_DEG } from "./math";
import { toRiveColor } from "./color";

export class FederatedPointerEvent {
    type: string = "";
    global: Point = new Point();
    client: Point = new Point();
    screen: Point = new Point();
    movement: Point = new Point();
    target: Container? = null;
    currentTarget: Container? = null;
    pointerId: f64 = 0;
    pointerType: string = "mouse";
    button: i32 = 0;
    buttons: i32 = 0;
    deltaX: f64 = 0;
    deltaY: f64 = 0;
    timeStamp: f64 = 0;
    propagationStopped: bool = false;
    defaultPrevented: bool = false;

    get globalX(): f64 { return this.global.x; }
    get globalY(): f64 { return this.global.y; }
    get clientX(): f64 { return this.global.x; }
    get clientY(): f64 { return this.global.y; }
    get x(): f64 { return this.global.x; }
    get y(): f64 { return this.global.y; }

    // Pixi 7 code reads event.data.global.
    get data(): FederatedPointerEvent { return this; }

    stopPropagation(): void {
        this.propagationStopped = true;
    }

    stopImmediatePropagation(): void {
        this.propagationStopped = true;
    }

    preventDefault(): void {
        this.defaultPrevented = true;
    }

    getLocalPosition(container: Container, out: Point? = null): Point {
        return container.toLocal(this.global, null, out);
    }
}

export type FederatedEvent = FederatedPointerEvent;
export type FederatedWheelEvent = FederatedPointerEvent;
export type EventListener = (event: FederatedPointerEvent) => void;

class ListenerEntry {
    fn: EventListener;
    once: bool;

    constructor(fn: EventListener, once: bool) {
        this.fn = fn;
        this.once = once;
    }
}

export class DestroyOptions {
    children: bool = false;
    texture: bool = false;
    textureSource: bool = false;
    context: bool = false;
    style: bool = false;
}

export function blendModeOf(name: string, inherited: BlendMode): BlendMode {
    if (name == "inherit") return inherited;
    if (name == "normal") return BlendMode.srcOver;
    if (name == "add") return BlendMode.additive;
    if (name == "multiply") return BlendMode.multiply;
    if (name == "screen") return BlendMode.screen;
    if (name == "overlay") return BlendMode.overlay;
    if (name == "darken") return BlendMode.darken;
    if (name == "lighten") return BlendMode.lighten;
    if (name == "color-dodge") return BlendMode.colorDodge;
    if (name == "color-burn") return BlendMode.colorBurn;
    if (name == "hard-light") return BlendMode.hardLight;
    if (name == "soft-light") return BlendMode.softLight;
    if (name == "difference") return BlendMode.difference;
    if (name == "exclusion") return BlendMode.exclusion;
    if (name == "hue") return BlendMode.hue;
    if (name == "saturation") return BlendMode.saturation;
    if (name == "color") return BlendMode.color;
    if (name == "luminosity") return BlendMode.luminosity;
    return BlendMode.srcOver;
}

// What a constructor takes; a field left at its default is not applied.
export class ContainerOptions {
    label: string = "";
    x: f64 = NaN;
    y: f64 = NaN;
    position: Point? = null;
    scale: Point? = null;
    pivot: Point? = null;
    origin: Point? = null;
    skew: Point? = null;
    rotation: f64 = 0;
    angle: f64 = 0;
    alpha: f64 = 1;
    visible: bool = true;
    renderable: bool = true;
    tint: f64 = 0xffffff;
    blendMode: string = "inherit";
    eventMode: string = "passive";
    interactive: bool = false;
    interactiveChildren: bool = true;
    cursor: string = "default";
    hitArea: HitArea? = null;
    zIndex: f64 = 0;
    sortableChildren: bool = false;
    isRenderGroup: bool = false;
    width: f64 = NaN;
    height: f64 = NaN;
    children: Array<Container>? = null;
    parent: Container? = null;
    mask: Container? = null;
}

export class MaskOptions {
    mask: Container? = null;
    inverse: bool = false;
}

export class Container {
    label: string = "";
    position: Point = new Point();
    scale: Point = new Point(1, 1);
    pivot: Point = new Point();
    origin: Point = new Point();
    skew: Point = new Point();
    rotation: f64 = 0;
    alpha: f64 = 1;
    isRenderGroup: bool = false;
    roundPixels: bool = false;
    cullable: bool = false;
    visible: bool = true;
    renderable: bool = true;
    children: Array<Container> = [];
    parent: Container? = null;
    sortableChildren: bool = false;
    tint: f64 = 0xffffff;
    blendMode: string = "inherit";
    eventMode: string = "passive";
    interactiveChildren: bool = true;
    cursor: string = "default";
    hitArea: HitArea? = null;
    destroyed: bool = false;
    // How many containers use this one as their mask; a mask does not draw.
    maskUses: i32 = 0;

    private maskValue: Container? = null;
    private maskInverse: bool = false;
    private zIndexValue: f64 = 0;
    private sortDirty: bool = false;
    private listeners: Map<string, Array<ListenerEntry>>? = null;

    constructor(options: ContainerOptions? = null) {
        if (options != null) this.applyOptions(options);
    }

    protected applyOptions(o: ContainerOptions): void {
        this.label = o.label;
        if (o.position != null) this.position.copyFrom(o.position!);
        if (!isNaN(o.x)) this.position.x = o.x;
        if (!isNaN(o.y)) this.position.y = o.y;
        if (o.scale != null) this.scale.copyFrom(o.scale!);
        if (o.pivot != null) this.pivot.copyFrom(o.pivot!);
        if (o.origin != null) this.origin.copyFrom(o.origin!);
        if (o.skew != null) this.skew.copyFrom(o.skew!);
        this.rotation = o.angle != 0 ? o.angle * DEG_TO_RAD : o.rotation;
        this.alpha = o.alpha;
        this.visible = o.visible;
        this.renderable = o.renderable;
        this.tint = o.tint;
        this.blendMode = o.blendMode;
        this.eventMode = o.interactive ? "static" : o.eventMode;
        this.interactiveChildren = o.interactiveChildren;
        this.cursor = o.cursor;
        this.hitArea = o.hitArea;
        this.isRenderGroup = o.isRenderGroup;
        this.sortableChildren = o.sortableChildren;
        if (o.zIndex != 0) this.zIndex = o.zIndex;
        let children = o.children;
        if (children != null) {
            for (let i = 0; i < children.length; i++) this.addChild(children[i]);
        }
        if (o.mask != null) this.mask = o.mask;
        if (o.parent != null) o.parent!.addChild(this);
        if (!isNaN(o.width)) this.width = o.width;
        if (!isNaN(o.height)) this.height = o.height;
    }

    // Pixi's older name for label.
    get name(): string { return this.label; }
    set name(value: string) { this.label = value; }

    get x(): f64 { return this.position.x; }
    set x(value: f64) { this.position.x = value; }
    get y(): f64 { return this.position.y; }
    set y(value: f64) { this.position.y = value; }

    get angle(): f64 { return this.rotation * RAD_TO_DEG; }
    set angle(value: f64) { this.rotation = value * DEG_TO_RAD; }

    get zIndex(): f64 { return this.zIndexValue; }
    set zIndex(value: f64) {
        if (this.zIndexValue == value) return;
        this.zIndexValue = value;
        let p = this.parent;
        if (p != null) {
            p.sortableChildren = true;
            p.sortDirty = true;
        }
    }

    get interactive(): bool {
        return this.eventMode == "static" || this.eventMode == "dynamic";
    }
    set interactive(value: bool) {
        this.eventMode = value ? "static" : "passive";
    }

    get mask(): Container? { return this.maskValue; }
    set mask(value: Container?) {
        let old = this.maskValue;
        if (old != null) old.maskUses--;
        this.maskValue = value;
        if (value != null) value.maskUses++;
    }

    setMask(options: MaskOptions): void {
        this.mask = options.mask;
        this.maskInverse = options.inverse;
    }

    // Drawing is not cached here; the call is kept so ports need no edit.
    cacheAsTexture(enabled: bool = true): void {}
    updateCacheTexture(): void {}
    get isCachedAsTexture(): bool { return false; }

    get width(): f64 {
        return Math.abs(this.scale.x) * this.getLocalBounds().width;
    }
    set width(value: f64) {
        let local = this.getLocalBounds().width;
        if (local != 0) {
            this.scale.x = (this.scale.x < 0 ? -1 : 1) * value / local;
        }
    }

    get height(): f64 {
        return Math.abs(this.scale.y) * this.getLocalBounds().height;
    }
    set height(value: f64) {
        let local = this.getLocalBounds().height;
        if (local != 0) {
            this.scale.y = (this.scale.y < 0 ? -1 : 1) * value / local;
        }
    }

    setSize(width: f64, height: f64 = NaN): void {
        this.width = width;
        this.height = isNaN(height) ? width : height;
    }

    // Children

    addChild<T extends Container>(child: T): T {
        let c: Container = child;
        let old = c.parent;
        if (old != null) old.removeChild(c);
        this.children.push(c);
        c.parent = this;
        if (this.sortableChildren) this.sortDirty = true;
        return child;
    }

    addChildAt<T extends Container>(child: T, index: i32): T {
        let c: Container = child;
        let old = c.parent;
        if (old != null) old.removeChild(c);
        let at = index < 0 ? 0 : index > this.children.length ? this.children.length : index;
        insertAt(this.children, at, c);
        c.parent = this;
        if (this.sortableChildren) this.sortDirty = true;
        return child;
    }

    removeChild<T extends Container>(child: T): T {
        let c: Container = child;
        let index = this.children.indexOf(c);
        if (index >= 0) {
            this.children.splice(index, 1);
            c.parent = null;
        }
        return child;
    }

    removeChildAt(index: i32): Container {
        let child = this.children[index];
        this.children.splice(index, 1);
        child.parent = null;
        return child;
    }

    removeChildren(beginIndex: i32 = 0, endIndex: i32 = -1): Array<Container> {
        let end = endIndex < 0 ? this.children.length : endIndex;
        let removed = this.children.splice(beginIndex, end - beginIndex);
        for (let i = 0; i < removed.length; i++) {
            removed[i].parent = null;
        }
        return removed;
    }

    removeFromParent(): void {
        let p = this.parent;
        if (p != null) p.removeChild(this);
    }

    getChildAt(index: i32): Container {
        return this.children[index];
    }

    getChildIndex(child: Container): i32 {
        return this.children.indexOf(child);
    }

    setChildIndex(child: Container, index: i32): void {
        let current = this.children.indexOf(child);
        if (current < 0) return;
        this.children.splice(current, 1);
        insertAt(this.children, index, child);
    }

    swapChildren(a: Container, b: Container): void {
        let ia = this.children.indexOf(a);
        let ib = this.children.indexOf(b);
        if (ia < 0 || ib < 0) return;
        this.children[ia] = b;
        this.children[ib] = a;
    }

    getChildByLabel(label: string, deep: bool = false): Container? {
        for (let i = 0; i < this.children.length; i++) {
            let child = this.children[i];
            if (child.label == label) return child;
        }
        if (deep) {
            for (let i = 0; i < this.children.length; i++) {
                let found = this.children[i].getChildByLabel(label, true);
                if (found != null) return found;
            }
        }
        return null;
    }

    sortChildren(): void {
        // Insertion sort keeps equal zIndex children in their added order.
        let list = this.children;
        for (let i = 1; i < list.length; i++) {
            let item = list[i];
            let j = i - 1;
            while (j >= 0 && list[j].zIndexValue > item.zIndexValue) {
                list[j + 1] = list[j];
                j--;
            }
            list[j + 1] = item;
        }
        this.sortDirty = false;
    }

    destroy<T = DestroyOptions?>(options: T = null): void {
        let withChildren = false;
        if (isBoolean<T>()) {
            withChildren = <bool>options;
        } else if (options != null && options instanceof DestroyOptions) {
            withChildren = (options as DestroyOptions).children;
        }
        this.removeFromParent();
        this.mask = null;
        this.listeners = null;
        this.destroyed = true;
        let old = this.children;
        this.children = [];
        for (let i = 0; i < old.length; i++) {
            old[i].parent = null;
            if (withChildren) old[i].destroy(true);
        }
    }

    // Transforms

    get localTransform(): Matrix {
        let rotation = this.rotation;
        let sx = this.scale.x;
        let sy = this.scale.y;
        let a = Math.cos(rotation + this.skew.y) * sx;
        let b = Math.sin(rotation + this.skew.y) * sx;
        let c = -Math.sin(rotation - this.skew.x) * sy;
        let d = Math.cos(rotation - this.skew.x) * sy;
        let px = this.pivot.x;
        let py = this.pivot.y;
        let ox = -this.origin.x;
        let oy = -this.origin.y;
        return new Matrix(
            a, b, c, d,
            this.position.x - (px * a + py * c) + (ox * a + oy * c) - ox,
            this.position.y - (px * b + py * d) + (ox * b + oy * d) - oy);
    }

    get worldTransform(): Matrix {
        let world = this.localTransform;
        let p = this.parent;
        while (p != null) {
            world.prepend(p.localTransform);
            p = p.parent;
        }
        return world;
    }

    toGlobal(position: Point, out: Point? = null, skipUpdate: bool = false): Point {
        return this.worldTransform.apply(position, out);
    }

    toLocal(position: Point, from: Container? = null, out: Point? = null, skipUpdate: bool = false): Point {
        let global = from != null ? from.toGlobal(position) : position;
        return this.worldTransform.applyInverse(global, out);
    }

    getGlobalPosition(out: Point? = null, skipUpdate: bool = false): Point {
        let result = out != null ? out : new Point();
        let p = this.parent;
        if (p != null) {
            p.toGlobal(this.position, result);
        } else {
            result.copyFrom(this.position);
        }
        return result;
    }

    // Bounds

    // Adds this object's own content, without children, in local space.
    addOwnBounds(bounds: Bounds, matrix: Matrix?): void {}

    collectBounds(bounds: Bounds, matrix: Matrix?): void {
        this.addOwnBounds(bounds, matrix);
        for (let i = 0; i < this.children.length; i++) {
            let child = this.children[i];
            if (!child.visible || child.maskUses > 0) continue;
            let childMatrix = child.localTransform;
            if (matrix != null) childMatrix.prepend(matrix);
            child.collectBounds(bounds, childMatrix);
        }
    }

    getLocalBounds(): Bounds {
        let bounds = new Bounds();
        this.collectBounds(bounds, null);
        return bounds;
    }

    getBounds(skipUpdate: bool = false): Bounds {
        let bounds = new Bounds();
        this.collectBounds(bounds, this.worldTransform);
        return bounds;
    }

    // Whether a point in local space lands on this object's own content.
    containsPoint(point: Point): bool {
        return false;
    }

    // Events

    on(event: string, fn: EventListener): Container {
        this.addListener(event, fn, false);
        return this;
    }

    once(event: string, fn: EventListener): Container {
        this.addListener(event, fn, true);
        return this;
    }

    addEventListener(event: string, fn: EventListener): void {
        this.addListener(event, fn, false);
    }

    removeEventListener(event: string, fn: EventListener): void {
        this.off(event, fn);
    }

    private addListener(event: string, fn: EventListener, once: bool): void {
        let map = this.listeners;
        if (map == null) {
            map = new Map<string, Array<ListenerEntry>>();
            this.listeners = map;
        }
        if (!map.has(event)) map.set(event, []);
        map.get(event).push(new ListenerEntry(fn, once));
    }

    off(event: string, fn: EventListener? = null): Container {
        let map = this.listeners;
        if (map == null || !map.has(event)) return this;
        if (fn == null) {
            map.delete(event);
            return this;
        }
        let list = map.get(event);
        for (let i = list.length - 1; i >= 0; i--) {
            if (list[i].fn == fn) list.splice(i, 1);
        }
        return this;
    }

    removeAllListeners(event: string? = null): Container {
        let map = this.listeners;
        if (map == null) return this;
        if (event == null) {
            this.listeners = null;
        } else {
            map.delete(event);
        }
        return this;
    }

    listenerCount(event: string): i32 {
        let map = this.listeners;
        if (map == null || !map.has(event)) return 0;
        return map.get(event).length;
    }

    emit(event: string, payload: FederatedPointerEvent): bool {
        let map = this.listeners;
        if (map == null || !map.has(event)) return false;
        let list = map.get(event);
        if (list.length == 0) return false;
        // A listener may add or remove listeners while it runs.
        let snapshot = list.slice(0);
        for (let i = 0; i < snapshot.length; i++) {
            let entry = snapshot[i];
            if (entry.once) {
                let index = list.indexOf(entry);
                if (index >= 0) list.splice(index, 1);
            }
            entry.fn(payload);
        }
        return true;
    }

    // Rendering

    // Draws this object's own content in local space.
    renderSelf(renderer: Renderer, blend: BlendMode): void {}

    render(renderer: Renderer, inherited: BlendMode): void {
        if (!this.visible || !this.renderable || this.alpha <= 0 || this.maskUses > 0) return;
        let blend = blendModeOf(this.blendMode, inherited);
        renderer.save();
        let m = this.maskValue;
        if (m != null) {
            // The mask sits in its own place in the tree, so bring its
            // geometry into the space this container's parent draws in.
            let relative = m.worldTransform;
            let p = this.parent;
            if (p != null) relative.prepend(p.worldTransform.invert());
            let clip = new Path();
            m.addClipGeometry(clip, relative);
            if (this.maskInverse) {
                // Even odd with a rectangle around everything keeps what is outside the mask.
                let far: f32 = 1000000;
                clip.fillRule = FillRule.evenOdd;
                clip.moveTo(Vector.xy(-far, -far));
                clip.lineTo(Vector.xy(far, -far));
                clip.lineTo(Vector.xy(far, far));
                clip.lineTo(Vector.xy(-far, far));
                clip.close();
            }
            renderer.clipPath(clip);
        }
        renderer.transform(this.localMat2D());
        if (this.alpha < 1) renderer.modulateOpacity(this.alpha);
        if (this.tint != 0xffffff) renderer.modulateColor(toRiveColor(this.tint, 1));
        this.renderSelf(renderer, blend);
        if (this.sortableChildren && this.sortDirty) this.sortChildren();
        // A child may leave the tree from its own draw; walk a stable copy
        // only when that can matter, which drawing never does here.
        let list = this.children;
        for (let i = 0; i < list.length; i++) {
            list[i].render(renderer, blend);
        }
        renderer.restore();
    }

    // Adds the geometry this object clips to when it is used as a mask.
    addClipGeometry(clip: Path, matrix: Matrix): void {
        for (let i = 0; i < this.children.length; i++) {
            let child = this.children[i];
            let childMatrix = child.localTransform;
            childMatrix.prepend(matrix);
            child.addClipGeometry(clip, childMatrix);
        }
    }

    localMat2D(): Mat2D {
        return this.localTransform.toMat2D();
    }
}

function insertAt(list: Array<Container>, index: i32, item: Container): void {
    list.push(item);
    for (let i = list.length - 1; i > index; i--) {
        list[i] = list[i - 1];
    }
    list[index] = item;
}
