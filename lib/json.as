import { Dynamic, DynamicKind } from "rive/dynamic";
import { parseJson } from "rive/json";
import { Dict } from "./dict";
import { Pair } from "./lang";
import { Runtime } from "./runtime";
import { str } from "./str";

// What JavaScript holds in a value typed `any` that came from JSON: nothing, null, a flag, a number, text, a list or
// an object. Reads answer as JavaScript does, and a read of what is not there answers undefined instead of trapping.
export class Json {
    static readonly UNDEFINED: Json = new Json(null, true);
    static readonly NULL: Json = new Json(null, false);

    private value: Dynamic?;
    private missing: bool;

    constructor(value: Dynamic?, missing: bool) {
        this.value = value;
        this.missing = missing;
    }

    // JSON.parse. Text that is not JSON is reported once and reads as undefined, where JavaScript throws.
    static parse(text: string): Json {
        let result = parseJson(text);
        if (!result.ok) {
            Runtime.log("pixi: JSON.parse: " + result.error!);
            return Json.UNDEFINED;
        }
        return Json.wrap(result.value);
    }

    private static wrap(value: Dynamic?): Json {
        return value == null ? Json.NULL : new Json(value, false);
    }

    // A flag, a number, text, a dictionary of numbers or another Json as a Json.
    static of<T>(value: T): Json {
        if (isBoolean<T>()) return new Json(Dynamic.fromBool(<bool>value), false);
        if (isFloat<T>() || isInteger<T>()) return new Json(Dynamic.fromNumber(<f64>value), false);
        if (isString<T>()) {
            // Text that may be missing arrives here as well, and a missing one is null.
            let text = changetype<string?>(value);
            return text == null ? Json.NULL : new Json(Dynamic.fromString(text), false);
        }
        if (value instanceof Json) return value as Json;
        if (value instanceof Dict<f64>) {
            let dict = value as Dict<f64>;
            let table = Dynamic.newTable();
            for (const key of dict.keys()) table.set(key, Dynamic.fromNumber(dict[key]));
            return new Json(table, false);
        }
        Runtime.unsupported("a value of this type as JSON");
        return Json.UNDEFINED;
    }

    // Text that may be missing, which is undefined then.
    static ofNumbers(values: Array<f64>?): Json {
        return values != null ? new Json(Dynamic.fromNumbers(values), false) : Json.UNDEFINED;
    }

    static ofTexts(values: Array<string>?): Json {
        if (values == null) return Json.UNDEFINED;
        let out: Array<Dynamic?> = [];
        for (let i = 0; i < values.length; i++) out.push(Dynamic.fromString(values[i]));
        return new Json(Dynamic.fromArray(out), false);
    }

    private isKind(kind: DynamicKind): bool {
        let value = this.value;
        return value != null && value.kind == kind;
    }

    // `value !== undefined`
    get defined(): bool {
        return !this.missing;
    }

    // `value == null`, which undefined answers to as well.
    get absent(): bool {
        return this.value == null;
    }

    // `value === null`
    get isNull(): bool {
        return this.value == null && !this.missing;
    }

    typeOf(): string {
        let value = this.value;
        if (value == null) return this.missing ? "undefined" : "object";
        if (value.kind == DynamicKind.boolean) return "boolean";
        if (value.kind == DynamicKind.number) return "number";
        if (value.kind == DynamicKind.string) return "string";
        return "object";
    }

    // Array.isArray
    isList(): bool {
        let value = this.value;
        if (value == null || value.kind != DynamicKind.table) return false;
        return Dynamic.length(value) > 0 || Dynamic.toJson(value) == "[]";
    }

    // Number.isFinite, which is false for anything but a number.
    isFinite(): bool {
        return this.isKind(DynamicKind.number) && isFinite(Dynamic.asNumber(this.value));
    }

    // Number.isInteger
    isInteger(): bool {
        return this.isFinite() && Math.floor(this.num()) == this.num();
    }

    // Number.isSafeInteger
    isSafeInteger(): bool {
        return this.isInteger() && Math.abs(this.num()) <= 9007199254740991;
    }

    // `{}`
    static object(): Json {
        return new Json(Dynamic.newTable(), false);
    }

    // A list of values as one value.
    static listOf(items: Array<Json>): Json {
        let out: Array<Dynamic?> = [];
        for (let i = 0; i < items.length; i++) out.push(items[i].value);
        return new Json(Dynamic.fromArray(out), false);
    }

