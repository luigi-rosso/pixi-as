import { setTimeout } from '../lib/pixi';

const waiting: Array<string> = [];

/**
* Throtle function calls to a minimum interval, in millisecons, using a name as reference for simplicity
* @param name The name in which the throle function will store timeouts
* @param interval The minimum interval between calls in milliseconds
* @param fn The throttled function
*/
export function throttle(name: string, interval: f64, fn: () => void): void {
    if (waiting.includes(name)) return;
    fn();
    waiting.push(name);
    setTimeout((): void => { waiting.splice(waiting.indexOf(name), 1); }, interval);
}
