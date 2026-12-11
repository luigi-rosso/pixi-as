import { Sprite, SpriteOptions } from "./sprite";
import { Texture } from "./texture";
import { Ticker, TickerCallback } from "./ticker";

// A texture and the milliseconds it shows for.
export class FrameObject {
    texture: Texture = Texture.EMPTY;
    time: f64 = 0;
}

export type AnimatedSpriteCallback = () => void;
export type AnimatedSpriteFrameCallback = (currentFrame: f64) => void;

export class AnimatedSpriteOptions extends SpriteOptions {
    textures: Array<Texture>? = null;
    // Pixi's textures given as frame objects, each with its own duration.
    frames: Array<FrameObject>? = null;
    animationSpeed: f64 = 1;
    autoPlay: bool = false;
    autoUpdate: bool = true;
    loop: bool = true;
    updateAnchor: bool = false;
    onComplete: AnimatedSpriteCallback? = null;
    onFrameChange: AnimatedSpriteFrameCallback? = null;
    onLoop: AnimatedSpriteCallback? = null;
}

export class AnimatedSprite extends Sprite {
    animationSpeed: f64 = 1;
    loop: bool = true;
    updateAnchor: bool = false;
    onComplete: AnimatedSpriteCallback? = null;
    onFrameChange: AnimatedSpriteFrameCallback? = null;
    onLoop: AnimatedSpriteCallback? = null;

    private frameTextures: Array<Texture> = [];
    private durations: Array<f64>? = null;
    private isPlaying: bool = false;
    private autoUpdates: bool = true;
    private connected: bool = false;
    private currentTime: f64 = 0;
    private previousFrame: i32 = -1;
    // Kept so the shared ticker can be handed the same callback to remove.
    private tick: TickerCallback;

    constructor(options: AnimatedSpriteOptions) {
        super(options);
        this.tick = (ticker: Ticker): void => { this.update(ticker); };
        this.animationSpeed = options.animationSpeed;
        this.loop = options.loop;
        this.updateAnchor = options.updateAnchor;
        this.onComplete = options.onComplete;
        this.onFrameChange = options.onFrameChange;
        this.onLoop = options.onLoop;
        this.autoUpdates = options.autoUpdate;
        if (options.frames != null) {
            this.frames = options.frames!;
        } else if (options.textures != null) {
            this.textures = options.textures!;
        }
        if (options.autoPlay) this.play();
    }

    // Pixi's constructor from an array, of textures or of frame objects.
    static of<T>(frames: T, autoUpdate: bool = true): AnimatedSprite {
        let options = new AnimatedSpriteOptions();
        options.autoUpdate = autoUpdate;
        if (frames instanceof Array<FrameObject>) {
            options.frames = frames as Array<FrameObject>;
        } else {
            options.textures = frames as Array<Texture>;
        }
        return new AnimatedSprite(options);
    }

    static fromFrames(frames: Array<string>): AnimatedSprite {
        let textures: Array<Texture> = [];
        for (let i = 0; i < frames.length; i++) textures.push(Texture.from(frames[i]));
        return AnimatedSprite.of(textures);
    }

    static fromImages(images: Array<string>): AnimatedSprite {
        return AnimatedSprite.fromFrames(images);
    }

    get totalFrames(): f64 { return this.frameTextures.length; }
    get playing(): bool { return this.isPlaying; }

    get textures(): Array<Texture> { return this.frameTextures; }
    set textures(value: Array<Texture>) {
        this.setFrames(value, null);
    }

    set frames(value: Array<FrameObject>) {
        let textures: Array<Texture> = [];
        let durations: Array<f64> = [];
        for (let i = 0; i < value.length; i++) {
            textures.push(value[i].texture);
            durations.push(value[i].time);
        }
        this.setFrames(textures, durations);
    }

    private setFrames(textures: Array<Texture>, durations: Array<f64>?): void {
        this.frameTextures = textures;
        this.durations = durations;
        this.previousFrame = -1;
        this.gotoAndStop(0);
        this.updateTexture();
    }

    private frameIndex(): i32 {
        let count = this.frameTextures.length;
        if (count == 0) return 0;
        let frame = <i32>Math.floor(this.currentTime) % count;
        return frame < 0 ? frame + count : frame;
    }

    get currentFrame(): f64 { return this.frameIndex(); }
    set currentFrame(value: f64) {
        if (value < 0 || value >= this.totalFrames) return;
        let previous = this.frameIndex();
        this.currentTime = Math.floor(value);
        if (previous != this.frameIndex()) this.updateTexture();
    }

    get autoUpdate(): bool { return this.autoUpdates; }
    set autoUpdate(value: bool) {
        this.autoUpdates = value;
        this.connect(value && this.isPlaying);
    }

    private connect(on: bool): void {
        if (on == this.connected) return;
        this.connected = on;
        if (on) {
            Ticker.shared.add(this.tick);
        } else {
            Ticker.shared.remove(this.tick);
        }
    }

    play(): void {
        this.isPlaying = true;
        this.connect(this.autoUpdates);
    }

    stop(): void {
        this.isPlaying = false;
        this.connect(false);
    }

    gotoAndStop(frameNumber: f64): void {
        this.stop();
        this.currentFrame = frameNumber;
    }

    gotoAndPlay(frameNumber: f64): void {
        this.currentFrame = frameNumber;
        this.play();
    }

    update(ticker: Ticker): void {
        if (this.destroyed) this.stop();
        if (!this.isPlaying || this.frameTextures.length == 0) return;
        let elapsed = this.animationSpeed * ticker.deltaTime;
        let previous = this.frameIndex();
        let durations = this.durations;
        if (durations != null) {
            let lag = (this.currentTime % 1) * durations[this.frameIndex()] + elapsed / 60 * 1000;
            while (lag < 0) {
                this.currentTime--;
                lag += durations[this.frameIndex()];
            }
            let sign: f64 = elapsed < 0 ? -1 : 1;
            this.currentTime = Math.floor(this.currentTime);
            while (lag >= durations[this.frameIndex()]) {
                lag -= durations[this.frameIndex()] * sign;
                this.currentTime += sign;
            }
            this.currentTime += lag / durations[this.frameIndex()];
        } else {
            this.currentTime += elapsed;
        }

        let complete = this.onComplete;
        if (!this.loop && (this.currentTime < 0 || this.currentTime >= this.frameTextures.length)) {
            this.gotoAndStop(this.currentTime < 0 ? 0 : this.frameTextures.length - 1);
            if (complete != null) complete();
        } else if (previous != this.frameIndex()) {
            let looped = this.onLoop;
            let wrapped = this.animationSpeed > 0 ? this.frameIndex() < previous : this.frameIndex() > previous;
            if (this.loop && looped != null && wrapped) looped();
            this.updateTexture();
        }
    }

    private updateTexture(): void {
        let frame = this.frameIndex();
        if (this.previousFrame == frame || frame >= this.frameTextures.length) return;
        this.previousFrame = frame;
        this.texture = this.frameTextures[frame];
        let anchor = this.texture.defaultAnchor;
        if (this.updateAnchor && anchor != null) this.anchor.copyFrom(anchor);
        let changed = this.onFrameChange;
        if (changed != null) changed(frame);
    }
}
