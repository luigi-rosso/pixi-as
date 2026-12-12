import { gsap } from 'gsap';
import { Application, Assets, Container, Graphics, Text } from 'pixi.js';
import { Player } from './player';
import { State } from './config';

const app = new Application();
await app.init({ background: '#1099bb', resizeTo: window });
document.body.appendChild(app.canvas);

const texture = await Assets.load('assets/bunny.png');
const world = new Container();
app.stage.addChild(world);

const ground = app.screen.height - 100;
const floor = new Graphics().rect(0, ground, app.screen.width, 100).fill(0x2d6a4f);
world.addChild(floor);

const players: Player[] = [];
for (let i = 0; i < 3; i++) {
  const player = new Player(texture, { left: 40, right: app.screen.width - 40 });
  player.x = 100 + i * 150;
  player.y = ground - i * 80;
  player.scale.set(2);
  players.push(player);
  world.addChild(player);
}

let score = 0;
const label = new Text({ text: 'Score: 0', style: { fill: 'white', fontSize: 24 } });
label.position.set(20, 20);
app.stage.addChild(label);
gsap.from(label, { alpha: 0, y: -20, duration: 0.6, ease: 'back.out' });

window.addEventListener('keydown', (event) => {
  if (event.code === 'Space' && !event.repeat) {
    for (const player of players) player.jump();
  }
});

function updateScore(amount: number) {
  score += amount;
  label.text = `Score: ${score}`;
}

app.ticker.add((ticker) => {
  for (const player of players) {
    player.update(ticker, ground);
    if (player.state === State.Jumping) updateScore(1);
  }
});
