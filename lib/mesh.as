import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { TriangleBuffer, VertexBuffer } from "rive/image";
import { Vector } from "rive/vector";
import { Container, ContainerOptions } from "./container";
import { Bounds, Matrix, Point } from "./math";
import { Texture } from "./texture";

// Pixi's typed arrays are arrays of f64 here, the type a ported program's numbers have.
export class Buffer {
    data: Array<f64>;

    constructor(data: Array<f64>) {
        this.data = data;
    }

    // A mesh reads its buffers when it draws, so there is nothing to flush.
    update(): void {}
}

export class Attribute {
    buffer: Buffer;

    constructor(data: Array<f64>) {
        this.buffer = new Buffer(data);
    }
}

export class MeshGeometryOptions {
    positions: Array<f64>? = null;
    uvs: Array<f64>? = null;
    indices: Array<f64>? = null;
}

// Triangle lists only; Pixi's other topologies are not drawn.
export class MeshGeometry {
    indexBuffer: Buffer;

    private position: Attribute;
    private uv: Attribute;

    constructor(options: MeshGeometryOptions? = null) {
        let positions = options != null ? options.positions : null;
        let uvs = options != null ? options.uvs : null;
        let indices = options != null ? options.indices : null;
        if (uvs == null) uvs = positions != null ? sized([], positions.length) : [0, 0, 1, 0, 1, 1, 0, 1];
        this.position = new Attribute(positions != null ? positions : [0, 0, 1, 0, 1, 1, 0, 1]);
        this.uv = new Attribute(uvs);
        this.indexBuffer = new Buffer(indices != null ? indices : [0, 1, 2, 0, 2, 3]);
    }

    get positions(): Array<f64> { return this.position.buffer.data; }
    set positions(value: Array<f64>) { this.position.buffer.data = value; }

    get uvs(): Array<f64> { return this.uv.buffer.data; }
    set uvs(value: Array<f64>) { this.uv.buffer.data = value; }

    get indices(): Array<f64> { return this.indexBuffer.data; }
    set indices(value: Array<f64>) { this.indexBuffer.data = value; }

    getAttribute(name: string): Attribute {
        return name == "aUV" ? this.uv : this.position;
    }

    getBuffer(name: string): Buffer {
        return this.getAttribute(name).buffer;
    }

    getIndex(): Buffer {
        return this.indexBuffer;
    }

    get bounds(): Bounds {
        let bounds = new Bounds();
        let positions = this.positions;
        for (let i = 0; i + 1 < positions.length; i += 2) bounds.addPoint(positions[i], positions[i + 1]);
        return bounds;
    }
}

export class MeshOptions extends ContainerOptions {
    geometry: MeshGeometry? = null;
    texture: Texture? = null;
    roundPixels: bool = false;
}

// What a draw buffer was last filled from. A drawn buffer must stay as it is
// for the rest of the frame, so it refills only when its source changed.
class Drawn {
    private values: Array<f64> = [];

    changed(data: Array<f64>): bool {
        let same = data.length == this.values.length;
        for (let i = 0; same && i < data.length; i++) same = data[i] == this.values[i];
        if (!same) this.values = data.slice(0);
        return !same;
    }
}

export class Mesh extends Container {
    private geometryValue: MeshGeometry? = null;
    private textureValue: Texture = Texture.WHITE;

    private drawVertices: VertexBuffer = new VertexBuffer();
    private drawUvs: VertexBuffer = new VertexBuffer();
    private drawTriangles: TriangleBuffer = new TriangleBuffer();
    private drawnPositions: Drawn = new Drawn();
    private drawnUvs: Drawn = new Drawn();
    private drawnFrame: Drawn = new Drawn();
    private drawnIndices: Drawn = new Drawn();

