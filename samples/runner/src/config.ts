export const GRAVITY = 0.5;
export const SPEED = 4;

export interface Bounds {
  left: number;
  right: number;
}

export enum State {
  Idle,
  Running,
  Jumping,
}

export function clamp(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}
