import { Context, Layout } from "rive/host";
import { KeyboardEvent, PointerEvent } from "rive/events";
import { Renderer } from "rive/renderer";
import { BlendMode, Paint, PaintStyle } from "rive/paint";
import { Path } from "rive/path";
import { Vector } from "rive/vector";
import { toRiveColor } from "./color";
import { Container, FederatedPointerEvent } from "./container";
import { Dict } from "./dict";
import { Canvas, dispatchDomKey, dispatchDomPointer, document, Window, window } from "./dom";
import { Point, Rectangle } from "./math";
import { Tweens } from "./gsap";
import { RenderTexture } from "./render_texture";
import { Runtime } from "./runtime";
import { sound } from "./sound";
import { Assets } from "./texture";
import { Ticker } from "./ticker";
import { Timers } from "./timers";

export class ApplicationOptions {
    background: f64 = 0x000000;
    backgroundColor: f64 = NaN;
    backgroundAlpha: f64 = 1;
    width: f64 = 800;
    height: f64 = 600;
    antialias: bool = false;
    resolution: f64 = 1;
    autoDensity: bool = false;
    autoStart: bool = true;
    sharedTicker: bool = false;
    hello: bool = false;
    preference: string = "";
    resizeTo: Window? = null;
    useBackBuffer: bool = false;
    powerPreference: string = "";
    canvas: Canvas? = null;
}

export class RenderOptions {
    container: Container? = null;
    target: RenderTexture? = null;
    clear: bool = true;
    clearColor: f64 = 0;
}

export class GenerateTextureOptions {
    target: Container? = null;
    frame: Rectangle? = null;
    resolution: f64 = 1;
    antialias: bool = false;
}

export class RendererInfo {
    name: string = "rive";
    resolution: f64 = 1;
    screen: Rectangle;
    events: EventSystem;
    background: f64 = 0;
    canvas: Canvas;
    extract: ExtractSystem;

    constructor(screen: Rectangle, events: EventSystem, canvas: Canvas) {
        this.screen = screen;
        this.events = events;
        this.canvas = canvas;
        this.extract = new ExtractSystem(this);
    }

    get width(): f64 { return this.screen.width; }
    get height(): f64 { return this.screen.height; }

    // Rive sizes what is drawn, so this only changes what `screen` answers.
    resize(width: f64, height: f64): void {
        this.screen.width = width;
        this.screen.height = height;
    }

    render(options: RenderOptions): void {
        let container = options.container;
        let target = options.target;
        if (container == null || target == null) return;
        target.draw(container, options.clear, options.clearColor, options.clearColor == 0 ? 0 : 1);
    }

    generateTexture(options: GenerateTextureOptions): RenderTexture {
        let container = options.target!;
        let frame = options.frame;
        let bounds = frame != null ? frame : container.getLocalBounds().rectangle;
        let texture = RenderTexture.create({ width: bounds.width, height: bounds.height });
        // The container's own placement is left out, as Pixi does.
        let holder = new Container();
        let saved = container.parent;
        holder.position.set(-bounds.x, -bounds.y);
        let copy = new Container();
        copy.addChild(container);
        holder.addChild(copy);
        let position = container.position.clone();
        container.position.set(0, 0);
        texture.draw(holder, true);
        container.position.copyFrom(position);
        if (saved != null) saved.addChild(container); else copy.removeChild(container);
        return texture;
    }
}

// Pixi's extract system, of which only the drawing of a container into a texture is here.
export class ExtractSystem {
    private renderer: RendererInfo;

    constructor(renderer: RendererInfo) {
        this.renderer = renderer;
    }

    texture(options: GenerateTextureOptions): RenderTexture {
        return this.renderer.generateTexture(options);
    }
}

function isInteractiveMode(mode: string): bool {
    return mode == "static" || mode == "dynamic";
}

export class EventSystem {
    stage: Container;
    // Kept for code that sets them; Rive draws no cursor.
    cursorStyles: Dict<string> = new Dict<string>();
    private pressed: Map<i32, Container> = new Map<i32, Container>();
    private over: Container? = null;
    private last: Point = new Point();

    constructor(stage: Container) {
        this.stage = stage;
    }

