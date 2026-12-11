import { Color as RiveColor } from "rive/color";

// Pixi colors are 0xRRGGBB numbers with a separate alpha; Rive's are 0xAARRGGBB.
export function toRiveColor(rgb: f64, alpha: f64 = 1): RiveColor {
    let a = alpha <= 0 ? 0 : alpha >= 1 ? 255 : <u32>Math.round(alpha * 255);
    return (a << 24) | (<u32>rgb & 0xffffff);
}

class NamedColors {
    static table: Map<string, f64>? = null;

    static get(): Map<string, f64> {
        let existing = NamedColors.table;
        if (existing != null) return existing;
        let t = new Map<string, f64>();
        t.set("black", 0x000000);
        t.set("white", 0xffffff);
        t.set("red", 0xff0000);
        t.set("green", 0x008000);
        t.set("blue", 0x0000ff);
        t.set("yellow", 0xffff00);
        t.set("cyan", 0x00ffff);
        t.set("aqua", 0x00ffff);
        t.set("magenta", 0xff00ff);
        t.set("fuchsia", 0xff00ff);
        t.set("orange", 0xffa500);
        t.set("purple", 0x800080);
        t.set("pink", 0xffc0cb);
        t.set("brown", 0xa52a2a);
        t.set("gray", 0x808080);
        t.set("grey", 0x808080);
        t.set("silver", 0xc0c0c0);
        t.set("gold", 0xffd700);
        t.set("lime", 0x00ff00);
        t.set("navy", 0x000080);
        t.set("teal", 0x008080);
        t.set("maroon", 0x800000);
        t.set("olive", 0x808000);
        t.set("indigo", 0x4b0082);
        t.set("violet", 0xee82ee);
        t.set("coral", 0xff7f50);
        t.set("salmon", 0xfa8072);
        t.set("crimson", 0xdc143c);
        t.set("tomato", 0xff6347);
        t.set("skyblue", 0x87ceeb);
        t.set("steelblue", 0x4682b4);
        t.set("royalblue", 0x4169e1);
        t.set("dodgerblue", 0x1e90ff);
        t.set("hotpink", 0xff69b4);
        t.set("limegreen", 0x32cd32);
        t.set("forestgreen", 0x228b22);
        t.set("darkgreen", 0x006400);
        t.set("darkblue", 0x00008b);
        t.set("darkred", 0x8b0000);
        t.set("lightgray", 0xd3d3d3);
        t.set("lightgrey", 0xd3d3d3);
        t.set("darkgray", 0xa9a9a9);
        t.set("darkgrey", 0xa9a9a9);
        t.set("lightblue", 0xadd8e6);
        t.set("lightgreen", 0x90ee90);
        t.set("beige", 0xf5f5dc);
        t.set("ivory", 0xfffff0);
        t.set("khaki", 0xf0e68c);
        t.set("tan", 0xd2b48c);
        t.set("turquoise", 0x40e0d0);
        t.set("transparent", 0x000000);
        NamedColors.table = t;
        return t;
    }
}

// A parsed color: rgb as 0xRRGGBB and alpha from 0 to 1.
export class ParsedColor {
    rgb: f64 = 0xffffff;
    alpha: f64 = 1;
}

function parseChannel(text: string): f64 {
    let t = text.trim();
    if (t.endsWith("%")) return parseFloat(t.substring(0, t.length - 1)) * 2.55;
    return parseFloat(t);
}

// Parses '#rgb', '#rrggbb', '#rrggbbaa', '0xrrggbb', 'rgb()', 'rgba()' and common names.
export function parseColor(text: string): ParsedColor {
    let out = new ParsedColor();
    let s = text.trim().toLowerCase();
    if (s.startsWith("#") || s.startsWith("0x")) {
        let hex = s.startsWith("#") ? s.substring(1) : s.substring(2);
        if (hex.length == 3 || hex.length == 4) {
            let wide = "";
            for (let i = 0; i < hex.length; i++) {
                wide += hex.charAt(i) + hex.charAt(i);
            }
            hex = wide;
        }
        if (hex.length == 8) {
            out.alpha = <f64>parseInt(hex.substring(6), 16) / 255;
            hex = hex.substring(0, 6);
        }
        out.rgb = <f64>parseInt(hex, 16);
        return out;
    }
    if (s.startsWith("rgb")) {
        let open = s.indexOf("(");
        let close = s.indexOf(")");
        if (open >= 0 && close > open) {
            let parts = s.substring(open + 1, close).split(",");
            if (parts.length >= 3) {
                let r = Math.min(255, Math.max(0, Math.round(parseChannel(parts[0]))));
                let g = Math.min(255, Math.max(0, Math.round(parseChannel(parts[1]))));
                let b = Math.min(255, Math.max(0, Math.round(parseChannel(parts[2]))));
                out.rgb = r * 65536 + g * 256 + b;
                if (parts.length >= 4) out.alpha = parseFloat(parts[3].trim());
            }
        }
        return out;
    }
    let names = NamedColors.get();
    if (names.has(s)) {
        out.rgb = names.get(s);
        if (s == "transparent") out.alpha = 0;
    }
    return out;
}

// Any color input a Pixi call takes, as 0xRRGGBB.
export function colorOf<T>(value: T): f64 {
    if (isString<T>()) {
        return parseColor(changetype<string>(value)).rgb;
    }
    return <f64>value;
}
