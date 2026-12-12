import { Audio, AudioSound, AudioSource } from "rive/audio";
import { Dict } from "./dict";
import { Runtime } from "./runtime";
import { Assets } from "./texture";
import { Tweenable } from "./tweenable";

export type CompleteCallback = (sound: Sound) => void;
export type LoadedCallback = (error: string?, sound: Sound) => void;

// Seconds before a loop's pass ends that the next one is scheduled.
const LOOP_LEAD: f64 = 0.1;

export class SoundOptions {
    url: string = "";
    autoPlay: bool = false;
    // Sounds ship in the file, so every one is preloaded.
    preload: bool = false;
    singleInstance: bool = false;
    volume: f64 = 1;
    speed: f64 = 1;
    loop: bool = false;
    complete: CompleteCallback? = null;
    loaded: LoadedCallback? = null;
}

export class PlayOptions {
    start: f64 = 0;
    // NaN plays to the end of the sound.
    end: f64 = NaN;
    speed: f64 = 1;
    loop: bool = false;
    volume: f64 = 1;
    muted: bool = false;
    singleInstance: bool = false;
    complete: CompleteCallback? = null;

    // { ...base, ...over }: what `over` sets wins.
    static merge(base: PlayOptions, over: PlayOptions?): PlayOptions {
        if (over == null) return base;
        if (over.start != 0) base.start = over.start;
        if (!isNaN(over.end)) base.end = over.end;
        if (over.speed != 1) base.speed = over.speed;
        if (over.loop) base.loop = true;
        if (over.volume != 1) base.volume = over.volume;
        if (over.muted) base.muted = true;
        if (over.singleInstance) base.singleInstance = true;
        if (over.complete != null) base.complete = over.complete;
        return base;
    }
}

function audioAsset(url: string): AudioSource? {
    let context = Runtime.context;
    return context != null ? context.audio(Assets.nameOf(url)) : null;
}

function silence(pass: AudioSound): void {
    pass.stop();
    pass.release();
}

function refreshAll(instances: Array<IMediaInstance>): void {
    // A pause listener may stop instances while this runs.
    let list = instances.slice(0);
    for (let i = 0; i < list.length; i++) list[i].refresh();
}

class Listener {
    event: string = "";
    once: bool = false;
    fn!: () => void;
}

// What a sound and each of its instances carry. Tweenable so a tween can
// hold one as its target, for killTweensOf.
class SoundControls extends Tweenable {
    protected volumeValue: f64 = 1;
    protected mutedValue: bool = false;
    protected pausedValue: bool = false;

    get volume(): f64 { return this.volumeValue; }
    set volume(value: f64) {
        this.volumeValue = value;
        this.refresh();
    }

    get muted(): bool { return this.mutedValue; }
    set muted(value: bool) {
        this.mutedValue = value;
        this.refresh();
    }

    get paused(): bool { return this.pausedValue; }
    set paused(value: bool) {
        this.pausedValue = value;
        this.refresh();
    }

    refresh(): void {}
}

class SoundContext {
    volume: f64 = 1;
    speed: f64 = 1;
    muted: bool = false;
    paused: bool = false;
    instances: Array<IMediaInstance> = [];
    loading: Array<Sound> = [];

    refresh(): void {
        refreshAll(this.instances);
    }

    // Loops and ends what is playing; the host calls this each frame.
    update(): void {
        let loading = this.loading;
        this.loading = [];
        for (let i = 0; i < loading.length; i++) loading[i].load();
        let playing = this.instances.slice(0);
        for (let i = 0; i < playing.length; i++) playing[i].update();
    }
}

export class IMediaInstance extends SoundControls {
    private static count: i32 = 0;

    id: i32 = IMediaInstance.count++;
    loop: bool;
    speed: f64;
    private parent: Sound;
    private start: f64;
    private end: f64;
    private complete: CompleteCallback?;
    private held: bool = false;
    private retried: bool = false;
    // What is playing, then a loop's next pass scheduled to start as it ends.
    private passes: Array<AudioSound> = [];
    private listeners: Array<Listener> = [];

    constructor(parent: Sound, options: PlayOptions) {
        super();
        this.parent = parent;
        this.loop = options.loop;
        this.speed = options.speed;
        this.start = options.start;
        this.end = options.end;
        this.complete = options.complete != null ? options.complete : parent.options.complete;
        this.volumeValue = options.volume;
        this.mutedValue = options.muted;
        parent.instances.push(this);
        sound.context.instances.push(this);
        this.begin(-1);
        this.refresh();
    }

    get progress(): f64 {
        return this.passes.length > 0 ? this.passes[0].time() / this.parent.duration : 1;
    }

