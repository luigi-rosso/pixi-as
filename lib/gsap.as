import { Dict } from "./dict";
import { Tweenable } from "./tweenable";

// GSAP's tweens and timelines over anything `Tweenable`: display objects
// and points. Driven by the host frame, as GSAP's own ticker is.

const EASE_NONE = 0;
const EASE_POWER = 1;
const EASE_SINE = 2;
const EASE_EXPO = 3;
const EASE_CIRC = 4;
const EASE_BACK = 5;
const EASE_ELASTIC = 6;
const EASE_BOUNCE = 7;
const EASE_STEPS = 8;
const EASE_CUSTOM = 9;

const MODE_IN = 0;
const MODE_OUT = 1;
const MODE_IN_OUT = 2;

class Ease {
    family: i32 = EASE_NONE;
    mode: i32 = MODE_OUT;
    a: f64 = NaN;
    b: f64 = NaN;
    // A custom ease's curve as points, x rising from 0 to 1.
    xs: Array<f64> = [];
    ys: Array<f64> = [];

    at(p: f64): f64 {
        if (this.family == EASE_NONE || p <= 0 || p >= 1) return p <= 0 ? 0 : p >= 1 ? 1 : p;
        if (this.family == EASE_CUSTOM) return this.sample(p);
        if (this.family == EASE_STEPS) return Math.min(1, Math.floor(p * this.a + 1e-9) / this.a);
        if (this.mode == MODE_IN) return this.easeIn(p);
        if (this.mode == MODE_OUT) return 1 - this.easeIn(1 - p);
        return p < 0.5 ? this.easeIn(p * 2) / 2 : 1 - this.easeIn((1 - p) * 2) / 2;
    }

    private sample(p: f64): f64 {
        let low = 0;
        let high = this.xs.length - 1;
        while (high - low > 1) {
            let middle = (low + high) >> 1;
            if (this.xs[middle] <= p) low = middle;
            else high = middle;
        }
        let span = this.xs[high] - this.xs[low];
        let t = span > 0 ? (p - this.xs[low]) / span : 0;
        return this.ys[low] + (this.ys[high] - this.ys[low]) * t;
    }

    private easeIn(p: f64): f64 {
        let family = this.family;
        if (family == EASE_POWER) return Math.pow(p, this.a + 1);
        if (family == EASE_SINE) return 1 - Math.cos(p * Math.PI / 2);
        if (family == EASE_EXPO) return Math.pow(2, 10 * (p - 1)) * p + p * p * p * p * p * p * (1 - p);
        if (family == EASE_CIRC) return 1 - Math.sqrt(1 - p * p);
        return 1 - this.easeOut(1 - p);
    }

    // Back, elastic and bounce are defined by how they arrive.
    private easeOut(p: f64): f64 {
        if (this.family == EASE_BACK) {
            let overshoot = isNaN(this.a) ? 1.70158 : this.a;
            let q = p - 1;
            return q * q * ((overshoot + 1) * q + overshoot) + 1;
        }
        if (this.family == EASE_ELASTIC) {
            let amplitude = isNaN(this.a) ? 1 : this.a;
            let period = isNaN(this.b) ? (this.mode == MODE_IN_OUT ? 0.45 : 0.3) : this.b;
            let p1 = amplitude >= 1 ? amplitude : 1;
            let p2 = period / (amplitude < 1 ? amplitude : 1);
            let p3 = p2 / (Math.PI * 2) * Math.asin(1 / p1);
            return p1 * Math.pow(2, -10 * p) * Math.sin((p - p3) * (Math.PI * 2) / p2) + 1;
        }
        let n1 = 7.5625;
        let d1 = 2.75;
        if (p < 1 / d1) return n1 * p * p;
        if (p < 2 / d1) return n1 * (p - 1.5 / d1) * (p - 1.5 / d1) + 0.75;
        if (p < 2.5 / d1) return n1 * (p - 2.25 / d1) * (p - 2.25 / d1) + 0.9375;
        return n1 * (p - 2.625 / d1) * (p - 2.625 / d1) + 0.984375;
    }
}

const EASE_NAMES: Array<string> = ["none", "linear", "power0", "power1", "quad", "power2", "cubic", "power3", "quart",
    "power4", "quint", "strong", "sine", "expo", "circ", "back", "elastic", "bounce", "steps"];
const EASE_FAMILIES: Array<i32> = [EASE_NONE, EASE_NONE, EASE_NONE, EASE_POWER, EASE_POWER, EASE_POWER, EASE_POWER,
    EASE_POWER, EASE_POWER, EASE_POWER, EASE_POWER, EASE_POWER, EASE_SINE, EASE_EXPO, EASE_CIRC, EASE_BACK, EASE_ELASTIC,
    EASE_BOUNCE, EASE_STEPS];
const EASE_POWERS: Array<f64> = [0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 4, NaN, NaN, NaN, NaN, NaN, NaN, 1];

