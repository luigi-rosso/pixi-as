import { Image, ImageFilter, ImageSampler, ImageWrap, TriangleBuffer, VertexBuffer } from "rive/image";
import { Vector } from "rive/vector";
import { Point, Rectangle } from "./math";
import { Runtime } from "./runtime";
import { Spritesheet, SpritesheetData } from "./spritesheet";

export class SCALE_MODES {
    static NEAREST: string = "nearest";
    static LINEAR: string = "linear";
}

export class TextureSource {
    image: Image? = null;
    scaleMode: string = "linear";
    addressMode: string = "clamp-to-edge";
    label: string = "";
    // Image pixels per unit, so a 2x image reads at half its pixel size.
    resolution: f64 = 1;

    constructor(image: Image? = null) {
        this.image = image;
    }

    // An image has no size until it decodes, which is after it is handed out.
    get loaded(): bool {
        let i = this.image;
        return i == null || i.width > 0;
    }

    get width(): f64 {
        let i = this.image;
        return i != null && i.width > 0 ? <f64>i.width / this.resolution : 1;
    }

    get height(): f64 {
        let i = this.image;
        return i != null && i.height > 0 ? <f64>i.height / this.resolution : 1;
    }

    get filter(): ImageFilter {
        return this.scaleMode == "nearest" ? ImageFilter.nearest : ImageFilter.bilinear;
    }

    get sampler(): ImageSampler {
        let wrap = this.addressMode == "repeat" ? ImageWrap.repeat
            : this.addressMode == "mirror-repeat" ? ImageWrap.mirror
            : ImageWrap.clamp;
        return ImageSampler(wrap, wrap, this.filter);
    }
}

export class TextureBorders {
    left: f64 = 0;
    top: f64 = 0;
    right: f64 = 0;
    bottom: f64 = 0;
}

export class Texture {
    source: TextureSource;
    label: string = "";
    // Where the frame sits inside the untrimmed image, or null when untrimmed.
    trim: Rectangle?;
    // 2 when the frame is stored a quarter turn clockwise, as packers rotate.
    rotate: i32;
    defaultAnchor: Point? = null;
    defaultBorders: TextureBorders? = null;

    // Null for a texture that shows its whole source.
    private subFrame: Rectangle?;
    // The untrimmed size, or null when the frame is the whole image.
    private origSize: Rectangle?;

    private meshVertices: VertexBuffer? = null;
    private meshUvs: VertexBuffer? = null;
    private meshTriangles: TriangleBuffer? = null;

    private static white: Texture? = null;
    private static empty: Texture? = null;

    constructor(
        source: TextureSource,
        frame: Rectangle? = null,
        orig: Rectangle? = null,
        trim: Rectangle? = null,
        rotate: i32 = 0,
    ) {
        this.source = source;
        this.subFrame = frame;
        this.origSize = orig;
        this.trim = trim;
        this.rotate = rotate;
    }

    // The part of the source this texture shows, in source pixels.
    get frame(): Rectangle {
        let f = this.subFrame;
        return f != null ? f : new Rectangle(0, 0, this.source.width, this.source.height);
    }

    // The size the texture draws at.
    get orig(): Rectangle {
        return new Rectangle(0, 0, this.width, this.height);
    }

    get width(): f64 {
        let o = this.origSize;
        if (o != null) return o.width;
        let f = this.subFrame;
        return f != null ? f.width : this.source.width;
    }

    get height(): f64 {
        let o = this.origSize;
        if (o != null) return o.height;
        let f = this.subFrame;
        return f != null ? f.height : this.source.height;
    }

    // Pixi 7 name for the source.
    get baseTexture(): TextureSource { return this.source; }

    get isFullFrame(): bool {
        if (this.trim != null || this.rotate != 0 || this.source.resolution != 1) return false;
        let f = this.subFrame;
        return f == null
            || (f.x == 0 && f.y == 0 && f.width == this.source.width && f.height == this.source.height);
    }

    static get WHITE(): Texture {
        let existing = Texture.white;
        if (existing != null) return existing;
        let pixels = new ArrayBuffer(4);
        let view = new DataView(pixels);
        view.setUint32(0, 0xffffffff, true);
        let created = new Texture(new TextureSource(Image.fromPixels(1, 1, pixels)));
        created.label = "WHITE";
        Texture.white = created;
        return created;
    }

    static get EMPTY(): Texture {
        let existing = Texture.empty;
        if (existing != null) return existing;
        let created = new Texture(new TextureSource(null));
        created.label = "EMPTY";
        Texture.empty = created;
        return created;
    }