    constructor(options: MeshOptions? = null) {
        super();
        if (options != null) {
            // Pixi applies these before the mesh has a geometry, so a width or
            // height among them scales nothing.
            this.applyOptions(options);
            this.geometryValue = options.geometry;
            if (options.texture != null) this.textureValue = options.texture!;
            this.roundPixels = options.roundPixels;
        }
    }

    // Pixi's default geometry, a unit quad, until one is set.
    get geometry(): MeshGeometry {
        let geometry = this.geometryValue;
        if (geometry == null) {
            geometry = new MeshGeometry();
            this.geometryValue = geometry;
        }
        return geometry;
    }
    set geometry(value: MeshGeometry) { this.geometryValue = value; }

    get texture(): Texture { return this.textureValue; }
    set texture(value: Texture) {
        this.textureValue = value;
        this.updateGeometry();
    }

    // Brings the geometry up to date with what it follows. Runs when the
    // texture is set and before each draw.
    protected updateGeometry(): void {}

    override addOwnBounds(bounds: Bounds, matrix: Matrix?): void {
        let geometry = this.geometryValue;
        if (geometry != null) bounds.addBounds(geometry.bounds, matrix);
    }

    override containsPoint(point: Point): bool {
        let geometry = this.geometry;
        if (!geometry.bounds.contains(point.x, point.y)) return false;
        let p = geometry.positions;
        let indices = geometry.indices;
        for (let i = 0; i + 2 < indices.length; i += 3) {
            let a = <i32>indices[i] * 2;
            let b = <i32>indices[i + 1] * 2;
            let c = <i32>indices[i + 2] * 2;
            if (pointInTriangle(point.x, point.y, p[a], p[a + 1], p[b], p[b + 1], p[c], p[c + 1])) return true;
        }
        return false;
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        let texture = this.texture;
        let image = texture.source.image;
        if (image == null || !texture.source.loaded) return;
        this.updateGeometry();
        let geometry = this.geometry;
        if (this.drawnPositions.changed(geometry.positions)) fill(this.drawVertices, geometry.positions, 0, 0, 1, 1);
        // Pixi's uvs span the texture's frame, the renderer's the whole image.
        let frame = texture.frame;
        let across = texture.source.width;
        let down = texture.source.height;
        let span = [frame.x / across, frame.y / down, frame.width / across, frame.height / down];
        let uvsChanged = this.drawnUvs.changed(geometry.uvs);
        if (this.drawnFrame.changed(span) || uvsChanged) fill(this.drawUvs, geometry.uvs, span[0], span[1], span[2], span[3]);
        let indices = geometry.indices;
        if (this.drawnIndices.changed(indices)) {
            this.drawTriangles.reset();
            for (let i = 0; i + 2 < indices.length; i += 3) {
                this.drawTriangles.add(<u32>indices[i], <u32>indices[i + 1], <u32>indices[i + 2]);
            }
        }
        if (this.drawTriangles.length == 0) return;
        renderer.drawImageMesh(
            image, texture.source.sampler,
            this.drawVertices, this.drawUvs, this.drawTriangles,
            blend, 1);
    }
}

function fill(buffer: VertexBuffer, data: Array<f64>, x: f64, y: f64, width: f64, height: f64): void {
    buffer.reset();
    for (let i = 0; i + 1 < data.length; i += 2) {
        buffer.add(Vector.xy(<f32>(x + data[i] * width), <f32>(y + data[i + 1] * height)));
    }
}

function sized(data: Array<f64>, length: i32): Array<f64> {
    if (data.length == length) return data;
    let out: Array<f64> = [];
    for (let i = 0; i < length; i++) out.push(0);
    return out;
}