    // Starts a pass at an engine time, or now when the time is negative.
    private begin(at: f64): void {
        let source = this.parent.source;
        if (source == null) return;
        if (this.speed * this.parent.speed * sound.context.speed != 1) Runtime.unsupported("sound speed");
        let pass = at < 0 ? Audio.play(source) : Audio.playAtTime(source, at);
        if (pass == null) return;
        if (this.start > 0) pass.seek(this.start);
        pass.volume = this.gain;
        this.passes.push(pass);
    }

    private get gain(): f64 {
        let context = sound.context;
        if (this.mutedValue || this.parent.muted || context.muted) return 0;
        return this.volumeValue * this.parent.volume * context.volume;
    }

    override refresh(): void {
        let gain = this.gain;
        for (let i = 0; i < this.passes.length; i++) this.passes[i].volume = gain;
        let held = this.pausedValue || this.parent.paused || sound.context.paused;
        if (held == this.held) return;
        this.held = held;
        // A scheduled pass would start while this one is held.
        if (this.passes.length > 1) silence(this.passes.pop());
        if (this.passes.length > 0) {
            if (held) this.passes[0].pause(); else this.passes[0].resume();
        }
        this.emit(held ? "paused" : "resumed");
        this.emit("pause");
    }

    update(): void {
        if (this.held) return;
        let looping = this.loop || this.parent.loop;
        if (this.passes.length == 0) {
            // The host has no audio engine before its first frame; a loop keeps waiting for one.
            if (looping || !this.retried) this.begin(-1); else this.finish("end");
            this.retried = true;
            return;
        }
        let pass = this.passes[0];
        let position = pass.time();
        let end = isNaN(this.end) ? this.parent.duration : this.end;
        if (looping && this.passes.length == 1 && end - position < LOOP_LEAD) {
            this.begin(Audio.time() + end - position);
        } else if (!looping && this.passes.length > 1) {
            silence(this.passes.pop());
        }
        this.emit("progress");
        if (!pass.completed() && position < end) return;
        if (looping) silence(this.passes.shift()); else this.finish("end");
    }

    stop(): void {
        this.finish("stop");
    }

    private finish(event: string): void {
        let playing = sound.context.instances;
        let index = playing.indexOf(this);
        if (index < 0) return;
        playing.splice(index, 1);
        let siblings = this.parent.instances;
        siblings.splice(siblings.indexOf(this), 1);
        let complete = this.complete;
        if (event == "end" && complete != null) complete(this.parent);
        this.emit(event);
        this.listeners = [];
        while (this.passes.length > 0) silence(this.passes.pop());
    }

    on(event: string, fn: () => void): IMediaInstance {
        this.listeners.push({ event, fn });
        return this;
    }

    once(event: string, fn: () => void): IMediaInstance {
        this.listeners.push({ event, fn, once: true });
        return this;
    }

    off(event: string, fn: (() => void)? = null): IMediaInstance {
        this.listeners = this.listeners.filter((entry) => entry.event != event || (fn != null && entry.fn != fn));
        return this;
    }

    private emit(event: string): void {
        if (this.listeners.length == 0) return;
        let heard = this.listeners.filter((entry) => entry.event == event);
        this.listeners = this.listeners.filter((entry) => entry.event != event || !entry.once);
        for (let i = 0; i < heard.length; i++) heard[i].fn();
    }
}

export class Sound extends SoundControls {
    url: string;
    options: SoundOptions;
    singleInstance: bool;
    loop: bool;
    speed: f64;
    instances: Array<IMediaInstance> = [];
    private asset: AudioSource? = null;
    private missing: bool = false;

    constructor(options: SoundOptions) {
        super();
        this.options = options;
        this.url = options.url;
        this.singleInstance = options.singleInstance;
        this.loop = options.loop;
        this.speed = options.speed;
        this.volumeValue = options.volume;
        if (options.loaded != null || options.autoPlay) sound.context.loading.push(this);
    }

    // Takes a file name, a list of them, options or a sound.
    static from<T = SoundOptions?>(source: T): Sound {
        if (isString<T>()) {
            return new Sound({ url: <string>source });
        } else if (isArray<T>()) {
            return new Sound({ url: (source as Array<string>)[0] });
        } else if (source instanceof Sound) {
            return source as Sound;
        }
        return new Sound(source as SoundOptions);
    }

    get source(): AudioSource? {
        if (this.asset == null && !this.missing && Runtime.context != null) {
            this.asset = audioAsset(this.url);
            this.missing = this.asset == null;
            if (this.missing) {
                Runtime.log("pixi: no audio asset named '" + Assets.nameOf(this.url) + "' for " + this.url
                    + "; Rive plays wav, mp3 and flac files");
            }
        }
        return this.asset;
    }

