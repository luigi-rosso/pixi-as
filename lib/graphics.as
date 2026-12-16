import { Renderer } from "rive/renderer";
import { BlendMode, Paint, PaintStyle, StrokeCap, StrokeJoin } from "rive/paint";
import { Path } from "rive/path";
import { Vector } from "rive/vector";
import { ImageSampler, ImageWrap, TriangleBuffer, VertexBuffer } from "rive/image";
import { Container } from "./container";
import { parseColor, toRiveColor } from "./color";
import { FillGradient } from "./gradient";
import { Bounds, Matrix, Point, pointInPolygon } from "./math";
import { drawSVG } from "./svg";
import { drawMesh, OpacityScope, Texture } from "./texture";

export class FillStyle {
    color: f64 = 0xffffff;
    alpha: f64 = 1;
    fill: FillGradient? = null;
    texture: Texture? = null;
    matrix: Matrix? = null;
    // "local" stretches the texture over the shape, "global" tiles it at its own size.
    textureSpace: string = "local";
}

export class StrokeStyle extends FillStyle {
    width: f64 = 1;
    alignment: f64 = 0.5;
    miterLimit: f64 = 10;
    cap: string = "butt";
    join: string = "miter";
    pixelLine: bool = false;
}

const VERB_MOVE: u8 = 0;
const VERB_LINE: u8 = 1;
const VERB_QUAD: u8 = 2;
const VERB_CUBIC: u8 = 3;
const VERB_CLOSE: u8 = 4;

// The control point distance that makes a cubic follow a quarter circle.
const KAPPA: f64 = 0.5522847498307936;

const CURVE_STEPS: i32 = 16;

// Path geometry as Pixi code builds it, kept so it can be measured and hit
// tested as well as drawn.
export class GraphicsPath {
    verbs: Array<u8> = [];
    coords: Array<f64> = [];
    lastX: f64 = 0;
    lastY: f64 = 0;
    startX: f64 = 0;
    startY: f64 = 0;
    open: bool = false;

    private flat: Array<Array<f64>>? = null;
    private closedFlags: Array<bool> = [];

    get isEmpty(): bool {
        for (let i = 0; i < this.verbs.length; i++) {
            if (this.verbs[i] != VERB_MOVE) return false;
        }
        return true;
    }

    clone(): GraphicsPath {
        let copy = new GraphicsPath();
        copy.verbs = this.verbs.slice(0);
        copy.coords = this.coords.slice(0);
        copy.lastX = this.lastX;
        copy.lastY = this.lastY;
        copy.startX = this.startX;
        copy.startY = this.startY;
        copy.open = this.open;
        return copy;
    }

    clear(): void {
        this.verbs = [];
        this.coords = [];
        this.open = false;
        this.flat = null;
    }

    moveTo(x: f64, y: f64): void {
        if (this.verbs.length > 0 && this.verbs[this.verbs.length - 1] == VERB_MOVE) {
            this.coords[this.coords.length - 2] = x;
            this.coords[this.coords.length - 1] = y;
        } else {
            this.verbs.push(VERB_MOVE);
            this.coords.push(x);
            this.coords.push(y);
        }
        this.lastX = x;
        this.lastY = y;
        this.startX = x;
        this.startY = y;
        this.open = true;
        this.flat = null;
    }

    private ensureOpen(): void {
        if (!this.open) this.moveTo(this.lastX, this.lastY);
    }

    lineTo(x: f64, y: f64): void {
        this.ensureOpen();
        this.verbs.push(VERB_LINE);
        this.coords.push(x);
        this.coords.push(y);
        this.lastX = x;
        this.lastY = y;
        this.flat = null;
    }

    quadTo(cx: f64, cy: f64, x: f64, y: f64): void {
        this.ensureOpen();
        this.verbs.push(VERB_QUAD);
        this.coords.push(cx);
        this.coords.push(cy);
        this.coords.push(x);
        this.coords.push(y);
        this.lastX = x;
        this.lastY = y;
        this.flat = null;
    }

    cubicTo(c1x: f64, c1y: f64, c2x: f64, c2y: f64, x: f64, y: f64): void {
        this.ensureOpen();
        this.verbs.push(VERB_CUBIC);
        this.coords.push(c1x);
        this.coords.push(c1y);
        this.coords.push(c2x);
        this.coords.push(c2y);
        this.coords.push(x);
        this.coords.push(y);
        this.lastX = x;
        this.lastY = y;
        this.flat = null;
    }

    close(): void {
        if (!this.open) return;
        this.verbs.push(VERB_CLOSE);
        this.lastX = this.startX;
        this.lastY = this.startY;
        this.open = false;
        this.flat = null;
    }

    addPath(other: GraphicsPath): void {
        appendPath(this, other);
        this.lastX = other.lastX;
        this.lastY = other.lastY;
        this.startX = other.startX;
        this.startY = other.startY;
        this.open = other.open;
        this.flat = null;
    }