const easeCache: Map<string, Ease> = new Map<string, Ease>();

// 'power2.inOut', 'back.out(1.7)', 'elastic(1, 0.3)', 'steps(12)', 'none'.
function easeOf(name: string): Ease {
    if (easeCache.has(name)) return easeCache.get(name);
    let ease = new Ease();
    let text = name.trim();
    let open = text.indexOf("(");
    if (open >= 0) {
        let close = text.indexOf(")");
        let args = text.substring(open + 1, close < 0 ? text.length : close).split(",");
        if (args.length > 0 && args[0].trim().length > 0) ease.a = parseFloat(args[0].trim());
        if (args.length > 1) ease.b = parseFloat(args[1].trim());
        text = text.substring(0, open);
    }
    let dot = text.indexOf(".");
    let mode = dot < 0 ? "out" : text.substring(dot + 1).toLowerCase();
    let family = (dot < 0 ? text : text.substring(0, dot)).toLowerCase();
    let index = EASE_NAMES.indexOf(family);
    if (index >= 0) {
        ease.family = EASE_FAMILIES[index];
        if (!isNaN(EASE_POWERS[index]) && ease.family != EASE_STEPS) ease.a = EASE_POWERS[index];
        if (ease.family == EASE_STEPS && isNaN(ease.a)) ease.a = 1;
    }
    ease.mode = mode == "in" ? MODE_IN : mode == "inout" ? MODE_IN_OUT : MODE_OUT;
    easeCache.set(name, ease);
    return ease;
}

const CUSTOM_STEPS = 40;

function numbersIn(text: string): Array<f64> {
    let out: Array<f64> = [];
    let token = "";
    for (let i = 0; i <= text.length; i++) {
        let c = i < text.length ? text.charAt(i) : ",";
        let digit = (c >= "0" && c <= "9") || c == "." || c == "e" || (c == "-" && (token == "" || token.endsWith("e")));
        if (digit) {
            token += c;
            continue;
        }
        if (token != "") out.push(parseFloat(token));
        token = c == "-" ? "-" : "";
    }
    return out;
}

// GSAP's CustomEase: a curve drawn as an SVG path of cubic segments, or the four numbers of one cubic bezier.
export class CustomEase {
    static create(name: string, data: string): string {
        let n = numbersIn(data);
        if (n.length == 4) n = [0, 0, n[0], n[1], n[2], n[3], 1, 1];
        let ease = new Ease();
        ease.family = EASE_CUSTOM;
        for (let i = 2; i + 5 < n.length; i += 6) {
            let x0 = n[i - 2];
            let y0 = n[i - 1];
            for (let step = i == 2 ? 0 : 1; step <= CUSTOM_STEPS; step++) {
                let t = <f64>step / CUSTOM_STEPS;
                let u = 1 - t;
                ease.xs.push(u * u * u * x0 + 3 * u * u * t * n[i] + 3 * u * t * t * n[i + 2] + t * t * t * n[i + 4]);
                ease.ys.push(u * u * u * y0 + 3 * u * u * t * n[i + 1] + 3 * u * t * t * n[i + 3] + t * t * t * n[i + 5]);
            }
        }
        if (ease.xs.length < 2) ease.family = EASE_NONE;
        easeCache.set(name, ease);
        return name;
    }

    // The ease's name, or empty text when there is none by that name.
    static get(name: string): string {
        return easeCache.has(name) ? name : "";
    }
}

export class Physics2D {
    velocity: f64 = 0;
    angle: f64 = 0;
    gravity: f64 = 0;
    acceleration: f64 = 0;
    accelerationAngle: f64 = 90;
    each: Dict<(index: f64) => f64>? = null;

    resolve(index: f64): Physics2D {
        let each = this.each;
        if (each == null) return this;
        let own: Physics2D = {
            velocity: this.velocity,
            angle: this.angle,
            gravity: this.gravity,
            acceleration: this.acceleration,
            accelerationAngle: this.accelerationAngle,
        };
        let keys = each.keys();
        for (let i = 0; i < keys.length; i++) {
            let read = each[keys[i]];
            let value = read(index);
            if (keys[i] == "velocity") own.velocity = value;
            else if (keys[i] == "angle") own.angle = value;
            else if (keys[i] == "gravity") own.gravity = value;
            else if (keys[i] == "acceleration") own.acceleration = value;
            else if (keys[i] == "accelerationAngle") own.accelerationAngle = value;
        }
        return own;
    }
}

export class Keyframes {
    x: Array<f64>? = null;
    y: Array<f64>? = null;
    alpha: Array<f64>? = null;
    rotation: Array<f64>? = null;
    angle: Array<f64>? = null;
    scale: Array<f64>? = null;
    scaleX: Array<f64>? = null;
    scaleY: Array<f64>? = null;
    width: Array<f64>? = null;
    height: Array<f64>? = null;
    ease: string = "none";
    easeEach: string = "power1.inOut";

