// The browser's timers, run from the host's frame clock.

class Timer {
    id: f64 = 0;
    due: f64 = 0;
    every: f64 = -1;
    fn!: () => void;
}

export class Timers {
    static now: f64 = 0;
    static list: Array<Timer> = [];
    static frames: Array<(time: f64) => void> = [];
    static nextId: f64 = 1;

    static add(fn: () => void, delay: f64, every: f64): f64 {
        let id = Timers.nextId++;
        Timers.list.push({ id, due: Timers.now + delay, every, fn });
        return id;
    }

    static clear(id: f64): void {
        for (let i = 0; i < Timers.list.length; i++) {
            if (Timers.list[i].id == id) {
                Timers.list.splice(i, 1);
                return;
            }
        }
    }

    static update(seconds: f64): void {
        Timers.now += seconds * 1000;
        let frames = Timers.frames;
        Timers.frames = [];
        for (let i = 0; i < frames.length; i++) frames[i](Timers.now);
        let due = Timers.list.filter((timer) => timer.due <= Timers.now);
        for (let i = 0; i < due.length; i++) {
            let timer = due[i];
            if (timer.every < 0) {
                Timers.clear(timer.id);
            } else {
                // A long frame runs an interval once, not once a period missed.
                timer.due = Timers.now + timer.every;
            }
            timer.fn();
        }
    }
}

export function setTimeout(fn: () => void, delay: f64 = 0): f64 {
    return Timers.add(fn, delay, -1);
}

export function setInterval(fn: () => void, delay: f64 = 0): f64 {
    return Timers.add(fn, delay, Math.max(delay, 0));
}

export function clearTimeout(id: f64): void {
    Timers.clear(id);
}

export function clearInterval(id: f64): void {
    Timers.clear(id);
}

export function requestAnimationFrame(fn: (time: f64) => void): f64 {
    Timers.frames.push(fn);
    return 0;
}

export class Performance {
    now(): f64 { return Timers.now; }
}

export const performance: Performance = new Performance();
