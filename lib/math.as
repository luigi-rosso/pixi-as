import { Mat2D } from "rive/mat2d";
import { Tweenable } from "./tweenable";

export const DEG_TO_RAD: f64 = Math.PI / 180;
export const RAD_TO_DEG: f64 = 180 / Math.PI;

export interface HitArea {
    contains(x: f64, y: f64): bool;
}

export class Point extends Tweenable {
    x: f64;
    y: f64;

    constructor(x: f64 = 0, y: f64 = 0) {
        super();
        this.x = x;
        this.y = y;
    }

    override getTween(name: string): f64 {
        return name == "x" ? this.x : name == "y" ? this.y : NaN;
    }

    override setTween(name: string, value: f64): void {
        if (name == "x") this.x = value;
        else if (name == "y") this.y = value;
    }

    set(x: f64 = 0, y: f64 = NaN): Point {
        this.x = x;
        this.y = isNaN(y) ? x : y;
        return this;
    }

    copyFrom(other: Point): Point {
        this.x = other.x;
        this.y = other.y;
        return this;
    }

    copyTo(other: Point): Point {
        other.x = this.x;
        other.y = this.y;
        return other;
    }

    clone(): Point {
        return new Point(this.x, this.y);
    }

    equals(other: Point): bool {
        return this.x == other.x && this.y == other.y;
    }
}

export function pointOf(value: f64): Point {
    return new Point(value, value);
}

export class Rectangle implements HitArea {
    x: f64;
    y: f64;
    width: f64;
    height: f64;

    constructor(x: f64 = 0, y: f64 = 0, width: f64 = 0, height: f64 = 0) {
        this.x = x;
        this.y = y;
        this.width = width;
        this.height = height;
    }

    get left(): f64 { return this.x; }
    get right(): f64 { return this.x + this.width; }
    get top(): f64 { return this.y; }
    get bottom(): f64 { return this.y + this.height; }

    contains(x: f64, y: f64): bool {
        if (this.width <= 0 || this.height <= 0) return false;
        return x >= this.x && x < this.x + this.width && y >= this.y && y < this.y + this.height;
    }

    clone(): Rectangle {
        return new Rectangle(this.x, this.y, this.width, this.height);
    }

    copyFrom(other: Rectangle): Rectangle {
        this.x = other.x;
        this.y = other.y;
        this.width = other.width;
        this.height = other.height;
        return this;
    }

    pad(paddingX: f64 = 0, paddingY: f64 = NaN): Rectangle {
        let py = isNaN(paddingY) ? paddingX : paddingY;
        this.x -= paddingX;
        this.y -= py;
        this.width += paddingX * 2;
        this.height += py * 2;
        return this;
    }

    intersects(other: Rectangle): bool {
        return this.x < other.right && other.x < this.right && this.y < other.bottom && other.y < this.bottom;
    }
}

export class Circle implements HitArea {
    x: f64;
    y: f64;
    radius: f64;

    constructor(x: f64 = 0, y: f64 = 0, radius: f64 = 0) {
        this.x = x;
        this.y = y;
        this.radius = radius;
    }

    contains(x: f64, y: f64): bool {
        if (this.radius <= 0) return false;
        let dx = this.x - x;
        let dy = this.y - y;
        return dx * dx + dy * dy <= this.radius * this.radius;
    }
}

export class Polygon implements HitArea {
    points: Array<f64>;

    constructor(points: Array<f64> = []) {
        this.points = points;
    }

    contains(x: f64, y: f64): bool {
        return pointInPolygon(this.points, x, y);
    }
}

export function pointInPolygon(points: Array<f64>, x: f64, y: f64): bool {
    let inside = false;
    let count = points.length / 2;
    let j = count - 1;
    for (let i = 0; i < count; i++) {
        let xi = points[i * 2];
        let yi = points[i * 2 + 1];
        let xj = points[j * 2];
        let yj = points[j * 2 + 1];
        if ((yi > y) != (yj > y) && x < (xj - xi) * ((y - yi) / (yj - yi)) + xi) {
            inside = !inside;
        }
        j = i;
    }
    return inside;
}

// Pixi's matrix, where a point maps to (a*x + c*y + tx, b*x + d*y + ty).
export class Matrix {
    a: f64;
    b: f64;
    c: f64;
    d: f64;
    tx: f64;
    ty: f64;

    constructor(a: f64 = 1, b: f64 = 0, c: f64 = 0, d: f64 = 1, tx: f64 = 0, ty: f64 = 0) {
        this.a = a;
        this.b = b;
        this.c = c;
        this.d = d;
        this.tx = tx;
        this.ty = ty;
    }

    set(a: f64, b: f64, c: f64, d: f64, tx: f64, ty: f64): Matrix {
        this.a = a;
        this.b = b;
        this.c = c;
        this.d = d;
        this.tx = tx;
        this.ty = ty;
        return this;
    }

    identity(): Matrix {
        return this.set(1, 0, 0, 1, 0, 0);
    }

    clone(): Matrix {
        return new Matrix(this.a, this.b, this.c, this.d, this.tx, this.ty);
    }

    copyFrom(other: Matrix): Matrix {
        return this.set(other.a, other.b, other.c, other.d, other.tx, other.ty);
    }

    translate(x: f64, y: f64): Matrix {
        this.tx += x;
        this.ty += y;
        return this;
    }

    scale(x: f64, y: f64): Matrix {
        this.a *= x;
        this.d *= y;
        this.c *= x;
        this.b *= y;
        this.tx *= x;
        this.ty *= y;
        return this;
    }

