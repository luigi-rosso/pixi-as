import { Sprite, Texture, Ticker } from 'pixi.js';
import { GRAVITY, SPEED, State, clamp, Bounds } from './config';

export class Player extends Sprite {
  public velocityY = 0;
  public state: State = State.Idle;
  private bounds: Bounds;
  private jumps = 0;

  constructor(texture: Texture, bounds: Bounds) {
    super(texture);
    this.bounds = bounds;
    this.anchor.set(0.5, 1);
    this.eventMode = 'static';
    this.on('pointerdown', () => this.jump());
  }

  jump(): void {
    if (this.jumps >= 2) return;
    this.velocityY = -10;
    this.jumps++;
    this.state = State.Jumping;
  }

  update(ticker: Ticker, ground: number): void {
    this.velocityY += GRAVITY * ticker.deltaTime;
    this.y += this.velocityY * ticker.deltaTime;
    if (this.y >= ground) {
      this.y = ground;
      this.velocityY = 0;
      this.jumps = 0;
      this.state = State.Running;
    }
    this.x = clamp(this.x + SPEED * ticker.deltaTime, this.bounds.left, this.bounds.right);
    if (this.x === this.bounds.right) this.x = this.bounds.left;
  }
}
