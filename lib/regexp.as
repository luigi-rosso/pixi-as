import { Runtime } from "./runtime";

// A regular expression for the patterns code tests and cuts text with: literals, classes, groups, alternation,
// anchors and repeats, under the flags g, i, m and s. Lookarounds, backreferences and Unicode classes are not here.

const CHAR: i32 = 0;
const ANY: i32 = 1;
const SET: i32 = 2;
const START: i32 = 3;
const END: i32 = 4;
const JUMP: i32 = 5;
const SPLIT: i32 = 6;
const SAVE: i32 = 7;
const MATCH: i32 = 8;
const WORD_EDGE: i32 = 9;

class CharSet {
    ranges: Array<i32> = [];
    negated: bool = false;

    add(from: i32, to: i32): void {
        this.ranges.push(from);
        this.ranges.push(to);
    }

    // \d, \w or \s by its letter.
    addClass(letter: i32): void {
        if (letter == 0x64) this.add(0x30, 0x39);
        else if (letter == 0x77) {
            this.add(0x30, 0x39);
            this.add(0x41, 0x5a);
            this.add(0x61, 0x7a);
            this.add(0x5f, 0x5f);
        } else {
            this.add(0x09, 0x0d);
            this.add(0x20, 0x20);
            this.add(0xa0, 0xa0);
            this.add(0xfeff, 0xfeff);
        }
    }

    has(code: i32, ignoreCase: bool): bool {
        let found = this.holds(code);
        if (!found && ignoreCase) found = this.holds(lower(code)) || this.holds(upper(code));
        return found != this.negated;
    }

    private holds(code: i32): bool {
        for (let i = 0; i < this.ranges.length; i += 2) {
            if (code >= this.ranges[i] && code <= this.ranges[i + 1]) return true;
        }
        return false;
    }
}

function insertAt(list: Array<i32>, index: i32, value: i32): void {
    list.push(value);
    for (let i = list.length - 1; i > index; i--) list[i] = list[i - 1];
    list[index] = value;
}

function lower(code: i32): i32 {
    return code >= 0x41 && code <= 0x5a ? code + 32 : code;
}

function upper(code: i32): i32 {
    return code >= 0x61 && code <= 0x7a ? code - 32 : code;
}

function isWord(code: i32): bool {
    return (code >= 0x30 && code <= 0x39) || (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a) || code == 0x5f;
}

export class Pattern {
    readonly source: string;
    readonly flags: string;
    private global: bool;
    private ignoreCase: bool;
    private multiline: bool;
    private dotAll: bool;
    private ops: Array<i32> = [];
    private first: Array<i32> = [];
    private second: Array<i32> = [];
    private sets: Array<CharSet> = [];
    private groups: i32 = 0;
    private at: i32 = 0;
    private text: string = "";
    private saved: Array<i32> = [];
    private end: i32 = -1;

    constructor(source: string, flags: string = "") {
        this.source = source;
        this.flags = flags;
        this.global = flags.includes("g");
        this.ignoreCase = flags.includes("i");
        this.multiline = flags.includes("m");
        this.dotAll = flags.includes("s");
        if (flags.includes("y") || flags.includes("u")) Runtime.unsupported("the y and u flags of a regular expression");
        this.alternatives();
        if (this.at < source.length) Runtime.unsupported("the regular expression /" + source + "/");
        this.push(MATCH, 0, 0);
    }

    private push(op: i32, a: i32, b: i32): i32 {
        this.ops.push(op);
        this.first.push(a);
        this.second.push(b);
        return this.ops.length - 1;
    }

    private peek(): i32 {
        return this.at < this.source.length ? this.source.charCodeAt(this.at) : -1;
    }

    // a|b|c: each choice but the last starts with a split and ends with a jump past the rest.
    private alternatives(): void {
        let jumps: Array<i32> = [];
        while (true) {
            let start = this.ops.length;
            this.sequence();
            if (this.peek() != 0x7c) break;
            this.at++;
            this.insert(start, SPLIT, start + 1, this.ops.length + 2);
            jumps.push(this.push(JUMP, 0, 0));
        }
        for (let i = 0; i < jumps.length; i++) this.first[jumps[i]] = this.ops.length;
    }