function pointInTriangle(px: f64, py: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64): bool {
    let v2x = x3 - x1;
    let v2y = y3 - y1;
    let v1x = x2 - x1;
    let v1y = y2 - y1;
    let v0x = px - x1;
    let v0y = py - y1;
    let dot00 = v2x * v2x + v2y * v2y;
    let dot01 = v2x * v1x + v2y * v1y;
    let dot02 = v2x * v0x + v2y * v0y;
    let dot11 = v1x * v1x + v1y * v1y;
    let dot12 = v1x * v0x + v1y * v0y;
    let invDenom = 1 / (dot00 * dot11 - dot01 * dot01);
    let u = (dot11 * dot02 - dot01 * dot12) * invDenom;
    let v = (dot00 * dot12 - dot01 * dot02) * invDenom;
    return u >= 0 && v >= 0 && u + v < 1;
}

export class SimpleMeshOptions extends MeshOptions {
    vertices: Array<f64>? = null;
    uvs: Array<f64>? = null;
    indices: Array<f64>? = null;
}

export class MeshSimple extends Mesh {
    // Kept for ports; a mesh always draws its buffers as they stand.
    autoUpdate: bool = true;

    constructor(options: SimpleMeshOptions) {
        super(options);
        this.geometry = new MeshGeometry({ positions: options.vertices, uvs: options.uvs, indices: options.indices });
    }

    get vertices(): Array<f64> { return this.geometry.positions; }
    set vertices(value: Array<f64>) { this.geometry.positions = value; }
}

export class PlaneGeometryOptions {
    width: f64 = 100;
    height: f64 = 100;
    verticesX: f64 = 10;
    verticesY: f64 = 10;
}

export class PlaneGeometry extends MeshGeometry {
    width: f64;
    height: f64;
    verticesX: f64;
    verticesY: f64;

    constructor(options: PlaneGeometryOptions? = null) {
        super();
        let o = options != null ? options : new PlaneGeometryOptions();
        this.width = o.width;
        this.height = o.height;
        this.verticesX = o.verticesX;
        this.verticesY = o.verticesY;
        this.build();
    }

    build(): void {
        let columns = <i32>this.verticesX;
        let rows = <i32>this.verticesY;
        let sizeX = this.width / (columns - 1);
        let sizeY = this.height / (rows - 1);
        let positions: Array<f64> = [];
        let uvs: Array<f64> = [];
        let indices: Array<f64> = [];
        for (let row = 0; row < rows; row++) {
            for (let column = 0; column < columns; column++) {
                positions.push(column * sizeX);
                positions.push(row * sizeY);
                uvs.push(<f64>column / (columns - 1));
                uvs.push(<f64>row / (rows - 1));
            }
        }
        for (let row = 0; row < rows - 1; row++) {
            for (let column = 0; column < columns - 1; column++) {
                let corner = row * columns + column;
                let below = corner + columns;
                indices.push(corner);
                indices.push(corner + 1);
                indices.push(below);
                indices.push(corner + 1);
                indices.push(below + 1);
                indices.push(below);
            }
        }
        this.positions = positions;
        this.uvs = uvs;
        this.indices = indices;
    }

    resize(width: f64, height: f64): void {
        if (this.width == width && this.height == height) return;
        this.width = width;
        this.height = height;
        this.layout();
    }

    protected layout(): void {
        this.build();
    }
}

// A texture's size also changes when its image decodes.
function fitPlane(mesh: Mesh): void {
    let geometry = mesh.geometry;
    if (geometry instanceof PlaneGeometry) {
        (geometry as PlaneGeometry).resize(mesh.texture.width, mesh.texture.height);
    }
}

export class MeshPlaneOptions extends MeshOptions {
    verticesX: f64 = 10;
    verticesY: f64 = 10;
}

export class MeshPlane extends Mesh {
    autoResize: bool = true;

    constructor(options: MeshPlaneOptions) {
        super(options);
        this.geometry = new PlaneGeometry({
            width: this.texture.width, height: this.texture.height,
            verticesX: options.verticesX, verticesY: options.verticesY,
        });
    }

    protected override updateGeometry(): void {
        if (this.autoResize) fitPlane(this);
    }
}

export class RopeGeometryOptions {
    width: f64 = 200;
    points: Array<Point> = [];
    textureScale: f64 = 0;
}

