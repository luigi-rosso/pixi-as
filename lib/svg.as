import { parseColor } from "./color";
import { FillStyle, Graphics, GraphicsPath, StrokeStyle } from "./graphics";
import { Bounds, DEG_TO_RAD, Matrix } from "./math";
import { RenderTexture } from "./render_texture";
import { Runtime } from "./runtime";
import { Texture } from "./texture";

const QUOTE: i32 = 34;
const APOSTROPHE: i32 = 39;
const PLUS: i32 = 43;
const COMMA: i32 = 44;
const MINUS: i32 = 45;
const POINT: i32 = 46;
const SLASH: i32 = 47;
const ZERO: i32 = 48;
const NINE: i32 = 57;
const EQUALS: i32 = 61;
const GREATER: i32 = 62;

function isSpace(c: i32): bool {
    return c == 32 || (c >= 9 && c <= 13);
}

function isDigit(c: i32): bool {
    return c >= ZERO && c <= NINE;
}

export class XMLElement {
    name: string;
    attributes: Map<string, string> = new Map<string, string>();
    children: Array<XMLElement> = [];

    constructor(name: string) {
        this.name = name;
    }

    attribute(name: string, fallback: string = ""): string {
        return this.attributes.has(name) ? this.attributes.get(name) : fallback;
    }

    // A length in user units; a percentage has none, so it reads as the fallback.
    number(name: string, fallback: f64 = 0): f64 {
        let text = this.attribute(name);
        let value = new Scanner(text).number();
        return isNaN(value) || text.endsWith("%") ? fallback : value;
    }
}

// The index after the next `mark` at or after `from`, or the end of the text.
function skipPast(text: string, mark: string, from: i32): i32 {
    let at = text.indexOf(mark, from);
    return at < 0 ? text.length : at + mark.length;
}

function decodeEntities(value: string): string {
    if (value.indexOf("&") < 0) return value;
    return value.replaceAll("&lt;", "<").replaceAll("&gt;", ">").replaceAll("&quot;", "\"")
        .replaceAll("&apos;", "'").replaceAll("&amp;", "&");
}

// Reads the elements and attributes of an XML document and returns its root.
// Comments, the doctype, processing instructions and text are skipped.
export function parseXML(text: string): XMLElement? {
    let root: XMLElement? = null;
    let open: Array<XMLElement> = [];
    let n = text.length;
    let i = text.indexOf("<");
    while (i >= 0) {
        if (text.startsWith("<!--", i)) {
            i = skipPast(text, "-->", i);
        } else if (text.startsWith("<![CDATA[", i)) {
            i = skipPast(text, "]]>", i);
        } else if (text.startsWith("<!", i)) {
            // A doctype can declare entities in brackets, which hold more tags.
            let close = skipPast(text, ">", i);
            let bracket = text.indexOf("[", i);
            i = bracket >= 0 && bracket < close ? skipPast(text, "]>", bracket) : close;
        } else if (text.startsWith("<?", i)) {
            i = skipPast(text, "?>", i);
        } else if (text.startsWith("</", i)) {
            if (open.length > 0) open.pop();
            i = skipPast(text, ">", i);
        } else {
            let j = i + 1;
            while (j < n && !endsName(text.charCodeAt(j))) j++;
            // A bare "<" is text.
            if (j == i + 1) {
                i = text.indexOf("<", j);
                continue;
            }
            let element = new XMLElement(text.substring(i + 1, j));
            let selfClosing = false;
            while (j < n) {
                let c = text.charCodeAt(j);
                if (c == GREATER) break;
                let start = j;
                while (j < n && !endsName(text.charCodeAt(j))) j++;
                if (j == start) {
                    if (c == SLASH) selfClosing = true;
                    j++;
                    continue;
                }
                let key = text.substring(start, j);
                while (j < n && isSpace(text.charCodeAt(j))) j++;
                if (j >= n || text.charCodeAt(j) != EQUALS) continue;
                j++;
                while (j < n && isSpace(text.charCodeAt(j))) j++;
                let quote = j < n ? text.charCodeAt(j) : 0;
                if (quote != QUOTE && quote != APOSTROPHE) continue;
                let end = text.indexOf(quote == QUOTE ? "\"" : "'", j + 1);
                if (end < 0) end = n;
                element.attributes.set(key, decodeEntities(text.substring(j + 1, end)));
                j = end + 1;
            }
            if (open.length > 0) {
                open[open.length - 1].children.push(element);
            } else if (root == null) {
                root = element;
            }
            if (!selfClosing) open.push(element);
            i = j;
        }
        i = text.indexOf("<", i);
    }
    return root;
}

