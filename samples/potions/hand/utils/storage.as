import { Match3StatsData } from '../match3/Match3Stats';

// Kept for the session only: a Rive script has no localStorage, and no JSON to save an object as.
class StorageWrapper {
    private strings: Map<string, string> = new Map<string, string>();
    private numbers: Map<string, f64> = new Map<string, f64>();
    private bools: Map<string, bool> = new Map<string, bool>();
    private objects: Map<string, Match3StatsData> = new Map<string, Match3StatsData>();

    public getString(key: string): string {
        return this.strings.has(key) ? this.strings.get(key) : '';
    }

    public setString(key: string, value: string): void {
        this.strings.set(key, value);
    }

    public getNumber(key: string): f64 {
        return this.numbers.has(key) ? this.numbers.get(key) : NaN;
    }

    public setNumber(key: string, value: f64): void {
        this.numbers.set(key, value);
    }

    public getBool(key: string): bool {
        return this.bools.has(key) && this.bools.get(key);
    }

    public setBool(key: string, value: bool): void {
        this.bools.set(key, value);
    }

    public getObject(key: string): Match3StatsData? {
        return this.objects.has(key) ? this.objects.get(key) : null;
    }

    public setObject(key: string, value: Match3StatsData): void {
        this.objects.set(key, value);
    }
}

export const storage = new StorageWrapper();