    static from(source: string): Texture {
        return Assets.get(source);
    }

    // A quad over this texture's frame, built once.
    vertices(): VertexBuffer {
        let existing = this.meshVertices;
        if (existing != null) return existing;
        let v = new VertexBuffer();
        let t = this.trim;
        let x0 = <f32>(t != null ? t.x : 0);
        let y0 = <f32>(t != null ? t.y : 0);
        let x1 = x0 + <f32>(t != null ? t.width : this.width);
        let y1 = y0 + <f32>(t != null ? t.height : this.height);
        v.add2(Vector.xy(x0, y0), Vector.xy(x1, y0));
        v.add2(Vector.xy(x1, y1), Vector.xy(x0, y1));
        // A size read before the image decodes is not the real one.
        if (this.source.loaded) this.meshVertices = v;
        return v;
    }

    uvs(): VertexBuffer {
        let existing = this.meshUvs;
        if (existing != null) return existing;
        let u = new VertexBuffer();
        let f = this.frame;
        let u0 = <f32>(f.x / this.source.width);
        let v0 = <f32>(f.y / this.source.height);
        let u1 = <f32>((f.x + f.width) / this.source.width);
        let v1 = <f32>((f.y + f.height) / this.source.height);
        if (this.rotate == 2) {
            u.add2(Vector.xy(u1, v0), Vector.xy(u1, v1));
            u.add2(Vector.xy(u0, v1), Vector.xy(u0, v0));
        } else {
            u.add2(Vector.xy(u0, v0), Vector.xy(u1, v0));
            u.add2(Vector.xy(u1, v1), Vector.xy(u0, v1));
        }
        if (this.source.loaded) this.meshUvs = u;
        return u;
    }

    triangles(): TriangleBuffer {
        let existing = this.meshTriangles;
        if (existing != null) return existing;
        let t = new TriangleBuffer();
        t.add(0, 1, 2);
        t.add(0, 2, 3);
        this.meshTriangles = t;
        return t;
    }
}

class PendingLoad {
    texture: Texture;
    promise: Promise<Texture>;

    constructor(texture: Texture, promise: Promise<Texture>) {
        this.texture = texture;
        this.promise = promise;
    }
}

export class AssetEntry {
    alias: string = "";
    src: string = "";
}

export class AssetBundle {
    name: string = "";
    assets: Array<AssetEntry> = [];
}

export class AssetsManifest {
    bundles: Array<AssetBundle> = [];
}

export class AssetsInitOptions {
    manifest: AssetsManifest? = null;
    basePath: string = "";
}

export class Assets {
    private static pending: Array<PendingLoad> = [];
    private static cache: Map<string, Texture> = new Map<string, Texture>();
    private static sheets: Map<string, Spritesheet> = new Map<string, Spritesheet>();
    private static aliases: Map<string, string> = new Map<string, string>();
    private static bundles: Map<string, Array<AssetEntry>> = new Map<string, Array<AssetEntry>>();

    // The source an alias was added for, or the source itself.
    private static resolve(source: string): string {
        return Assets.aliases.has(source) ? Assets.aliases.get(source) : source;
    }

    // The asset name a Pixi source maps to: the file name without its
    // folder, query or extension.
    static nameOf(source: string): string {
        let name = Assets.resolve(source);
        let query = name.indexOf("?");
        if (query >= 0) name = name.substring(0, query);
        let slash = name.lastIndexOf("/");
        if (slash >= 0) name = name.substring(slash + 1);
        let dot = name.lastIndexOf(".");
        if (dot > 0) name = name.substring(0, dot);
        return name;
    }

    static init(options: AssetsInitOptions? = null): Promise<void> {
        let manifest = options != null ? options.manifest : null;
        if (manifest != null) {
            for (let i = 0; i < manifest.bundles.length; i++) {
                Assets.addBundle(manifest.bundles[i].name, manifest.bundles[i].assets);
            }
        }
        return Promise.resolve<void>();
    }

    static add(asset: AssetEntry): void {
        Assets.aliases.set(asset.alias, asset.src);
    }

    static addBundle(name: string, assets: Array<AssetEntry>): void {
        Assets.bundles.set(name, assets);
        for (let i = 0; i < assets.length; i++) Assets.add(assets[i]);
    }

    // Makes a texture findable by name, as a loaded spritesheet's frames are.
    static register(name: string, texture: Texture): void {
        Assets.cache.set(name, texture);
    }

