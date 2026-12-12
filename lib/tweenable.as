// What a tween can read and write by name. A name the object does not
// have reads as NaN and is left alone.
export class Tweenable {
    getTween(name: string): f64 {
        return NaN;
    }

    setTween(name: string, value: f64): void {}
}