    collect(names: Array<string>, values: Array<Array<f64>>): void {
        addFrames(names, values, "x", this.x);
        addFrames(names, values, "y", this.y);
        addFrames(names, values, "alpha", this.alpha);
        addFrames(names, values, "rotation", this.rotation);
        addFrames(names, values, "angle", this.angle);
        addFrames(names, values, "scale", this.scale);
        addFrames(names, values, "scaleX", this.scaleX);
        addFrames(names, values, "scaleY", this.scaleY);
        addFrames(names, values, "width", this.width);
        addFrames(names, values, "height", this.height);
    }
}

function addFrames(names: Array<string>, values: Array<Array<f64>>, name: string, frames: Array<f64>?): void {
    if (frames == null || frames.length == 0) return;
    names.push(name);
    values.push(frames);
}

function addValue(names: Array<string>, values: Array<f64>, name: string, value: f64): void {
    if (isNaN(value)) return;
    names.push(name);
    values.push(value);
}

// A property a tween reaches through code, for objects that are not `Tweenable`.
export class TweenProp {
    read: () => f64;
    write: (value: f64) => void;
    to: f64;

    constructor(read: () => f64, write: (value: f64) => void, to: f64) {
        this.read = read;
        this.write = write;
        this.to = to;
    }
}

// Tweened through props alone, yet found by killTweensOf under the object it stands for.
class StandIn extends Tweenable {
    object: Tweenable;

    constructor(object: Tweenable) {
        super();
        this.object = object;
    }
}

export function standIn<T>(object: T): Tweenable {
    return new StandIn(changetype<Tweenable>(object));
}

// Holds the object the tween started on, as GSAP holds its target.
export function tweenProp<T>(object: T, read: (object: T) => f64, write: (object: T, value: f64) => void, to: f64): TweenProp {
    return new TweenProp((): f64 => read(object), (value: f64): void => { write(object, value); }, to);
}

export class TweenVars {
    // What to tween. NaN leaves a property alone.
    x: f64 = NaN;
    y: f64 = NaN;
    alpha: f64 = NaN;
    rotation: f64 = NaN;
    angle: f64 = NaN;
    scale: f64 = NaN;
    scaleX: f64 = NaN;
    scaleY: f64 = NaN;
    width: f64 = NaN;
    height: f64 = NaN;
    pivotX: f64 = NaN;
    pivotY: f64 = NaN;
    skewX: f64 = NaN;
    skewY: f64 = NaN;
    tint: f64 = NaN;
    zIndex: f64 = NaN;
    // Amounts added to where the target is, GSAP's '+=100'.
    by: Dict<f64>? = null;
    // Values worked out per target, GSAP's function values and 'random(a, b)'.
    each: Dict<(index: f64) => f64>? = null;
    keyframes: Keyframes? = null;
    physics2D: Physics2D? = null;
    props: Array<TweenProp> = [];

    duration: f64 = NaN;
    delay: f64 = 0;
    ease: string = "";
    repeat: f64 = 0;
    repeatDelay: f64 = 0;
    yoyo: bool = false;
    // Seconds between one target's start and the next, and where the wave
    // begins: 'start', 'end', 'center' or 'edges'.
    stagger: f64 = 0;
    // Seconds from the first target's start to the last's, in place of `stagger`.
    staggerAmount: f64 = NaN;
    staggerFrom: string = "start";
    // Repeats each target on its own instead of the whole wave.
    staggerRepeat: f64 = 0;
    staggerRepeatDelay: f64 = 0;
    staggerYoyo: bool = false;
    paused: bool = false;
    defaults: TweenVars? = null;
    onStart: (() => void)? = null;
    onUpdate: (() => void)? = null;
    onRepeat: (() => void)? = null;
    onComplete: (() => void)? = null;

    collect(names: Array<string>, values: Array<f64>): void {
        addValue(names, values, "x", this.x);
        addValue(names, values, "y", this.y);
        addValue(names, values, "alpha", this.alpha);
        addValue(names, values, "rotation", this.rotation);
        addValue(names, values, "angle", this.angle);
        addValue(names, values, "scale", this.scale);
        addValue(names, values, "scaleX", this.scaleX);
        addValue(names, values, "scaleY", this.scaleY);
        addValue(names, values, "width", this.width);
        addValue(names, values, "height", this.height);
        addValue(names, values, "pivotX", this.pivotX);
        addValue(names, values, "pivotY", this.pivotY);
        addValue(names, values, "skewX", this.skewX);
        addValue(names, values, "skewY", this.skewY);
        addValue(names, values, "tint", this.tint);
        addValue(names, values, "zIndex", this.zIndex);
    }
}