function endsName(c: i32): bool {
    return isSpace(c) || c == EQUALS || c == GREATER || c == SLASH || c == QUOTE || c == APOSTROPHE;
}

class Scanner {
    text: string;
    pos: i32 = 0;
    failed: bool = false;

    constructor(text: string) {
        this.text = text;
    }

    peek(): i32 {
        let text = this.text;
        let n = text.length;
        let i = this.pos;
        while (i < n) {
            let c = text.charCodeAt(i);
            if (c != COMMA && !isSpace(c)) {
                this.pos = i;
                return c;
            }
            i++;
        }
        this.pos = n;
        return 0;
    }

    get hasNumber(): bool {
        let c = this.peek();
        return isDigit(c) || c == MINUS || c == PLUS || c == POINT;
    }

    // NaN, with `failed` set, when what comes next is not a number.
    number(): f64 {
        let first = this.peek();
        let text = this.text;
        let n = text.length;
        let i = this.pos;
        if (first == MINUS || first == PLUS) i++;
        let mantissa: f64 = 0;
        let scale: f64 = 1;
        let digits = 0;
        let fraction = false;
        while (i < n) {
            let c = text.charCodeAt(i);
            if (isDigit(c)) {
                mantissa = mantissa * 10 + <f64>(c - ZERO);
                if (fraction) scale *= 10;
                digits++;
            } else if (c == POINT && !fraction) {
                fraction = true;
            } else {
                break;
            }
            i++;
        }
        if (digits == 0) {
            this.failed = true;
            return NaN;
        }
        let value = mantissa / scale;
        let e = i < n ? text.charCodeAt(i) : 0;
        if (e == 101 || e == 69) {
            let j = i + 1;
            let sign = j < n ? text.charCodeAt(j) : 0;
            if (sign == MINUS || sign == PLUS) j++;
            let exponent: f64 = 0;
            let from = j;
            while (j < n && isDigit(text.charCodeAt(j))) {
                exponent = exponent * 10 + <f64>(text.charCodeAt(j) - ZERO);
                j++;
            }
            // An "e" with no digits after it starts a unit such as "em".
            if (j > from) {
                value *= Math.pow(10, sign == MINUS ? -exponent : exponent);
                i = j;
            }
        }
        this.pos = i;
        return first == MINUS ? -value : value;
    }

    // An arc flag is one digit, which may run into the number after it.
    flag(): f64 {
        let c = this.peek();
        if (c != ZERO && c != ZERO + 1) {
            this.failed = true;
            return NaN;
        }
        this.pos++;
        return <f64>(c - ZERO);
    }

    numbers(): Array<f64> {
        let out: Array<f64> = [];
        while (this.hasNumber) {
            let value = this.number();
            if (this.failed) break;
            out.push(value);
        }
        return out;
    }
}

const MOVE: i32 = 77;
const LINE: i32 = 76;
const HORIZONTAL: i32 = 72;
const VERTICAL: i32 = 86;
const CUBIC: i32 = 67;
const SMOOTH_CUBIC: i32 = 83;
const QUAD: i32 = 81;
const SMOOTH_QUAD: i32 = 84;
const ARC: i32 = 65;
const CLOSE: i32 = 90;

function argumentCount(command: i32): i32 {
    if (command == CLOSE) return 0;
    if (command == HORIZONTAL || command == VERTICAL) return 1;
    if (command == MOVE || command == LINE || command == SMOOTH_QUAD) return 2;
    if (command == SMOOTH_CUBIC || command == QUAD) return 4;
    if (command == CUBIC) return 6;
    if (command == ARC) return 7;
    return -1;
}

