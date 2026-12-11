import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { Mat2D } from "rive/mat2d";
import { Path } from "rive/path";
import { Vector } from "rive/vector";
import { VertexBuffer } from "rive/image";
import { Container, ContainerOptions } from "./container";
import { Bounds, Matrix, Point } from "./math";
import { Assets, Texture } from "./texture";

export class SpriteOptions extends ContainerOptions {
    texture: Texture? = null;
    anchor: Point? = null;
    roundPixels: bool = false;
}

export class Sprite extends Container {
    anchor: Point = new Point();
    texture: Texture = Texture.EMPTY;

    constructor(options: SpriteOptions? = null) {
        super();
        if (options != null) {
            if (options.texture != null) this.texture = options.texture!;
            if (options.anchor != null) this.anchor.copyFrom(options.anchor!);
            this.applyOptions(options);
        }
    }

    // Takes a texture or the name of a loaded one.
    static from<T>(source: T): Sprite {
        let sprite = new Sprite();
        if (isString<T>()) {
            sprite.texture = Assets.get(<string>source);
        } else {
            sprite.texture = source as Texture;
        }
        return sprite;
    }

    // The size of what the sprite draws, before its scale.
    get localWidth(): f64 { return this.texture.width; }
    get localHeight(): f64 { return this.texture.height; }

    override get width(): f64 {
        return Math.abs(this.scale.x) * this.texture.width;
    }
    override set width(value: f64) {
        let w = this.texture.width;
        if (w != 0) this.scale.x = (this.scale.x < 0 ? -1 : 1) * value / w;
    }

    override get height(): f64 {
        return Math.abs(this.scale.y) * this.texture.height;
    }
    override set height(value: f64) {
        let h = this.texture.height;
        if (h != 0) this.scale.y = (this.scale.y < 0 ? -1 : 1) * value / h;
    }

    override addOwnBounds(bounds: Bounds, matrix: Matrix?): void {
        let w = this.localWidth;
        let h = this.localHeight;
        let x0 = -this.anchor.x * w;
        let y0 = -this.anchor.y * h;
        bounds.addFrame(x0, y0, x0 + w, y0 + h, matrix);
    }

    override containsPoint(point: Point): bool {
        let w = this.localWidth;
        let h = this.localHeight;
        let x0 = -this.anchor.x * w;
        let y0 = -this.anchor.y * h;
        return point.x >= x0 && point.x <= x0 + w && point.y >= y0 && point.y <= y0 + h;
    }

    override addClipGeometry(clip: Path, matrix: Matrix): void {
        // Alpha masking has no equivalent, so a sprite masks to its frame.
        let w = this.localWidth;
        let h = this.localHeight;
        let x0 = -this.anchor.x * w;
        let y0 = -this.anchor.y * h;
        let p = new Point();
        clip.moveTo(vectorOf(matrix.apply(p.set(x0, y0))));
        clip.lineTo(vectorOf(matrix.apply(p.set(x0 + w, y0))));
        clip.lineTo(vectorOf(matrix.apply(p.set(x0 + w, y0 + h))));
        clip.lineTo(vectorOf(matrix.apply(p.set(x0, y0 + h))));
        clip.close();
        super.addClipGeometry(clip, matrix);
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        let texture = this.texture;
        let image = texture.source.image;
        if (image == null) return;
        let ox = -this.anchor.x * texture.width;
        let oy = -this.anchor.y * texture.height;
        let offset = ox != 0 || oy != 0;
        if (offset) {
            renderer.save();
            renderer.transform(Mat2D.withTranslation(<f32>ox, <f32>oy));
        }
        if (texture.isFullFrame) {
            renderer.drawImage(image, texture.source.sampler, blend, 1);
        } else {
            renderer.drawImageMesh(
                image, texture.source.sampler,
                texture.vertices(), texture.uvs(), texture.triangles(),
                blend, 1);
        }
        if (offset) renderer.restore();
    }
}

function vectorOf(point: Point): Vector {
    return Vector.xy(<f32>point.x, <f32>point.y);
}

// A sprite drawn at a set size rather than its texture's, as Pixi's tiling
// and nine slice sprites are, through a mesh it keeps.
export class SizedSprite extends Sprite {
    protected meshVertices: VertexBuffer = new VertexBuffer();
    protected meshUvs: VertexBuffer = new VertexBuffer();

    private sizeWidth: f64 = NaN;
    private sizeHeight: f64 = NaN;
    private meshInputs: Array<f64> = [];

    override get localWidth(): f64 {
        return isNaN(this.sizeWidth) ? this.texture.width : this.sizeWidth;
    }
    override get localHeight(): f64 {
        return isNaN(this.sizeHeight) ? this.texture.height : this.sizeHeight;
    }

    override get width(): f64 { return this.localWidth; }
    override set width(value: f64) { this.sizeWidth = value; }
    override get height(): f64 { return this.localHeight; }
    override set height(value: f64) { this.sizeHeight = value; }

    // Empties the mesh for a refill when what it was built from changed. A
    // drawn buffer must stay as it is for the rest of the frame.
    protected meshChanged(inputs: Array<f64>): bool {
        let same = inputs.length == this.meshInputs.length;
        for (let i = 0; same && i < inputs.length; i++) same = inputs[i] == this.meshInputs[i];
        if (same) return false;
        this.meshInputs = inputs;
        this.meshVertices.reset();
        this.meshUvs.reset();
        return true;
    }
}