    rect(x: f64, y: f64, w: f64, h: f64): void {
        this.moveTo(x, y);
        this.lineTo(x + w, y);
        this.lineTo(x + w, y + h);
        this.lineTo(x, y + h);
        this.close();
    }

    ellipse(cx: f64, cy: f64, rx: f64, ry: f64): void {
        let kx = rx * KAPPA;
        let ky = ry * KAPPA;
        this.moveTo(cx + rx, cy);
        this.cubicTo(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry);
        this.cubicTo(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy);
        this.cubicTo(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry);
        this.cubicTo(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy);
        this.close();
    }

    roundRect(x: f64, y: f64, w: f64, h: f64, radius: f64): void {
        let r = Math.max(0, Math.min(radius, Math.min(w, h) / 2));
        if (r == 0) {
            this.rect(x, y, w, h);
            return;
        }
        let k = r * (1 - KAPPA);
        this.moveTo(x + r, y);
        this.lineTo(x + w - r, y);
        this.cubicTo(x + w - k, y, x + w, y + k, x + w, y + r);
        this.lineTo(x + w, y + h - r);
        this.cubicTo(x + w, y + h - k, x + w - k, y + h, x + w - r, y + h);
        this.lineTo(x + r, y + h);
        this.cubicTo(x + k, y + h, x, y + h - k, x, y + h - r);
        this.lineTo(x, y + r);
        this.cubicTo(x, y + k, x + k, y, x + r, y);
        this.close();
    }

    poly(points: Array<f64>, close: bool): void {
        if (points.length < 2) return;
        this.moveTo(points[0], points[1]);
        for (let i = 2; i + 1 < points.length; i += 2) {
            this.lineTo(points[i], points[i + 1]);
        }
        if (close) this.close();
    }

    arc(cx: f64, cy: f64, radius: f64, startAngle: f64, endAngle: f64, counterclockwise: bool): void {
        let sweep = endAngle - startAngle;
        let full = Math.PI * 2;
        if (!counterclockwise) {
            if (sweep < 0) sweep = sweep % full + full;
            if (sweep > full) sweep = full;
        } else {
            if (sweep > 0) sweep = sweep % full - full;
            if (sweep < -full) sweep = -full;
        }
        let sx = cx + Math.cos(startAngle) * radius;
        let sy = cy + Math.sin(startAngle) * radius;
        if (this.open) {
            this.lineTo(sx, sy);
        } else {
            this.moveTo(sx, sy);
        }
        if (sweep == 0) return;
        let segments = <i32>Math.ceil(Math.abs(sweep) / (Math.PI / 2));
        let step = sweep / <f64>segments;
        let handle = (4 / 3) * Math.tan(step / 4) * radius;
        let angle = startAngle;
        for (let i = 0; i < segments; i++) {
            let next = angle + step;
            let cosA = Math.cos(angle);
            let sinA = Math.sin(angle);
            let cosB = Math.cos(next);
            let sinB = Math.sin(next);
            this.cubicTo(
                cx + cosA * radius - sinA * handle, cy + sinA * radius + cosA * handle,
                cx + cosB * radius + sinB * handle, cy + sinB * radius - cosB * handle,
                cx + cosB * radius, cy + sinB * radius);
            angle = next;
        }
    }

    arcTo(x1: f64, y1: f64, x2: f64, y2: f64, radius: f64): void {
        this.ensureOpen();
        let x0 = this.lastX;
        let y0 = this.lastY;
        let ax = x0 - x1;
        let ay = y0 - y1;
        let bx = x2 - x1;
        let by = y2 - y1;
        let la = Math.sqrt(ax * ax + ay * ay);
        let lb = Math.sqrt(bx * bx + by * by);
        let cross = ax * by - ay * bx;
        if (la < 1e-8 || lb < 1e-8 || Math.abs(cross) < 1e-8 || radius == 0) {
            this.lineTo(x1, y1);
            return;
        }
        let cosT = (ax * bx + ay * by) / (la * lb);
        let half = Math.acos(Math.max(-1, Math.min(1, cosT))) / 2;
        let dist = radius / Math.tan(half);
        let t1x = x1 + (ax / la) * dist;
        let t1y = y1 + (ay / la) * dist;
        let t2x = x1 + (bx / lb) * dist;
        let t2y = y1 + (by / lb) * dist;
        let centerDist = radius / Math.sin(half);
        let mx = ax / la + bx / lb;
        let my = ay / la + by / lb;
        let ml = Math.sqrt(mx * mx + my * my);
        let ccx = x1 + (mx / ml) * centerDist;
        let ccy = y1 + (my / ml) * centerDist;
        let start = Math.atan2(t1y - ccy, t1x - ccx);
        let end = Math.atan2(t2y - ccy, t2x - ccx);
        this.lineTo(t1x, t1y);
        this.arc(ccx, ccy, radius, start, end, cross > 0);
    }