// The subpaths of SVG path data, one path each so that holes can be told
// from outlines. Reading stops at the first thing that is not path data.
export function parseSVGPath(d: string): Array<GraphicsPath> {
    let out: Array<GraphicsPath> = [];
    let path = new GraphicsPath();
    let scanner = new Scanner(d);
    let args: Array<f64> = [0, 0, 0, 0, 0, 0, 0];
    let command = 0;
    let previous = 0;
    let x: f64 = 0;
    let y: f64 = 0;
    let startX: f64 = 0;
    let startY: f64 = 0;
    let controlX: f64 = 0;
    let controlY: f64 = 0;
    while (true) {
        let c = scanner.peek();
        if (c == 0) break;
        if (c >= ARC) {
            command = c;
            scanner.pos++;
        } else if (command == MOVE || command == MOVE + 32) {
            // Coordinates after the first pair of a move are lines.
            command += LINE - MOVE;
        } else if (command == 0) {
            break;
        }
        let relative = command >= 97;
        let kind = relative ? command - 32 : command;
        let count = argumentCount(kind);
        if (count < 0) break;
        for (let i = 0; i < count; i++) {
            args[i] = kind == ARC && (i == 3 || i == 4) ? scanner.flag() : scanner.number();
        }
        if (scanner.failed) break;
        let baseX = relative ? x : 0;
        let baseY = relative ? y : 0;
        if (kind == CLOSE) {
            path.close();
            x = startX;
            y = startY;
            command = 0;
        } else if (kind == MOVE) {
            x = baseX + args[0];
            y = baseY + args[1];
            startX = x;
            startY = y;
            path = new GraphicsPath();
            path.moveTo(x, y);
            out.push(path);
        } else {
            // Drawing on after a close starts a subpath where the last began.
            if (!path.open) {
                path = new GraphicsPath();
                path.moveTo(x, y);
                out.push(path);
            }
            if (kind == LINE) {
                x = baseX + args[0];
                y = baseY + args[1];
                path.lineTo(x, y);
            } else if (kind == HORIZONTAL) {
                x = baseX + args[0];
                path.lineTo(x, y);
            } else if (kind == VERTICAL) {
                y = baseY + args[0];
                path.lineTo(x, y);
            } else if (kind == CUBIC || kind == SMOOTH_CUBIC) {
                let smooth = kind == SMOOTH_CUBIC;
                let mirrors = previous == CUBIC || previous == SMOOTH_CUBIC;
                let c1x = smooth ? (mirrors ? 2 * x - controlX : x) : baseX + args[0];
                let c1y = smooth ? (mirrors ? 2 * y - controlY : y) : baseY + args[1];
                let at = smooth ? 0 : 2;
                controlX = baseX + args[at];
                controlY = baseY + args[at + 1];
                x = baseX + args[at + 2];
                y = baseY + args[at + 3];
                path.cubicTo(c1x, c1y, controlX, controlY, x, y);
            } else if (kind == QUAD || kind == SMOOTH_QUAD) {
                let smooth = kind == SMOOTH_QUAD;
                let mirrors = previous == QUAD || previous == SMOOTH_QUAD;
                controlX = smooth ? (mirrors ? 2 * x - controlX : x) : baseX + args[0];
                controlY = smooth ? (mirrors ? 2 * y - controlY : y) : baseY + args[1];
                let at = smooth ? 0 : 2;
                x = baseX + args[at];
                y = baseY + args[at + 1];
                path.quadTo(controlX, controlY, x, y);
            } else {
                x = baseX + args[5];
                y = baseY + args[6];
                arcTo(path, args[0], args[1], args[2], args[3] != 0, args[4] != 0, x, y);
            }
        }
        previous = kind;
    }
    return out;
}