export class RopeGeometry extends MeshGeometry {
    points: Array<Point>;
    textureScale: f64;
    width: f64;

    constructor(options: RopeGeometryOptions) {
        super({ positions: [] });
        this.points = options.points;
        this.width = options.width;
        this.textureScale = options.textureScale;
        this.build();
    }

    private build(): void {
        let points = this.points;
        let total = points.length;
        if (total < 1) return;
        let uvs = sized(this.uvs, total * 4);
        let indices = sized(this.indices, (total - 1) * 6);
        let amount: f64 = 0;
        let prev = points[0];
        let textureWidth = this.width * this.textureScale;
        for (let i = 0; i < total; i++) {
            if (this.textureScale > 0) {
                let dx = prev.x - points[i].x;
                let dy = prev.y - points[i].y;
                prev = points[i];
                amount += Math.sqrt(dx * dx + dy * dy) / textureWidth;
            } else {
                amount = <f64>i / (total - 1);
            }
            let index = i * 4;
            uvs[index] = amount;
            uvs[index + 1] = 0;
            uvs[index + 2] = amount;
            uvs[index + 3] = 1;
        }
        for (let i = 0; i < total - 1; i++) {
            let index = i * 2;
            let at = i * 6;
            indices[at] = index;
            indices[at + 1] = index + 1;
            indices[at + 2] = index + 2;
            indices[at + 3] = index + 2;
            indices[at + 4] = index + 1;
            indices[at + 5] = index + 3;
        }
        this.uvs = uvs;
        this.indices = indices;
        this.updateVertices();
    }

    updateVertices(): void {
        let points = this.points;
        let total = points.length;
        if (total < 1) return;
        let vertices = sized(this.positions, total * 4);
        let lastPoint = points[0];
        let halfWidth = (this.textureScale > 0 ? this.textureScale * this.width : this.width) / 2;
        for (let i = 0; i < total; i++) {
            let point = points[i];
            let nextPoint = i < total - 1 ? points[i + 1] : point;
            let perpY = -(nextPoint.x - lastPoint.x);
            let perpX = nextPoint.y - lastPoint.y;
            let perpLength = Math.sqrt(perpX * perpX + perpY * perpY);
            if (perpLength < 1e-6) {
                perpX = 0;
                perpY = 0;
            } else {
                perpX *= halfWidth / perpLength;
                perpY *= halfWidth / perpLength;
            }
            let index = i * 4;
            vertices[index] = point.x + perpX;
            vertices[index + 1] = point.y + perpY;
            vertices[index + 2] = point.x - perpX;
            vertices[index + 3] = point.y - perpY;
            lastPoint = point;
        }
        this.positions = vertices;
    }

    // The uvs follow the points' spacing only when the texture repeats.
    update(): void {
        if (this.textureScale > 0) {
            this.build();
        } else {
            this.updateVertices();
        }
    }
}

export class MeshRopeOptions extends MeshOptions {
    points: Array<Point> = [];
    textureScale: f64 = 0;
}

export class MeshRope extends Mesh {
    autoUpdate: bool = true;

    constructor(options: MeshRopeOptions) {
        super(options);
        let texture = this.texture;
        // A rope's width option is its thickness, which the texture's height
        // replaces at the first draw, as in Pixi.
        this.geometry = new RopeGeometry({
            width: isNaN(options.width) ? texture.height : options.width,
            points: options.points,
            textureScale: options.textureScale,
        });
        if (options.textureScale > 0) texture.source.addressMode = "repeat";
    }

    protected override updateGeometry(): void {
        let geometry = this.geometry;
        if (!(geometry instanceof RopeGeometry)) return;
        let rope = geometry as RopeGeometry;
        if (this.autoUpdate || rope.width != this.texture.height) {
            rope.width = this.texture.height;
            rope.update();
        }
    }
}

export class PerspectivePlaneGeometry extends PlaneGeometry {
    corners: Array<f64>;

