// What the porting tool knows of GSAP: the part lib/gsap.as implements.
export interface TweenVars {
  [key: string]: any;
  duration?: number;
  delay?: number;
  ease?: string;
  repeat?: number;
  repeatDelay?: number;
  yoyo?: boolean;
  paused?: boolean;
  defaults?: TweenVars;
  onStart?: () => void;
  onUpdate?: () => void;
  onRepeat?: () => void;
  onComplete?: () => void;
}

export interface Animation {
  duration(): number;
  kill(): this;
  pause(): this;
  play(from?: number): this;
  resume(): this;
  restart(): this;
  seek(time: number): this;
  time(): number;
  progress(value?: number): number;
  timeScale(value?: number): number;
  totalDuration(): number;
  isActive(): boolean;
  totalProgress(value?: number): number;
  then(onFulfilled?: () => void): this;
}

export interface Tween extends Animation {
  targets: any[];
}

export interface Timeline extends Animation {
  to(targets: any, vars: TweenVars, position?: number | string): Timeline;
  from(targets: any, vars: TweenVars, position?: number | string): Timeline;
  fromTo(targets: any, fromVars: TweenVars, toVars: TweenVars, position?: number | string): Timeline;
  set(targets: any, vars: TweenVars, position?: number | string): Timeline;
  add(child: Animation, position?: number | string): Timeline;
  call(callback: () => void, params?: any[] | null, position?: number | string): Timeline;
  addLabel(label: string, position?: number | string): Timeline;
}

export interface GsapUtils {
  random(min: number, max: number, snap?: number): number;
  random<T>(list: T[]): T;
  clamp(min: number, max: number, value: number): number;
  mapRange(inMin: number, inMax: number, outMin: number, outMax: number, value: number): number;
  interpolate(start: number, end: number, progress: number): number;
  snap(increment: number, value: number): number;
  wrap(min: number, max: number, value: number): number;
  normalize(min: number, max: number, value: number): number;
}

export interface Gsap {
  utils: GsapUtils;
  to(targets: any, vars: TweenVars): Tween;
  from(targets: any, vars: TweenVars): Tween;
  fromTo(targets: any, fromVars: TweenVars, toVars: TweenVars): Tween;
  set(targets: any, vars: TweenVars): Tween;
  timeline(vars?: TweenVars): Timeline;
  getProperty(target: any, name: string): number;
  quickTo(target: any, name: string, vars?: TweenVars): (value: number) => void;
  delayedCall(delay: number, callback: () => void): Tween;
  killTweensOf(targets: any): void;
  getTweensOf(targets: any): Animation[];
  defaults(vars: TweenVars): void;
  registerPlugin(...plugins: any[]): void;
}

export const gsap: Gsap;
export default gsap;

type AnimationOf = Animation;
type TweenOf = Tween;
type TimelineOf = Timeline;

// The global `gsap.core.Tween` spelling of the same types.
declare global {
  namespace gsap {
    namespace core {
      type Animation = AnimationOf;
      type Tween = TweenOf;
      type Timeline = TimelineOf;
    }
  }
}
