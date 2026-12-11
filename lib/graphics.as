import { Renderer } from "rive/renderer";
import { BlendMode, Paint, PaintStyle, StrokeCap, StrokeJoin } from "rive/paint";
import { FillRule, Path } from "rive/path";
import { Vector } from "rive/vector";
import { Container } from "./container";
import { parseColor, toRiveColor } from "./color";
import { FillGradient } from "./gradient";
import { Bounds, Matrix, Point, pointInPolygon } from "./math";

export class FillStyle {
    color: f64 = 0xffffff;
    alpha: f64 = 1;
    fill: FillGradient? = null;
}

export class StrokeStyle {
    width: f64 = 1;
    color: f64 = 0xffffff;
    alpha: f64 = 1;
    alignment: f64 = 0.5;
    miterLimit: f64 = 10;
    cap: string = "butt";
    join: string = "miter";
    pixelLine: bool = false;
    fill: FillGradient? = null;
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
    // Whether a contour is open to draw into.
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
        // A move right after a move replaces it.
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

    // As canvas arc: joins from the current point, then sweeps.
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

    // As canvas arcTo: rounds the corner at (x1, y1) on the way to (x2, y2).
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

    // Every contour as a polyline, curves stepped.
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

    addTo(path: Path, matrix: Matrix? = null): void {
        let c = 0;
        let p = new Point();
        for (let i = 0; i < this.verbs.length; i++) {
            let verb = this.verbs[i];
            if (verb == VERB_MOVE) {
                path.moveTo(mapped(this.coords[c], this.coords[c + 1], matrix, p));
                c += 2;
            } else if (verb == VERB_LINE) {
                path.lineTo(mapped(this.coords[c], this.coords[c + 1], matrix, p));
                c += 2;
            } else if (verb == VERB_QUAD) {
                let control = mapped(this.coords[c], this.coords[c + 1], matrix, p);
                let end = mapped(this.coords[c + 2], this.coords[c + 3], matrix, p);
                path.quadTo(control, end);
                c += 4;
            } else if (verb == VERB_CUBIC) {
                let c1 = mapped(this.coords[c], this.coords[c + 1], matrix, p);
                let c2 = mapped(this.coords[c + 2], this.coords[c + 3], matrix, p);
                let end = mapped(this.coords[c + 4], this.coords[c + 5], matrix, p);
                path.cubicTo(c1, c2, end);
                c += 6;
            } else {
                path.close();
            }
        }
    }

    containsPoint(x: f64, y: f64): bool {
        let contours = this.flatten();
        for (let i = 0; i < contours.length; i++) {
            if (pointInPolygon(contours[i], x, y)) return true;
        }
        return false;
    }

    // Whether a point is within `distance` of the outline.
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
    path: Path? = null;
    gradient: FillGradient? = null;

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

    // Path building

    moveTo(x: f64, y: f64): Graphics {
        this.active.moveTo(x, y);
        this.tick++;
        return this;
    }

    lineTo(x: f64, y: f64): Graphics {
        this.active.lineTo(x, y);
        this.tick++;
        return this;
    }

    quadraticCurveTo(cpx: f64, cpy: f64, x: f64, y: f64): Graphics {
        this.active.quadTo(cpx, cpy, x, y);
        this.tick++;
        return this;
    }

    bezierCurveTo(cp1x: f64, cp1y: f64, cp2x: f64, cp2y: f64, x: f64, y: f64): Graphics {
        this.active.cubicTo(cp1x, cp1y, cp2x, cp2y, x, y);
        this.tick++;
        return this;
    }

    arc(x: f64, y: f64, radius: f64, startAngle: f64, endAngle: f64, counterclockwise: bool = false): Graphics {
        this.active.arc(x, y, radius, startAngle, endAngle, counterclockwise);
        this.tick++;
        return this;
    }

    arcTo(x1: f64, y1: f64, x2: f64, y2: f64, radius: f64): Graphics {
        this.active.arcTo(x1, y1, x2, y2, radius);
        this.tick++;
        return this;
    }

    closePath(): Graphics {
        this.active.close();
        this.tick++;
        return this;
    }

    beginPath(): Graphics {
        this.active = new GraphicsPath();
        return this;
    }

