import { Runtime } from "./runtime";

// Stand ins for the few browser globals nearly every Pixi entry file
// touches, so those lines port unchanged.

export class DomEvent {
    type: string = "";
    clientX: f64 = 0;
    clientY: f64 = 0;
    key: string = "";
    code: string = "";
    keyCode: f64 = 0;
    shiftKey: bool = false;
    ctrlKey: bool = false;
    altKey: bool = false;
    metaKey: bool = false;
    repeat: bool = false;

    get offsetX(): f64 { return this.clientX; }
    get offsetY(): f64 { return this.clientY; }
    get pageX(): f64 { return this.clientX; }
    get pageY(): f64 { return this.clientY; }
    get x(): f64 { return this.clientX; }
    get y(): f64 { return this.clientY; }

    preventDefault(): void {}
    stopPropagation(): void {}
}

export type DomListener = (event: DomEvent) => void;

export class DomTarget {
    private listeners: Map<string, Array<DomListener>> = new Map<string, Array<DomListener>>();

    addEventListener(type: string, listener: DomListener): void {
        if (!this.listeners.has(type)) this.listeners.set(type, []);
        this.listeners.get(type).push(listener);
    }

    removeEventListener(type: string, listener: DomListener): void {
        if (!this.listeners.has(type)) return;
        let list = this.listeners.get(type);
        let index = list.indexOf(listener);
        if (index >= 0) list.splice(index, 1);
    }

    dispatchEvent(event: DomEvent): bool {
        if (!this.listeners.has(event.type)) return false;
        let list = this.listeners.get(event.type).slice(0);
        for (let i = 0; i < list.length; i++) list[i](event);
        return list.length > 0;
    }
}

// Styles a page would lay the canvas out with, kept so writes to them compile.
export class CanvasStyle {
    width: string = "";
    height: string = "";
    cursor: string = "";
    touchAction: string = "";
}

export class Canvas extends DomTarget {
    style: CanvasStyle = new CanvasStyle();
    get width(): f64 { return Runtime.width; }
    get height(): f64 { return Runtime.height; }
}

export class DomElement extends DomTarget {
    appendChild(canvas: Canvas): Canvas {
        return canvas;
    }
}

export class Document extends DomTarget {
    body: DomElement = new DomElement();
    visibilityState: string = "visible";
    hidden: bool = false;
}

export class Location {
    href: string = "";
    search: string = "";
    hash: string = "";
}

// The names and values of a query string such as "?a=1&b=2".
export class URLSearchParams {
    private values: Map<string, string> = new Map<string, string>();

    constructor(query: string = "") {
        let pairs = (query.startsWith("?") ? query.substring(1) : query).split("&");
        for (let i = 0; i < pairs.length; i++) {
            let at = pairs[i].indexOf("=");
            if (pairs[i].length == 0) continue;
            if (at < 0) this.values.set(pairs[i], "");
            else this.values.set(pairs[i].substring(0, at), pairs[i].substring(at + 1));
        }
    }

    has(name: string): bool {
        return this.values.has(name);
    }

    get(name: string): string? {
        return this.values.has(name) ? this.values.get(name) : null;
    }
}

export class Window extends DomTarget {
    devicePixelRatio: f64 = 1;
    location: Location = new Location();

    // There is no other window to open or page to scroll.
    open(url: string = "", target: string = ""): Window? {
        Runtime.unsupported("window.open");
        return null;
    }

    focus(): void {}

    scrollTo(x: f64, y: f64): void {}

    get innerWidth(): f64 { return Runtime.width; }
    get innerHeight(): f64 { return Runtime.height; }
}

export const window: Window = new Window();
export const document: Document = new Document();

export function domPointerTypes(kind: string): Array<string> {
    if (kind == "down") return ["pointerdown", "mousedown", "touchstart"];
    if (kind == "move") return ["pointermove", "mousemove", "touchmove"];
    return ["pointerup", "mouseup", "touchend", "click"];
}