    private prune(target: Container, location: Point): bool {
        if (!target.visible || !target.renderable || target.maskUses > 0) return true;
        if (target.eventMode == "none") return true;
        if (target.eventMode == "passive" && !target.interactiveChildren) return true;
        let area = target.hitArea;
        if (area != null) {
            let local = target.worldTransform.applyInverse(location);
            if (!area.contains(local.x, local.y)) return true;
        }
        return false;
    }

    private test(target: Container, location: Point): bool {
        if (target.hitArea != null) return true;
        return target.containsPoint(target.worldTransform.applyInverse(location));
    }

    // The chain from the hit object up, empty when the hit object is not
    // interactive, or null when nothing was hit.
    private hitTestRecursive(target: Container, mode: string, location: Point): Array<Container>? {
        if (this.prune(target, location)) return null;
        if (target.interactiveChildren) {
            let children = target.children;
            for (let i = children.length - 1; i >= 0; i--) {
                let child = children[i];
                let nested = this.hitTestRecursive(child, isInteractiveMode(mode) ? mode : child.eventMode, location);
                if (nested != null) {
                    if (nested.length > 0 && nested[nested.length - 1].parent == null) continue;
                    if (nested.length > 0 || target.interactive) nested.push(target);
                    return nested;
                }
            }
        }
        if (this.test(target, location)) {
            let chain: Array<Container> = [];
            if (target.interactive) chain.push(target);
            return chain;
        }
        return null;
    }

    hitTest(x: f64, y: f64): Container? {
        let chain = this.hitTestRecursive(this.stage, this.stage.eventMode, new Point(x, y));
        return chain != null && chain.length > 0 ? chain[0] : null;
    }

    private makeEvent(type: string, x: f64, y: f64, id: i32, target: Container?): FederatedPointerEvent {
        let event = new FederatedPointerEvent();
        event.type = type;
        event.global.set(x, y);
        event.client.set(x, y);
        event.screen.set(x, y);
        event.movement.set(x - this.last.x, y - this.last.y);
        event.pointerId = <f64>id;
        event.target = target;
        return event;
    }

    private bubble(type: string, x: f64, y: f64, id: i32, target: Container): void {
        let event = this.makeEvent(type, x, y, id, target);
        let current: Container? = target;
        while (current != null && !event.propagationStopped) {
            event.currentTarget = current;
            current.emit(type, event);
            current = current.parent;
        }
    }

    private direct(type: string, x: f64, y: f64, id: i32, target: Container): void {
        let event = this.makeEvent(type, x, y, id, target);
        event.currentTarget = target;
        target.emit(type, event);
    }

    private broadcast(type: string, event: FederatedPointerEvent, target: Container): void {
        if (target.listenerCount(type) > 0) {
            event.currentTarget = target;
            target.emit(type, event);
        }
        let children = target.children.slice(0);
        for (let i = 0; i < children.length; i++) {
            this.broadcast(type, event, children[i]);
        }
    }

    private isAncestorOrSelf(ancestor: Container, node: Container): bool {
        let current: Container? = node;
        while (current != null) {
            if (current == ancestor) return true;
            current = current.parent;
        }
        return false;
    }

    private updateOver(x: f64, y: f64, id: i32, target: Container?): void {
        let old = this.over;
        if (old == target) return;
        if (old != null) {
            this.bubble("pointerout", x, y, id, old);
            this.bubble("mouseout", x, y, id, old);
            let leaving: Container? = old;
            while (leaving != null && (target == null || !this.isAncestorOrSelf(leaving, target))) {
                this.direct("pointerleave", x, y, id, leaving);
                this.direct("mouseleave", x, y, id, leaving);
                leaving = leaving.parent;
            }
        }
        if (target != null) {
            this.bubble("pointerover", x, y, id, target);
            this.bubble("mouseover", x, y, id, target);
            let entering: Container? = target;
            while (entering != null && (old == null || !this.isAncestorOrSelf(entering, old))) {
                this.direct("pointerenter", x, y, id, entering);
                this.direct("mouseenter", x, y, id, entering);
                entering = entering.parent;
            }
        }
        this.over = target;
    }

