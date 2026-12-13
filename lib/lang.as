// What JavaScript code leans on and AnimaScript has no form for.

// `a || b` for numbers: the first unless JavaScript reads it as false.
export function either(value: f64, fallback: f64): f64 {
    return value != 0 && !isNaN(value) ? value : fallback;
}

export function eitherText(value: string, fallback: string): string {
    return value != "" ? value : fallback;
}

// The From forms run the fallback only when it is needed, as JavaScript does.
export function eitherFrom(value: f64, fallback: () => f64): f64 {
    return value != 0 && !isNaN(value) ? value : fallback();
}

export function eitherTextFrom(value: string, fallback: () => string): string {
    return value != "" ? value : fallback();
}

export function orElseFrom(value: f64, fallback: () => f64): f64 {
    return isNaN(value) ? fallback() : value;
}

// Sets a list's length as JavaScript does, with `fill` standing where the new items are undefined.
export function resize<T>(items: Array<T>, length: f64, fill: T): void {
    let wanted = <i32>length;
    if (wanted < items.length) items.length = wanted;
    while (items.length < wanted) items.push(fill);
}

// `value ?? fallback` for a number, where NaN stands for one that was never given.
export function orElse(value: f64, fallback: f64): f64 {
    return isNaN(value) ? fallback : value;
}

// A number as the 32 bit integer JavaScript's bitwise operators work on.
export function int32(value: f64): i32 {
    return <i32><i64>value;
}

// Math.imul.
export function imul(a: f64, b: f64): f64 {
    return <f64><i32>(<i64>int32(a) * <i64>int32(b));
}

// `a === b` for numbers that may both be missing.
export function sameNumber(a: f64, b: f64): bool {
    return a == b || (isNaN(a) && isNaN(b));
}

export function find<T>(items: Array<T>, test: (item: T) => bool): T? {
    for (const item of items) {
        if (test(item)) return item;
    }
    return null;
}

// The item at an index, or null past either end as JavaScript answers undefined. A missing list reads the same,
// as `list?.[index]` does.
export function at<T>(items: Array<T>?, index: f64): T? {
    let i = <i32>index;
    return items != null && i >= 0 && i < items!.length ? items![i] : null;
}

export function numberAt(items: Array<f64>?, index: f64): f64 {
    let i = <i32>index;
    return items != null && i >= 0 && i < items!.length ? items![i] : NaN;
}

export function textAt(items: Array<string>?, index: f64): string {
    let i = <i32>index;
    return items != null && i >= 0 && i < items!.length ? items![i] : "";
}

// A store at a list's end adds to it, as it does in JavaScript, where a plain store traps here.
export function put<T>(items: Array<T>, index: f64, value: T): void {
    let i = <i32>index;
    if (i == items.length) items.push(value);
    else items[i] = value;
}

// A number stored past the end leaves missing numbers before it.
export function putNumber(items: Array<f64>, index: f64, value: f64): void {
    let i = <i32>index;
    while (items.length < i) items.push(NaN);
    if (i == items.length) items.push(value);
    else items[i] = value;
}

// pop and shift for a list that may be empty, which answer undefined in JavaScript and trap here.
export function popFrom<T>(items: Array<T>): T? {
    return items.length > 0 ? items.pop() : null;
}

export function shiftFrom<T>(items: Array<T>): T? {
    return items.length > 0 ? items.shift() : null;
}

export function popNumber(items: Array<f64>): f64 {
    return items.length > 0 ? items.pop() : NaN;
}

export function shiftNumber(items: Array<f64>): f64 {
    return items.length > 0 ? items.shift() : NaN;
}

// A list without its gaps.
export function compact<T>(items: Array<T?>): Array<T> {
    let out: Array<T> = [];
    for (let i = 0; i < items.length; i++) {
        let item = items[i];
        if (item != null) out.push(item);
    }
    return out;
}

// What a Map holds for a key, or null where JavaScript answers undefined.
export function mapGet<K, V>(map: Map<K, V>, key: K): V? {
    return map.has(key) ? map.get(key) : null;
}

export function mapNumber<K>(map: Map<K, f64>, key: K): f64 {
    return map.has(key) ? map.get(key) : NaN;
}

export function mapOf<K, V>(other: Map<K, V>): Map<K, V> {
    let out = new Map<K, V>();
    for (const key of other.keys()) out.set(key, other.get(key)!);
    return out;
}

export class ClassBase {
    name: string;

    constructor(name: string) {
        this.name = name;
    }
}

// A class passed around as a value: its name and a way to make one.
export class Class<T> extends ClassBase {
    create: () => T;
    private wider: ClassBase? = null;

    // This class as one of a base type's classes, the same value each time.
    widen<B>(): Class<B> {
        if (this.wider == null) this.wider = new Class<B>(this.name, (): B => changetype<B>(this.create()));
        return changetype<Class<B>>(this.wider!);
    }

    constructor(name: string, create: () => T) {
        super(name);
        this.create = create;
    }
}

// What `object.constructor` answers in JavaScript.
export interface Constructed {
    classOf(): ClassBase;
}