function mixColor(from: f64, to: f64, t: f64): f64 {
    let a = <u32>from;
    let b = <u32>to;
    let r = Math.round(<f64>((a >> 16) & 255) + (<f64>((b >> 16) & 255) - <f64>((a >> 16) & 255)) * t);
    let g = Math.round(<f64>((a >> 8) & 255) + (<f64>((b >> 8) & 255) - <f64>((a >> 8) & 255)) * t);
    let bl = Math.round(<f64>(a & 255) + (<f64>(b & 255) - <f64>(a & 255)) * t);
    return r * 65536 + g * 256 + bl;
}

function targetsOf<T>(targets: T): Array<Tweenable> {
    if (isArray<T>()) return changetype<Array<Tweenable>>(targets).slice(0);
    return [changetype<Tweenable>(targets)];
}

class Phase {
    progress: f64 = 0;
    // Seconds into the current repeat, never run backwards by a yoyo.
    elapsed: f64 = 0;
    iteration: f64 = 0;

    set(time: f64, duration: f64, repeat: f64, repeatDelay: f64, yoyo: bool): Phase {
        let cycle = duration + repeatDelay;
        let iteration = cycle > 0 ? Math.floor(time / cycle) : 0;
        if (repeat >= 0 && iteration > repeat) iteration = repeat;
        let local = Math.min(duration, time - iteration * cycle);
        this.elapsed = local;
        this.iteration = iteration;
        let progress = duration > 0 ? local / duration : 1;
        this.progress = yoyo && iteration % 2 == 1 ? 1 - progress : progress;
        return this;
    }
}

const phase: Phase = new Phase();
const targetPhase: Phase = new Phase();

export class Animation {
    protected length: f64 = 0;
    repeat: f64 = 0;
    repeatDelay: f64 = 0;
    yoyo: bool = false;
    paused: bool = false;
    startTime: f64 = 0;
    timeline: Timeline? = null;
    onStart: (() => void)? = null;
    onUpdate: (() => void)? = null;
    onRepeat: (() => void)? = null;
    onComplete: (() => void)? = null;
    // Seconds since it started; negative while a delay runs.
    protected playhead: f64 = 0;
    protected rate: f64 = 1;
    protected killed: bool = false;
    protected clock: f64 = 0;
    private last: f64 = -1;
    private lastIteration: f64 = 0;
    private settled: Promise<void>? = null;
    private afterwards: (() => void)? = null;

    protected configure(vars: TweenVars, defaults: TweenVars?): void {
        let duration = vars.duration;
        if (isNaN(duration) && defaults != null) duration = defaults.duration;
        this.length = isNaN(duration) ? 0.5 : duration;
        this.repeat = vars.repeat;
        this.repeatDelay = vars.repeatDelay;
        this.yoyo = vars.yoyo;
        this.paused = vars.paused;
        this.onStart = vars.onStart;
        this.onUpdate = vars.onUpdate;
        this.onRepeat = vars.onRepeat;
        this.onComplete = vars.onComplete;
    }

    // How long one repeat lasts, which a tween with staggered targets stretches.
    protected span(): f64 {
        return this.length;
    }

    duration(): f64 {
        return this.span();
    }

    totalDuration(): f64 {
        if (this.repeat < 0) return Infinity;
        return this.span() * (this.repeat + 1) + this.repeatDelay * this.repeat;
    }

    protected apply(progress: f64, elapsed: f64): void {}

    render(time: f64): void {
        let last = this.last;
        this.last = time;
        if (time < 0) {
            // A timeline running backwards past the start puts it back there.
            if (last >= 0) this.apply(0, 0);
            return;
        }
        let total = this.totalDuration();
        let done = time >= total;
        if (done && last >= total) return;
        this.clock = done ? total : time;
        phase.set(this.clock, this.span(), this.repeat, this.repeatDelay, this.yoyo);
        let iteration = phase.iteration;
        if (last < 0) {
            let started = this.onStart;
            if (started != null) started();
        } else if (iteration != this.lastIteration) {
            let repeated = this.onRepeat;
            if (repeated != null) repeated();
        }
        this.lastIteration = iteration;
        this.apply(phase.progress, phase.elapsed);
        let updated = this.onUpdate;
        if (updated != null) updated();
        if (done) {
            let completed = this.onComplete;
            if (completed != null) completed();
            let after = this.afterwards;
            this.afterwards = null;
            if (after != null) after();
            this.settle();
        }
    }

    // Lets go of whatever awaits this, which a kill alone leaves waiting as GSAP does.
    settle(): void {
        let settled = this.settled;
        this.settled = null;
        if (settled != null) settled.resolve();
    }

    // What `await tween` waits on in GSAP.
    finished(): Promise<void> {
        if (this.settled == null) this.settled = new Promise<void>();
        return this.settled!;
    }

    // GSAP keeps one callback, which the next call replaces.
    then(done: () => void): Animation {
        if (this.last >= this.totalDuration()) done();
        else this.afterwards = done;
        return this;
    }

