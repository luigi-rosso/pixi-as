// What the porting tool knows of @pixi/sound: the part lib/sound.as implements.
export type CompleteCallback = (sound: Sound) => void;
export type LoadedCallback = (error: string | null, sound: Sound) => void;

export interface SoundOptions {
  url?: string;
  autoPlay?: boolean;
  preload?: boolean;
  singleInstance?: boolean;
  volume?: number;
  speed?: number;
  loop?: boolean;
  complete?: CompleteCallback;
  loaded?: LoadedCallback;
}

export type Options = SoundOptions;

export interface PlayOptions {
  start?: number;
  end?: number;
  speed?: number;
  loop?: boolean;
  volume?: number;
  muted?: boolean;
  singleInstance?: boolean;
  complete?: CompleteCallback;
}

export type InstanceEvent = 'end' | 'stop' | 'pause' | 'paused' | 'resumed' | 'progress';

export interface IMediaInstance {
  readonly id: number;
  readonly progress: number;
  paused: boolean;
  volume: number;
  speed: number;
  loop: boolean;
  muted: boolean;
  stop(): void;
  refresh(): void;
  on(event: InstanceEvent, fn: () => void): this;
  once(event: InstanceEvent, fn: () => void): this;
  off(event: InstanceEvent, fn?: () => void): this;
}

export class Sound {
  static from(source: string | string[] | SoundOptions | Sound): Sound;
  constructor(options: SoundOptions);
  url: string;
  options: SoundOptions;
  singleInstance: boolean;
  loop: boolean;
  speed: number;
  volume: number;
  muted: boolean;
  paused: boolean;
  readonly instances: IMediaInstance[];
  readonly isLoaded: boolean;
  readonly isPlayable: boolean;
  readonly isPlaying: boolean;
  readonly duration: number;
  play(options?: PlayOptions | CompleteCallback): IMediaInstance;
  stop(): this;
  pause(): this;
  resume(): this;
  refresh(): void;
  destroy(): void;
}

export interface SoundLibrary {
  volumeAll: number;
  speedAll: number;
  disableAutoPause: boolean;
  add(alias: string, source: string | string[] | SoundOptions | Sound): Sound;
  add(map: Record<string, string>): Record<string, Sound>;
  remove(alias: string): this;
  removeAll(): this;
  exists(alias: string): boolean;
  find(alias: string): Sound;
  isPlaying(): boolean;
  play(alias: string, options?: PlayOptions | CompleteCallback): IMediaInstance;
  stop(alias: string): Sound;
  pause(alias: string): Sound;
  resume(alias: string): Sound;
  volume(alias: string, volume?: number): number;
  speed(alias: string, speed?: number): number;
  duration(alias: string): number;
  stopAll(): this;
  pauseAll(): this;
  resumeAll(): this;
  togglePauseAll(): boolean;
  muteAll(): this;
  unmuteAll(): this;
  toggleMuteAll(): boolean;
}

export const sound: SoundLibrary;