    rect(x: f64, y: f64, w: f64, h: f64): Graphics {
        this.active.rect(x, y, w, h);
        this.tick++;
        return this;
    }

    roundRect(x: f64, y: f64, w: f64, h: f64, radius: f64 = 0): Graphics {
        this.active.roundRect(x, y, w, h, radius);
        this.tick++;
        return this;
    }

    circle(x: f64, y: f64, radius: f64): Graphics {
        this.active.ellipse(x, y, radius, radius);
        this.tick++;
        return this;
    }

    ellipse(x: f64, y: f64, radiusX: f64, radiusY: f64): Graphics {
        this.active.ellipse(x, y, radiusX, radiusY);
        this.tick++;
        return this;
    }

    poly(points: Array<f64>, close: bool = true): Graphics {
        this.active.poly(points, close);
        this.tick++;
        return this;
    }

    regularPoly(x: f64, y: f64, radius: f64, sides: i32, rotation: f64 = 0): Graphics {
        let count = sides < 3 ? 3 : sides;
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

    star(x: f64, y: f64, points: i32, radius: f64, innerRadius: f64 = 0, rotation: f64 = 0): Graphics {
        let inner = innerRadius == 0 ? radius / 2 : innerRadius;
        let startAngle = -Math.PI / 2 + rotation;
        let count = points * 2;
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

    // Styles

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

    // Painting

    private takePath(wantStroke: bool): GraphicsPath? {
        let count = this.instructions.length;
        if (this.tick == 0 && count > 0 && this.instructions[count - 1].isStroke != wantStroke) {
            return this.instructions[count - 1].geometry;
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
        let paint = instruction.paint;
        paint.style = PaintStyle.stroke;
        paint.color = toRiveColor(s.color, s.alpha);
        paint.thickness = <f32>s.width;
        paint.cap = s.cap == "round" ? StrokeCap.round : s.cap == "square" ? StrokeCap.square : StrokeCap.butt;
        paint.join = s.join == "round" ? StrokeJoin.round : s.join == "bevel" ? StrokeJoin.bevel : StrokeJoin.miter;
        instruction.gradient = s.fill;
        this.instructions.push(instruction);
        this.nextPath();
        return this;
    }

    // Cuts the current path out of the fill or stroke before it.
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
        return this;
    }

    // Container

    override addOwnBounds(bounds: Bounds, matrix: Matrix?): void {
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            instruction.geometry.addBounds(bounds, matrix, instruction.isStroke ? instruction.strokeWidth / 2 : 0);
        }
    }

    override containsPoint(point: Point): bool {
        for (let i = this.instructions.length - 1; i >= 0; i--) {
            let instruction = this.instructions[i];
            if (instruction.isStroke) {
                if (instruction.geometry.nearOutline(point.x, point.y, instruction.strokeWidth / 2)) return true;
            } else if (instruction.geometry.containsPoint(point.x, point.y)) {
                let hole = instruction.hole;
                if (hole == null || !hole.containsPoint(point.x, point.y)) return true;
            }
        }
        return false;
    }

    override addClipGeometry(clip: Path, matrix: Matrix): void {
        clip.fillRule = FillRule.nonZero;
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            if (!instruction.isStroke) instruction.geometry.addTo(clip, matrix);
        }
        super.addClipGeometry(clip, matrix);
    }

    override renderSelf(renderer: Renderer, blend: BlendMode): void {
        for (let i = 0; i < this.instructions.length; i++) {
            let instruction = this.instructions[i];
            let path = instruction.path;
            if (path == null) {
                path = new Path();
                let hole = instruction.hole;
                if (hole != null) {
                    path.fillRule = FillRule.evenOdd;
                    instruction.geometry.addTo(path);
                    hole.addTo(path);
                } else {
                    path.fillRule = FillRule.nonZero;
                    instruction.geometry.addTo(path);
                }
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
            if (instruction.paint.blendMode != blend) instruction.paint.blendMode = blend;
            renderer.drawPath(path, instruction.paint);
        }
    }
}

function appendPath(target: GraphicsPath, source: GraphicsPath): void {
    for (let i = 0; i < source.verbs.length; i++) target.verbs.push(source.verbs[i]);
    for (let i = 0; i < source.coords.length; i++) target.coords.push(source.coords[i]);
}
