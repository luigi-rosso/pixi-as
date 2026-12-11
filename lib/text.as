import { Renderer } from "rive/renderer";
import { BlendMode, Paint, PaintStyle, StrokeJoin } from "rive/paint";
import { Mat2D } from "rive/mat2d";
import { Font, Text as RiveText, TextAlign, TextRunStyle, TextSizing, TextWrap } from "rive/text";
import { toRiveColor } from "./color";
import { Container, ContainerOptions } from "./container";
import { StrokeStyle } from "./graphics";
import { Bounds, Matrix, Point } from "./math";
import { Runtime } from "./runtime";

export class DropShadow {
    alpha: f64 = 1;
    angle: f64 = Math.PI / 6;
    blur: f64 = 0;
    color: f64 = 0x000000;
    distance: f64 = 5;
}

export class TextStyle {
    fontFamily: string = "Arial";
    fontSize: f64 = 26;
    fontStyle: string = "normal";
    fontWeight: string = "normal";
    fill: f64 = 0x000000;
    align: string = "left";
    stroke: StrokeStyle? = null;
    dropShadow: DropShadow? = null;
    wordWrap: bool = false;
    wordWrapWidth: f64 = 100;
    breakWords: bool = false;
    lineHeight: f64 = 0;
    letterSpacing: f64 = 0;
    padding: f64 = 0;
    trim: bool = false;

    clone(): TextStyle {
        return {
            fontFamily: this.fontFamily,
            fontSize: this.fontSize,
            fontStyle: this.fontStyle,
            fontWeight: this.fontWeight,
            fill: this.fill,
            align: this.align,
            stroke: this.stroke,
            dropShadow: this.dropShadow,
            wordWrap: this.wordWrap,
            wordWrapWidth: this.wordWrapWidth,
            breakWords: this.breakWords,
            lineHeight: this.lineHeight,
            letterSpacing: this.letterSpacing,
            padding: this.padding,
            trim: this.trim,
        };
    }
}

export class TextOptions extends ContainerOptions {
    text: string = "";
    style: TextStyle? = null;
    anchor: Point? = null;
    resolution: f64 = 1;
    roundPixels: bool = false;
}

// The font file every family falls back to when the project has no asset
// named after it.
const FALLBACK_FONT: string = "arimo";

function weightOf(name: string): f32 {
    if (name == "normal") return 400;
    if (name == "bold") return 700;
    if (name == "bolder") return 800;
    if (name == "lighter") return 300;
    let parsed = parseFloat(name);
    return isNaN(parsed) ? 400 : <f32>parsed;
}

export class Fonts {
    private static cache: Map<string, Font> = new Map<string, Font>();

    private static find(name: string): Font? {
        let context = Runtime.context;
        if (context == null) return null;
        let font = context.font(name);
        if (font != null) return font;
        let blob = context.blob(name);
        return blob != null ? Font.decode(blob.toArrayBuffer()) : null;
    }

    // The font asset named after the family, as written or lowercased with
    // spaces removed, at the nearest weight the font has.
    static get(family: string, weight: string): Font? {
        let key = family + "|" + weight;
        if (Fonts.cache.has(key)) return Fonts.cache.get(key);
        let base = Fonts.find(family);
        if (base == null) base = Fonts.find(family.toLowerCase().replaceAll(" ", ""));
        if (base == null) {
            base = Fonts.find(FALLBACK_FONT);
            if (base != null && family != "Arial") {
                Runtime.log("pixi: no font asset named '" + family + "', using " + FALLBACK_FONT);
            }
        }
        if (base == null) {
            Runtime.unsupported("text without a font asset (add " + FALLBACK_FONT + ".ttf to the project)");
            return null;
        }
        let font: Font = base;
        let wanted = weightOf(weight);
        if (wanted != 400) {
            let axes = base.axes();
            for (let i = 0; i < axes.length; i++) {
                if (axes[i].tag == "wght") {
                    let value = wanted < axes[i].min ? axes[i].min : wanted > axes[i].max ? axes[i].max : wanted;
                    let options = new Map<string, f32>();
                    options.set("wght", value);
                    font = base.withOptions(options);
                }
            }
        }
        Fonts.cache.set(key, font);
        return font;
    }
}

export class Text extends Container {
    anchor: Point = new Point();

    private textValue: string = "";
    private styleValue: TextStyle = new TextStyle();
    private shaped: RiveText? = null;
    // The style values the shaped text was built from.
    private shapedKey: string = "";
    private fillPaint: Paint = new Paint();
    private strokePaint: Paint = new Paint();
    private shadowPaint: Paint = new Paint();
    private measured: Bounds = new Bounds();

    constructor(options: TextOptions? = null) {
        super();
        if (options != null) {
            this.textValue = options.text;
            let style = options.style;
            if (style != null) this.styleValue = style;
            if (options.anchor != null) this.anchor.copyFrom(options.anchor!);
            this.applyOptions(options);
        }
    }

    get text(): string { return this.textValue; }
    set text(value: string) { this.textValue = value; }

    get style(): TextStyle { return this.styleValue; }
    set style(value: TextStyle) { this.styleValue = value; }

