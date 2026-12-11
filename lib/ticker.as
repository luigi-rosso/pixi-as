export type TickerCallback = (ticker: Ticker) => void;

export class Ticker {
    // Frames elapsed at 60 per second, so 1 on a steady 60 fps.
    deltaTime: f64 = 1;
    deltaMS: f64 = 1000 / 60;
    elapsedMS: f64 = 1000 / 60;
    lastTime: f64 = 0;
    speed: f64 = 1;
    started: bool = true;
    autoStart: bool = true;
    maxFPS: f64 = 0;
    minFPS: f64 = 10;

    private callbacks: Array<TickerCallback> = [];
    private onceFlags: Array<bool> = [];
    private static sharedTicker: Ticker? = null;

    static get shared(): Ticker {
        let existing = Ticker.sharedTicker;
        if (existing != null) return existing;
        let created = new Ticker();
        Ticker.sharedTicker = created;
        return created;
    }

    get FPS(): f64 {
        return this.elapsedMS > 0 ? 1000 / this.elapsedMS : 0;
    }

    get count(): i32 {
        return this.callbacks.length;
    }

    add(fn: TickerCallback): Ticker {
        this.callbacks.push(fn);
        this.onceFlags.push(false);
        return this;
    }

    addOnce(fn: TickerCallback): Ticker {
        this.callbacks.push(fn);
        this.onceFlags.push(true);
        return this;
    }

    remove(fn: TickerCallback): Ticker {
        let index = this.callbacks.indexOf(fn);
        if (index >= 0) {
            this.callbacks.splice(index, 1);
            this.onceFlags.splice(index, 1);
        }
        return this;
    }

    start(): void {
        this.started = true;
    }

    stop(): void {
        this.started = false;
    }

    destroy(): void {
        this.callbacks = [];
        this.onceFlags = [];
        this.started = false;
    }

    // Runs one frame of `seconds`; the host calls this.
    update(seconds: f64): void {
        if (!this.started) return;
        let elapsed = seconds * 1000;
        let longest = 1000 / this.minFPS;
        if (elapsed > longest) elapsed = longest;
        this.elapsedMS = elapsed;
        this.deltaMS = elapsed * this.speed;
        this.deltaTime = this.deltaMS * 60 / 1000;
        this.lastTime += elapsed;
        // A callback may add or remove callbacks while it runs.
        let list = this.callbacks.slice(0);
        let once = this.onceFlags.slice(0);
        for (let i = 0; i < list.length; i++) {
            if (once[i]) this.remove(list[i]);
            list[i](this);
        }
    }
}