    get isLoaded(): bool { return this.source != null; }
    get isPlayable(): bool { return this.isLoaded; }
    get isPlaying(): bool { return !this.pausedValue && this.instances.length > 0; }

    get duration(): f64 {
        let source = this.source;
        return source != null ? source.duration : NaN;
    }

    override refresh(): void {
        refreshAll(this.instances);
    }

    // Reports the load a frame later, once the host can look assets up.
    load(): void {
        let loaded = this.options.loaded;
        if (loaded != null) loaded(this.isLoaded ? null : "no audio asset for " + this.url, this);
        if (this.options.autoPlay) this.play();
    }

    play(options: PlayOptions? = null): IMediaInstance {
        let chosen = options != null ? options : new PlayOptions();
        if (this.singleInstance || chosen.singleInstance) this.stop();
        return new IMediaInstance(this, chosen);
    }

    stop(): Sound {
        let playing = this.instances.slice(0);
        for (let i = 0; i < playing.length; i++) playing[i].stop();
        return this;
    }

    pause(): Sound {
        this.paused = true;
        return this;
    }

    resume(): Sound {
        this.paused = false;
        return this;
    }

    destroy(): void {
        this.stop();
    }
}

export class SoundLibrary {
    context: SoundContext = new SoundContext();
    // Kept for code that sets it.
    disableAutoPause: bool = false;
    private sounds: Map<string, Sound> = new Map<string, Sound>();

    get volumeAll(): f64 { return this.context.volume; }
    set volumeAll(value: f64) {
        this.context.volume = value;
        this.context.refresh();
    }

    get speedAll(): f64 { return this.context.speed; }
    set speedAll(value: f64) { this.context.speed = value; }

    // Takes an alias and what Sound.from takes, or a Dict of file names by
    // alias, which answers the last sound added.
    add<A, S = SoundOptions?>(alias: A, source: S = null): Sound {
        if (isString<A>()) {
            let added = Sound.from<S>(source);
            this.sounds.set(<string>alias, added);
            return added;
        } else {
            let files = alias as Dict<string>;
            let names = files.keys();
            let last = Sound.from("");
            for (let i = 0; i < names.length; i++) last = this.add(names[i], files[names[i]]);
            return last;
        }
    }

    remove(alias: string): SoundLibrary {
        if (this.sounds.has(alias)) {
            this.sounds.get(alias).destroy();
            this.sounds.delete(alias);
        }
        return this;
    }

    removeAll(): SoundLibrary {
        this.stopAll();
        this.sounds.clear();
        return this;
    }

    // Any audio asset answers to its name, as a sound Pixi's Assets loaded does.
    exists(alias: string): bool {
        return this.sounds.has(alias) || audioAsset(alias) != null;
    }

    find(alias: string): Sound {
        if (!this.sounds.has(alias)) this.add(alias, alias);
        return this.sounds.get(alias);
    }

    isPlaying(): bool {
        return this.sounds.values().some((each) => each.isPlaying);
    }

    play(alias: string, options: PlayOptions? = null): IMediaInstance {
        return this.find(alias).play(options);
    }

    stop(alias: string): Sound {
        return this.find(alias).stop();
    }

    pause(alias: string): Sound {
        return this.find(alias).pause();
    }

    resume(alias: string): Sound {
        return this.find(alias).resume();
    }

    volume(alias: string, volume: f64 = NaN): f64 {
        let found = this.find(alias);
        if (!isNaN(volume)) found.volume = volume;
        return found.volume;
    }

    speed(alias: string, speed: f64 = NaN): f64 {
        let found = this.find(alias);
        if (!isNaN(speed)) found.speed = speed;
        return found.speed;
    }

    duration(alias: string): f64 {
        return this.find(alias).duration;
    }

    stopAll(): SoundLibrary {
        let all = this.sounds.values();
        for (let i = 0; i < all.length; i++) all[i].stop();
        return this;
    }

    private setPaused(paused: bool): SoundLibrary {
        this.context.paused = paused;
        this.context.refresh();
        return this;
    }

    pauseAll(): SoundLibrary { return this.setPaused(true); }
    resumeAll(): SoundLibrary { return this.setPaused(false); }
    togglePauseAll(): bool { return this.setPaused(!this.context.paused).context.paused; }

    private setMuted(muted: bool): SoundLibrary {
        this.context.muted = muted;
        this.context.refresh();
        return this;
    }

    muteAll(): SoundLibrary { return this.setMuted(true); }
    unmuteAll(): SoundLibrary { return this.setMuted(false); }
    toggleMuteAll(): bool { return this.setMuted(!this.context.muted).context.muted; }
}

export const sound: SoundLibrary = new SoundLibrary();