// Adds an SVG arc from the path's last point to (x, y) as cubics, following
// the SVG specification's conversion from end points to a centre.
function arcTo(path: GraphicsPath, radiusX: f64, radiusY: f64, degrees: f64, large: bool, sweep: bool, x: f64, y: f64): void {
    let x0 = path.lastX;
    let y0 = path.lastY;
    let rx = Math.abs(radiusX);
    let ry = Math.abs(radiusY);
    if (x0 == x && y0 == y) return;
    if (rx == 0 || ry == 0) {
        path.lineTo(x, y);
        return;
    }
    let cosPhi = Math.cos(degrees * DEG_TO_RAD);
    let sinPhi = Math.sin(degrees * DEG_TO_RAD);
    let dx = (x0 - x) / 2;
    let dy = (y0 - y) / 2;
    let x1 = cosPhi * dx + sinPhi * dy;
    let y1 = cosPhi * dy - sinPhi * dx;
    // Radii too small to span the end points grow until they do.
    let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry);
    if (lambda > 1) {
        rx *= Math.sqrt(lambda);
        ry *= Math.sqrt(lambda);
    }
    let spread = rx * rx * y1 * y1 + ry * ry * x1 * x1;
    let factor = Math.sqrt(Math.max(0, (rx * rx * ry * ry - spread) / spread));
    if (large == sweep) factor = -factor;
    let cx1 = factor * rx * y1 / ry;
    let cy1 = -factor * ry * x1 / rx;
    let cx = cosPhi * cx1 - sinPhi * cy1 + (x0 + x) / 2;
    let cy = sinPhi * cx1 + cosPhi * cy1 + (y0 + y) / 2;
    let angle = Math.atan2((y1 - cy1) / ry, (x1 - cx1) / rx);
    let delta = Math.atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx) - angle;
    if (sweep && delta < 0) delta += Math.PI * 2;
    if (!sweep && delta > 0) delta -= Math.PI * 2;
    let segments = <i32>Math.max(1, Math.ceil(Math.abs(delta) / (Math.PI / 2) - 1e-9));
    let step = delta / <f64>segments;
    let handle = (4 / 3) * Math.tan(step / 4);
    for (let i = 0; i < segments; i++) {
        let next = angle + step;
        let cosA = Math.cos(angle);
        let sinA = Math.sin(angle);
        let cosB = Math.cos(next);
        let sinB = Math.sin(next);
        let ax = rx * (cosA - handle * sinA);
        let ay = ry * (sinA + handle * cosA);
        let bx = rx * (cosB + handle * sinB);
        let by = ry * (sinB - handle * cosB);
        path.cubicTo(
            cx + cosPhi * ax - sinPhi * ay, cy + sinPhi * ax + cosPhi * ay,
            cx + cosPhi * bx - sinPhi * by, cy + sinPhi * bx + cosPhi * by,
            i == segments - 1 ? x : cx + cosPhi * rx * cosB - sinPhi * ry * sinB,
            i == segments - 1 ? y : cy + sinPhi * rx * cosB + cosPhi * ry * sinB);
        angle = next;
    }
}

function roundedRect(path: GraphicsPath, x: f64, y: f64, w: f64, h: f64, radiusX: f64, radiusY: f64): void {
    let rx = Math.min(radiusX, w / 2);
    let ry = Math.min(radiusY, h / 2);
    if (rx <= 0 || ry <= 0) {
        path.rect(x, y, w, h);
        return;
    }
    path.moveTo(x + rx, y);
    path.lineTo(x + w - rx, y);
    arcTo(path, rx, ry, 0, false, true, x + w, y + ry);
    path.lineTo(x + w, y + h - ry);
    arcTo(path, rx, ry, 0, false, true, x + w - rx, y + h);
    path.lineTo(x + rx, y + h);
    arcTo(path, rx, ry, 0, false, true, x, y + h - ry);
    path.lineTo(x, y + ry);
    arcTo(path, rx, ry, 0, false, true, x + rx, y);
    path.close();
}

class SVGPaint {
    // Whether any element down to here named a paint, and whether it was "none".
    given: bool = false;
    none: bool = false;
    color: f64 = 0;
    colorAlpha: f64 = 1;
    opacity: f64 = 1;

    get painted(): bool {
        return this.given && !this.none;
    }

    get alpha(): f64 {
        return this.colorAlpha * this.opacity;
    }

    clone(): SVGPaint {
        let copy = new SVGPaint();
        copy.given = this.given;
        copy.none = this.none;
        copy.color = this.color;
        copy.colorAlpha = this.colorAlpha;
        copy.opacity = this.opacity;
        return copy;
    }

    parse(value: string): void {
        let reference = value.startsWith("url(");
        if (reference) Runtime.unsupported("an SVG gradient or pattern");
        this.given = true;
        this.none = reference || value == "none";
        if (this.none) return;
        let parsed = parseColor(value);
        this.color = parsed.rgb;
        this.colorAlpha = parsed.alpha;
    }
}