    flatten(): Array<Array<f64>> {
        let existing = this.flat;
        if (existing != null) return existing;
        let out: Array<Array<f64>> = [];
        let closed: Array<bool> = [];
        let current: Array<f64> = [];
        let c = 0;
        let px: f64 = 0;
        let py: f64 = 0;
        for (let i = 0; i < this.verbs.length; i++) {
            let verb = this.verbs[i];
            if (verb == VERB_MOVE) {
                if (current.length >= 4) {
                    out.push(current);
                    closed.push(false);
                }
                px = this.coords[c];
                py = this.coords[c + 1];
                c += 2;
                current = [px, py];
            } else if (verb == VERB_LINE) {
                px = this.coords[c];
                py = this.coords[c + 1];
                c += 2;
                current.push(px);
                current.push(py);
            } else if (verb == VERB_QUAD) {
                let cx = this.coords[c];
                let cy = this.coords[c + 1];
                let ex = this.coords[c + 2];
                let ey = this.coords[c + 3];
                c += 4;
                for (let s = 1; s <= CURVE_STEPS; s++) {
                    let t = <f64>s / <f64>CURVE_STEPS;
                    let u = 1 - t;
                    current.push(u * u * px + 2 * u * t * cx + t * t * ex);
                    current.push(u * u * py + 2 * u * t * cy + t * t * ey);
                }
                px = ex;
                py = ey;
            } else if (verb == VERB_CUBIC) {
                let c1x = this.coords[c];
                let c1y = this.coords[c + 1];
                let c2x = this.coords[c + 2];
                let c2y = this.coords[c + 3];
                let ex = this.coords[c + 4];
                let ey = this.coords[c + 5];
                c += 6;
                for (let s = 1; s <= CURVE_STEPS; s++) {
                    let t = <f64>s / <f64>CURVE_STEPS;
                    let u = 1 - t;
                    current.push(u * u * u * px + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * ex);
                    current.push(u * u * u * py + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * ey);
                }
                px = ex;
                py = ey;
            } else {
                if (current.length >= 4) {
                    out.push(current);
                    closed.push(true);
                }
                current = [];
            }
        }
        if (current.length >= 4) {
            out.push(current);
            closed.push(false);
        }
        this.flat = out;
        this.closedFlags = closed;
        return out;
    }

    contourClosed(index: i32): bool {
        this.flatten();
        return this.closedFlags[index];
    }

    // A path fills where it winds clockwise, so every contour goes in
    // clockwise, or counterclockwise to cut a hole.
    addTo(path: Path, matrix: Matrix? = null, hole: bool = false): void {
        let mirrored = matrix != null && matrix.a * matrix.d - matrix.b * matrix.c < 0;
        let p = new Point();
        let verb = 0;
        let coord = 0;
        while (verb < this.verbs.length) {
            let end = verb + 1;
            let coordEnd = coord + 2;
            while (end < this.verbs.length && this.verbs[end] != VERB_MOVE) {
                coordEnd += verbCoords(this.verbs[end]);
                end++;
            }
            let clockwise = (this.signedArea(coord, coordEnd) >= 0) != mirrored;
            if (clockwise != hole) {
                this.addContour(path, matrix, p, verb, end, coord);
            } else {
                this.addContourReversed(path, matrix, p, verb, end, coordEnd);
            }
            verb = end;
            coord = coordEnd;
        }
    }

    // Positive when the points wind clockwise with y pointing down.
    private signedArea(from: i32, to: i32): f64 {
        let area: f64 = 0;
        let px = this.coords[to - 2];
        let py = this.coords[to - 1];
        for (let i = from; i < to; i += 2) {
            let x = this.coords[i];
            let y = this.coords[i + 1];
            area += px * y - x * py;
            px = x;
            py = y;
        }
        return area;
    }

    private addContour(path: Path, matrix: Matrix?, p: Point, from: i32, to: i32, coord: i32): void {
        let c = coord;
        for (let i = from; i < to; i++) {
            let verb = this.verbs[i];
            if (verb == VERB_MOVE) {
                path.moveTo(mapped(this.coords[c], this.coords[c + 1], matrix, p));
            } else if (verb == VERB_LINE) {
                path.lineTo(mapped(this.coords[c], this.coords[c + 1], matrix, p));
            } else if (verb == VERB_QUAD) {
                let control = mapped(this.coords[c], this.coords[c + 1], matrix, p);
                path.quadTo(control, mapped(this.coords[c + 2], this.coords[c + 3], matrix, p));
            } else if (verb == VERB_CUBIC) {
                let c1 = mapped(this.coords[c], this.coords[c + 1], matrix, p);
                let c2 = mapped(this.coords[c + 2], this.coords[c + 3], matrix, p);
                path.cubicTo(c1, c2, mapped(this.coords[c + 4], this.coords[c + 5], matrix, p));
            } else {
                path.close();
            }
            c += verbCoords(verb);
        }
    }

