// A JavaScript object used as a dictionary: any string is a key, and a key
// that was never set reads as false, 0 or null.
export class Dict<T> {
    private entries: Map<string, T> = new Map<string, T>();
    private missing!: T;

    operator[](key: string): T {
        return this.entries.has(key) ? this.entries.get(key) : this.missing;
    }

    operator[]=(key: string, value: T): void {
        this.entries.set(key, value);
    }

    get size(): i32 {
        return this.entries.size;
    }

    set(key: string, value: T): Dict<T> {
        this.entries.set(key, value);
        return this;
    }

    has(key: string): bool {
        return this.entries.has(key);
    }

    delete(key: string): bool {
        return this.entries.delete(key);
    }

    clear(): void {
        this.entries.clear();
    }

    copy(): Dict<T> {
        return new Dict<T>().setAll(this);
    }

    setAll(other: Dict<T>): Dict<T> {
        for (const key of other.keys()) this.entries.set(key, other[key]);
        return this;
    }

    keys(): Array<string> {
        return this.entries.keys();
    }

    values(): Array<T> {
        return this.entries.values();
    }
}

// A number read by a key that may not be there, where NaN stands for one that was never set.
export function dictNumber(dict: Dict<f64>, key: string): f64 {
    return dict.has(key) ? dict[key] : NaN;
}