export function dispatchDomPointer(target: DomTarget, kind: string, x: f64, y: f64): void {
    let types = domPointerTypes(kind);
    for (let i = 0; i < types.length; i++) {
        target.dispatchEvent({ type: types[i], clientX: x, clientY: y });
    }
}

const LETTERS = "abcdefghijklmnopqrstuvwxyz";
const DIGITS = "0123456789";
const PUNCTUATION_CODES: Array<i32> = [39, 44, 45, 46, 47, 59, 61, 91, 92, 93, 96];
const PUNCTUATION_KEYS: Array<string> = ["'", ",", "-", ".", "/", ";", "=", "[", "\\", "]", "`"];
const PUNCTUATION_NAMES: Array<string> = ["Quote", "Comma", "Minus", "Period", "Slash", "Semicolon", "Equal",
    "BracketLeft", "Backslash", "BracketRight", "Backquote"];
const PUNCTUATION_KEY_CODES: Array<f64> = [222, 188, 189, 190, 191, 186, 187, 219, 220, 221, 192];
// Host codes 256 to 269 in order.
const NAMED_KEYS: Array<string> = ["Escape", "Enter", "Tab", "Backspace", "Insert", "Delete", "ArrowRight",
    "ArrowLeft", "ArrowDown", "ArrowUp", "PageUp", "PageDown", "Home", "End"];
const NAMED_KEY_CODES: Array<f64> = [27, 13, 9, 8, 45, 46, 39, 37, 40, 38, 33, 34, 36, 35];
// Host codes 340 to 343, and again for the right hand keys from 344.
const MODIFIER_KEYS: Array<string> = ["Shift", "Control", "Alt", "Meta"];
const MODIFIER_KEY_CODES: Array<f64> = [16, 17, 18, 91];

function nameKey(event: DomEvent, host: i32): void {
    if (host == 32) {
        event.key = " ";
        event.code = "Space";
        event.keyCode = 32;
    } else if (host >= 48 && host <= 57) {
        event.key = DIGITS.charAt(host - 48);
        event.code = "Digit" + event.key;
        event.keyCode = host;
    } else if (host >= 65 && host <= 90) {
        let letter = LETTERS.charAt(host - 65);
        event.key = event.shiftKey ? letter.toUpperCase() : letter;
        event.code = "Key" + letter.toUpperCase();
        event.keyCode = host;
    } else if (host >= 256 && host <= 269) {
        event.key = NAMED_KEYS[host - 256];
        event.code = event.key;
        event.keyCode = NAMED_KEY_CODES[host - 256];
    } else if (host >= 290 && host <= 313) {
        event.key = "F" + (host - 289).toString();
        event.code = event.key;
        event.keyCode = host - 289 + 111;
    } else if (host >= 320 && host <= 329) {
        event.key = DIGITS.charAt(host - 320);
        event.code = "Numpad" + event.key;
        event.keyCode = host - 320 + 96;
    } else if (host >= 340 && host <= 347) {
        let index = (host - 340) % 4;
        event.key = MODIFIER_KEYS[index];
        event.code = event.key + (host < 344 ? "Left" : "Right");
        event.keyCode = MODIFIER_KEY_CODES[index];
    } else {
        let index = PUNCTUATION_CODES.indexOf(host);
        if (index < 0) {
            event.key = "Unidentified";
            return;
        }
        event.key = PUNCTUATION_KEYS[index];
        event.code = PUNCTUATION_NAMES[index];
        event.keyCode = PUNCTUATION_KEY_CODES[index];
    }
}

export function dispatchDomKey(host: i32, phase: string, shift: bool, control: bool, alt: bool, meta: bool): bool {
    let event: DomEvent = {
        type: phase == "up" ? "keyup" : "keydown",
        shiftKey: shift,
        ctrlKey: control,
        altKey: alt,
        metaKey: meta,
        repeat: phase == "repeat",
    };
    nameKey(event, host);
    let heard = document.dispatchEvent(event);
    return window.dispatchEvent(event) || heard;
}
