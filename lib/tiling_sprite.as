import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { ImageSampler, ImageWrap } from "rive/image";
import { Vector } from "rive/vector";
import { Matrix, Point } from "./math";
import { Runtime } from "./runtime";
import { SizedSprite, SpriteOptions } from "./sprite";
import { Assets, Texture } from "./texture";

export class TilingSpriteOptions extends SpriteOptions {
    tilePosition: Point? = null;
    tileScale: Point? = null;
    tileRotation: f64 = 0;
    applyAnchorToTexture: bool = false;
}

export class TilingSprite extends SizedSprite {
    tilePosition: Point = new Point();
    tileScale: Point = new Point(1, 1);
    tileRotation: f64 = 0;
    // Whether the tiles start at the anchor instead of the top left corner.
    applyAnchorToTexture: bool = false;

    constructor(options: TilingSpriteOptions? = null) {
        super(options);
        if (options != null) {
            if (options.tilePosition != null) this.tilePosition.copyFrom(options.tilePosition!);
            if (options.tileScale != null) this.tileScale.copyFrom(options.tileScale!);
            this.tileRotation = options.tileRotation;
            this.applyAnchorToTexture = options.applyAnchorToTexture;
        }
    }

    // Takes a texture or the name of a loaded one.
    static from<T>(source: T, options: TilingSpriteOptions? = null): TilingSprite {
        let sprite = new TilingSprite(options);
        if (isString<T>()) {
            sprite.texture = Assets.get(<string>source);
        } else {
            sprite.texture = source as Texture;
        }
        return sprite;
    }

    private rebuild(): void {
        let texture = this.texture;
        let w = this.width;
        let h = this.height;
        let x0 = -this.anchor.x * w;
        let y0 = -this.anchor.y * h;
        let cos = Math.cos(this.tileRotation);
        let sin = Math.sin(this.tileRotation);
        let tile = new Matrix(
            cos * this.tileScale.x * texture.width, sin * this.tileScale.x * texture.width,
            -sin * this.tileScale.y * texture.height, cos * this.tileScale.y * texture.height,
            this.tilePosition.x, this.tilePosition.y);
        let ox = this.applyAnchorToTexture ? x0 : 0;
        let oy = this.applyAnchorToTexture ? y0 : 0;
        let corner = new Point();
        for (let i = 0; i < 4; i++) {
            let x = i == 1 || i == 2 ? w : 0;
            let y = i >= 2 ? h : 0;
            this.meshVertices.add(Vector.xy(<f32>(x0 + x), <f32>(y0 + y)));
            tile.applyInverse(corner.set(ox + x, oy + y), corner);
            this.meshUvs.add(Vector.xy(<f32>corner.x, <f32>corner.y));
        }
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        let texture = this.texture;
        let image = texture.source.image;
        if (image == null || !texture.source.loaded) return;
        // The repeat sampler tiles a whole image, not a part of one.
        if (!texture.isFullFrame) {
            Runtime.unsupported("a TilingSprite of a spritesheet frame");
            return;
        }
        if (this.meshChanged([
            this.width, this.height, this.anchor.x, this.anchor.y,
            this.tilePosition.x, this.tilePosition.y, this.tileScale.x, this.tileScale.y,
            this.tileRotation, this.applyAnchorToTexture ? 1 : 0, texture.width, texture.height,
        ])) this.rebuild();
        renderer.drawImageMesh(
            image, ImageSampler(ImageWrap.repeat, ImageWrap.repeat, texture.source.filter),
            this.meshVertices, this.meshUvs, texture.triangles(),
            blend, 1);
    }
}