class SVGStyle {
    fill: SVGPaint = new SVGPaint();
    stroke: SVGPaint = new SVGPaint();
    strokeWidth: f64 = 1;
    cap: string = "butt";
    join: string = "miter";
    evenOdd: bool = false;
    opacity: f64 = 1;
    hidden: bool = false;
    // Where the element's coordinates land, or null to read the file as
    // Pixi's parser does, which knows no transforms.
    matrix: Matrix? = null;

    derive(element: XMLElement): SVGStyle {
        let style = new SVGStyle();
        style.fill = this.fill.clone();
        style.stroke = this.stroke.clone();
        style.strokeWidth = this.strokeWidth;
        style.cap = this.cap;
        style.join = this.join;
        style.evenOdd = this.evenOdd;
        style.opacity = this.opacity;
        style.matrix = this.matrix;
        let keys = element.attributes.keys();
        for (let i = 0; i < keys.length; i++) style.set(keys[i], element.attributes.get(keys[i]));
        // What the style attribute declares wins over the attributes.
        let declarations = element.attribute("style").split(";");
        for (let i = 0; i < declarations.length; i++) {
            let colon = declarations[i].indexOf(":");
            if (colon > 0) style.set(declarations[i].substring(0, colon).trim(), declarations[i].substring(colon + 1).trim());
        }
        return style;
    }

    private set(key: string, value: string): void {
        if (value == "inherit") return;
        if (key == "fill") {
            this.fill.parse(value);
        } else if (key == "stroke") {
            this.stroke.parse(value);
        } else if (key == "fill-opacity") {
            this.fill.opacity = numberOf(value, 1);
        } else if (key == "stroke-opacity") {
            this.stroke.opacity = numberOf(value, 1);
        } else if (key == "opacity") {
            this.opacity *= numberOf(value, 1);
        } else if (key == "stroke-width") {
            this.strokeWidth = numberOf(value, 1);
        } else if (key == "stroke-linecap") {
            this.cap = value;
        } else if (key == "stroke-linejoin") {
            this.join = value;
        } else if (key == "fill-rule") {
            this.evenOdd = value == "evenodd";
        } else if (key == "display") {
            this.hidden = value == "none";
        } else if (key == "transform") {
            let matrix = this.matrix;
            if (matrix != null) this.matrix = appendTransforms(matrix.clone(), value);
        }
    }

    get fillStyle(): FillStyle? {
        let fill = this.fill;
        // SVG fills black by default; Pixi's parser only when there is no stroke either.
        let painted = fill.given ? !fill.none : this.matrix != null || !this.stroke.painted;
        if (!painted) return null;
        let style = new FillStyle();
        style.color = fill.color;
        style.alpha = fill.alpha * this.opacity;
        return style;
    }

    get strokeStyle(): StrokeStyle? {
        let stroke = this.stroke;
        if (!stroke.painted || this.strokeWidth <= 0) return null;
        let style = new StrokeStyle();
        style.color = stroke.color;
        style.alpha = stroke.alpha * this.opacity;
        let m = this.matrix;
        style.width = this.strokeWidth * (m != null ? Math.sqrt(Math.abs(m.a * m.d - m.b * m.c)) : 1);
        style.cap = this.cap;
        style.join = this.join;
        return style;
    }
}

function numberOf(value: string, fallback: f64): f64 {
    let number = new Scanner(value).number();
    return isNaN(number) ? fallback : number;
}

function appendTransforms(matrix: Matrix, value: string): Matrix {
    let from = 0;
    while (true) {
        let open = value.indexOf("(", from);
        let close = value.indexOf(")", open);
        if (open < 0 || close < 0) break;
        let name = value.substring(from, open).trim();
        let v = new Scanner(value.substring(open + 1, close)).numbers();
        let count = v.length;
        let step = new Matrix();
        if (name.endsWith("matrix") && count == 6) {
            step.set(v[0], v[1], v[2], v[3], v[4], v[5]);
        } else if (name.endsWith("translate") && count > 0) {
            step.translate(v[0], count > 1 ? v[1] : 0);
        } else if (name.endsWith("scale") && count > 0) {
            step.scale(v[0], count > 1 ? v[1] : v[0]);
        } else if (name.endsWith("rotate") && count > 0) {
            let cx = count == 3 ? v[1] : 0;
            let cy = count == 3 ? v[2] : 0;
            step.translate(-cx, -cy).rotate(v[0] * DEG_TO_RAD).translate(cx, cy);
        } else if (name.endsWith("skewX") && count > 0) {
            step.c = Math.tan(v[0] * DEG_TO_RAD);
        } else if (name.endsWith("skewY") && count > 0) {
            step.b = Math.tan(v[0] * DEG_TO_RAD);
        }
        matrix.append(step);
        from = close + 1;
    }
    return matrix;
}