    // Puts an instruction before the ones from `index` on, which move one place down.
    private insert(index: i32, op: i32, a: i32, b: i32): void {
        for (let i = 0; i < this.ops.length; i++) {
            if (this.ops[i] != JUMP && this.ops[i] != SPLIT) continue;
            // A jump from before lands on the new instruction; one from after it meant the one that moved.
            let least = i >= index ? index : index + 1;
            if (this.first[i] >= least) this.first[i]++;
            if (this.ops[i] == SPLIT && this.second[i] >= least) this.second[i]++;
        }
        insertAt(this.ops, index, op);
        insertAt(this.first, index, a);
        insertAt(this.second, index, b);
    }

    private sequence(): void {
        while (this.at < this.source.length) {
            let c = this.peek();
            if (c == 0x7c || c == 0x29) return;
            let start = this.ops.length;
            this.atom();
            this.repeat(start);
        }
    }

    private atom(): void {
        let c = this.source.charCodeAt(this.at++);
        if (c == 0x28) {
            let capture = -1;
            if (this.peek() == 0x3f) {
                if (this.source.charCodeAt(this.at + 1) != 0x3a) Runtime.unsupported("a lookaround or a named group in a regular expression");
                this.at += 2;
            } else {
                capture = ++this.groups;
                this.push(SAVE, capture * 2, 0);
            }
            this.alternatives();
            if (capture >= 0) this.push(SAVE, capture * 2 + 1, 0);
            this.at++;
        } else if (c == 0x5b) {
            this.push(SET, this.set(), 0);
        } else if (c == 0x2e) {
            this.push(ANY, 0, 0);
        } else if (c == 0x5e) {
            this.push(START, 0, 0);
        } else if (c == 0x24) {
            this.push(END, 0, 0);
        } else if (c == 0x5c) {
            let e = this.source.charCodeAt(this.at++);
            let letter = lower(e);
            if (e == 0x62) this.push(WORD_EDGE, 0, 0);
            else if (letter == 0x64 || letter == 0x77 || letter == 0x73) {
                let set = new CharSet();
                set.addClass(letter);
                set.negated = e != letter;
                this.sets.push(set);
                this.push(SET, this.sets.length - 1, 0);
            } else this.push(CHAR, this.escaped(e), 0);
        } else {
            this.push(CHAR, c, 0);
        }
    }

    // The character an escape stands for, after its letter was read.
    private escaped(e: i32): i32 {
        if (e == 0x6e) return 0x0a;
        if (e == 0x72) return 0x0d;
        if (e == 0x74) return 0x09;
        if (e == 0x66) return 0x0c;
        if (e == 0x76) return 0x0b;
        if (e == 0x30) return 0;
        if (e == 0x78 || e == 0x75) {
            let digits = e == 0x78 ? 2 : 4;
            let code = <i32>parseInt(this.source.substring(this.at, this.at + digits), 16);
            this.at += digits;
            return code;
        }
        return e;
    }

    private set(): i32 {
        let set = new CharSet();
        if (this.peek() == 0x5e) {
            set.negated = true;
            this.at++;
        }
        while (this.at < this.source.length && this.peek() != 0x5d) {
            let c = this.source.charCodeAt(this.at++);
            if (c == 0x5c) {
                let e = this.source.charCodeAt(this.at++);
                if (e == 0x64 || e == 0x77 || e == 0x73) {
                    set.addClass(e);
                    continue;
                }
                c = this.escaped(e);
            }
            let to = c;
            if (this.peek() == 0x2d && this.at + 1 < this.source.length && this.source.charCodeAt(this.at + 1) != 0x5d) {
                this.at++;
                to = this.source.charCodeAt(this.at++);
                if (to == 0x5c) to = this.escaped(this.source.charCodeAt(this.at++));
            }
            set.add(c, to);
        }
        this.at++;
        this.sets.push(set);
        return this.sets.length - 1;
    }

