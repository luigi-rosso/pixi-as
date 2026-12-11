import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { TriangleBuffer } from "rive/image";
import { Vector } from "rive/vector";
import { SizedSprite, SpriteOptions } from "./sprite";

export class NineSliceSpriteOptions extends SpriteOptions {
    leftWidth: f64 = NaN;
    topHeight: f64 = NaN;
    rightWidth: f64 = NaN;
    bottomHeight: f64 = NaN;
}

export class NineSliceSprite extends SizedSprite {
    leftWidth: f64 = 10;
    topHeight: f64 = 10;
    rightWidth: f64 = 10;
    bottomHeight: f64 = 10;

    private static grid: TriangleBuffer? = null;

    constructor(options: NineSliceSpriteOptions? = null) {
        super(options);
        let borders = this.texture.defaultBorders;
        if (borders != null) {
            this.leftWidth = borders.left;
            this.topHeight = borders.top;
            this.rightWidth = borders.right;
            this.bottomHeight = borders.bottom;
        }
        if (options != null) {
            if (!isNaN(options.leftWidth)) this.leftWidth = options.leftWidth;
            if (!isNaN(options.topHeight)) this.topHeight = options.topHeight;
            if (!isNaN(options.rightWidth)) this.rightWidth = options.rightWidth;
            if (!isNaN(options.bottomHeight)) this.bottomHeight = options.bottomHeight;
        }
        let anchor = this.texture.defaultAnchor;
        if (anchor != null && (options == null || options.anchor == null)) this.anchor.copyFrom(anchor);
    }

    // The triangles of a 4 by 4 vertex grid, shared by every nine slice.
    private static triangles(): TriangleBuffer {
        let existing = NineSliceSprite.grid;
        if (existing != null) return existing;
        let t = new TriangleBuffer();
        for (let row: u32 = 0; row < 3; row++) {
            for (let column: u32 = 0; column < 3; column++) {
                let i = row * 4 + column;
                t.add(i, i + 1, i + 5);
                t.add(i, i + 5, i + 4);
            }
        }
        NineSliceSprite.grid = t;
        return t;
    }

    private rebuild(): void {
        let texture = this.texture;
        let frame = texture.frame;
        let w = this.width;
        let h = this.height;
        // Borders that do not fit the size shrink together, as Pixi's do.
        let across = this.leftWidth + this.rightWidth;
        let down = this.topHeight + this.bottomHeight;
        let shrink = Math.min(w > across ? 1 : w / across, h > down ? 1 : h / down);
        let x0 = -this.anchor.x * w;
        let y0 = -this.anchor.y * h;
        let xs = [x0, x0 + this.leftWidth * shrink, x0 + w - this.rightWidth * shrink, x0 + w];
        let ys = [y0, y0 + this.topHeight * shrink, y0 + h - this.bottomHeight * shrink, y0 + h];
        let us = [frame.x, frame.x + this.leftWidth, frame.right - this.rightWidth, frame.right];
        let vs = [frame.y, frame.y + this.topHeight, frame.bottom - this.bottomHeight, frame.bottom];
        let sourceWidth = texture.source.width;
        let sourceHeight = texture.source.height;
        for (let row = 0; row < 4; row++) {
            for (let column = 0; column < 4; column++) {
                this.meshVertices.add(Vector.xy(<f32>xs[column], <f32>ys[row]));
                this.meshUvs.add(Vector.xy(<f32>(us[column] / sourceWidth), <f32>(vs[row] / sourceHeight)));
            }
        }
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        let texture = this.texture;
        let image = texture.source.image;
        if (image == null || !texture.source.loaded) return;
        let frame = texture.frame;
        if (this.meshChanged([
            this.width, this.height, this.anchor.x, this.anchor.y,
            this.leftWidth, this.topHeight, this.rightWidth, this.bottomHeight,
            frame.x, frame.y, frame.width, frame.height, texture.source.width, texture.source.height,
        ])) this.rebuild();
        renderer.drawImageMesh(
            image, texture.source.sampler,
            this.meshVertices, this.meshUvs, NineSliceSprite.triangles(),
            blend, 1);
    }
}
