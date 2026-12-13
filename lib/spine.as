import { Container } from "./container";

// Spine has no port. This stands in for it so a game runs: the skeleton is not drawn and its bones stay at rest.

export class SpineFromOptions {
    skeleton: string = "";
    atlas: string = "";
    scale: f64 = 1;
}

export class Bone {
    x: f64 = 0;
    y: f64 = 0;
    rotation: f64 = 0;
    scaleX: f64 = 1;
    scaleY: f64 = 1;
    ax: f64 = 0;
    ay: f64 = 0;
    arotation: f64 = 0;
    ascaleX: f64 = 1;
    ascaleY: f64 = 1;
}

export class Skeleton {
    bones: Array<Bone> = [];

    // Games read bones by index, so there are enough at rest for a read to land on one.
    constructor() {
        for (let i = 0; i < 64; i++) this.bones.push(new Bone());
    }
}

export class AnimationState {
    timeScale: f64 = 1;
    setAnimation(track: f64, name: string, loop: bool = false): void {}
    addAnimation(track: f64, name: string, loop: bool = false, delay: f64 = 0): void {}
    clearTracks(): void {}
}

export class Spine extends Container {
    autoUpdate: bool = true;
    skeleton: Skeleton = new Skeleton();
    state: AnimationState = new AnimationState();

    static from(options: SpineFromOptions): Spine {
        return new Spine();
    }

    update(seconds: f64): void {}
}