    private addContourReversed(path: Path, matrix: Matrix?, p: Point, from: i32, to: i32, coordEnd: i32): void {
        let closed = this.verbs[to - 1] == VERB_CLOSE;
        let c = coordEnd;
        path.moveTo(mapped(this.coords[c - 2], this.coords[c - 1], matrix, p));
        for (let i = to - 1; i > from; i--) {
            let verb = this.verbs[i];
            // Each segment ends where the one before it ended.
            c -= verbCoords(verb);
            let start = mapped(this.coords[c - 2], this.coords[c - 1], matrix, p);
            if (verb == VERB_LINE) {
                path.lineTo(start);
            } else if (verb == VERB_QUAD) {
                path.quadTo(mapped(this.coords[c], this.coords[c + 1], matrix, p), start);
            } else if (verb == VERB_CUBIC) {
                let c2 = mapped(this.coords[c + 2], this.coords[c + 3], matrix, p);
                path.cubicTo(c2, mapped(this.coords[c], this.coords[c + 1], matrix, p), start);
            }
        }
        if (closed) path.close();
    }

    containsPoint(x: f64, y: f64): bool {
        let contours = this.flatten();
        for (let i = 0; i < contours.length; i++) {
            if (pointInPolygon(contours[i], x, y)) return true;
        }
        return false;
    }

    nearOutline(x: f64, y: f64, distance: f64): bool {
        let contours = this.flatten();
        let limit = distance * distance;
        for (let i = 0; i < contours.length; i++) {
            let pts = contours[i];
            let count = pts.length / 2;
            let segments = this.closedFlags[i] ? count : count - 1;
            for (let s = 0; s < segments; s++) {
                let a = s * 2;
                let b = ((s + 1) % count) * 2;
                if (segmentDistanceSquared(x, y, pts[a], pts[a + 1], pts[b], pts[b + 1]) <= limit) return true;
            }
        }
        return false;
    }

    addBounds(bounds: Bounds, matrix: Matrix?, pad: f64): void {
        let contours = this.flatten();
        let local = new Bounds();
        for (let i = 0; i < contours.length; i++) {
            let pts = contours[i];
            for (let j = 0; j + 1 < pts.length; j += 2) {
                local.addPoint(pts[j], pts[j + 1]);
            }
        }
        if (local.isEmpty) return;
        bounds.addFrame(local.minX - pad, local.minY - pad, local.maxX + pad, local.maxY + pad, matrix);
    }
}

function verbCoords(verb: u8): i32 {
    if (verb == VERB_CLOSE) return 0;
    if (verb == VERB_QUAD) return 4;
    if (verb == VERB_CUBIC) return 6;
    return 2;
}

function mapped(x: f64, y: f64, matrix: Matrix?, scratch: Point): Vector {
    if (matrix == null) return Vector.xy(<f32>x, <f32>y);
    matrix.apply(scratch.set(x, y), scratch);
    return Vector.xy(<f32>scratch.x, <f32>scratch.y);
}

function segmentDistanceSquared(px: f64, py: f64, ax: f64, ay: f64, bx: f64, by: f64): f64 {
    let dx = bx - ax;
    let dy = by - ay;
    let lengthSquared = dx * dx + dy * dy;
    let t = lengthSquared == 0 ? 0 : ((px - ax) * dx + (py - ay) * dy) / lengthSquared;
    t = Math.max(0, Math.min(1, t));
    let cx = ax + dx * t - px;
    let cy = ay + dy * t - py;
    return cx * cx + cy * cy;
}

class Instruction {
    isStroke: bool;
    geometry: GraphicsPath;
    hole: GraphicsPath? = null;
    paint: Paint = new Paint();
    strokeWidth: f64 = 0;
    miterLimit: f64 = 0;
    path: Path? = null;
    gradient: FillGradient? = null;
    texture: Texture? = null;
    isImage: bool = false;
    tint: f64 = 0xffffff;
    alpha: f64 = 1;
    // Where an image sits, or where each point of a shape reads its texture.
    matrix: Matrix = new Matrix();
    mesh: TextureMesh? = null;

    constructor(isStroke: bool, geometry: GraphicsPath) {
        this.isStroke = isStroke;
        this.geometry = geometry;
    }
}

export class Graphics extends Container {
    private instructions: Array<Instruction> = [];
    private active: GraphicsPath = new GraphicsPath();
    private fillStyleValue: FillStyle = new FillStyle();
    private strokeStyleValue: StrokeStyle = new StrokeStyle();
    // Path calls since the last fill or stroke; zero lets a stroke share
    // the path the fill before it used.
    private tick: i32 = 0;
    private transformValue: Matrix? = null;
    private transformStack: Array<Matrix?> = [];
    // How many of the active path's coordinates the transform has moved.
    private placed: i32 = 0;

    moveTo(x: f64, y: f64): Graphics {
        this.active.moveTo(x, y);
        return this.touch();
    }

    lineTo(x: f64, y: f64): Graphics {
        this.active.lineTo(x, y);
        return this.touch();
    }

    quadraticCurveTo(cpx: f64, cpy: f64, x: f64, y: f64): Graphics {
        this.active.quadTo(cpx, cpy, x, y);
        return this.touch();
    }

    bezierCurveTo(cp1x: f64, cp1y: f64, cp2x: f64, cp2y: f64, x: f64, y: f64): Graphics {
        this.active.cubicTo(cp1x, cp1y, cp2x, cp2y, x, y);
        return this.touch();
    }