function windingAround(points: Array<f64>, x: f64, y: f64): i32 {
    let winding = 0;
    let count = points.length / 2;
    let x0 = points[count * 2 - 2];
    let y0 = points[count * 2 - 1];
    for (let i = 0; i < count; i++) {
        let x1 = points[i * 2];
        let y1 = points[i * 2 + 1];
        let side = (x1 - x0) * (y - y0) - (x - x0) * (y1 - y0);
        if (y0 <= y) {
            if (y1 > y && side > 0) winding++;
        } else if (y1 <= y && side < 0) {
            winding--;
        }
        x0 = x1;
        y0 = y1;
    }
    return winding;
}

// How a closed polyline winds around its own inside: 1, -1, or 0 with no area.
function windingOf(points: Array<f64>): i32 {
    let area: f64 = 0;
    let count = points.length / 2;
    let x0 = points[count * 2 - 2];
    let y0 = points[count * 2 - 1];
    for (let i = 0; i < count; i++) {
        let x1 = points[i * 2];
        let y1 = points[i * 2 + 1];
        area += x0 * y1 - x1 * y0;
        x0 = x1;
        y0 = y1;
    }
    return area > 0 ? 1 : area < 0 ? -1 : 0;
}

// Which subpaths of a compound path are holes under its fill rule: the ones
// with paint around them and none inside. Subpaths must not cross each other.
function findHoles(contours: Array<GraphicsPath>, evenOdd: bool): Array<bool> {
    let polygons: Array<Array<f64>> = [];
    let boxes: Array<Bounds> = [];
    for (let i = 0; i < contours.length; i++) {
        let flat = contours[i].flatten();
        polygons.push(flat.length > 0 ? flat[0] : []);
        let box = new Bounds();
        contours[i].addBounds(box, null, 0);
        boxes.push(box);
    }
    let holes: Array<bool> = [];
    for (let i = 0; i < polygons.length; i++) {
        let polygon = polygons[i];
        // How the other subpaths wind around this one, sampled at its first point.
        let around = 0;
        if (polygon.length > 0) {
            let x = polygon[0];
            let y = polygon[1];
            for (let j = 0; j < polygons.length; j++) {
                if (j != i && boxes[j].contains(x, y)) around += windingAround(polygons[j], x, y);
            }
        }
        holes.push(evenOdd ? around % 2 != 0 : around != 0 && around + windingOf(polygon) == 0);
    }
    return holes;
}

function paint(graphics: Graphics, contours: Array<GraphicsPath>, style: SVGStyle, fills: bool): void {
    let drawn: Array<GraphicsPath> = [];
    let matrix = style.matrix;
    for (let i = 0; i < contours.length; i++) {
        let contour = contours[i];
        if (contour.isEmpty) continue;
        if (matrix != null) {
            let coords = contour.coords;
            for (let c = 0; c < coords.length; c += 2) {
                let x = coords[c];
                let y = coords[c + 1];
                coords[c] = matrix.a * x + matrix.c * y + matrix.tx;
                coords[c + 1] = matrix.b * x + matrix.d * y + matrix.ty;
            }
        }
        drawn.push(contour);
    }
    if (drawn.length == 0) return;
    let fill = fills ? style.fillStyle : null;
    let stroke = style.strokeStyle;
    let cut = false;
    if (fill != null) {
        // Graphics winds every contour clockwise to fill it, so a hole has to be cut.
        let holes: Array<bool>? = drawn.length > 1 ? findHoles(drawn, style.evenOdd) : null;
        for (let i = 0; i < drawn.length; i++) {
            if (holes == null || !holes[i]) graphics.path(drawn[i]);
        }
        graphics.fill<FillStyle>(fill);
        if (holes != null && holes.includes(true)) {
            for (let i = 0; i < drawn.length; i++) {
                if (holes[i]) graphics.path(drawn[i]);
            }
            graphics.cut();
            cut = true;
        }
    }
    if (stroke != null) {
        // A stroke shares the fill's path unless holes were taken out of it.
        if (fill == null || cut) {
            for (let i = 0; i < drawn.length; i++) graphics.path(drawn[i]);
        }
        graphics.stroke<StrokeStyle>(stroke);
    }
}