    // Moves a root animation on by a frame; false once it has finished.
    step(seconds: f64): bool {
        if (this.killed) return false;
        if (this.paused) return true;
        this.playhead += seconds * this.rate;
        this.render(this.playhead);
        return this.playhead < this.totalDuration();
    }

    kill(): Animation {
        this.killed = true;
        let parent = this.timeline;
        if (parent != null) parent.remove(this);
        return this;
    }

    pause(): Animation {
        this.paused = true;
        return this;
    }

    play(from: f64 = NaN): Animation {
        if (!isNaN(from)) this.seek(from);
        this.paused = false;
        Tweens.revive(this);
        return this;
    }

    resume(): Animation {
        return this.play();
    }

    restart(): Animation {
        this.playhead = 0;
        this.last = -1;
        return this.play();
    }

    seek(time: f64): Animation {
        this.playhead = time;
        this.render(time);
        return this;
    }

    time(): f64 {
        return Math.max(0, this.playhead);
    }

    progress(value: f64 = NaN): f64 {
        let total = this.totalDuration();
        if (!isNaN(value) && total < Infinity) this.seek(value * total);
        return total > 0 && total < Infinity ? Math.min(1, this.time() / total) : 0;
    }

    totalProgress(value: f64 = NaN): f64 {
        return this.progress(value);
    }

    timeScale(value: f64 = NaN): f64 {
        if (!isNaN(value)) this.rate = value;
        return this.rate;
    }

    isActive(): bool {
        return !this.killed && !this.paused && this.playhead >= 0 && this.playhead < this.totalDuration();
    }

    wait(delay: f64): void {
        this.playhead = -delay;
    }

    get isKilled(): bool {
        return this.killed;
    }

    hasTarget(target: Tweenable): bool {
        return false;
    }
}

const KIND_TO = 0;
const KIND_FROM = 1;
const KIND_FROM_TO = 2;

class TargetState {
    target: Tweenable;
    index: i32;
    ready: bool = false;
    names: Array<string> = [];
    from: Array<f64> = [];
    to: Array<f64> = [];
    frameNames: Array<string> = [];
    frames: Array<Array<f64>> = [];
    startX: f64 = 0;
    startY: f64 = 0;
    physics: Physics2D? = null;
    propFrom: Array<f64> = [];
    propTo: Array<f64> = [];
    offset: f64 = 0;

    constructor(target: Tweenable, index: i32) {
        this.target = target;
        this.index = index;
    }
}

export class Tween extends Animation {
    override play(from: f64 = NaN): Tween {
        super.play(from);
        return this;
    }

    private states: Array<TargetState> = [];
    private vars: TweenVars;
    private fromVars: TweenVars? = null;
    private kind: i32 = KIND_TO;
    private easing: Ease;
    private frameEase: Ease = easeOf("none");
    private eachEase: Ease = easeOf("power1.inOut");
    private spread: f64 = 0;
    private separate: bool = false;

    constructor(targets: Array<Tweenable>, vars: TweenVars, kind: i32, fromVars: TweenVars?, defaults: TweenVars?) {
        super();
        this.vars = vars;
        this.kind = kind;
        this.fromVars = fromVars;
        this.configure(vars, defaults);
        let ease = vars.ease;
        if (ease == "" && defaults != null) ease = defaults.ease;
        this.easing = easeOf(ease == "" ? "power1.out" : ease);
        let keyframes = vars.keyframes;
        if (keyframes != null) {
            this.frameEase = easeOf(keyframes.ease);
            this.eachEase = easeOf(keyframes.easeEach);
        }
        this.separate = vars.staggerRepeat != 0;
        let count = targets.length;
        let middle = <f64>(count - 1) / 2;
        let from = vars.stagger < 0 ? "end" : vars.staggerFrom;
        let most: f64 = 0;
        for (let i = 0; i < count; i++) {
            let state = new TargetState(targets[i], i);
            state.offset = from == "end" ? <f64>(count - 1 - i) : from == "center" ? Math.abs(<f64>i - middle)
                : from == "edges" ? middle - Math.abs(<f64>i - middle) : <f64>i;
            most = Math.max(most, state.offset);
            this.states.push(state);
        }
        let each = isNaN(vars.staggerAmount) ? Math.abs(vars.stagger) : most > 0 ? vars.staggerAmount / most : 0;
        for (let i = 0; i < count; i++) this.states[i].offset *= each;
        this.spread = most * each;
        // A tween from somewhere shows that place at once, as GSAP's does.
        if (kind != KIND_TO) {
            for (let i = 0; i < this.states.length; i++) {
                this.prepare(this.states[i]);
                this.draw(this.states[i], 0, 0);
            }
        }
    }

    get targets(): Array<Tweenable> {
        let out: Array<Tweenable> = [];
        for (let i = 0; i < this.states.length; i++) out.push(this.states[i].target);
        return out;
    }

