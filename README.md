# pixi-as

PixiJS v8's API for Rive, written in AnimaScript, with a tool that ports a PixiJS program written in TypeScript or
JavaScript to it.

A Pixi game is code: a tree of containers and sprites built and moved by scripts. `pixi-as` keeps that code. The
library in `lib/` gives the same classes under the same names (`Application`, `Container`, `Sprite`, `Graphics`,
`Text`, `Assets`, `Ticker`, pointer events), drawn by the Rive renderer, and `tools/port.mjs` rewrites the source into
AnimaScript that the Rive CLI builds into a `.riv`. No scene files or RML are involved.

Upstream: [pixijs/pixijs](https://github.com/pixijs/pixijs) v8.23. PixiJS is MIT licensed, and so is this port
(`LICENSE`).

## Status

Early. The measure is PixiJS's own example set: every official example is ported by the tool and compiled with no
hand edits, and the ones that compile are rendered and compared with PixiJS's reference previews.

- Of PixiJS's 87 official examples, 42 port, compile and run, 41 of them with nothing to finish by hand. Most of
  the rest wait on filters, meshes, SVG, the DOM or another npm package (GSAP, three.js). One, a 100,000 sprite
  stress test, compiles but exceeds Rive's time limit for a script call.
- A small multi file game (`samples/runner`: a class extending `Sprite`, modules, an enum, an interface) ports,
  builds and runs with no hand edits.

What is missing is listed under [Coverage](#coverage). The largest gaps are filters, meshes, keyboard input and SVG.

## Quick start

You need the Rive CLI (`rive`) and Node 20 or later.

Run one of the examples in this repo, which is itself a Rive CLI project:

```sh
rive . --artboard=examples/events_dragging
```

Port a project:

```sh
cd tools && npm install && cd ..
node tools/port.mjs samples/runner/src out/runner --assets=samples/runner/assets
rive out/runner
```

That ports every `.ts` and `.js` file under the source folder, copies the library and its fallback font beside
them, copies the assets, and writes a `rive.yaml` whose `main` is the entry file. The tool prints what it could not
port mechanically, one line each:

```
main.ts:41:9  needs work  'gsap' has no AnimaScript port; replace what it does
main.ts:58:3  check       the alpha of 'rgba(0,0,0,0.5)' was dropped; pass it as alpha
```

`needs work` lines will not compile until they are fixed by hand. `check` lines compile, and say where the port
made a choice worth a look. One file at a time works too: `node tools/port.mjs game.ts game.as --lib=./lib/pixi`.

## What a port looks like

PixiJS:

```ts
(async () => {
  const app = new Application();
  await app.init({ background: '#1099bb', resizeTo: window });
  document.body.appendChild(app.canvas);

  const texture = await Assets.load('https://pixijs.com/assets/bunny.png');
  const bunny = new Sprite(texture);
  bunny.anchor.set(0.5);
  app.stage.addChild(bunny);

  let elapsed = 0;
  function spin(ticker) {
    elapsed += ticker.deltaTime;
    bunny.rotation = elapsed * 0.1;
  }
  app.ticker.add(spin);
})();
```

AnimaScript, as the tool writes it:

```ts
import { Application, Assets, document, PixiMain, Sprite, Ticker, window } from './lib/pixi';

export class Main extends PixiMain {
    private elapsed: f64 = 0;
    private bunny!: Sprite;

    override async main(): Promise<void> {
        const app = new Application();
        await app.init({ background: 0x1099bb, resizeTo: window });
        document.body.appendChild(app.canvas);

        const texture = await Assets.load('https://pixijs.com/assets/bunny.png');
        this.bunny = Sprite.from(texture);
        this.bunny.anchor.set(0.5);
        app.stage.addChild(this.bunny);

        this.elapsed = 0;
        app.ticker.add((ticker) => this.spin(ticker));
    }

    private spin(ticker: Ticker): void {
        this.elapsed += ticker.deltaTime;
        this.bunny.rotation = this.elapsed * 0.1;
    }
}
```

The entry file becomes a class that extends `PixiMain`, the script the Rive artboard runs. Its top level code is the
body of `main()`, its functions are methods, and the variables those functions share are fields. A file that only
declares and exports things stays a module.

## What the tool rewrites

- `number` to `f64`, `boolean` to `bool`, `T | null` to `T?`, `T[]` to `Array<T>`, `===` to `==`.
- Number types written out where AnimaScript would otherwise read a whole number, and a cast where two whole
  numbers divide.
- CSS color strings (`'#1099bb'`, `'red'`) to numbers wherever PixiJS takes a color.
- Functions declared inside functions to closures, ordered after what they capture; variables a closure writes to
  a `Box`.
- Handlers that use `this` to take the object as a parameter, and listeners removed with `off` to one kept
  function value so the removal finds it.
- Fields added to library objects (`sprite.speed = 2`) to a generated subclass that declares them.
- Object literals and data only interfaces to classes.
- Simple destructuring, `addChild(a, b)`, `array.push(a, b)`, `promise.then(...)`, sort comparators, optional
  parameters, numbers in strings and templates.
- Older PixiJS call forms to the v8 options form the library takes: `new Sprite(texture)`,
  `new Text(string, style)`, `new FillGradient(x0, y0, x1, y1)`, `renderer.render(container, { renderTexture })`.

It reports and leaves for you: imports of other npm packages, spread, `try`/`catch`, union types, `any` it cannot
resolve, DOM calls beyond the few the library stands in for, and library members that do not exist yet.

## Coverage

| Area | State |
| --- | --- |
| `Application`, `Ticker`, `Container` transforms, pivot, origin, skew, alpha, tint, blend modes, z order | yes |
| `Sprite`, `Texture`, `Assets.load` for images | yes |
| `Graphics`: paths, shapes, fills, strokes, holes, hit testing | yes |
| `FillGradient`, linear and radial, on fills and strokes | yes; radial gradients have no inner radius |
| `Text`, `TextStyle`: fill, stroke, drop shadow, word wrap, alignment | yes, with fonts from the project |
| Pointer events with PixiJS's hit testing and bubbling, `hitArea`, `eventMode`, `cursor` | yes; the cursor does not change |
| Masks | a `Graphics` mask clips to its shape, inverse masks included; a `Sprite` mask clips to its rectangle |
| `RenderTexture`, `renderer.render`, `renderer.generateTexture` | yes |
| `setTimeout`, `setInterval`, `requestAnimationFrame`, `window` size, `addEventListener` for pointer and resize | yes |
| Spritesheets (TexturePacker JSON hash), `AnimatedSprite`, `Assets` bundles and manifests | yes; a sheet's `textures` and `animations` are Maps, read with `.get(name)` |
| `TilingSprite` | yes, for whole image textures |
| `NineSliceSprite` | yes |
| `BitmapText`, `HTMLText` | drawn as `Text` |
| Keyboard input | not yet |
| Filters, meshes, `ParticleContainer` as its own class, SVG, video, tagged text, `cacheAsTexture` | not yet |

## Differences to know about

- **Assets are project files.** `Assets.load('https://pixijs.com/assets/bunny.png')` finds the image named `bunny`
  in the project, whatever folder it is in, so file names must be unique. The URL is not fetched.
- **Fonts are project files too.** A `fontFamily` draws with the font file of that name, lower cased
  (`fonts/arial.ttf`), and falls back to `fonts/arimo.ttf`, which the tool copies in.
- **Constructors take the v8 options object.** `new Sprite({ texture })` or `Sprite.from(texture)`, not
  `new Sprite(texture)`; AnimaScript has no overloads. The tool rewrites these.
- **A spritesheet loads with `Assets.loadSpritesheet('sheet.json')`.** `Assets.load` always answers with a texture.
  The tool rewrites a load of a `.json` file.
- **The page is one artboard.** `resizeTo: window` follows the artboard's size, `document.body.appendChild` does
  nothing, and `window.innerWidth` is the artboard's width.
- **Numbers print as JavaScript prints them** through `str(value)`, which the tool adds where a number meets a
  string.

## Layout

```
lib/        the library; lib/pixi.as exports all of it
tools/      port.mjs, the porting tool; examples.mjs, the scoreboard
examples/   official PixiJS examples as the tool ported them, and their assets
samples/    TypeScript sources to try the tool on
fonts/      Arimo, the fallback font (SIL Open Font License)
```

To use the library without the tool, copy `lib/` and `fonts/` into a Rive CLI project and import from
`./lib/pixi`.

## The scoreboard

```sh
git clone --depth 1 https://github.com/pixijs/pixijs vendor/pixijs
node tools/examples.mjs vendor/pixijs --rive=rive --full --shots
```

This ports every example into `build/ported`, compiles them, writes `scoreboard.txt` with the first error of each
one that fails, and with `--shots` renders each one that compiles to `build/ported/shots`.

## License

MIT, as PixiJS is. `LICENSE` keeps the PixiJS authors' copyright. The example images under `examples/assets` come
from the PixiJS examples. Arimo is under the SIL Open Font License (`fonts/arimo-OFL.txt`).
