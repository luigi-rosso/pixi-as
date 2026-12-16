import { Audio as Engine } from "rive/audio";
import { Json } from "./json";
import { Runtime } from "./runtime";
import { IMediaInstance, Sound } from "./sound";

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
    isComposing: bool = false;
    target: DomTarget? = null;

    // No element of a page takes part here, so the path an event took is empty.
    composedPath(): Array<DomTarget> { return []; }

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

export class DomRect {
    x: f64 = 0;
    y: f64 = 0;
    width: f64 = 0;
    height: f64 = 0;

    get left(): f64 { return this.x; }
    get top(): f64 { return this.y; }
    get right(): f64 { return this.x + this.width; }
    get bottom(): f64 { return this.y + this.height; }
}

// There is one surface and no page around it, so every element is where the artboard is.
export class DomElement extends DomTarget {
    parentElement: DomElement? = null;

    appendChild(child: DomElement): DomElement {
        child.parentElement = this;
        return child;
    }

    remove(): void {
        this.parentElement = null;
    }

    // Nothing here holds keyboard focus.
    blur(): void {}

    getBoundingClientRect(): DomRect {
        return { x: 0, y: 0, width: Runtime.width, height: Runtime.height };
    }

    // No element here can be typed into or carries attributes.
    contentEditable: string = "inherit";
    isContentEditable: bool = false;
    getAttribute(_name: string): string? { return null; }
}

// A text field of a page, which a key handler steps aside for. None exists here.
export class DomInput extends DomElement {}

export class Canvas extends DomElement {
    style: CanvasStyle = new CanvasStyle();
    get width(): f64 { return Runtime.width; }
    get height(): f64 { return Runtime.height; }
}

// The styles a page would work out for an element; there are no style sheets, so every property reads as empty.
export class CssStyle {
    getPropertyValue(name: string): string {
        Runtime.unsupported("getComputedStyle (every property reads as empty)");
        return "";
    }
}

export function getComputedStyle(element: DomElement): CssStyle {
    return new CssStyle();
}

export class FontFaceDescriptors {
    weight: string = "";
    style: string = "";
    stretch: string = "";
    display: string = "";
    unicodeRange: string = "";
}

// A family the page loads from an address, which here is the font asset with the file's name.
export class FontFace {
    family: string;
    asset: string;
    status: string = "loaded";

    constructor(family: string, source: string, _descriptors: FontFaceDescriptors? = null) {
        this.family = family;
        let address = source.startsWith("url(") ? source.substring(4, source.lastIndexOf(")")) : source;
        address = address.replaceAll("\"", "").replaceAll("'", "");
        let name = address.substring(address.lastIndexOf("/") + 1);
        let dot = name.indexOf(".");
        this.asset = (dot < 0 ? name : name.substring(0, dot)).toLowerCase();
    }

    load(): Promise<FontFace> {
        let made = new Promise<FontFace>();
        made.resolve(this);
        return made;
    }
}

// The families the page has added, by the font asset each one reads.
export class FontFaceSet {
    private static assets: Map<string, string> = new Map<string, string>();

    static assetOf(family: string): string? {
        return FontFaceSet.assets.has(family) ? FontFaceSet.assets.get(family) : null;
    }

    add(face: FontFace): FontFaceSet {
        FontFaceSet.assets.set(face.family, face.asset);
        return this;
    }

    get ready(): Promise<FontFaceSet> {
        let made = new Promise<FontFaceSet>();
        made.resolve(this);
        return made;
    }
}

// The page's audio element: the audio asset with the file's name, played by the sound library.
export class Audio extends DomTarget {
    src: string;
    volume: f64 = 1;
    playbackRate: f64 = 1;
    currentTime: f64 = 0;
    loop: bool = false;
    private playing: IMediaInstance? = null;

    constructor(src: string = "") {
        super();
        this.src = src;
    }

    get paused(): bool { return this.playing == null; }

    play(): Promise<void> {
        this.pause();
        this.playing = Sound.from(this.src).play({
            start: this.currentTime, volume: this.volume, speed: this.playbackRate, loop: this.loop,
            complete: (_sound) => { this.playing = null; },
        });
        let made = new Promise<void>();
        made.resolve();
        return made;
    }

    pause(): void {
        let playing = this.playing;
        if (playing != null) playing.stop();
        this.playing = null;
    }
}

export type OscillatorType = string;

export class AudioParam {
    value: f64;

    constructor(value: f64) {
        this.value = value;
    }

    setValueAtTime(value: f64, _time: f64): AudioParam {
        this.value = value;
        return this;
    }

    linearRampToValueAtTime(value: f64, _time: f64): AudioParam {
        return this.setValueAtTime(value, _time);
    }

    exponentialRampToValueAtTime(value: f64, _time: f64): AudioParam {
        return this.setValueAtTime(value, _time);
    }
}

export class AudioNode {
    connect(target: AudioNode): AudioNode {
        return target;
    }

    disconnect(): void {}
}

export class GainNode extends AudioNode {
    gain: AudioParam = new AudioParam(1);
}

export class OscillatorNode extends AudioNode {
    type: OscillatorType = "sine";
    frequency: AudioParam = new AudioParam(440);
    detune: AudioParam = new AudioParam(0);

    start(_when: f64 = 0): void {
        Runtime.unsupported("a Web Audio oscillator");
    }

    stop(_when: f64 = 0): void {}
}

// Web Audio's graph builds and stays silent: nothing here synthesises sound.
export class AudioContext {
    destination: AudioNode = new AudioNode();
    state: string = "running";

    get currentTime(): f64 { return Engine.time(); }

    createOscillator(): OscillatorNode {
        return new OscillatorNode();
    }

    createGain(): GainNode {
        return new GainNode();
    }

    resume(): Promise<void> {
        let made = new Promise<void>();
        made.resolve();
        return made;
    }
}

export class Document extends DomTarget {
    body: DomElement = new DomElement();
    documentElement: DomElement = new DomElement();
    activeElement: DomElement? = null;
    visibilityState: string = "visible";
    hidden: bool = false;
    fonts: FontFaceSet = new FontFaceSet();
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

// There is one page and no way back from it.
export class DomHistory {
    back(): void {}
}

export class Window extends DomTarget {
    devicePixelRatio: f64 = 1;
    location: Location = new Location();
    history: DomHistory = new DomHistory();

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

// A page's key and value store, kept here for as long as the script runs.
export class Storage {
    private items: Map<string, string> = new Map<string, string>();

    getItem(key: string): string? {
        return this.items.has(key) ? this.items.get(key) : null;
    }

    setItem(key: string, value: string): void {
        this.items.set(key, value);
    }

    removeItem(key: string): void {
        this.items.delete(key);
    }

    clear(): void {
        this.items.clear();
    }
}

export const localStorage: Storage = new Storage();
export const sessionStorage: Storage = new Storage();
// What a page or its host leaves on the global object: nothing here.
export const globalThis: Json = Json.object();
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
