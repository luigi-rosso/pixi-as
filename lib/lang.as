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

// A list's find for a test that takes the index and the list as well.
export function findWhere<T>(items: Array<T>, test: (item: T, index: i32, list: Array<T>) => bool): T? {
    for (let i = 0; i < items.length; i++) {
        if (test(items[i], i, items)) return items[i];
    }
    return null;
}

// A list's flatMap: the lists the function answers with, end to end.
export function flatMap<T, U>(items: Array<T>, each: (item: T, index: i32, list: Array<T>) => Array<U>): Array<U> {
    let out: Array<U> = [];
    for (let i = 0; i < items.length; i++) {
        let made = each(items[i], i, items);
        for (let j = 0; j < made.length; j++) out.push(made[j]);
    }
    return out;
}

// Promise.resolve() with no value
export function settledPromise(): Promise<void> {
    let made = new Promise<void>();
    made.resolve();
    return made;
}

// new Promise(run): the reject function does nothing, as a promise cannot be rejected here
export function promiseOf<T>(run: (resolve: (value: T) => void, reject: () => void) => void): Promise<T> {
    let made = new Promise<T>();
    run((value: T): void => made.resolve(value), (): void => {});
    return made;
}

// new Promise<void>(run)
export function voidPromise(run: (resolve: () => void, reject: () => void) => void): Promise<void> {
    let made = new Promise<void>();
    run((): void => made.resolve(), (): void => {});
    return made;
}

// new Set(list)
export function setOf<T>(items: Array<T>): Set<T> {
    let out = new Set<T>();
    for (let i = 0; i < items.length; i++) out.add(items[i]);
    return out;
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

// `text.split(/a|b/)`: cut at whichever separator stands at each place, the one listed first winning.
export function splitAny(text: string, separators: Array<string>): Array<string> {
    let out: Array<string> = [];
    let start = 0;
    let i = 0;
    while (i < text.length) {
        let length = 0;
        for (let s = 0; s < separators.length && length == 0; s++) {
            if (text.startsWith(separators[s], i)) length = separators[s].length;
        }
        if (length == 0) {
            i++;
            continue;
        }
        out.push(text.substring(start, i));
        i += length;
        start = i;
    }
    out.push(text.substring(start));
    return out;
}

// A list as one whose items may be missing, which a list of ones that are all there is not here.
export function gapped<T>(items: Array<T>): Array<T?> {
    let out: Array<T?> = [];
    for (let i = 0; i < items.length; i++) out.push(items[i]);
    return out;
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

// A TypeScript tuple of two types.
export class Pair<A, B> {
    first: A;
    second: B;

    constructor(first: A, second: B) {
        this.first = first;
        this.second = second;
    }
}

// A TypeScript tuple of three types.
export class Triple<A, B, C> {
    first: A;
    second: B;
    third: C;

    constructor(first: A, second: B, third: C) {
        this.first = first;
        this.second = second;
        this.third = third;
    }
}

// What `map.entries()` lists in JavaScript: each key with its value.
export function mapEntries<K, V>(map: Map<K, V>): Array<Pair<K, V>> {
    const pairs: Array<Pair<K, V>> = [];
    for (const key of map.keys()) pairs.push(new Pair<K, V>(key, map.get(key)));
    return pairs;
}

// What `new Map(pairs)` builds in JavaScript from pairs of two kinds.
export function mapOfEntries<K, V>(pairs: Array<Pair<K, V>>): Map<K, V> {
    const out = new Map<K, V>();
    for (let i = 0; i < pairs.length; i++) out.set(pairs[i].first, pairs[i].second);
    return out;
}

// What `new Map(pairs)` builds in JavaScript from pairs of one kind, each a list of two.
export function mapOfPairs<T>(pairs: Array<Array<T>>): Map<T, T> {
    const out = new Map<T, T>();
    for (let i = 0; i < pairs.length; i++) out.set(pairs[i][0], pairs[i][1]);
    return out;
}

// What `Array.from({ length }, make)` builds in JavaScript: a list of what `make` answers for each index.
export function listFrom<T>(length: f64, make: (index: f64) => T): Array<T> {
    const items: Array<T> = [];
    for (let index = 0; index < length; index++) items.push(make(index));
    return items;
}