    pointerDown(x: f64, y: f64, id: i32): bool {
        let target = this.hitTest(x, y);
        this.updateOver(x, y, id, target);
        this.last.set(x, y);
        if (target == null) return false;
        this.pressed.set(id, target);
        this.bubble("pointerdown", x, y, id, target);
        this.bubble("mousedown", x, y, id, target);
        this.bubble("touchstart", x, y, id, target);
        return true;
    }

    pointerMove(x: f64, y: f64, id: i32): bool {
        let target = this.hitTest(x, y);
        this.updateOver(x, y, id, target);
        if (target != null) {
            this.bubble("pointermove", x, y, id, target);
            this.bubble("mousemove", x, y, id, target);
            this.bubble("touchmove", x, y, id, target);
        }
        let event = this.makeEvent("globalpointermove", x, y, id, target);
        this.broadcast("globalpointermove", event, this.stage);
        this.broadcast("globalmousemove", event, this.stage);
        this.broadcast("globaltouchmove", event, this.stage);
        this.last.set(x, y);
        return target != null;
    }

    pointerUp(x: f64, y: f64, id: i32): bool {
        let target = this.hitTest(x, y);
        let press: Container? = this.pressed.has(id) ? this.pressed.get(id) : null;
        this.pressed.delete(id);
        if (target != null) {
            this.bubble("pointerup", x, y, id, target);
            this.bubble("mouseup", x, y, id, target);
            this.bubble("touchend", x, y, id, target);
        }
        if (press != null) {
            if (target != null && this.isAncestorOrSelf(press, target)) {
                this.bubble("pointertap", x, y, id, press);
                this.bubble("click", x, y, id, press);
                this.bubble("tap", x, y, id, press);
            } else {
                this.bubble("pointerupoutside", x, y, id, press);
                this.bubble("mouseupoutside", x, y, id, press);
                this.bubble("touchendoutside", x, y, id, press);
            }
        }
        this.last.set(x, y);
        return target != null || press != null;
    }

    pointerExit(x: f64, y: f64, id: i32): void {
        this.updateOver(x, y, id, null);
    }
}

export class Application {
    stage: Container = new Container();
    screen: Rectangle = new Rectangle(0, 0, 800, 600);
    ticker: Ticker = new Ticker();
    canvas: Canvas = new Canvas();
    renderer: RendererInfo;
    events: EventSystem;
    // Whether the app follows the size Rive lays the script out at.
    fillsHost: bool = false;

    private background: f64 = 0;
    private backgroundAlpha: f64 = 1;
    private backgroundPath: Path = new Path();
    private backgroundPaint: Paint = new Paint();
    private backgroundWidth: f64 = -1;
    private backgroundHeight: f64 = -1;

    static all: Array<Application> = [];

    constructor() {
        this.events = new EventSystem(this.stage);
        this.renderer = new RendererInfo(this.screen, this.events, this.canvas);
        this.stage.label = "stage";
        this.backgroundPaint.style = PaintStyle.fill;
        Application.all.push(this);
    }

    // Pixi 7 name for the canvas.
    get view(): Canvas { return this.canvas; }

    init(options: ApplicationOptions? = null): Promise<void> {
        let o = options != null ? options : new ApplicationOptions();
        this.background = isNaN(o.backgroundColor) ? o.background : o.backgroundColor;
        this.backgroundAlpha = o.backgroundAlpha;
        this.renderer.background = this.background;
        this.fillsHost = o.resizeTo != null;
        if (this.fillsHost) {
            this.screen.width = Runtime.width;
            this.screen.height = Runtime.height;
        } else {
            this.screen.width = o.width;
            this.screen.height = o.height;
        }
        if (o.sharedTicker) this.ticker = Ticker.shared;
        if (!o.autoStart) this.ticker.stop();
        return Promise.resolve<void>();
    }

    hostResized(width: f64, height: f64): void {
        if (!this.fillsHost) return;
        this.screen.width = width;
        this.screen.height = height;
    }

    start(): void {
        this.ticker.start();
    }

    stop(): void {
        this.ticker.stop();
    }

    destroy(_rendererOptions: bool = false, _options: bool = false): void {
        let index = Application.all.indexOf(this);
        if (index >= 0) Application.all.splice(index, 1);
        this.ticker.destroy();
        this.stage.destroy(true);
    }