    static get(source: string): Texture {
        // A spritesheet frame is known by its whole name, extension included.
        if (Assets.cache.has(source)) return Assets.cache.get(source);
        let name = Assets.nameOf(source);
        if (Assets.cache.has(name)) return Assets.cache.get(name);
        let texture = Texture.EMPTY;
        if (Assets.resolve(source).endsWith(".json")) {
            texture = Assets.spritesheet(source).texture;
        } else {
            let context = Runtime.context;
            let image = context != null ? context.image(name) : null;
            if (image != null) {
                texture = new Texture(new TextureSource(image));
                texture.label = name;
                texture.source.label = name;
            } else {
                Runtime.log("pixi: no image asset named '" + name + "' for " + source);
            }
        }
        Assets.cache.set(name, texture);
        return texture;
    }

    // The spritesheet a JSON asset describes, with its frames registered by
    // name; empty when there is no such asset.
    static spritesheet(source: string): Spritesheet {
        let name = Assets.nameOf(source);
        if (Assets.sheets.has(name)) return Assets.sheets.get(name);
        let context = Runtime.context;
        let blob = context != null ? context.blob(name) : null;
        let data: SpritesheetData? = null;
        if (blob != null) data = SpritesheetData.parse(String.UTF8.decode(blob.toArrayBuffer()));
        if (data == null) Runtime.log("pixi: no spritesheet asset named '" + name + "' for " + source);
        let sheet = data != null
            ? new Spritesheet(Assets.get(data.meta.image), data)
            : new Spritesheet(Texture.EMPTY, new SpritesheetData());
        let textures = sheet.parseSync();
        let keys = textures.keys();
        for (let i = 0; i < keys.length; i++) Assets.register(keys[i], textures.get(keys[i]));
        Assets.sheets.set(name, sheet);
        return sheet;
    }

    // Resolves once the image has decoded, so its size reads right after. A
    // spritesheet JSON resolves with the texture of the sheet's image.
    static load(source: string): Promise<Texture> {
        let texture = Assets.get(source);
        if (texture.source.loaded) return Promise.resolve<Texture>(texture);
        let promise = new Promise<Texture>();
        Assets.pending.push(new PendingLoad(texture, promise));
        return promise;
    }

    // Pixi's load of a spritesheet JSON, for when the sheet itself is wanted.
    static loadSpritesheet(source: string): Promise<Spritesheet> {
        return Assets.load(source).map<Spritesheet>((texture) => Assets.spritesheet(source));
    }

    // Settles the loads whose images have decoded; the host calls this.
    static poll(): void {
        if (Assets.pending.length == 0) return;
        let waiting = Assets.pending;
        Assets.pending = [];
        for (let i = 0; i < waiting.length; i++) {
            let load = waiting[i];
            if (load.texture.source.loaded) {
                load.promise.resolve(load.texture);
            } else {
                Assets.pending.push(load);
            }
        }
    }

    // Pixi's array form of load; resolves once every texture has decoded.
    static loadAll(sources: Array<string>): Promise<Map<string, Texture>> {
        let loads: Array<Promise<Texture>> = [];
        for (let i = 0; i < sources.length; i++) {
            loads.push(Assets.load(sources[i]));
        }
        return Promise.all<Texture>(loads).map<Map<string, Texture>>((textures) => {
            let out = new Map<string, Texture>();
            for (let i = 0; i < sources.length; i++) {
                out.set(sources[i], textures[i]);
            }
            return out;
        });
    }

    // Resolves with the bundle's textures by alias.
    static loadBundle(name: string): Promise<Map<string, Texture>> {
        let aliases: Array<string> = [];
        if (Assets.bundles.has(name)) {
            let assets = Assets.bundles.get(name);
            for (let i = 0; i < assets.length; i++) aliases.push(assets[i].alias);
        } else {
            Runtime.log("pixi: no asset bundle named '" + name + "'");
        }
        return Assets.loadAll(aliases);
    }

    // Takes one source or an array of them. Assets ship in the file, so this
    // only starts their decode.
    static backgroundLoad<T>(sources: T): void {
        if (isString<T>()) {
            Assets.get(<string>sources);
        } else {
            let list = sources as Array<string>;
            for (let i = 0; i < list.length; i++) Assets.get(list[i]);
        }
    }

    // Takes one bundle name or an array of them.
    static backgroundLoadBundle<T>(names: T): void {
        if (isString<T>()) {
            Assets.loadBundle(<string>names);
        } else {
            let list = names as Array<string>;
            for (let i = 0; i < list.length; i++) Assets.loadBundle(list[i]);
        }
    }
}