function drawElement(graphics: Graphics, element: XMLElement, inherited: SVGStyle): void {
    let style = inherited.derive(element);
    if (style.hidden) return;
    let name = element.name;
    if (name == "svg" || name == "g" || name == "a") {
        for (let i = 0; i < element.children.length; i++) drawElement(graphics, element.children[i], style);
        return;
    }
    let path = new GraphicsPath();
    let contours: Array<GraphicsPath> = [path];
    let fills = true;
    if (name == "path") {
        contours = parseSVGPath(element.attribute("d"));
    } else if (name == "rect") {
        // One corner radius given stands for both.
        let rx = element.number("rx", element.number("ry"));
        roundedRect(path, element.number("x"), element.number("y"), element.number("width"), element.number("height"),
            rx, element.number("ry", rx));
    } else if (name == "circle") {
        let r = element.number("r");
        path.ellipse(element.number("cx"), element.number("cy"), r, r);
    } else if (name == "ellipse") {
        path.ellipse(element.number("cx"), element.number("cy"), element.number("rx"), element.number("ry"));
    } else if (name == "line") {
        path.moveTo(element.number("x1"), element.number("y1"));
        path.lineTo(element.number("x2"), element.number("y2"));
        fills = false;
    } else if (name == "polygon" || name == "polyline") {
        path.poly(new Scanner(element.attribute("points")).numbers(), name == "polygon");
        // Pixi's parser only strokes a polyline.
        fills = name == "polygon" || style.matrix != null;
    } else if (name != "defs" && name != "title" && name != "desc" && name != "metadata" && name != "style") {
        Runtime.unsupported("an SVG <" + name + "> element");
    }
    paint(graphics, contours, style, fills);
}

// Draws SVG markup into a Graphics as Pixi's parser reads it: in the file's
// own coordinates, without its transforms, view box or size.
export function drawSVG(graphics: Graphics, text: string): void {
    let root = parseXML(text);
    if (root != null) drawElement(graphics, root, new SVGStyle());
}

// SVG markup as the image a browser shows, at `resolution` pixels a unit,
// stretched to a width or height when one is given.
export function svgTexture(text: string, resolution: f64 = 1, width: f64 = NaN, height: f64 = NaN): Texture {
    let root = parseXML(text);
    if (root == null) return Texture.EMPTY;
    let box = new Scanner(root.attribute("viewBox")).numbers();
    let boxed = box.length == 4 && box[2] > 0 && box[3] > 0;
    // A browser gives an image without a size 300 by 150, or what fits in
    // that at the shape of its view box.
    let ratio = boxed ? box[2] / box[3] : 2;
    let w = root.number("width", NaN);
    let h = root.number("height", NaN);
    if (!(w > 0)) w = h > 0 ? h * ratio : Math.min(300, 150 * ratio);
    if (!(h > 0)) h = w / ratio;
    let style = new SVGStyle();
    let matrix = new Matrix();
    if (boxed) {
        let fit = Math.min(w / box[2], h / box[3]);
        matrix.translate(-box[0], -box[1]).scale(fit, fit).translate((w - box[2] * fit) / 2, (h - box[3] * fit) / 2);
    }
    let outWidth = isNaN(width) ? w : width;
    let outHeight = isNaN(height) ? h : height;
    matrix.scale(outWidth / w * resolution, outHeight / h * resolution);
    style.matrix = matrix;
    let graphics = new Graphics();
    drawElement(graphics, root, style);
    let texture = RenderTexture.create({ width: outWidth * resolution, height: outHeight * resolution });
    texture.source.resolution = resolution;
    texture.draw(graphics);
    return texture;
}
