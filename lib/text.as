import { Renderer } from "rive/renderer";
import { BlendMode, Paint, PaintStyle, StrokeJoin } from "rive/paint";
import { Mat2D } from "rive/mat2d";
import { Font, Text as RiveText, TextAlign, TextRunStyle, TextSizing, TextWrap } from "rive/text";
import { toRiveColor } from "./color";
import { Container, ContainerOptions } from "./container";
import { Dict } from "./dict";
import { FontFaceSet } from "./dom";
import { FillGradient } from "./gradient";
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

// What a tag changes for the text inside it. Unset fields keep the style around them.
export class TagStyle {
    fontFamily: string = "";
    fontSize: f64 = NaN;
    fontWeight: string = "";
    fill: f64 = NaN;
    letterSpacing: f64 = NaN;
    // Drawn upright: the fallback font has no italic cut for part of a line.
    fontStyle: string = "";
}

export class TextureStyleOptions {
    scaleMode: string = "linear";
}

export class TextStyle {
    fontFamily: string = "Arial";
    fontSize: f64 = 26;
    fontStyle: string = "normal";
    fontWeight: string = "normal";
    fill: f64 = 0x000000;
    // Takes the place of `fill` when set.
    fillGradient: FillGradient? = null;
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
    tagStyles: Dict<TagStyle>? = null;

    clone(): TextStyle {
        return {
            fontFamily: this.fontFamily,
            fontSize: this.fontSize,
            fontStyle: this.fontStyle,
            fontWeight: this.fontWeight,
            fill: this.fill,
            fillGradient: this.fillGradient,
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
            tagStyles: this.tagStyles,
        };
    }

    // { ...base, ...over }: what `over` sets away from the defaults wins.
    static merge(base: TextStyle, over: TextStyle?): TextStyle {
        if (over == null) return base;
        let unset = new TextStyle();
        if (over.fontFamily != unset.fontFamily) base.fontFamily = over.fontFamily;
        if (over.fontSize != unset.fontSize) base.fontSize = over.fontSize;
        if (over.fontStyle != unset.fontStyle) base.fontStyle = over.fontStyle;
        if (over.fontWeight != unset.fontWeight) base.fontWeight = over.fontWeight;
        if (over.fill != unset.fill) base.fill = over.fill;
        if (over.fillGradient != null) base.fillGradient = over.fillGradient;
        if (over.align != unset.align) base.align = over.align;
        if (over.stroke != null) base.stroke = over.stroke;
        if (over.dropShadow != null) base.dropShadow = over.dropShadow;
        if (over.wordWrap) base.wordWrap = true;
        if (over.wordWrapWidth != unset.wordWrapWidth) base.wordWrapWidth = over.wordWrapWidth;
        if (over.breakWords) base.breakWords = true;
        if (over.lineHeight != unset.lineHeight) base.lineHeight = over.lineHeight;
        if (over.letterSpacing != unset.letterSpacing) base.letterSpacing = over.letterSpacing;
        if (over.padding != unset.padding) base.padding = over.padding;
        if (over.trim) base.trim = true;
        if (over.tagStyles != null) base.tagStyles = over.tagStyles;
        return base;
    }
}

export class TextOptions extends ContainerOptions {
    text: string = "";
    style: TextStyle? = null;
    anchor: Point? = null;
    resolution: f64 = 1;
    roundPixels: bool = false;
    textureStyle: TextureStyleOptions? = null;
}

class StyledRun {
    text: string = "";
    family: string = "";
    weight: string = "";
    size: f64 = 0;
    fill: f64 = 0;
    letterSpacing: f64 = 0;
}

function runOf(style: TextStyle, tags: Array<TagStyle>): StyledRun {
    let run: StyledRun = {
        family: style.fontFamily,
        weight: style.fontWeight,
        size: style.fontSize,
        fill: style.fill,
        letterSpacing: style.letterSpacing,
    };
    for (let i = 0; i < tags.length; i++) {
        let tag = tags[i];
        if (tag.fontFamily != "") run.family = tag.fontFamily;
        if (tag.fontWeight != "") run.weight = tag.fontWeight;
        if (!isNaN(tag.fontSize)) run.size = tag.fontSize;
        if (!isNaN(tag.fill)) run.fill = tag.fill;
        if (!isNaN(tag.letterSpacing)) run.letterSpacing = tag.letterSpacing;
    }
    return run;
}

