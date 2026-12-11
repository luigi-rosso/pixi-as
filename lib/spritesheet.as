import { Dynamic, DynamicKind } from "rive/dynamic";
import { parseJson } from "rive/json";
import { Point, Rectangle } from "./math";
import { Runtime } from "./runtime";
import { Texture, TextureBorders, TextureSource } from "./texture";

export class SpritesheetRect {
    x: f64 = 0;
    y: f64 = 0;
    w: f64 = 0;
    h: f64 = 0;
}

export class SpritesheetFrameData {
    frame: SpritesheetRect = new SpritesheetRect();
    rotated: bool = false;
    // False only when the data says so, as Pixi reads it.
    trimmed: bool = true;
    spriteSourceSize: SpritesheetRect? = null;
    sourceSize: SpritesheetRect? = null;
    anchor: Point? = null;
    borders: TextureBorders? = null;
    // Milliseconds the frame shows for, which Aseprite writes.
    duration: f64 = 0;
}

export class SpritesheetMeta {
    app: string = "";
    version: string = "";
    image: string = "";
    format: string = "";
    size: SpritesheetRect? = null;
    scale: f64 = 1;
}

function numberAt(table: Dynamic?, key: string, fallback: f64 = 0): f64 {
    let value = Dynamic.get(table, key);
    if (value == null) return fallback;
    if (value.kind == DynamicKind.string) return parseFloat(Dynamic.asString(value));
    return value.kind == DynamicKind.number ? Dynamic.asNumber(value) : fallback;
}

function stringAt(table: Dynamic?, key: string): string {
    let value = Dynamic.get(table, key);
    return value != null && value.kind == DynamicKind.string ? Dynamic.asString(value) : "";
}

function boolAt(table: Dynamic?, key: string, fallback: bool): bool {
    let value = Dynamic.get(table, key);
    return value != null && value.kind == DynamicKind.boolean ? Dynamic.asBool(value) : fallback;
}

function tableAt(table: Dynamic?, key: string): Dynamic? {
    let value = Dynamic.get(table, key);
    return value != null && value.kind == DynamicKind.table ? value : null;
}

function rectAt(table: Dynamic?, key: string): SpritesheetRect? {
    let value = tableAt(table, key);
    if (value == null) return null;
    let rect = new SpritesheetRect();
    rect.x = numberAt(value, "x");
    rect.y = numberAt(value, "y");
    rect.w = numberAt(value, "w");
    rect.h = numberAt(value, "h");
    return rect;
}

export class SpritesheetData {
    frames: Map<string, SpritesheetFrameData> = new Map<string, SpritesheetFrameData>();
    animations: Map<string, Array<string>> = new Map<string, Array<string>>();
    meta: SpritesheetMeta = new SpritesheetMeta();

    // Reads the JSON hash format TexturePacker and Aseprite write, or null
    // when the text is not that.
    static parse(json: string): SpritesheetData? {
        let result = parseJson(json);
        let frames = tableAt(result.value, "frames");
        if (!result.ok || frames == null) return null;
        let data = new SpritesheetData();

        let frameMap = Dynamic.asMap(frames);
        let names = frameMap.keys();
        for (let i = 0; i < names.length; i++) {
            let entry = frameMap.get(names[i]);
            let rect = rectAt(entry, "frame");
            if (rect == null) continue;
            let frame = new SpritesheetFrameData();
            frame.frame = rect;
            frame.rotated = boolAt(entry, "rotated", false);
            frame.trimmed = boolAt(entry, "trimmed", true);
            frame.spriteSourceSize = rectAt(entry, "spriteSourceSize");
            frame.sourceSize = rectAt(entry, "sourceSize");
            frame.duration = numberAt(entry, "duration");
            let anchor = tableAt(entry, "anchor");
            if (anchor != null) frame.anchor = new Point(numberAt(anchor, "x"), numberAt(anchor, "y"));
            let borders = tableAt(entry, "borders");
            if (borders != null) {
                let b = new TextureBorders();
                b.left = numberAt(borders, "left");
                b.top = numberAt(borders, "top");
                b.right = numberAt(borders, "right");
                b.bottom = numberAt(borders, "bottom");
                frame.borders = b;
            }
            data.frames.set(names[i], frame);
        }

        let animations = tableAt(result.value, "animations");
        if (animations != null) {
            let animationMap = Dynamic.asMap(animations);
            let keys = animationMap.keys();
            for (let i = 0; i < keys.length; i++) {
                let list = Dynamic.asArray(animationMap.get(keys[i]));
                let frameNames: Array<string> = [];
                for (let j = 0; j < list.length; j++) frameNames.push(Dynamic.asString(list[j]));
                data.animations.set(keys[i], frameNames);
            }
        }

        let meta = tableAt(result.value, "meta");
        data.meta.app = stringAt(meta, "app");
        data.meta.version = stringAt(meta, "version");
        data.meta.image = stringAt(meta, "image");
        data.meta.format = stringAt(meta, "format");
        data.meta.size = rectAt(meta, "size");
        data.meta.scale = numberAt(meta, "scale", 1);
        return data;
    }
}

export class Spritesheet {
    texture: Texture;
    textureSource: TextureSource;
    textures: Map<string, Texture> = new Map<string, Texture>();
    animations: Map<string, Array<Texture>> = new Map<string, Array<Texture>>();
    data: SpritesheetData;
    resolution: f64 = 1;

    constructor(texture: Texture, data: SpritesheetData) {
        this.texture = texture;
        this.textureSource = texture.source;
        this.data = data;
        if (data.meta.scale > 0) {
            this.resolution = data.meta.scale;
            texture.source.resolution = this.resolution;
        }
    }

    parse(): Promise<Map<string, Texture>> {
        return Promise.resolve<Map<string, Texture>>(this.parseSync());
    }

    parseSync(): Map<string, Texture> {
        let scale = 1 / this.resolution;
        let names = this.data.frames.keys();
        for (let i = 0; i < names.length; i++) {
            let data = this.data.frames.get(names[i]);
            let rect = data.frame;
            let x = Math.floor(rect.x) * scale;
            let y = Math.floor(rect.y) * scale;
            let w = Math.floor(rect.w) * scale;
            let h = Math.floor(rect.h) * scale;
            let size = data.trimmed && data.sourceSize != null ? data.sourceSize! : rect;
            let orig = new Rectangle(0, 0, Math.floor(size.w) * scale, Math.floor(size.h) * scale);
            let frame = data.rotated ? new Rectangle(x, y, h, w) : new Rectangle(x, y, w, h);
            let trim: Rectangle? = null;
            let placed = data.spriteSourceSize;
            if (data.trimmed && placed != null) {
                trim = new Rectangle(Math.floor(placed.x) * scale, Math.floor(placed.y) * scale, w, h);
            }
            let texture = new Texture(this.textureSource, frame, orig, trim, data.rotated ? 2 : 0);
            texture.defaultAnchor = data.anchor;
            texture.defaultBorders = data.borders;
            texture.label = names[i];
            this.textures.set(names[i], texture);
        }

        let keys = this.data.animations.keys();
        for (let i = 0; i < keys.length; i++) {
            let frameNames = this.data.animations.get(keys[i]);
            let list: Array<Texture> = [];
            for (let j = 0; j < frameNames.length; j++) {
                if (this.textures.has(frameNames[j])) {
                    list.push(this.textures.get(frameNames[j]));
                } else {
                    Runtime.log("pixi: animation '" + keys[i] + "' names a missing frame '" + frameNames[j] + "'");
                }
            }
            this.animations.set(keys[i], list);
        }
        return this.textures;
    }
}