    arc(x: f64, y: f64, radius: f64, startAngle: f64, endAngle: f64, counterclockwise: bool = false): Graphics {
        this.active.arc(x, y, radius, startAngle, endAngle, counterclockwise);
        return this.touch();
    }

    arcTo(x1: f64, y1: f64, x2: f64, y2: f64, radius: f64): Graphics {
        this.active.arcTo(x1, y1, x2, y2, radius);
        return this.touch();
    }

    closePath(): Graphics {
        this.active.close();
        return this.touch();
    }

    beginPath(): Graphics {
        this.active = new GraphicsPath();
        this.placed = 0;
        return this;
    }

    rect(x: f64, y: f64, w: f64, h: f64): Graphics {
        this.active.rect(x, y, w, h);
        return this.touch();
    }

    roundRect(x: f64, y: f64, w: f64, h: f64, radius: f64 = 0): Graphics {
        this.active.roundRect(x, y, w, h, radius);
        return this.touch();
    }

    circle(x: f64, y: f64, radius: f64): Graphics {
        this.active.ellipse(x, y, radius, radius);
        return this.touch();
    }

    ellipse(x: f64, y: f64, radiusX: f64, radiusY: f64): Graphics {
        this.active.ellipse(x, y, radiusX, radiusY);
        return this.touch();
    }

    poly(points: Array<f64>, close: bool = true): Graphics {
        this.active.poly(points, close);
        return this.touch();
    }

    regularPoly(x: f64, y: f64, radius: f64, sides: f64, rotation: f64 = 0): Graphics {
        let count = sides < 3 ? 3 : <i32>sides;
        let startAngle = -Math.PI / 2 + rotation;
        let delta = (Math.PI * 2) / <f64>count;
        let points: Array<f64> = [];
        for (let i = 0; i < count; i++) {
            let angle = startAngle - <f64>i * delta;
            points.push(x + radius * Math.cos(angle));
            points.push(y + radius * Math.sin(angle));
        }
        return this.poly(points, true);
    }

    roundPoly(x: f64, y: f64, radius: f64, sides: f64, corner: f64, rotation: f64 = 0): Graphics {
        let count = sides < 3 ? 3 : <i32>sides;
        if (corner <= 0) return this.regularPoly(x, y, radius, sides, rotation);
        let cut = Math.min(corner, radius * Math.sin(Math.PI / <f64>count) - 0.001);
        let startAngle = -Math.PI / 2 + rotation;
        let delta = (Math.PI * 2) / <f64>count;
        let internal = (<f64>(count - 2) * Math.PI) / <f64>count / 2;
        for (let i = 0; i < count; i++) {
            let angle = <f64>i * delta + startAngle;
            let x0 = x + radius * Math.cos(angle);
            let y0 = y + radius * Math.sin(angle);
            let before = angle + Math.PI + internal;
            let after = angle - Math.PI - internal;
            let x1 = x0 + cut * Math.cos(before);
            let y1 = y0 + cut * Math.sin(before);
            if (i == 0) this.moveTo(x1, y1);
            else this.lineTo(x1, y1);
            this.quadraticCurveTo(x0, y0, x0 + cut * Math.cos(after), y0 + cut * Math.sin(after));
        }
        return this.closePath();
    }

    star(x: f64, y: f64, points: f64, radius: f64, innerRadius: f64 = 0, rotation: f64 = 0): Graphics {
        let inner = innerRadius == 0 ? radius / 2 : innerRadius;
        let startAngle = -Math.PI / 2 + rotation;
        let count = <i32>points * 2;
        let delta = (Math.PI * 2) / <f64>count;
        let polygon: Array<f64> = [];
        for (let i = 0; i < count; i++) {
            let r = i % 2 == 1 ? inner : radius;
            let angle = <f64>i * delta + startAngle;
            polygon.push(x + r * Math.cos(angle));
            polygon.push(y + r * Math.sin(angle));
        }
        return this.poly(polygon, true);
    }

    path(path: GraphicsPath): Graphics {
        this.active.addPath(path);
        return this.touch();
    }

    svg(text: string): Graphics {
        drawSVG(this, text);
        return this;
    }

    static from(context: Graphics): Graphics {
        let graphics = new Graphics();
        graphics.instructions = context.instructions;
        return graphics;
    }

    // Transform, as Pixi's GraphicsContext has it. Container owns the names
    // scale and rotation, so these carry Graphics' own longer names.

    private place(coords: Array<f64>, from: i32): void {
        let matrix = this.transformValue;
        if (matrix == null) return;
        let p = new Point();
        for (let i = from; i + 1 < coords.length; i += 2) {
            matrix.apply(p.set(coords[i], coords[i + 1]), p);
            coords[i] = p.x;
            coords[i + 1] = p.y;
        }
    }

    private touch(): Graphics {
        this.place(this.active.coords, this.placed);
        this.placed = this.active.coords.length;
        this.tick++;
        return this;
    }