    protected override span(): f64 {
        if (!this.separate) return this.length + this.spread;
        let repeat = this.vars.staggerRepeat;
        if (repeat < 0) return Infinity;
        return this.spread + this.length * (repeat + 1) + this.vars.staggerRepeatDelay * repeat;
    }

    private prepare(state: TargetState): void {
        if (state.ready) return;
        state.ready = true;
        let target = state.target;
        let names: Array<string> = [];
        let values: Array<f64> = [];
        this.vars.collect(names, values);
        let each = this.vars.each;
        if (each != null) {
            let keys = each.keys();
            for (let i = 0; i < keys.length; i++) {
                names.push(keys[i]);
                let value = each[keys[i]];
                values.push(value(<f64>state.index));
            }
        }
        let by = this.vars.by;
        if (by != null) {
            let keys = by.keys();
            for (let i = 0; i < keys.length; i++) {
                names.push(keys[i]);
                values.push(target.getTween(keys[i]) + by[keys[i]]);
            }
        }
        let starts: Array<string> = [];
        let startValues: Array<f64> = [];
        let fromVars = this.fromVars;
        if (fromVars != null) fromVars.collect(starts, startValues);
        for (let i = 0; i < names.length; i++) {
            let current = target.getTween(names[i]);
            if (isNaN(current)) continue;
            let from = current;
            let to = values[i];
            if (this.kind == KIND_FROM) {
                from = values[i];
                to = current;
            } else if (this.kind == KIND_FROM_TO) {
                let at = starts.indexOf(names[i]);
                if (at >= 0) from = startValues[at];
            }
            state.names.push(names[i]);
            state.from.push(from);
            state.to.push(to);
        }
        let props = this.vars.props;
        for (let i = 0; i < props.length; i++) {
            let current = props[i].read();
            let back = this.kind == KIND_FROM;
            state.propFrom.push(back ? props[i].to : current);
            state.propTo.push(back ? current : props[i].to);
        }
        let keyframes = this.vars.keyframes;
        if (keyframes != null) keyframes.collect(state.frameNames, state.frames);
        let physics = this.vars.physics2D;
        if (physics != null) {
            state.physics = physics.resolve(<f64>state.index);
            state.startX = target.getTween("x");
            state.startY = target.getTween("y");
        }
    }

    private draw(state: TargetState, progress: f64, elapsed: f64): void {
        let target = state.target;
        let eased = this.easing.at(progress);
        for (let i = 0; i < state.names.length; i++) {
            let name = state.names[i];
            let value = name == "tint" ? mixColor(state.from[i], state.to[i], eased)
                : state.from[i] + (state.to[i] - state.from[i]) * eased;
            target.setTween(name, value);
        }
        for (let i = 0; i < state.propFrom.length; i++) {
            this.vars.props[i].write(state.propFrom[i] + (state.propTo[i] - state.propFrom[i]) * eased);
        }
        if (state.frames.length > 0) {
            let across = this.frameEase.at(progress);
            for (let i = 0; i < state.frames.length; i++) {
                let frames = state.frames[i];
                let segments = frames.length - 1;
                if (segments < 1) {
                    target.setTween(state.frameNames[i], frames[0]);
                    continue;
                }
                let at = Math.min(<f64>segments - 1, Math.floor(across * <f64>segments));
                let index = <i32>at;
                let local = this.eachEase.at(across * <f64>segments - at);
                target.setTween(state.frameNames[i], frames[index] + (frames[index + 1] - frames[index]) * local);
            }
        }
        let physics = state.physics;
        if (physics != null) {
            let launch = physics.angle * Math.PI / 180;
            let push = physics.accelerationAngle * Math.PI / 180;
            let ax = Math.cos(push) * physics.acceleration;
            let ay = Math.sin(push) * physics.acceleration + physics.gravity;
            let t = elapsed;
            target.setTween("x", state.startX + Math.cos(launch) * physics.velocity * t + 0.5 * ax * t * t);
            target.setTween("y", state.startY + Math.sin(launch) * physics.velocity * t + 0.5 * ay * t * t);
        }
    }

    protected override apply(progress: f64, elapsed: f64): void {
        let vars = this.vars;
        // Each target runs the same tween its offset after the first.
        let time = this.separate ? this.clock : progress * this.span();
        for (let i = 0; i < this.states.length; i++) {
            let state = this.states[i];
            let own = Math.max(0, time - state.offset);
            this.prepare(state);
            if (this.separate) {
                targetPhase.set(own, this.length, vars.staggerRepeat, vars.staggerRepeatDelay, vars.staggerYoyo);
                this.draw(state, targetPhase.progress, targetPhase.elapsed);
            } else {
                own = Math.min(this.length, own);
                this.draw(state, this.length > 0 ? own / this.length : 1, own);
            }
        }
    }

    override hasTarget(target: Tweenable): bool {
        for (let i = 0; i < this.states.length; i++) {
            let own = this.states[i].target;
            if (own == target) return true;
            if (own instanceof StandIn && changetype<StandIn>(own).object == target) return true;
        }
        return false;
    }
}

