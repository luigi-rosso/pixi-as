import { Dict } from '../lib/pixi';
import { storage } from '../storage';

export type StatKey = string;

export class Stats {
    private _stats: Dict<f64> = new Dict<f64>();

    constructor() {
        this.reset();
        this.set('highscore', storage.getStorage().highscore);
    }

    public set(stat: string, value: f64): f64 {
        this._stats[stat] = value;
        return value;
    }

    public get(stat: string): f64 {
        return this._stats[stat];
    }

    public increment(stat: string, value: f64 = 1): f64 {
        return this.set(stat, this.get(stat) + value);
    }

    public reset(): void {
        for (const stat of ['score', 'highscore', 'bubblesPopped', 'bestCombo', 'powerupsUsed']) this._stats[stat] = 0;
    }
}