    private get ownTransform(): Matrix {
        let matrix = this.transformValue;
        if (matrix == null) {
            matrix = new Matrix();
            this.transformValue = matrix;
        }
        return matrix;
    }

    translateTransform(x: f64, y: f64 = NaN): Graphics {
        this.ownTransform.append(new Matrix(1, 0, 0, 1, x, isNaN(y) ? x : y));
        return this;
    }

    scaleTransform(x: f64, y: f64 = NaN): Graphics {
        this.ownTransform.append(new Matrix(x, 0, 0, isNaN(y) ? x : y, 0, 0));
        return this;
    }

    rotateTransform(angle: f64): Graphics {
        this.ownTransform.append(new Matrix().rotate(angle));
        return this;
    }

    transform(matrix: Matrix): Graphics {
        this.ownTransform.append(matrix);
        return this;
    }

    setTransform(matrix: Matrix): Graphics {
        this.transformValue = matrix.clone();
        return this;
    }

    getTransform(): Matrix {
        return this.ownTransform;
    }

    resetTransform(): Graphics {
        this.transformValue = null;
        return this;
    }

    save(): Graphics {
        let matrix = this.transformValue;
        this.transformStack.push(matrix != null ? matrix.clone() : null);
        return this;
    }

    restore(): Graphics {
        if (this.transformStack.length > 0) this.transformValue = this.transformStack.pop();
        return this;
    }

    get fillStyle(): FillStyle { return this.fillStyleValue; }
    get strokeStyle(): StrokeStyle { return this.strokeStyleValue; }

    setFillStyle<T = FillStyle?>(style: T = null, alpha: f64 = NaN): Graphics {
        if (isString<T>()) {
            let parsed = parseColor(changetype<string>(style));
            this.fillStyleValue = { color: parsed.rgb, alpha: isNaN(alpha) ? parsed.alpha : alpha };
        } else if (isInteger<T>() || isFloat<T>()) {
            this.fillStyleValue = { color: <f64>style, alpha: isNaN(alpha) ? 1 : alpha };
        } else if (style != null && style instanceof FillStyle) {
            this.fillStyleValue = changetype<FillStyle>(style);
        } else if (style != null && style instanceof FillGradient) {
            this.fillStyleValue = { fill: changetype<FillGradient>(style) };
        }
        return this;
    }

    setStrokeStyle<T = StrokeStyle?>(style: T = null): Graphics {
        if (isString<T>()) {
            let parsed = parseColor(changetype<string>(style));
            this.strokeStyleValue = { color: parsed.rgb, alpha: parsed.alpha };
        } else if (isInteger<T>() || isFloat<T>()) {
            this.strokeStyleValue = { color: <f64>style };
        } else if (style != null && style instanceof StrokeStyle) {
            this.strokeStyleValue = changetype<StrokeStyle>(style);
        }
        return this;
    }

    private takePath(wantStroke: bool): GraphicsPath? {
        let count = this.instructions.length;
        if (this.tick == 0 && count > 0) {
            let last = this.instructions[count - 1];
            if (last.isStroke != wantStroke && !last.isImage) return last.geometry;
        }
        if (this.active.isEmpty) return null;
        return this.active.clone();
    }

    private nextPath(): void {
        let x = this.active.lastX;
        let y = this.active.lastY;
        this.active = new GraphicsPath();
        this.active.lastX = x;
        this.active.lastY = y;
        this.tick = 0;
        this.placed = 0;
    }

    fill<T = FillStyle?>(style: T = null, alpha: f64 = NaN): Graphics {
        this.setFillStyle<T>(style, alpha);
        let geometry = this.takePath(false);
        if (geometry == null) return this;
        let instruction = new Instruction(false, geometry);
        let paint = instruction.paint;
        paint.style = PaintStyle.fill;
        paint.color = toRiveColor(this.fillStyleValue.color, this.fillStyleValue.alpha);
        instruction.gradient = this.fillStyleValue.fill;
        this.paintTexture(instruction, this.fillStyleValue, 0);
        this.instructions.push(instruction);
        this.nextPath();
        return this;
    }

    stroke<T = StrokeStyle?>(style: T = null): Graphics {
        this.setStrokeStyle<T>(style);
        let geometry = this.takePath(true);
        if (geometry == null) return this;
        let s = this.strokeStyleValue;
        let instruction = new Instruction(true, geometry);
        instruction.strokeWidth = s.width;
        if (s.join == "miter") instruction.miterLimit = s.miterLimit;
        let paint = instruction.paint;
        paint.style = PaintStyle.stroke;
        paint.color = toRiveColor(s.color, s.alpha);
        paint.thickness = <f32>s.width;
        paint.cap = s.cap == "round" ? StrokeCap.round : s.cap == "square" ? StrokeCap.square : StrokeCap.butt;
        paint.join = s.join == "round" ? StrokeJoin.round : s.join == "bevel" ? StrokeJoin.bevel : StrokeJoin.miter;
        instruction.gradient = s.fill;
        this.paintTexture(instruction, s, s.width);
        this.instructions.push(instruction);
        this.nextPath();
        return this;
    }

