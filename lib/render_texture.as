import { Canvas } from "rive/canvas";
import { BlendMode } from "rive/paint";
import { toRiveColor } from "./color";
import { Container } from "./container";
import { RenderSpace } from "./filters";
import { Runtime } from "./runtime";
import { Texture, TextureSource } from "./texture";

export class RenderTextureOptions {
    width: f64 = 100;
    height: f64 = 100;
    resolution: f64 = 1;
    antialias: bool = false;
    scaleMode: string = "linear";
}

export class RenderTexture extends Texture {
    canvas: Canvas;
    // Rive clears a canvas each frame, so drawing over what is there goes
    // through a second canvas that starts from the first one's image.
    private back: Canvas? = null;

    constructor(canvas: Canvas) {
        super(new TextureSource(canvas.image));
        this.canvas = canvas;
    }

    static create(options: RenderTextureOptions): RenderTexture {
        let texture = new RenderTexture(new Canvas(<u32>Math.max(1, Math.ceil(options.width)), <u32>Math.max(1, Math.ceil(options.height))));
        texture.source.scaleMode = options.scaleMode;
        return texture;
    }

    resize(width: f64, height: f64): void {
        this.canvas.resize(<u32>Math.max(1, Math.ceil(width)), <u32>Math.max(1, Math.ceil(height)));
        this.back = null;
    }

    draw(container: Container, clear: bool = true, clearColor: f64 = 0, clearAlpha: f64 = 0): void {
        let target = this.canvas;
        if (!clear) {
            let back = this.back;
            if (back == null) back = new Canvas(this.canvas.width, this.canvas.height);
            this.back = this.canvas;
            target = back;
        }
        let renderer = target.beginFrame(clear ? <u32>toRiveColor(clearColor, clearAlpha) : 0);
        if (renderer == null) {
            Runtime.unsupported("drawing to a render texture");
            return;
        }
        if (!clear) renderer.drawImage(this.canvas.image, this.source.sampler, BlendMode.srcOver, 1);
        let outer = RenderSpace.current;
        RenderSpace.current = RenderSpace.of(container, <f64>target.width, <f64>target.height);
        container.render(renderer, BlendMode.srcOver);
        RenderSpace.current = outer;
        target.endFrame();
        this.canvas = target;
        this.source.image = target.image;
    }
}