// How long a child holds its timeline open: one pass when it repeats forever.
function finite(child: Animation): f64 {
    let total = child.totalDuration();
    if (total < Infinity) return total;
    let once = child.duration();
    return once < Infinity ? once : 0;
}

export class Timeline extends Animation {
    override play(from: f64 = NaN): Timeline {
        super.play(from);
        return this;
    }

    private children: Array<Animation> = [];
    private labels: Map<string, f64> = new Map<string, f64>();
    private defaults: TweenVars? = null;
    private lastEnd: f64 = 0;
    private lastStart: f64 = 0;
    private drawn: f64 = 0;

    constructor(vars: TweenVars? = null) {
        super();
        if (vars != null) {
            this.configure(vars, null);
            this.defaults = vars.defaults;
        }
        this.length = 0;
    }

    private end(): f64 {
        let end: f64 = 0;
        for (let i = 0; i < this.children.length; i++) {
            let child = this.children[i];
            end = Math.max(end, child.startTime + finite(child));
        }
        return end;
    }

    // '' is the end, '2' a time, '+=1' and '-=1' from the end, '<' and '>'
    // the last child's start and end, each with an optional offset, or a label.
    private place(position: string): f64 {
        let text = position.trim();
        if (text == "") return this.end();
        let first = text.charAt(0);
        if (first == "<" || first == ">") {
            let base = first == "<" ? this.lastStart : this.lastEnd;
            let rest = text.substring(1).replace("=", "");
            return Math.max(0, base + (rest == "" ? 0 : parseFloat(rest)));
        }
        let relative = text.indexOf("=");
        if (relative > 0) {
            let sign: f64 = text.charAt(relative - 1) == "-" ? -1 : 1;
            let label = text.substring(0, relative - 1);
            let base = label == "" ? this.end() : this.labels.has(label) ? this.labels.get(label) : this.end();
            return Math.max(0, base + sign * parseFloat(text.substring(relative + 1)));
        }
        if (this.labels.has(text)) return this.labels.get(text);
        let time = parseFloat(text);
        if (!isNaN(time)) return time;
        let end = this.end();
        this.labels.set(text, end);
        return end;
    }

    add(child: Animation, position: string = ""): Timeline {
        Tweens.release(child);
        let old = child.timeline;
        if (old != null) old.remove(child);
        child.timeline = this;
        child.startTime = this.place(position);
        this.children.push(child);
        this.lastStart = child.startTime;
        this.lastEnd = child.startTime + finite(child);
        this.length = this.end();
        Tweens.revive(this);
        return this;
    }

    remove(child: Animation): Timeline {
        let index = this.children.indexOf(child);
        if (index >= 0) this.children.splice(index, 1);
        child.timeline = null;
        return this;
    }

    private tween<T>(targets: T, vars: TweenVars, kind: i32, fromVars: TweenVars?, position: string): Timeline {
        let child = new Tween(targetsOf<T>(targets), vars, kind, fromVars, this.defaults);
        let start = this.place(position) + vars.delay;
        return this.add(child, start.toString());
    }

    to<T>(targets: T, vars: TweenVars, position: string = ""): Timeline {
        return this.tween<T>(targets, vars, KIND_TO, null, position);
    }

    from<T>(targets: T, vars: TweenVars, position: string = ""): Timeline {
        return this.tween<T>(targets, vars, KIND_FROM, null, position);
    }

    fromTo<T>(targets: T, fromVars: TweenVars, toVars: TweenVars, position: string = ""): Timeline {
        return this.tween<T>(targets, toVars, KIND_FROM_TO, fromVars, position);
    }

    set<T>(targets: T, vars: TweenVars, position: string = ""): Timeline {
        vars.duration = 0;
        return this.tween<T>(targets, vars, KIND_TO, null, position);
    }

    call(callback: () => void, position: string = ""): Timeline {
        return this.add(new Tween([], { duration: 0, onStart: callback }, KIND_TO, null, null), position);
    }

    addLabel(label: string, position: string = ""): Timeline {
        this.labels.set(label, this.place(position));
        return this;
    }

    // A timeline with nothing on it yet waits for its first child.
    override step(seconds: f64): bool {
        return this.children.length == 0 ? !this.killed : super.step(seconds);
    }

    protected override apply(progress: f64, elapsed: f64): void {
        let time = progress * this.length;
        let forward = time >= this.drawn;
        this.drawn = time;
        let count = this.children.length;
        // Backwards, later children give way to earlier ones.
        for (let i = 0; i < count; i++) {
            let child = this.children[forward ? i : count - 1 - i];
            child.render(time - child.startTime);
        }
    }
}

export class Tweens {
    private static active: Array<Animation> = [];

    static add(animation: Animation, delay: f64): void {
        animation.wait(delay);
        Tweens.active.push(animation);
    }