    private paintTexture(instruction: Instruction, style: FillStyle, pad: f64): void {
        let texture = style.texture;
        if (texture == null || style.fill != null) return;
        instruction.texture = texture;
        instruction.tint = style.color;
        instruction.alpha = style.alpha;
        let bounds = new Bounds();
        instruction.geometry.addBounds(bounds, null, pad);
        instruction.matrix = textureMatrix(texture, style, bounds);
    }

    texture(texture: Texture, tint: f64 = 0xffffff, dx: f64 = 0, dy: f64 = 0, dw: f64 = NaN, dh: f64 = NaN): Graphics {
        let width = isNaN(dw) ? texture.width : dw;
        let height = isNaN(dh) ? texture.height : dh;
        let outline = new GraphicsPath();
        outline.rect(dx, dy, width, height);
        let instruction = new Instruction(false, outline);
        instruction.isImage = true;
        instruction.texture = texture;
        instruction.tint = tint;
        instruction.alpha = this.fillStyleValue.alpha;
        let matrix = instruction.matrix;
        matrix.scale(width / texture.width, height / texture.height).translate(dx, dy);
        let transform = this.transformValue;
        if (transform != null) matrix.prepend(transform);
        this.place(outline.coords, 0);
        this.instructions.push(instruction);
        return this;
    }

    cut(): Graphics {
        let hole = this.active.clone();
        for (let i = 0; i < 2; i++) {
            let index = this.instructions.length - 1 - i;
            if (index < 0) break;
            let instruction = this.instructions[index];
            let existing = instruction.hole;
            if (existing != null) {
                appendPath(existing, hole);
            } else {
                instruction.hole = hole;
                instruction.path = null;
                break;
            }
        }
        this.nextPath();
        return this;
    }

    clear(): Graphics {
        this.instructions = [];
        this.active = new GraphicsPath();
        this.tick = 0;
        this.placed = 0;
        this.transformValue = null;
        return this;
    }

    override addOwnBounds(bounds: Bounds, matrix: Matrix?): void {
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            instruction.geometry.addBounds(bounds, matrix, instruction.isStroke ? instruction.strokeWidth / 2 : 0);
        }
    }

    override containsPoint(point: Point): bool {
        for (let i = this.instructions.length - 1; i >= 0; i--) {
            let instruction = this.instructions[i];
            if (instruction.isImage) continue;
            if (instruction.isStroke) {
                if (instruction.geometry.nearOutline(point.x, point.y, instruction.strokeWidth / 2)) return true;
            } else if (instruction.geometry.containsPoint(point.x, point.y)) {
                let hole = instruction.hole;
                if (hole == null || !hole.containsPoint(point.x, point.y)) return true;
            }
        }
        return false;
    }

    override addClipGeometry(clip: Path, matrix: Matrix, hole: bool = false): void {
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            if (instruction.isStroke || instruction.isImage) continue;
            instruction.geometry.addTo(clip, matrix, hole);
            let cut = instruction.hole;
            if (cut != null) cut.addTo(clip, matrix, !hole);
        }
        super.addClipGeometry(clip, matrix, hole);
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            let texture = instruction.texture;
            if (texture != null && (instruction.isImage || instruction.isStroke)) {
                drawTextured(renderer, blend, instruction, texture, null);
                continue;
            }
            let path = instruction.path;
            if (path == null) {
                path = new Path();
                let hole = instruction.hole;
                instruction.geometry.addTo(path);
                if (hole != null) hole.addTo(path, null, true);
                instruction.path = path;
                // The stroke that shares this geometry draws the same path.
                if (i + 1 < this.instructions.length && this.instructions[i + 1].geometry == instruction.geometry
                    && this.instructions[i + 1].hole == null && hole == null) {
                    this.instructions[i + 1].path = path;
                }
            }
            let gradient = instruction.gradient;
            if (gradient != null && instruction.paint.gradient == null) {
                let bounds = new Bounds();
                instruction.geometry.addBounds(bounds, null, 0);
                instruction.paint.gradient = gradient.build(bounds);
            }
            if (texture != null) {
                drawTextured(renderer, blend, instruction, texture, path);
                continue;
            }
            if (instruction.paint.blendMode != blend) instruction.paint.blendMode = blend;
            renderer.drawPath(path, instruction.paint);
        }
    }
}

class TextureMesh {
    vertices: VertexBuffer = new VertexBuffer();
    uvs: VertexBuffer = new VertexBuffer();
    triangles: TriangleBuffer = new TriangleBuffer();
    private count: u32 = 0;

    constructor(private matrix: Matrix) {}

    add(x: f64, y: f64): u32 {
        this.vertices.add(Vector.xy(<f32>x, <f32>y));
        let uv = this.matrix.apply(new Point(x, y));
        this.uvs.add(Vector.xy(<f32>uv.x, <f32>uv.y));
        return this.count++;
    }

    quad(x0: f64, y0: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64): void {
        let first = this.add(x0, y0);
        this.add(x1, y1);
        this.add(x2, y2);
        this.add(x3, y3);
        this.triangles.add(first, first + 1, first + 2);
        this.triangles.add(first, first + 2, first + 3);
    }
}