    // A repeat after the instructions from `start` on: they are copied for each time they must match, then made optional.
    private repeat(start: i32): void {
        let c = this.peek();
        let min = 0;
        let max = -1;
        if (c == 0x2a) this.at++;
        else if (c == 0x2b) {
            min = 1;
            this.at++;
        } else if (c == 0x3f) {
            max = 1;
            this.at++;
        } else if (c == 0x7b && this.counts()) {
            let close = this.source.indexOf("}", this.at);
            let parts = this.source.substring(this.at + 1, close).split(",");
            min = <i32>parseInt(parts[0], 10);
            max = parts.length == 1 ? min : parts[1] == "" ? -1 : <i32>parseInt(parts[1], 10);
            this.at = close + 1;
        } else return;
        let lazy = this.peek() == 0x3f;
        if (lazy) this.at++;
        let ops = this.ops.splice(start, this.ops.length - start);
        let first = this.first.splice(start, this.first.length - start);
        let second = this.second.splice(start, this.second.length - start);
        for (let i = 0; i < min; i++) this.copy(ops, first, second, start);
        if (max < 0) {
            let split = this.push(SPLIT, 0, 0);
            this.copy(ops, first, second, start);
            this.push(JUMP, split, 0);
            this.choose(split, split + 1, this.ops.length, lazy);
            return;
        }
        let splits: Array<i32> = [];
        for (let i = min; i < max; i++) {
            splits.push(this.push(SPLIT, 0, 0));
            this.copy(ops, first, second, start);
        }
        for (let i = 0; i < splits.length; i++) this.choose(splits[i], splits[i] + 1, this.ops.length, lazy);
    }

    private choose(split: i32, body: i32, out: i32, lazy: bool): void {
        this.first[split] = lazy ? out : body;
        this.second[split] = lazy ? body : out;
    }

    private counts(): bool {
        let close = this.source.indexOf("}", this.at);
        if (close < 0) return false;
        for (let i = this.at + 1; i < close; i++) {
            let c = this.source.charCodeAt(i);
            if ((c < 0x30 || c > 0x39) && c != 0x2c) return false;
        }
        return close > this.at + 1;
    }

    // Appends instructions that were written at `from`, with their jumps moved to where they now stand.
    private copy(ops: Array<i32>, first: Array<i32>, second: Array<i32>, from: i32): void {
        let shift = this.ops.length - from;
        for (let i = 0; i < ops.length; i++) {
            let jumps = ops[i] == JUMP || ops[i] == SPLIT;
            this.push(ops[i], jumps ? first[i] + shift : first[i], ops[i] == SPLIT ? second[i] + shift : second[i]);
        }
    }

    private run(pc: i32, sp: i32): bool {
        let text = this.text;
        while (true) {
            let op = this.ops[pc];
            let code = sp < text.length ? text.charCodeAt(sp) : -1;
            if (op == CHAR) {
                let want = this.first[pc];
                if (code != want && !(this.ignoreCase && lower(code) == lower(want))) return false;
                sp++;
            } else if (op == ANY) {
                if (code < 0 || (!this.dotAll && (code == 0x0a || code == 0x0d))) return false;
                sp++;
            } else if (op == SET) {
                if (code < 0 || !this.sets[this.first[pc]].has(code, this.ignoreCase)) return false;
                sp++;
            } else if (op == START) {
                if (sp != 0 && !(this.multiline && text.charCodeAt(sp - 1) == 0x0a)) return false;
            } else if (op == END) {
                if (code >= 0 && !(this.multiline && code == 0x0a)) return false;
            } else if (op == WORD_EDGE) {
                let before = sp > 0 ? isWord(text.charCodeAt(sp - 1)) : false;
                let after = code >= 0 ? isWord(code) : false;
                if (before == after) return false;
            } else if (op == JUMP) {
                pc = this.first[pc];
                continue;
            } else if (op == SPLIT) {
                if (this.run(this.first[pc], sp)) return true;
                pc = this.second[pc];
                continue;
            } else if (op == SAVE) {
                let slot = this.first[pc];
                let old = this.saved[slot];
                this.saved[slot] = sp;
                if (this.run(pc + 1, sp)) return true;
                this.saved[slot] = old;
                return false;
            } else {
                this.end = sp;
                return true;
            }
            pc++;
        }
    }