    private key(): string {
        let s = this.styleValue;
        return this.textValue + "\u0001" + s.fontFamily + "|" + s.fontWeight + "|" + s.fontSize.toString()
            + "|" + s.align + "|" + (s.wordWrap ? s.wordWrapWidth.toString() : "-")
            + "|" + s.lineHeight.toString() + "|" + s.letterSpacing.toString();
    }

    // Shapes the text again when what it says or how it is set changed.
    private layout(): RiveText? {
        let key = this.key();
        let existing = this.shaped;
        if (existing != null && key == this.shapedKey) return existing;
        let s = this.styleValue;
        let font = Fonts.get(s.fontFamily, s.fontWeight);
        if (font == null) return null;
        // A text drawn this frame cannot be edited before the next one, so
        // a change builds a new one.
        let text = new RiveText();
        let run = new TextRunStyle(font);
        run.size = <f32>s.fontSize;
        if (s.lineHeight > 0) run.lineHeight = <f32>s.lineHeight;
        run.letterSpacing = <f32>s.letterSpacing;
        text.align = s.align == "center" ? TextAlign.center : s.align == "right" ? TextAlign.right : TextAlign.left;
        if (s.wordWrap) {
            text.sizing = TextSizing.autoHeight;
            text.wrap = TextWrap.wrap;
            text.maxWidth = <f32>s.wordWrapWidth;
        } else {
            text.sizing = TextSizing.autoWidth;
            text.wrap = TextWrap.noWrap;
        }
        text.append(this.textValue, run);
        this.shaped = text;
        this.shapedKey = key;
        let b = text.bounds();
        let m = this.measured.clear();
        m.addPoint(<f64>b.v0.x, <f64>b.v0.y);
        m.addPoint(<f64>b.v1.x, <f64>b.v1.y);
        if (s.wordWrap) {
            // Pixi measures the widest line, not the width it wrapped to.
            let widest: f64 = 0;
            for (let i = 0; i < text.lineCount; i++) {
                let w = <f64>text.line(i).width;
                if (w > widest) widest = w;
            }
            m.maxX = m.minX + widest;
        }
        return text;
    }

    private get localWidth(): f64 {
        this.layout();
        let stroke = this.styleValue.stroke;
        return this.measured.width + (stroke != null ? stroke.width : 0);
    }

    private get localHeight(): f64 {
        this.layout();
        let stroke = this.styleValue.stroke;
        return this.measured.height + (stroke != null ? stroke.width : 0);
    }

    override get width(): f64 {
        return Math.abs(this.scale.x) * this.localWidth;
    }
    override set width(value: f64) {
        let w = this.localWidth;
        if (w != 0) this.scale.x = (this.scale.x < 0 ? -1 : 1) * value / w;
    }

    override get height(): f64 {
        return Math.abs(this.scale.y) * this.localHeight;
    }
    override set height(value: f64) {
        let h = this.localHeight;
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

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        let text = this.layout();
        if (text == null) return;
        let s = this.styleValue;
        let stroke = s.stroke;
        let inset = stroke != null ? stroke.width / 2 : 0;
        let ox = -this.anchor.x * this.localWidth + inset - this.measured.x;
        let oy = -this.anchor.y * this.localHeight + inset - this.measured.y;
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>ox, <f32>oy));
        let italic = s.fontStyle == "italic" || s.fontStyle == "oblique";
        let shadow = s.dropShadow;
        if (shadow != null) {
            let paint = this.shadowPaint;
            paint.style = PaintStyle.fill;
            paint.color = toRiveColor(shadow.color, shadow.alpha);
            paint.feather = <f32>shadow.blur;
            paint.blendMode = blend;
            renderer.save();
            renderer.transform(Mat2D.withTranslation(
                <f32>(Math.cos(shadow.angle) * shadow.distance),
                <f32>(Math.sin(shadow.angle) * shadow.distance)));
            this.drawText(renderer, text, paint, italic);
            renderer.restore();
        }
        if (stroke != null && stroke.width > 0) {
            let paint = this.strokePaint;
            paint.style = PaintStyle.stroke;
            paint.color = toRiveColor(stroke.color, stroke.alpha);
            paint.thickness = <f32>stroke.width;
            paint.join = stroke.join == "miter" ? StrokeJoin.miter : stroke.join == "bevel" ? StrokeJoin.bevel : StrokeJoin.round;
            paint.blendMode = blend;
            this.drawText(renderer, text, paint, italic);
        }
        let fill = this.fillPaint;
        fill.style = PaintStyle.fill;
        fill.color = toRiveColor(s.fill, 1);
        fill.blendMode = blend;
        this.drawText(renderer, text, fill, italic);
        renderer.restore();
    }

    private drawText(renderer: Renderer, text: RiveText, paint: Paint, italic: bool): void {
        if (!italic) {
            text.draw(renderer, paint);
            return;
        }
        // The fallback font has no italic cut, so lean each line about its
        // own baseline.
        for (let i = 0; i < text.lineCount; i++) {
            let lean = Mat2D();
            lean.yx = -0.2;
            lean.tx = 0.2 * text.line(i).baseline;
            renderer.save();
            renderer.transform(lean);
            text.drawLines(renderer, i, i, paint);
            renderer.restore();
        }
    }
}

// Bitmap and HTML text draw as plain text here.
export class BitmapText extends Text {}
export class HTMLText extends Text {}
