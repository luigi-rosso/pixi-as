import { Context } from "rive/host";

// What the host script shares with every Pixi object.
export class Runtime {
    static context: Context? = null;
    static width: f64 = 800;
    static height: f64 = 600;
    static warned: Map<string, bool> = new Map<string, bool>();

    static log(message: string): void {
        let c = Runtime.context;
        if (c != null) c.log(message);
    }

    // Says once that a Pixi feature has no equivalent here yet.
    static unsupported(feature: string): void {
        if (Runtime.warned.has(feature)) return;
        Runtime.warned.set(feature, true);
        Runtime.log("pixi: " + feature + " is not supported and was skipped");
    }
}

// Promise.then for a callback that returns nothing.
export function then<T>(promise: Promise<T>, fn: (value: T) => void): void {
    promise.map<bool>((value) => {
        fn(value);
        return true;
    });
}