    constructor(options: PlaneGeometryOptions? = null) {
        super(options);
        this.corners = [0, 0, this.width, 0, this.width, this.height, 0, this.height];
    }

    setCorners(x0: f64, y0: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64): void {
        this.corners = [x0, y0, x1, y1, x2, y2, x3, y3];
        this.updateProjection();
    }

    // Moves the grid's vertices to where the projection that takes the flat
    // plane's corners to the set corners puts them.
    updateProjection(): void {
        let c = this.corners;
        let w = this.width;
        let h = this.height;
        let source = basisToPoints(0, 0, w, 0, w, h, 0, h);
        let destination = basisToPoints(c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7]);
        let m = multiply(adjugate(source), destination);
        let columns = <i32>this.verticesX;
        let sizeX = w / (columns - 1);
        let sizeY = h / (<i32>this.verticesY - 1);
        let vertices = this.positions;
        for (let i = 0; i + 1 < vertices.length; i += 2) {
            let index = i / 2;
            let row = index / columns;
            let x = (index % columns) * sizeX;
            let y = row * sizeY;
            let depth = m[6] * x + m[7] * y + m[8];
            vertices[i] = (m[0] * x + m[1] * y + m[2]) / depth;
            vertices[i + 1] = (m[3] * x + m[4] * y + m[5]) / depth;
        }
    }

    protected override layout(): void {
        this.updateProjection();
    }
}

// The matrices below are 3 by 3 in row order, as Pixi's compute2DProjection has them.

function adjugate(m: Array<f64>): Array<f64> {
    return [
        m[4] * m[8] - m[5] * m[7], m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
        m[5] * m[6] - m[3] * m[8], m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
        m[3] * m[7] - m[4] * m[6], m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
    ];
}

// b times a.
function multiply(a: Array<f64>, b: Array<f64>): Array<f64> {
    let out: Array<f64> = [];
    for (let row = 0; row < 9; row += 3) {
        for (let column = 0; column < 3; column++) {
            out.push(b[row] * a[column] + b[row + 1] * a[column + 3] + b[row + 2] * a[column + 6]);
        }
    }
    return out;
}

// The matrix that takes the projective basis to four points.
function basisToPoints(x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64, x4: f64, y4: f64): Array<f64> {
    let a = adjugate([x1, x2, x3, y1, y2, y3, 1, 1, 1]);
    let v0 = a[0] * x4 + a[1] * y4 + a[2];
    let v1 = a[3] * x4 + a[4] * y4 + a[5];
    let v2 = a[6] * x4 + a[7] * y4 + a[8];
    return [x1 * v0, x2 * v1, x3 * v2, y1 * v0, y2 * v1, y3 * v2, v0, v1, v2];
}

export class PerspectivePlaneOptions extends MeshPlaneOptions {
    x0: f64 = 0;
    y0: f64 = 0;
    x1: f64 = 100;
    y1: f64 = 0;
    x2: f64 = 100;
    y2: f64 = 100;
    x3: f64 = 0;
    y3: f64 = 100;
}

export class PerspectiveMesh extends Mesh {
    constructor(options: PerspectivePlaneOptions) {
        super(options);
        let plane = new PerspectivePlaneGeometry({
            width: this.texture.width, height: this.texture.height,
            verticesX: options.verticesX, verticesY: options.verticesY,
        });
        plane.setCorners(options.x0, options.y0, options.x1, options.y1, options.x2, options.y2, options.x3, options.y3);
        this.geometry = plane;
    }

    protected override updateGeometry(): void {
        fitPlane(this);
    }

    setCorners(x0: f64, y0: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64): void {
        let geometry = this.geometry;
        if (geometry instanceof PerspectivePlaneGeometry) {
            (geometry as PerspectivePlaneGeometry).setCorners(x0, y0, x1, y1, x2, y2, x3, y3);
        }
    }
}