function textureMatrix(texture: Texture, style: FillStyle, bounds: Bounds): Matrix {
    let matrix = new Matrix();
    let own = style.matrix;
    if (own != null) matrix.copyFrom(own).invert();
    if (style.textureSpace == "local") {
        let sx = 1 / (bounds.maxX - bounds.minX);
        let sy = 1 / (bounds.maxY - bounds.minY);
        return matrix.append(new Matrix(sx, 0, 0, sy, -bounds.minX * sx, -bounds.minY * sy));
    }
    let frame = texture.frame;
    return matrix.translate(frame.x, frame.y).scale(1 / texture.source.width, 1 / texture.source.height);
}

// A quad over everything the shape covers, for the path to clip.
function fillMesh(instruction: Instruction): TextureMesh {
    let mesh = new TextureMesh(instruction.matrix);
    let b = new Bounds();
    instruction.geometry.addBounds(b, null, 0);
    mesh.quad(b.minX, b.minY, b.maxX, b.minY, b.maxX, b.maxY, b.minX, b.maxY);
    return mesh;
}

// A stroke as triangles: a quad a segment, and a wedge on the outside of
// each corner, pointed while the miter limit allows.
function strokeMesh(instruction: Instruction): TextureMesh {
    let mesh = new TextureMesh(instruction.matrix);
    let half = instruction.strokeWidth / 2;
    let contours = instruction.geometry.flatten();
    for (let c = 0; c < contours.length; c++) {
        let line = contours[c];
        let closed = instruction.geometry.contourClosed(c);
        let count = line.length / 2;
        let segments = closed ? count : count - 1;
        let nx: f64 = 0;
        let ny: f64 = 0;
        let firstX: f64 = 0;
        let firstY: f64 = 0;
        let drawn = 0;
        // One more turn of a closed contour joins its last segment to its first.
        for (let i = 0; i < segments + (closed ? 1 : 0); i++) {
            let a = (i % count) * 2;
            let b = ((i + 1) % count) * 2;
            let dx = line[b] - line[a];
            let dy = line[b + 1] - line[a + 1];
            let length = Math.sqrt(dx * dx + dy * dy);
            if (length == 0) continue;
            let mx = (-dy / length) * half;
            let my = (dx / length) * half;
            if (drawn > 0) {
                let side: f64 = nx * my - ny * mx > 0 ? -1 : 1;
                let px = line[a];
                let py = line[a + 1];
                let ax = px + side * nx;
                let ay = py + side * ny;
                let bx = px + side * mx;
                let by = py + side * my;
                let spread = 1 + (nx * mx + ny * my) / (half * half);
                if (spread > 0 && Math.sqrt(2 / spread) <= instruction.miterLimit) {
                    mesh.quad(px, py, ax, ay, px + side * (nx + mx) / spread, py + side * (ny + my) / spread, bx, by);
                } else {
                    mesh.quad(px, py, ax, ay, bx, by, bx, by);
                }
            } else {
                firstX = mx;
                firstY = my;
            }
            if (i < segments) {
                mesh.quad(
                    line[a] + mx, line[a + 1] + my, line[b] + mx, line[b + 1] + my,
                    line[b] - mx, line[b + 1] - my, line[a] - mx, line[a + 1] - my);
            }
            nx = mx;
            ny = my;
            drawn++;
        }
    }
    return mesh;
}

function drawTextured(renderer: Renderer, blend: BlendMode, instruction: Instruction, texture: Texture, clip: Path?): void {
    let image = texture.source.image;
    if (image == null || !texture.source.loaded) return;
    renderer.save();
    let faded = instruction.alpha < 1;
    if (faded) renderer.modulateOpacity(<f32>instruction.alpha);
    if (instruction.tint != 0xffffff) renderer.modulateColor(toRiveColor(instruction.tint, 1));
    if (instruction.isImage) {
        renderer.transform(instruction.matrix.toMat2D());
        if (faded) OpacityScope.depth++;
        texture.drawFrame(renderer, blend);
        if (faded) OpacityScope.depth--;
    } else {
        if (clip != null) renderer.clipPath(clip);
        let mesh = instruction.mesh;
        if (mesh == null) {
            mesh = clip != null ? fillMesh(instruction) : strokeMesh(instruction);
            instruction.mesh = mesh;
        }
        drawMesh(
            renderer, image, ImageSampler(ImageWrap.repeat, ImageWrap.repeat, texture.source.filter),
            mesh.vertices, mesh.uvs, mesh.triangles, blend);
    }
    renderer.restore();
}

// Pixi's GraphicsContext: drawing kept apart from the Graphics that show it.
export class GraphicsContext extends Graphics {}

function appendPath(target: GraphicsPath, source: GraphicsPath): void {
    for (let i = 0; i < source.verbs.length; i++) target.verbs.push(source.verbs[i]);
    for (let i = 0; i < source.coords.length; i++) target.coords.push(source.coords[i]);
}