    rotate(angle: f64): Matrix {
        let cos = Math.cos(angle);
        let sin = Math.sin(angle);
        let a1 = this.a;
        let c1 = this.c;
        let tx1 = this.tx;
        this.a = a1 * cos - this.b * sin;
        this.b = a1 * sin + this.b * cos;
        this.c = c1 * cos - this.d * sin;
        this.d = c1 * sin + this.d * cos;
        this.tx = tx1 * cos - this.ty * sin;
        this.ty = tx1 * sin + this.ty * cos;
        return this;
    }

    // this = this * other, so other applies first.
    append(other: Matrix): Matrix {
        let a1 = this.a;
        let b1 = this.b;
        let c1 = this.c;
        let d1 = this.d;
        this.a = other.a * a1 + other.b * c1;
        this.b = other.a * b1 + other.b * d1;
        this.c = other.c * a1 + other.d * c1;
        this.d = other.c * b1 + other.d * d1;
        this.tx = other.tx * a1 + other.ty * c1 + this.tx;
        this.ty = other.tx * b1 + other.ty * d1 + this.ty;
        return this;
    }

    // this = other * this, so this applies first.
    prepend(other: Matrix): Matrix {
        let tx1 = this.tx;
        if (other.a != 1 || other.b != 0 || other.c != 0 || other.d != 1) {
            let a1 = this.a;
            let c1 = this.c;
            this.a = a1 * other.a + this.b * other.c;
            this.b = a1 * other.b + this.b * other.d;
            this.c = c1 * other.a + this.d * other.c;
            this.d = c1 * other.b + this.d * other.d;
        }
        this.tx = tx1 * other.a + this.ty * other.c + other.tx;
        this.ty = tx1 * other.b + this.ty * other.d + other.ty;
        return this;
    }

    invert(): Matrix {
        let a1 = this.a;
        let b1 = this.b;
        let c1 = this.c;
        let d1 = this.d;
        let tx1 = this.tx;
        let n = a1 * d1 - b1 * c1;
        this.a = d1 / n;
        this.b = -b1 / n;
        this.c = -c1 / n;
        this.d = a1 / n;
        this.tx = (c1 * this.ty - d1 * tx1) / n;
        this.ty = -(a1 * this.ty - b1 * tx1) / n;
        return this;
    }

    apply(pos: Point, out: Point? = null): Point {
        let result = out != null ? out : new Point();
        let x = pos.x;
        let y = pos.y;
        result.x = this.a * x + this.c * y + this.tx;
        result.y = this.b * x + this.d * y + this.ty;
        return result;
    }

    applyInverse(pos: Point, out: Point? = null): Point {
        let result = out != null ? out : new Point();
        let id = 1 / (this.a * this.d + this.c * -this.b);
        let x = pos.x;
        let y = pos.y;
        result.x = this.d * id * x + -this.c * id * y + (this.ty * this.c - this.tx * this.d) * id;
        result.y = this.a * id * y + -this.b * id * x + (-this.ty * this.a + this.tx * this.b) * id;
        return result;
    }

    toMat2D(): Mat2D {
        return Mat2D(<f32>this.a, <f32>this.b, <f32>this.c, <f32>this.d, <f32>this.tx, <f32>this.ty);
    }
}

export class Bounds {
    minX: f64 = Infinity;
    minY: f64 = Infinity;
    maxX: f64 = -Infinity;
    maxY: f64 = -Infinity;

    get isEmpty(): bool {
        return this.minX > this.maxX || this.minY > this.maxY;
    }

    clear(): Bounds {
        this.minX = Infinity;
        this.minY = Infinity;
        this.maxX = -Infinity;
        this.maxY = -Infinity;
        return this;
    }

    addPoint(x: f64, y: f64): void {
        if (x < this.minX) this.minX = x;
        if (y < this.minY) this.minY = y;
        if (x > this.maxX) this.maxX = x;
        if (y > this.maxY) this.maxY = y;
    }

    addFrame(x0: f64, y0: f64, x1: f64, y1: f64, matrix: Matrix? = null): void {
        if (matrix == null) {
            this.addPoint(x0, y0);
            this.addPoint(x1, y1);
            return;
        }
        this.addPoint(matrix.a * x0 + matrix.c * y0 + matrix.tx, matrix.b * x0 + matrix.d * y0 + matrix.ty);
        this.addPoint(matrix.a * x1 + matrix.c * y0 + matrix.tx, matrix.b * x1 + matrix.d * y0 + matrix.ty);
        this.addPoint(matrix.a * x0 + matrix.c * y1 + matrix.tx, matrix.b * x0 + matrix.d * y1 + matrix.ty);
        this.addPoint(matrix.a * x1 + matrix.c * y1 + matrix.tx, matrix.b * x1 + matrix.d * y1 + matrix.ty);
    }

    addBounds(other: Bounds, matrix: Matrix? = null): void {
        if (other.isEmpty) return;
        this.addFrame(other.minX, other.minY, other.maxX, other.maxY, matrix);
    }

    get rectangle(): Rectangle {
        if (this.isEmpty) return new Rectangle();
        return new Rectangle(this.minX, this.minY, this.maxX - this.minX, this.maxY - this.minY);
    }

    get x(): f64 { return this.isEmpty ? 0 : this.minX; }
    get y(): f64 { return this.isEmpty ? 0 : this.minY; }
    get width(): f64 { return this.isEmpty ? 0 : this.maxX - this.minX; }
    get height(): f64 { return this.isEmpty ? 0 : this.maxY - this.minY; }

    contains(x: f64, y: f64): bool {
        return x >= this.minX && x <= this.maxX && y >= this.minY && y <= this.maxY;
    }
}