// Splits text at the tags the style names; any other `<...>` stays as written.
function styledRuns(text: string, style: TextStyle): Array<StyledRun> {
    let runs: Array<StyledRun> = [];
    let styles = style.tagStyles;
    let open: Array<TagStyle> = [];
    let names: Array<string> = [];
    let current = runOf(style, open);
    let at = 0;
    while (styles != null && at < text.length) {
        let start = text.indexOf("<", at);
        let end = start < 0 ? -1 : text.indexOf(">", start);
        if (end < 0) break;
        let closing = text.charAt(start + 1) == "/";
        let name = text.substring(start + (closing ? 2 : 1), end);
        let known = closing ? names.length > 0 && names[names.length - 1] == name : styles.has(name);
        current.text += text.substring(at, known ? start : end + 1);
        at = end + 1;
        if (!known) continue;
        if (current.text != "") runs.push(current);
        if (closing) {
            open.pop();
            names.pop();
        } else {
            open.push(styles[name]);
            names.push(name);
        }
        current = runOf(style, open);
    }
    current.text += text.substring(at);
    if (current.text != "" || runs.length == 0) runs.push(current);
    return runs;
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
    private static aliases: Map<string, string> = new Map<string, string>();

    // Lets `name` stand for a family, as an installed bitmap font does.
    static alias(name: string, family: string): void {
        Fonts.aliases.set(name, family);
    }

    private static find(name: string): Font? {
        let context = Runtime.context;
        if (context == null) return null;
        let font = context.font(name);
        if (font != null) return font;
        let blob = context.blob(name);
        return blob != null ? Font.decode(blob.toArrayBuffer()) : null;
    }

    // The asset of one family: the one a FontFace gave it, or the one named
    // after it as written or lowercased with spaces removed.
    private static named(family: string): Font? {
        let added = FontFaceSet.assetOf(family);
        if (added != null) return Fonts.find(added);
        let base = Fonts.find(family);
        return base != null ? base : Fonts.find(family.toLowerCase().replaceAll(" ", ""));
    }

    // The font asset of the first family of a CSS list that has one, at the
    // nearest weight the font has.
    static get(name: string, weight: string): Font? {
        let family = Fonts.aliases.has(name) ? Fonts.aliases.get(name) : name;
        let key = family + "|" + weight;
        if (Fonts.cache.has(key)) return Fonts.cache.get(key);
        let base: Font? = null;
        let listed = family.split(",");
        for (let i = 0; i < listed.length && base == null; i++) {
            base = Fonts.named(listed[i].trim().replaceAll("\"", "").replaceAll("'", ""));
        }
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

// Pixi's measurer of text that is not on the stage.
export class CanvasTextMetrics {
    width: f64 = 0;
    height: f64 = 0;

    static measureText(text: string, style: TextStyle): CanvasTextMetrics {
        let made = new Text({ text: text, style: style });
        return { width: made.width, height: made.height };
    }
}

export class Text extends Container {
    anchor: Point = new Point();
    // Text is drawn from outlines at any scale, so this is kept only to be read back.
    resolution: f64 = 1;

    private textValue: string = "";
    private styleValue: TextStyle = new TextStyle();
    private shaped: RiveText? = null;
    private shapedKey: string = "";
    // One paint per run when tags colour the text, else none.
    private runPaints: Array<Paint> = [];
    private fillPaint: Paint = new Paint();
    private strokePaint: Paint = new Paint();
    private shadowPaint: Paint = new Paint();
    measured: Bounds = new Bounds();
    private paintedGradient: FillGradient? = null;
    private paintedKey: string = "";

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

    layout(): RiveText? {
        let key = this.key();
        let existing = this.shaped;
        if (existing != null && key == this.shapedKey) return existing;
        let s = this.styleValue;
        let runs = styledRuns(this.textValue, s);
        // A text drawn this frame cannot be edited before the next one, so
        // a change builds a new one.
        let text = new RiveText();
        text.align = s.align == "center" ? TextAlign.center : s.align == "right" ? TextAlign.right : TextAlign.left;
        if (s.wordWrap) {
            text.sizing = TextSizing.autoHeight;
            text.wrap = TextWrap.wrap;
            text.maxWidth = <f32>s.wordWrapWidth;
        } else {
            text.sizing = TextSizing.autoWidth;
            text.wrap = TextWrap.noWrap;
        }
        let paints: Array<Paint> = [];
        for (let i = 0; i < runs.length; i++) {
            let font = Fonts.get(runs[i].family, runs[i].weight);
            if (font == null) return null;
            let run = new TextRunStyle(font);
            run.size = <f32>runs[i].size;
            if (s.lineHeight > 0) run.lineHeight = <f32>s.lineHeight;
            run.letterSpacing = <f32>runs[i].letterSpacing;
            if (s.tagStyles != null) {
                let paint = new Paint();
                paint.color = toRiveColor(runs[i].fill, 1);
                run.paint = paint;
                paints.push(paint);
            }
            text.append(runs[i].text, run);
        }
        this.runPaints = paints;
        this.shaped = text;
        this.shapedKey = key;
        let b = text.bounds();
        let m = this.measured.clear();
        m.addPoint(<f64>b.v0.x, <f64>b.v0.y);
        m.addPoint(<f64>b.v1.x, <f64>b.v1.y);
        if (s.wordWrap) {
            // Pixi measures the lines, not the width they wrapped to.
            let left: f64 = Infinity;
            let right: f64 = -Infinity;
            for (let i = 0; i < text.lineCount; i++) {
                let line = text.line(i);
                left = Math.min(left, <f64>line.x);
                right = Math.max(right, <f64>line.x + <f64>line.width);
            }
            if (left < right) {
                m.minX = left;
                m.maxX = right;
            }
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
        let gradient = s.fillGradient;
        if (gradient != this.paintedGradient || this.shapedKey != this.paintedKey) {
            this.paintedGradient = gradient;
            this.paintedKey = this.shapedKey;
            fill.gradient = gradient != null ? gradient.build(this.measured) : null;
        }
        fill.blendMode = blend;
        let tagged = this.runPaints.length > 0;
        for (let i = 0; i < this.runPaints.length; i++) this.runPaints[i].blendMode = blend;
        this.drawText(renderer, text, tagged ? null : fill, italic);
        renderer.restore();
    }

    // A null paint draws each run in its own.
    private drawText(renderer: Renderer, text: RiveText, paint: Paint?, italic: bool): void {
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

export class BitmapFontInstallOptions {
    name: string = "";
    style: TextStyle? = null;
    // Ranges of characters to bake, which outlines do not need.
    chars: Array<Array<string>> = [];
    resolution: f64 = 1;
    padding: f64 = 4;
    textureStyle: TextureStyleOptions? = null;
}

export class BitmapFont {
    // Text is drawn from outlines here, so installing a font only names its family.
    static install(options: BitmapFontInstallOptions): void {
        let style = options.style;
        Fonts.alias(options.name, style != null ? style.fontFamily : options.name);
    }

    static uninstall(name: string): void {}
}

export class SplitTextOptions extends TextOptions {
    // Where each piece turns and scales about, from 0 to 1 of its size.
    lineAnchor: f64 = 0;
    wordAnchor: f64 = 0;
    charAnchor: f64 = 0;
    autoSplit: bool = true;
}

function anchorPiece(piece: Container, anchor: f64): void {
    if (anchor == 0) return;
    let w = piece.width * anchor;
    let h = piece.height * anchor;
    piece.pivot.set(w, h);
    piece.position.set(piece.x + w, piece.y + h);
}

export class SplitText extends Container {
    chars: Array<Text> = [];
    words: Array<Container> = [];
    lines: Array<Container> = [];
    lineAnchor: f64 = 0;
    wordAnchor: f64 = 0;
    charAnchor: f64 = 0;

    private source: Text = new Text();

    constructor(options: SplitTextOptions? = null) {
        super();
        if (options != null) {
            this.source.text = options.text;
            let style = options.style;
            if (style != null) this.source.style = style;
            this.lineAnchor = options.lineAnchor;
            this.wordAnchor = options.wordAnchor;
            this.charAnchor = options.charAnchor;
            this.applyOptions(options);
        }
        this.split();
    }

    get text(): string { return this.source.text; }
    set text(value: string) {
        this.source.text = value;
        this.split();
    }

    get style(): TextStyle { return this.source.style; }
    set style(value: TextStyle) {
        this.source.style = value;
        this.split();
    }

    split(): void {
        this.removeChildren();
        this.chars = [];
        this.words = [];
        this.lines = [];
        let shaped = this.source.layout();
        if (shaped == null) return;
        let origin = this.source.measured;
        let content = this.source.text;
        for (let l = 0; l < shaped.lineCount; l++) {
            let line = shaped.line(l);
            let glyphs = line.glyphs();
            let lineBox = new Container();
            lineBox.y = <f64>line.top - origin.y;
            let word: Container? = null;
            for (let g = 0; g < glyphs.length; g++) {
                let start = glyphs[g].textIndex;
                let end = g + 1 < glyphs.length ? glyphs[g + 1].textIndex : line.lastIndex + 1;
                let piece = content.substring(start, end > start ? end : start + 1);
                if (piece.trim() == "") {
                    word = null;
                    continue;
                }
                let x = <f64>glyphs[g].x - origin.x;
                if (word == null) {
                    word = new Container();
                    word.x = x;
                    lineBox.addChild(word);
                    this.words.push(word);
                }
                let char = new Text({ text: piece, style: this.source.style });
                char.x = x - word.x;
                word.addChild(char);
                this.chars.push(char);
            }
            this.addChild(lineBox);
            this.lines.push(lineBox);
        }
        for (let i = 0; i < this.chars.length; i++) {
            let char = this.chars[i];
            let anchor = this.charAnchor;
            char.anchor.set(anchor);
            char.position.set(char.x + char.width * anchor, char.y + char.height * anchor);
        }
        for (let i = 0; i < this.words.length; i++) anchorPiece(this.words[i], this.wordAnchor);
        for (let i = 0; i < this.lines.length; i++) anchorPiece(this.lines[i], this.lineAnchor);
    }
}

export class SplitBitmapText extends SplitText {}