    static release(animation: Animation): void {
        let index = Tweens.active.indexOf(animation);
        if (index >= 0) Tweens.active.splice(index, 1);
    }

    static revive(animation: Animation): void {
        if (animation.timeline != null || animation.isKilled) return;
        if (Tweens.active.indexOf(animation) < 0) Tweens.active.push(animation);
    }

    static update(seconds: f64): void {
        let list = Tweens.active.slice(0);
        for (let i = 0; i < list.length; i++) {
            if (!list[i].step(seconds)) Tweens.release(list[i]);
        }
    }

    static of(target: Tweenable): Array<Animation> {
        let out: Array<Animation> = [];
        for (let i = 0; i < Tweens.active.length; i++) {
            if (Tweens.active[i].hasTarget(target)) out.push(Tweens.active[i]);
        }
        return out;
    }

    static killOf(target: Tweenable): void {
        let list = Tweens.active.slice(0);
        for (let i = 0; i < list.length; i++) {
            let animation = list[i];
            if (animation.hasTarget(target)) animation.kill();
        }
    }
}

export class GsapUtils {
    random(min: f64, max: f64, snap: f64 = 0): f64 {
        let value = min + Math.random() * (max - min);
        return snap > 0 ? Math.round(value / snap) * snap : value;
    }

    // GSAP's random(array).
    pick<T>(list: Array<T>): T {
        return list[<i32>Math.floor(Math.random() * <f64>list.length)];
    }

    clamp(min: f64, max: f64, value: f64): f64 {
        return Math.min(max, Math.max(min, value));
    }

    mapRange(inMin: f64, inMax: f64, outMin: f64, outMax: f64, value: f64): f64 {
        return outMin + (value - inMin) / (inMax - inMin) * (outMax - outMin);
    }

    interpolate(start: f64, end: f64, progress: f64): f64 {
        return start + (end - start) * progress;
    }

    snap(increment: f64, value: f64): f64 {
        return Math.round(value / increment) * increment;
    }

    wrap(min: f64, max: f64, value: f64): f64 {
        let range = max - min;
        return range == 0 ? min : ((value - min) % range + range) % range + min;
    }

    normalize(min: f64, max: f64, value: f64): f64 {
        return (value - min) / (max - min);
    }
}

export class Gsap {
    utils: GsapUtils = new GsapUtils();
    private fallback: TweenVars? = null;

    private start<T>(targets: T, vars: TweenVars, kind: i32, fromVars: TweenVars?): Tween {
        let tween = new Tween(targetsOf<T>(targets), vars, kind, fromVars, this.fallback);
        Tweens.add(tween, vars.delay);
        return tween;
    }

    to<T>(targets: T, vars: TweenVars): Tween {
        return this.start<T>(targets, vars, KIND_TO, null);
    }

    from<T>(targets: T, vars: TweenVars): Tween {
        return this.start<T>(targets, vars, KIND_FROM, null);
    }

    fromTo<T>(targets: T, fromVars: TweenVars, toVars: TweenVars): Tween {
        return this.start<T>(targets, toVars, KIND_FROM_TO, fromVars);
    }

    set<T>(targets: T, vars: TweenVars): Tween {
        vars.duration = 0;
        let tween = new Tween(targetsOf<T>(targets), vars, KIND_TO, null, null);
        tween.render(0);
        return tween;
    }

    timeline(vars: TweenVars? = null): Timeline {
        let timeline = new Timeline(vars);
        Tweens.add(timeline, vars != null ? vars.delay : 0);
        return timeline;
    }

    getProperty<T>(target: T, name: string): f64 {
        return changetype<Tweenable>(target).getTween(name);
    }

    quickTo<T>(target: T, name: string, vars: TweenVars): (value: f64) => void {
        let subject = changetype<Tweenable>(target);
        let running = new QuickTween();
        return (value: f64) => {
            let old = running.tween;
            if (old != null) old.kill();
            let next: TweenVars = { duration: vars.duration, ease: vars.ease, by: new Dict<f64>() };
            next.by![name] = value - subject.getTween(name);
            running.tween = this.to(subject, next);
        };
    }

    delayedCall(delay: f64, callback: () => void): Tween {
        return this.to<Array<Tweenable>>([], { duration: 0, delay, onStart: callback });
    }

    getTweensOf<T>(targets: T): Array<Animation> {
        let list = targetsOf<T>(targets);
        let out: Array<Animation> = [];
        for (let i = 0; i < list.length; i++) out = out.concat(Tweens.of(list[i]));
        return out;
    }

    killTweensOf<T>(targets: T): void {
        let list = targetsOf<T>(targets);
        for (let i = 0; i < list.length; i++) Tweens.killOf(list[i]);
    }

    defaults(vars: TweenVars): void {
        this.fallback = vars;
    }
}

class QuickTween {
    tween: Tween? = null;
}

export const gsap: Gsap = new Gsap();