    render(renderer: Renderer): void {
        if (this.backgroundAlpha > 0) {
            if (this.backgroundWidth != this.screen.width || this.backgroundHeight != this.screen.height) {
                // The size is fixed at init or follows the host, so this
                // path is rebuilt between frames, never after a draw.
                this.backgroundWidth = this.screen.width;
                this.backgroundHeight = this.screen.height;
                let w = <f32>this.screen.width;
                let h = <f32>this.screen.height;
                let path = new Path();
                path.moveTo(Vector.xy(0, 0));
                path.lineTo(Vector.xy(w, 0));
                path.lineTo(Vector.xy(w, h));
                path.lineTo(Vector.xy(0, h));
                path.close();
                this.backgroundPath = path;
            }
            this.backgroundPaint.color = toRiveColor(this.background, this.backgroundAlpha);
            renderer.drawPath(this.backgroundPath, this.backgroundPaint);
        }
        this.stage.render(renderer, BlendMode.srcOver);
    }
}

// The script a ported project exports: Rive drives it, and it drives every
// Application the port creates.
export abstract class PixiMain extends Layout {
    private begun: bool = false;

    // The port's entry code, the body of what was the Pixi entry file.
    async main(): Promise<void> {}

    private begin(): void {
        if (this.begun) return;
        this.begun = true;
        this.main();
    }

    override init(context: Context): bool {
        Runtime.context = context;
        return true;
    }

    override resize(width: f64, height: f64, scale: f64): void {
        Runtime.width = width;
        Runtime.height = height;
        for (let i = 0; i < Application.all.length; i++) {
            Application.all[i].hostResized(width, height);
        }
        window.dispatchEvent({ type: "resize" });
        // Entry code reads the screen size, so it waits for the first one.
        this.begin();
    }

    override advance(seconds: f64): bool {
        this.begin();
        Assets.poll();
        Timers.update(seconds);
        Tweens.update(seconds);
        sound.context.update();
        let apps = Application.all.slice(0);
        // Animated sprites run on the shared ticker whether or not an app uses it.
        let shared = Ticker.shared;
        shared.update(seconds);
        for (let i = 0; i < apps.length; i++) {
            if (apps[i].ticker != shared) apps[i].ticker.update(seconds);
        }
        return true;
    }

    override draw(renderer: Renderer): void {
        for (let i = 0; i < Application.all.length; i++) {
            Application.all[i].render(renderer);
        }
    }

    // Listeners the port put on the page see the pointer before the stage does.
    private domPointer(kind: string, event: PointerEvent): void {
        dispatchDomPointer(window, kind, event.position.x, event.position.y);
        dispatchDomPointer(document, kind, event.position.x, event.position.y);
        for (let i = 0; i < Application.all.length; i++) {
            dispatchDomPointer(Application.all[i].canvas, kind, event.position.x, event.position.y);
        }
    }

    override keyboardEvent(event: KeyboardEvent): bool {
        return dispatchDomKey(<i32>event.key, event.phase, event.shift, event.control, event.alt, event.meta);
    }

    override pointerDown(event: PointerEvent): void {
        this.domPointer("down", event);
        for (let i = Application.all.length - 1; i >= 0; i--) {
            if (Application.all[i].events.pointerDown(event.position.x, event.position.y, <i32>event.id)) {
                event.hit();
                return;
            }
        }
    }

    override pointerMove(event: PointerEvent): void {
        this.domPointer("move", event);
        for (let i = Application.all.length - 1; i >= 0; i--) {
            if (Application.all[i].events.pointerMove(event.position.x, event.position.y, <i32>event.id)) {
                event.hit();
                return;
            }
        }
    }

    override pointerUp(event: PointerEvent): void {
        this.domPointer("up", event);
        for (let i = Application.all.length - 1; i >= 0; i--) {
            if (Application.all[i].events.pointerUp(event.position.x, event.position.y, <i32>event.id)) {
                event.hit();
                return;
            }
        }
    }

    override pointerExit(event: PointerEvent): void {
        for (let i = 0; i < Application.all.length; i++) {
            Application.all[i].events.pointerExit(event.position.x, event.position.y, <i32>event.id);
        }
    }
}