    // `value.key = item`, answering the object so a literal can be written as a chain. Undefined leaves the key out.
    set(key: string, item: Json): Json {
        let value = this.value;
        if (value == null || value.kind != DynamicKind.table) {
            Runtime.unsupported("setting a key of a JSON value that is not an object");
            return this;
        }
        if (item.missing) value.set(key, null);
        else if (item.value == null) value.setNull(key);
        else value.set(key, item.value);
        return this;
    }

    // Object.assign(value, other)
    setAll(other: Json): Json {
        for (const key of other.keys()) this.set(key, other.get(key));
        return this;
    }

    // `key in value`
    has(key: string): bool {
        let value = this.value;
        return value != null && value.kind == DynamicKind.table && Dynamic.has(value, key);
    }

    // JSON.stringify, without its indent.
    stringify(): string {
        return Dynamic.toJson(this.value);
    }

    // `value.key`
    get(key: string): Json {
        let value = this.value;
        if (value == null) return Json.UNDEFINED;
        if (key == "length") {
            if (value.kind == DynamicKind.string) return Json.of(<f64>Dynamic.asString(value).length);
            if (value.kind == DynamicKind.table && !Dynamic.has(value, key)) return Json.of(<f64>Dynamic.asArray(value).length);
        }
        if (value.kind != DynamicKind.table || !Dynamic.has(value, key)) return Json.UNDEFINED;
        return Json.wrap(Dynamic.get(value, key));
    }

    // `value[index]`
    at(index: f64): Json {
        let value = this.value;
        if (value == null || value.kind != DynamicKind.table) return Json.UNDEFINED;
        let items = Dynamic.asArray(value);
        let i = <i32>index;
        return i >= 0 && i < items.length && <f64>i == index ? Json.wrap(items[i]) : Json.UNDEFINED;
    }

    // `value[key]` where the key is itself a Json.
    item(key: Json): Json {
        return key.isKind(DynamicKind.number) ? this.at(key.num()) : this.get(key.text());
    }

    // The keys `for...in` walks: whole numbers first in rising order, then the rest as written.
    keys(): Array<string> {
        let value = this.value;
        if (value == null || value.kind != DynamicKind.table) return [];
        let items = Dynamic.asArray(value);
        let out: Array<string> = [];
        for (let i = 0; i < items.length; i++) out.push(str(i));
        let names = Dynamic.asMap(value).keys();
        let numbered: Array<f64> = [];
        for (let i = 0; i < names.length; i++) {
            let n = Json.indexOf(names[i]);
            if (n >= 0) numbered.push(n);
        }
        numbered.sort((a, b) => <i32>(a - b));
        for (let i = 0; i < numbered.length; i++) out.push(str(numbered[i]));
        for (let i = 0; i < names.length; i++) {
            if (Json.indexOf(names[i]) < 0) out.push(names[i]);
        }
        return out;
    }

    // Object.values
    values(): Array<Json> {
        let out: Array<Json> = [];
        for (const key of this.keys()) out.push(this.get(key));
        return out;
    }

    // The whole number a key spells as JavaScript would write it, or -1.
    private static indexOf(key: string): f64 {
        if (key.length == 0 || key.length > 10 || (key.length > 1 && key.charCodeAt(0) == 0x30)) return -1;
        let n: f64 = 0;
        for (let i = 0; i < key.length; i++) {
            let c = key.charCodeAt(i);
            if (c < 0x30 || c > 0x39) return -1;
            n = n * 10 + <f64>(c - 0x30);
        }
        return n;
    }

    // What a condition makes of the value.
    truthy(): bool {
        let value = this.value;
        if (value == null) return false;
        if (value.kind == DynamicKind.boolean) return Dynamic.asBool(value);
        if (value.kind == DynamicKind.number) {
            let n = Dynamic.asNumber(value);
            return n != 0 && !isNaN(n);
        }
        if (value.kind == DynamicKind.string) return Dynamic.asString(value) != "";
        return true;
    }

    flag(): bool {
        return this.truthy();
    }

    // The number held, or NaN for a value that is missing or is not one.
    num(): f64 {
        let value = this.value;
        if (value == null) return NaN;
        if (value.kind == DynamicKind.number) return Dynamic.asNumber(value);
        if (value.kind == DynamicKind.boolean) return Dynamic.asBool(value) ? 1 : 0;
        if (value.kind == DynamicKind.string) return parseFloat(Dynamic.asString(value));
        return NaN;
    }

    // The text held, a number or flag as JavaScript prints it, or the empty text for a missing value.
    text(): string {
        let found = this.textOrNull();
        return found != null ? found : "";
    }

