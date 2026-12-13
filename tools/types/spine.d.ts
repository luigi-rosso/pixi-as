import { Container } from 'pixi.js';

export interface SpineFromOptions {
    skeleton: string;
    atlas: string;
    scale?: number;
}

export class Bone {
    x: number;
    y: number;
    rotation: number;
    scaleX: number;
    scaleY: number;
    ax: number;
    ay: number;
    arotation: number;
    ascaleX: number;
    ascaleY: number;
}

export class Skeleton {
    bones: Bone[];
}

export class AnimationState {
    timeScale: number;
    setAnimation(track: number, name: string, loop?: boolean): void;
    addAnimation(track: number, name: string, loop?: boolean, delay?: number): void;
    clearTracks(): void;
}

export class Spine extends Container {
    static from(options: SpineFromOptions): Spine;
    autoUpdate: boolean;
    skeleton: Skeleton;
    state: AnimationState;
    update(seconds: number): void;
}
