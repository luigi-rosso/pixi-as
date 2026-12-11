import { Runtime } from "./runtime";

// Stand ins for the few browser globals nearly every Pixi entry file
// touches, so those lines port unchanged.

export class DomEvent {
    type: string = "";
    clientX: f64 = 0;
    clientY: f64 = 0;
    key: string = "";
    code: string = "";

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
        if (type.startsWith("key")) Runtime.unsupported("keyboard events");
        if (!this.listeners.has(type)) this.listeners.set(type, []);
        this.listeners.get(type).push(listener);
    }

    removeEventListener(type: string, listener: DomListener): void {
        if (!this.listeners.has(type)) return;
        let list = this.listeners.get(type);
        let index = list.indexOf(listener);
        if (index >= 0) list.splice(index, 1);
    }

    dispatchEvent(event: DomEvent): void {
        if (!this.listeners.has(event.type)) return;
        let list = this.listeners.get(event.type).slice(0);
        for (let i = 0; i < list.length; i++) list[i](event);
    }
}

export class Canvas extends DomTarget {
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
}

export class Window extends DomTarget {
    devicePixelRatio: f64 = 1;
    get innerWidth(): f64 { return Runtime.width; }
    get innerHeight(): f64 { return Runtime.height; }
}

export const window: Window = new Window();
export const document: Document = new Document();

// The DOM names one host pointer event goes by.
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