    // Where the first match at or after `from` starts, or -1; its end and groups are kept for the caller.
    private find(text: string, from: i32): i32 {
        this.text = text;
        for (let start = from; start <= text.length; start++) {
            this.saved = [];
            for (let i = 0; i < (this.groups + 1) * 2; i++) this.saved.push(-1);
            if (this.run(0, start)) return start;
        }
        return -1;
    }

    private group(index: i32): string {
        let from = this.saved[index * 2];
        let to = this.saved[index * 2 + 1];
        return from < 0 || to < 0 ? "" : this.text.substring(from, to);
    }

    test(text: string): bool {
        return this.find(text, 0) >= 0;
    }

    // The match and its groups, or null. A group that took no part reads as empty text, where JavaScript has undefined.
    exec(text: string): Array<string>? {
        let start = this.find(text, 0);
        if (start < 0) return null;
        let out: Array<string> = [text.substring(start, this.end)];
        for (let i = 1; i <= this.groups; i++) out.push(this.group(i));
        return out;
    }

    // `text.match(pattern)`: every match under the g flag, the first and its groups without it.
    matchIn(text: string): Array<string>? {
        if (!this.global) return this.exec(text);
        let out: Array<string> = [];
        let from = 0;
        while (from <= text.length) {
            let start = this.find(text, from);
            if (start < 0) break;
            out.push(text.substring(start, this.end));
            from = this.end > start ? this.end : start + 1;
        }
        return out.length > 0 ? out : null;
    }

    // `text.search(pattern)`
    search(text: string): f64 {
        return <f64>this.find(text, 0);
    }

    // `text.replace(pattern, with)`, where $& and $1 to $9 in `with` stand for the match and its groups.
    replace(text: string, replacement: string): string {
        return this.replaceEach(text, replacement, null);
    }

    // `text.replace(pattern, fn)`, where the function is handed the matched text.
    replaceWith(text: string, fn: (match: string) => string): string {
        return this.replaceEach(text, "", fn);
    }

    private replaceEach(text: string, replacement: string, fn: ((match: string) => string)?): string {
        let out = "";
        let from = 0;
        while (from <= text.length) {
            let start = this.find(text, from);
            if (start < 0) break;
            let end = this.end;
            out += text.substring(from, start);
            out += fn != null ? fn(text.substring(start, end)) : this.expand(replacement, start, end);
            from = end;
            if (end == start) {
                if (start < text.length) out += text.charAt(start);
                from = start + 1;
            }
            if (!this.global) break;
        }
        return from < text.length ? out + text.substring(from) : out;
    }

    private expand(replacement: string, start: i32, end: i32): string {
        if (!replacement.includes("$")) return replacement;
        let out = "";
        for (let i = 0; i < replacement.length; i++) {
            let c = replacement.charCodeAt(i);
            let next = i + 1 < replacement.length ? replacement.charCodeAt(i + 1) : -1;
            if (c == 0x24 && next == 0x26) {
                out += this.text.substring(start, end);
                i++;
            } else if (c == 0x24 && next >= 0x31 && next <= 0x39 && next - 0x30 <= this.groups) {
                out += this.group(next - 0x30);
                i++;
            } else {
                if (c == 0x24 && next == 0x24) i++;
                out += replacement.charAt(i);
            }
        }
        return out;
    }

    // `text.split(pattern)`
    split(text: string): Array<string> {
        let out: Array<string> = [];
        let from = 0;
        let at = 0;
        while (at <= text.length) {
            let start = this.find(text, at);
            if (start < 0 || start >= text.length) break;
            if (this.end == start) {
                at = start + 1;
                if (start == from) continue;
            }
            out.push(text.substring(from, start));
            from = this.end > start ? this.end : start;
            at = this.end > start ? this.end : start + 1;
        }
        out.push(text.substring(from));
        return out;
    }
}

const patterns: Map<string, Pattern> = new Map<string, Pattern>();

// A regular expression literal: the same source and flags give the pattern compiled the first time.
export function pattern(source: string, flags: string = ""): Pattern {
    let key = flags + "/" + source;
    if (!patterns.has(key)) patterns.set(key, new Pattern(source, flags));
    return patterns.get(key);
}