    textOrNull(): string? {
        let value = this.value;
        if (value == null) return null;
        if (value.kind == DynamicKind.string) return Dynamic.asString(value);
        if (value.kind == DynamicKind.number) return str(Dynamic.asNumber(value));
        if (value.kind == DynamicKind.boolean) return Dynamic.asBool(value) ? "true" : "false";
        return "[object Object]";
    }

    // The list held, empty for anything else.
    list(): Array<Json> {
        let value = this.value;
        let out: Array<Json> = [];
        if (value == null || value.kind != DynamicKind.table) return out;
        let items = Dynamic.asArray(value);
        for (let i = 0; i < items.length; i++) out.push(Json.wrap(items[i]));
        return out;
    }

    numbers(): Array<f64> {
        let items = this.list();
        let out = new Array<f64>(items.length);
        for (let i = 0; i < items.length; i++) out[i] = items[i].num();
        return out;
    }

    numbersOrNull(): Array<f64>? {
        return this.value == null ? null : this.numbers();
    }

    texts(): Array<string> {
        let items = this.list();
        let out: Array<string> = [];
        for (let i = 0; i < items.length; i++) out.push(items[i].text());
        return out;
    }

    textsOrNull(): Array<string>? {
        return this.value == null ? null : this.texts();
    }

    // `value ?? fallback`
    or(fallback: Json): Json {
        return this.value == null ? fallback : this;
    }

    // `a === b`
    same(other: Json): bool {
        let a = this.value;
        let b = other.value;
        if (a == null || b == null) return a == null && b == null && this.missing == other.missing;
        if (a.kind != b.kind) return false;
        return a.kind == DynamicKind.table ? a == b : Dynamic.equals(a, b);
    }
}

// An item of a list of Json, where a read past the end is undefined as it is in JavaScript.
export function jsonAt(items: Array<Json>, index: f64): Json {
    let i = <i32>index;
    return i >= 0 && i < items.length ? items[i] : Json.UNDEFINED;
}

// What `Object.entries(object)` lists in JavaScript, for a dictionary and for a Json object.
export function dictEntries<T>(dict: Dict<T>): Array<Pair<string, T>> {
    const pairs: Array<Pair<string, T>> = [];
    for (const key of dict.keys()) pairs.push(new Pair<string, T>(key, dict[key]));
    return pairs;
}

export function jsonEntries(json: Json): Array<Pair<string, Json>> {
    const pairs: Array<Pair<string, Json>> = [];
    for (const key of json.keys()) pairs.push(new Pair<string, Json>(key, json.get(key)));
    return pairs;
}

// jsonc-parser's parse: JSON that may hold comments and trailing commas. A document that does not parse is logged
// and reads as undefined; `errors` is left empty.
export class JsoncOptions {
    allowTrailingComma: bool = false;
    disallowComments: bool = false;
    allowEmptyContent: bool = false;
}

export function parseJsonc<E>(text: string, _errors: Array<E>? = null, _options: JsoncOptions? = null): Json {
    let plain = "";
    let start = 0;
    let i = 0;
    // Where a comma that may turn out to be a trailing one was written into `plain`.
    let comma = -1;
    while (i < text.length) {
        const c = text.charCodeAt(i);
        const next = i + 1 < text.length ? text.charCodeAt(i + 1) : 0;
        if (c == 0x22) {
            i++;
            while (i < text.length && text.charCodeAt(i) != 0x22) i += text.charCodeAt(i) == 0x5c ? 2 : 1;
            i++;
            comma = -1;
        } else if (c == 0x2f && (next == 0x2f || next == 0x2a)) {
            plain += text.substring(start, i);
            if (next == 0x2f) {
                while (i < text.length && text.charCodeAt(i) != 0x0a) i++;
            } else {
                i += 2;
                while (i + 1 < text.length && !(text.charCodeAt(i) == 0x2a && text.charCodeAt(i + 1) == 0x2f)) i++;
                i += 2;
            }
            start = i;
        } else {
            if (c == 0x2c) {
                plain += text.substring(start, i);
                start = i;
                comma = plain.length;
            } else if ((c == 0x7d || c == 0x5d) && comma >= 0) {
                plain = plain.substring(0, comma) + text.substring(start + 1, i);
                start = i;
                comma = -1;
            } else if (c != 0x20 && c != 0x09 && c != 0x0a && c != 0x0d) {
                comma = -1;
            }
            i++;
        }
    }
    return Json.parse(plain + text.substring(start));
}
