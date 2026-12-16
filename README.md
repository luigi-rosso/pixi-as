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

- Of PixiJS's 87 official examples, 76 port, compile and run with nothing to finish by hand. The other 11 need the
  DOM (HTML forms, `DOMContainer`, page screenshots), another renderer or package (three.js, GIF, Google web
  fonts, GSAP's `InertiaPlugin`), or lean on JavaScript's dynamic typing.
- A small multi file game (`samples/runner`: a class extending `Sprite`, modules, an enum, an interface, a GSAP
  tween and keyboard input) ports, builds and runs with no hand edits.
- PixiJS's open game [Bubbo Bubbo](https://github.com/pixijs/open-games/tree/main/bubbo-bubbo) (55 files, 8,100
  lines, with GSAP, `@pixi/ui`, `@pixi/sound`, `pixi-filters`, `typed-signals` and AssetPack) ports and plays from
  the title screen to the results screen. The tool ports 48 of its files; 7 are rewritten by hand and 33 small edits
  finish the rest. [A real game](#a-real-game-bubbo-bubbo) says what those were.
- PixiJS's open game [Puzzling Potions](https://github.com/pixijs/open-games/tree/main/puzzling-potions) (64 files,
  7,000 lines, a match three with GSAP's `CustomEase`, `@pixi/ui`, `@pixi/sound`, Spine and AssetPack) ports and
  plays from the home screen through a game to the results, with its popups. The tool ports 59 of its files; 5 are
  rewritten by hand and 16 small edits finish the rest. [A second game](#a-second-game-puzzling-potions) says what
  those were.
- Esoteric Software's Spine runtime (`spine-core` 4.2, 43 files, 13,000 lines) ports with the tool and 29 recorded
  edits, and poses the skeletons it was checked on as upstream does to 1e-13. It is in [`spine/`](#spine), under
  Spine's own licence, and draws Puzzling Potions' dragon and cauldron.

What is missing is listed under [Coverage](#coverage).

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
them, copies the assets, and writes a `rive.yaml` whose `main` is the entry file. An AssetPack `raw-assets` folder
works as the assets: its `{tags}` come off the names, and its `{m}` folders become the bundles of a `manifest.as`
to pass to `Assets.init`. The tool prints what it could not port mechanically, one line each:

```
main.ts:41:9  needs work  'three' has no AnimaScript port; replace what it does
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
- Objects used as dictionaries, `for...in`, `delete` and `Object.keys` to `Dict<T>`.
- Destructured parameters, `Object.assign` onto a library object, and spread of an object whose fields are known.
- GSAP calls: the `pixi: {}` block, relative values, stagger objects, numeric timeline positions.
- `pixi-filters`, `gsap`, `@pixi/ui`, `@pixi/sound` and `typed-signals` imports to the library's own.
- Types across files: one TypeScript program for the whole project, so a type another file declares is imported
  where the port needs to write it.
- Optional and nullable numbers to `f64` with `NaN` for missing, and the tests on them (`x ?? 1`, `x === undefined`,
  `if (x)`, `x || 1`) to `orElse`, `isNaN` and `either`. A fallback that does something (`cached || make()`) waits
  in a function, so it runs only when it is needed.
- A method passed as a value (`list.forEach(this.handle)`) to a function that calls it, and a method the ticker
  takes with its object (`ticker.add(screen.update, screen)`, and the matching `remove`) to `addMethod` and
  `removeMethod`.
- A class passed around as a value (`pool.get(Bubble)`, `systems.add(LevelSystem)`) to a `Class<T>` value declared
  beside the class, and `new Ctor()` on such a value to `Ctor.create()`.
- An interface with optional members that classes implement to a base class they extend.
- An object of functions (`export const audio = { play() {} }`) to a class and one instance of it.
- `{ ...defaults, ...options }` to a field by field merge, for the project's own shapes and the library's options.
- Reads JavaScript answers `undefined` for and AnimaScript traps on: a `Map.get` of a missing key, a list index past
  the end, and a list grown through `length`.
- `a && b()` as a statement, `Map` and `Set` `forEach`, `array.push(...list)`, `[...a, ...b]`, `Array.from`,
  `this.method.bind(this)`, rest parameters, overload signatures, `await` of a tween.
- `pop` and `shift` of a list that may be empty, which answer `undefined` in JavaScript and trap here, to `popFrom`
  and `shiftFrom`, and `list?.[i]` on a list that may be missing.
- `constructor(options: Partial<Options> = {})` with `{ ...defaults, ...options }`: where `Options` is
  `typeof defaults`, the class starts with the defaults' own values, so a field the caller leaves out keeps them.
- An interface that extends a library class and that classes satisfy by shape alone (`interface AppScreen extends
  Container`) to a base class those classes extend, and a class passed where its classes go to
  `XClass.widen<AppScreen>()`.
- An unnamed object whose fields match a shape the project names takes that name, and an object or class passed
  where a shape with fewer fields is wanted is passed as a copy of those fields.
- Bitwise operators and `Math.imul` on 32 bit integers as JavaScript computes them, and a `Math` function handed
  over as a value (`random = Math.random`).
- `return new Promise((resolve) => ...)`, `[a, b] = [b, a]`, `this['member']`, a parameter a nested function writes
  to, `String(x)`, `Boolean(x)`, and a `Record` with number keys.
- A listener or interface method that takes fewer parameters than its slot hands over.
- `any` to `Json` (`lib/json.as`): a value parsed from JSON or declared `any` is read by key and index and as the
  type of the place it stands in, `JSON.parse` is `Json.parse`, and a field or parameter typed `any` that is only
  ever handed one type is that type.
- An enum read by name or passed around (`Kind[name]`, `lookup(Kind, name)`) to a `KindMembers` dictionary beside
  it, and a plain number where an enum is wanted to a cast.
- A variable that may be missing, tested before a loop that assigns it: AnimaScript forgets the test there, so the
  reads TypeScript knows are safe take `!`.
- Labelled `break` and `continue` to a flag each loop on the way out passes on.
- `text[i]`, `split` on a regular expression of plain separators, places in text, lists and a `DataView` as
  integers, `list.find`, `Number`, `String` and `Boolean` written as types, and unions of lists and typed arrays of
  numbers to a list of numbers.
- An interface that is one index signature to `Dict<T>`, and a dictionary of numbers read for a key that may be
  missing to `NaN` when it is.
- `export * from`, sources indented with tabs, a file's opening comment kept at the top once, and a name the
  project declares winning over the library's name for something else.
- A union of the project's data shapes to one class: where a field with a literal value tells the shapes apart, the
  class has the fields of them all and each shape is a name for it; where nothing tells them apart, or a field is a
  number in one shape and text in another, the value is a `Json` read by key.
- `unknown` and a value of more than one plain kind (`string | number`, `Record<string, unknown>`) to `Json`, the
  tests code makes of one (`typeof`, `Array.isArray`, `Number.isFinite`, `'key' in value`) to the `Json` method that
  answers each, and a cast to one of the project's shapes (`value as Shape`, `as unknown as Shape`) to a function
  written beside the code that reads the shape out field by field.
- An imported JSON file to a module beside the port that parses the file when it is first asked for, a `.jsonc` file
  the same with its comments and trailing commas taken out, a file imported as text (`?raw`) to a module that answers
  the text, and an imported image, sound or font to the file's name, with the file copied into the project's assets.
  A `.woff` or `.woff2` font is unpacked into the font file it wraps.
- `try`/`catch` to the body and then the `finally`: nothing is caught here, so a failure the catch was written for
  traps, or reads as missing where the library answers so. A `catch` the project's own `throw` reaches is reported,
  and a promise's `.catch` is dropped and reported.
- Tuples of two or three types to `Pair` and `Triple`, a tuple of one type to a list, `map.entries()`,
  `Object.entries`, `new Map(pairs)`, `new Set(list)`, `for (const [key, value] of map)`, and a pattern bound in a
  loop or a declaration, defaults included.
- An object literal with getters or methods to a class written for it, which holds what the literal reads from around
  it, an unnamed object type two files share to one class both name, and `type X = A & B` to a class with the fields
  of both.
- Regular expressions to the library's `Pattern` (`lib/regexp.as`): `test`, `exec`, `match`, `search`, `replace` and
  `split`, with classes, groups, alternation, anchors and repeats under the flags `g`, `i`, `m` and `s`.
- Chains that may break (`a?.b.length`, `list?.[i]`, `a?.b ?? fallback`, `a && object`) on numbers, flags, lists and
  typed arrays, each to the missing value of its kind, and a list or text a JSON shape leaves out read as missing
  rather than empty.
- `typeof value` where the type says the answer, and a test for a browser class (`typeof FontFace !== 'undefined'`)
  as true for a class the library has.
- `#name` members, a type declared inside a function, `+text`, `void promise`, `Object.freeze`, `Date.now()` and
  `performance.now()` as the frame clock, `Math.min` and `Math.max` of more than two numbers, `filter(Boolean)`,
  `flatMap`, `Array.from({ length }, make)`, and `WeakMap` and `WeakSet` as `Map` and `Set`.
- The project's own tsconfig path aliases to relative imports, a field its module augmentation adds to a library
  class, tests left out, and `--skip` for the files a person writes by hand. A file the tool cannot read is reported
  and the rest of the project still ports.
- A function handed to a slot of more parameters wrapped to take them all, an object handed where an unnamed shape of
  methods is wanted as functions that call its own, and a function with no mechanical port that nothing in the
  project uses left out.
- A `destroy` override to the library's `onDestroy`, gradient stops built by a mapping function to the library's
  `ColorStop` with the alpha their colour text carries, and a colour put together at run time parsed there.
- `jsonc-parser`'s `parse` to the library's `parseJsonc`.
- `cacheAsTexture({ resolution })` to `cacheAsTexture(true, { resolution })`: the library takes the options after the
  flag.
- `new Audio(url)` to the library's `Audio`, which plays the audio asset with the file's name, and `HTMLAudioElement`
  to its type.
- `new FontFace(family, 'url(file.woff2)')` and `document.fonts.add(face)` to the library's stand ins: the family then
  draws with the font asset named after the file.
- Imports of `@esotericsoftware/spine-pixi-v8` and `spine-core` to `spine/index`, with `spine/` copied into the
  project, a skeleton's `.atlas` and `.skel` assets named apart from its JSON, and `new Spine(skeletonData)` to
  the options form. A Spine name or member the port does not have is reported by name.

It reports and leaves for you: imports of other npm packages, a `catch` the project's own `throw` reaches, an
overloaded method told apart by `typeof` of one parameter, union types with no shared base class and no telling field, `any` as a generic's type argument, `implements` of a class, statics read through a class value, DOM calls beyond the few the
library stands in for, and library members that do not exist yet.

## Coverage

| Area | State |
| --- | --- |
| `Application`, `Ticker`, `Container` transforms, pivot, origin, skew, alpha, tint, blend modes, z order | yes |
| `Sprite`, `Texture` with frames, trims and any `groupD8` rotation, `Assets.load` for images | yes |
| `Graphics`: paths, shapes, fills, strokes, holes, hit testing, `GraphicsContext` and its transforms, `texture()` | yes |
| Texture fills and strokes on `Graphics` | yes; a textured stroke has butt caps and miter or bevel joins |
| `FillGradient`, linear and radial, on fills, strokes and text | yes |
| SVG: `Graphics.svg()`, `Assets.load` of an `.svg` as a texture or as a `GraphicsContext` | paths, shapes, fills and strokes; no gradients, patterns, `<use>` or text |
| `Text`, `TextStyle`: fill, stroke, drop shadow, word wrap, alignment, tagged text, `SplitText` | yes, with fonts from the project |
| `BitmapText`, `BitmapFont.install`, `SplitBitmapText`, `HTMLText` | drawn as `Text` |
| Pointer events with PixiJS's hit testing and bubbling, `hitArea`, `eventMode`, `cursor` | yes; the cursor does not change |
| Keyboard: `keydown` and `keyup` on `window` or `document`, with `key`, `code`, `keyCode` and the modifiers | yes |
| Masks | a `Graphics` mask clips to its shape, inverse masks included; a `Sprite` mask masks by its texture's alpha or red channel |
| Filters: `BlurFilter`, `ColorMatrixFilter`, `DisplacementFilter`, `AlphaFilter`, `NoiseFilter`, `DropShadowFilter`, `ShockwaveFilter` | yes, at resolution 1; no custom `Filter` shaders |
| Meshes: `Mesh`, `MeshGeometry`, `MeshSimple`, `MeshPlane`, `MeshRope`, `PerspectiveMesh` | yes, as triangle lists |
| `RenderTexture`, `renderer.render`, `renderer.generateTexture` | yes |
| `setTimeout`, `setInterval`, `requestAnimationFrame`, `window` size, `addEventListener` for pointer and resize | yes |
| Spritesheets (TexturePacker JSON hash), `AnimatedSprite`, `Assets` bundles and manifests | yes; a sheet's `textures` and `animations` are Maps, read with `.get(name)` |
| `TilingSprite` | yes, for whole image textures |
| `NineSliceSprite` | yes |
| `Color` | yes |
| GSAP: `gsap.to`, `from`, `fromTo`, `set`, timelines, eases, `CustomEase`, stagger, keyframes, `getTweensOf`, `PixiPlugin` properties, `Physics2DPlugin` | yes, in `lib/gsap.as`; see below |
| `@pixi/ui`: `Button`, `ButtonContainer`, `FancyButton`, `Switcher`, `CheckBox`, `List`, `RadioGroup`, `ProgressBar`, `Slider` | yes, in `lib/ui.as`; written from the package's documented behaviour, not checked against its source |
| `@pixi/sound`: `sound.add`, `play`, `stop`, volume, mute, loop, `Sound.from` | yes, in `lib/sound.as`, for wav, mp3 and flac; `speed` is not supported |
| `typed-signals`: `Signal` with `connect`, `emit`, `disconnect` | yes, as `Signal0` to `Signal3` by the count of arguments |
| Spine (`@esotericsoftware/spine-pixi-v8`, `spine-core` 4.2) | yes, in `spine/` and not `lib/`, under Spine's own licence: skeleton JSON and binary, atlases, region and mesh attachments, every timeline and constraint, clipping, skins, `AnimationState` with mixing and listeners, slot colours and blend modes, slot objects; no dark tint. See [Spine](#spine) |
| `cacheAsTexture`, `updateCacheTexture`, `isCachedAsTexture` | yes, with `resolution` and `scaleMode`; the cache is a GPU canvas of the container's local bounds, redrawn only when either call asks |
| `Audio` elements: `new Audio(url)`, `volume`, `currentTime`, `loop`, `play`, `pause` | yes, over `lib/sound.as`; `playbackRate` other than 1 is not supported |
| Web Audio: `AudioContext`, `createOscillator`, `createGain`, `AudioParam` | builds and stays silent, with one line in the log |
| `FontFace`, `document.fonts.add`, CSS family lists in `fontFamily`, `.woff` and `.woff2` fonts | yes; the tool unpacks a web font into the font file it wraps |
| `ParticleContainer` as its own class, video, GIF, `DOMContainer` | not yet |

### GSAP

Most Pixi games animate with GSAP, so the library carries a small one of its own and the tool ports calls to it.
`gsap.to(sprite, { pixi: { scale: 2, tint: 0xff0000 }, duration: 1, ease: 'back.out' })` works as written; so do
`gsap.timeline()` with position strings and labels, `stagger`, `repeat`, `yoyo`, `keyframes`, relative values
(`'+=100'`), `gsap.utils` and `delayedCall`. Targets are library objects (`Container`, `Point`) or anything that
extends `Tweenable`; the tool turns a tween of a plain object's own properties into `props: [tweenProp(...)]` on a
`standIn(object)` target, so `gsap.killTweensOf(object)` still finds it.
`CustomEase.create(name, path)` takes an SVG path of cubic curves or four bezier numbers.
Not carried: `InertiaPlugin`, `ScrollTrigger`, `MotionPath`, CSS targets and eases written as functions.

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
- **An object used as a dictionary is a `Dict<T>`.** `scores['bob'] = 3`, `'bob' in scores` and
  `Object.keys(scores)` port to it. Reading a key that is not there answers zero or null rather than `undefined`.
- **Missing is a value, not `undefined`.** A number that may be missing is `NaN`. Optional text and anything else
  optional is `null`. An optional flag is `false`, and the tool marks a test that tells missing from false
  (`visible !== false`) as needing work. A list read past its end and a field declared with `!` and never set answer
  `NaN` for a number and the empty string for text, so a real `NaN` or `''` there reads as missing. The library's
  helpers carry this (`numberAt`, `textAt`, `at`, `mapGet`, `orElse`, `sameNumber`), and an argument that may be
  missing takes the parameter's default where the default is a plain value.
- **A class is not a value.** Where code passes a class, the port passes its `Class<T>`: `XClass.create()` makes
  one and `XClass.name` names it. Statics are not reachable through it, and neither is a constructor that takes
  arguments.
- **Casts are checked.** `value as Bubble` traps when the value is not a `Bubble`, where TypeScript only trusts
  it. Code that leans on an unchecked cast, a class that matches an interface by shape alone, or `any` needs a
  real type.
- **A `GraphicsContext` transform has Graphics' longer names.** `context.scale(2)` is `scaleTransform(2)`, and the
  same for `translate` and `rotate`, because `Container` owns `scale` and `rotation`. The tool rewrites these.
- **Filters and sprite masks draw on the GPU canvas.** They render at resolution 1 and are capped at 4096 pixels.
- **`blendMode = 'add'` adds for images too.** Sprites, meshes, tiling and nine slice sprites, cached containers and
  Spine's additive slots draw as one instance with full additiveness, which is how Rive adds an image.
- **A cached container is as large as its bounds.** `cacheAsTexture` draws into a canvas of the local bounds times the
  resolution, with no cap.
- **Nothing is caught.** AnimaScript has no exceptions: a `throw` traps, and the tool ports `try` as its body and
  its `finally`.
- **A fill winds clockwise.** Rive fills where a path winds clockwise, so the library turns every contour that way
  and holes the other. A shape that crosses itself fills only where it still winds clockwise.

## A real game: Bubbo Bubbo

`samples/bubbo` holds what it took to finish PixiJS's open game after the tool: the files written by hand
(`hand/`) and the edits made to the tool's output (`edits.mjs`), applied by `finish.mjs`.

```sh
git clone --depth 1 https://github.com/pixijs/open-games vendor/open-games
node tools/port.mjs vendor/open-games/bubbo-bubbo/src out/bubbo --assets=vendor/open-games/bubbo-bubbo/raw-assets
node samples/bubbo/finish.mjs out/bubbo
rive out/bubbo
```

Written by hand, because there is nothing to port them to or the code leans on `any`:

- `storage.ts`: `localStorage` behind accessors typed by key. Here a class with two fields, kept for the session.
- `assets.ts`: a URL resolver extension and a JSON manifest. Here it loads the bundles of the generated manifest.
- `navigation.ts`: screens passed as constructors, with data of any type. Here screens extend one `AppScreen`
  and their data one `ScreenData`.
- `game/Pool.ts`: pools keyed by constructor, holding `any`. Here keyed by class name.
- `game/Stats.ts`, `utils/i18n.ts`: objects indexed by `keyof typeof`. Here a `Dict`.
- `utils/device.ts`: reads the user agent, which a Rive script cannot.

Edited after the tool, 33 replacements over 13 files:

- Calls to the storage accessors, now reads and writes of its fields.
- Screen data: the three `prepare(data)` signatures and the two calls that pass a data literal.
- A static read through a class value (`Class.SYSTEM_ID`), now the class's name.
- A parameter that is a row number or the words `'top'` and `'bottom'`, split in two.
- A list holding two unrelated classes, given a base class.
- A class TypeScript accepts as a `System` by shape alone, now saying so.
- A stand-in object cast to `Bubble` and never checked, now typed as what it is.
- A call that hands the pool a class where it means an instance, which `any` hid.
- The page visibility listeners, which have nothing to listen to.

What is not checked: the game was played in the headless previewer by scripted clicks, so sound was not heard,
and it was not compared side by side with the original running in a browser.

## A second game: Puzzling Potions

`samples/potions` holds the same for PixiJS's match three game. It was ported to see what a second game would run
into, and what it ran into that was not particular to it went into the tool and the library.

```sh
node tools/port.mjs vendor/open-games/puzzling-potions/src out/potions --assets=vendor/open-games/puzzling-potions/raw-assets
node samples/potions/finish.mjs out/potions
rive out/potions
```

Written by hand:

- `utils/storage.ts`, `utils/assets.ts`, `utils/pool.ts`: as in Bubbo Bubbo, `localStorage` with JSON, a fetched
  manifest and a pool keyed by constructor.
- `utils/throttle.ts`: a `Record<string, unknown>` of timeout handles. Here a list of the names still waiting.
- `ui/Label.ts`: a `Text` whose style is the game's defaults spread under the caller's `TextStyle` or options.

Edited after the tool, 16 replacements over 10 files:

- A table of classes built with arguments (`new availableSpecials[name](match3, type)`), now a function.
- A static read through a class value (`ctor.assetBundles`), now looked up by the class's name.
- Texts read by a name made at run time (`i18n[mode + 'Mode']`).
- `randomItem`, which picks from a list or from an object's values, now from a list only.
- A reach into a tween's private promise (`tween['_prom']()`), now `tween.settle()`.
- A `name` field and a `tint` accessor declared over the library's own.
- `tileTransform.rotation`, here `tileRotation`, and the version number Vite defines at build time.
- A test of the stats read back from storage, which the hand written storage answers as the stats themselves.

The dragon and the cauldron are Spine animations, drawn and animated by [`spine/`](#spine); the timer on the
cauldron follows its bone. Checked the same way as Bubbo Bubbo: played headless by scripted pointer events through
the home screen, a game with matches, the results, and the settings and pause popups.

## Spine

`spine/` is Esoteric Software's Spine runtime in AnimaScript: `spine-core` 4.2 ported by `tools/port.mjs` with the
edits recorded in `spine/port/edits.mjs`, and a `Spine` display object written by hand that draws a skeleton's
triangles as `lib/mesh.as` draws a mesh's. It is kept out of `lib/` because it is **not MIT**: it is under the Spine
Runtimes License, which asks every user of a product that includes it to have their own Spine Editor licence. The
tool copies it into a project only when the project's source imports Spine.

```ts
import { Spine } from '@esotericsoftware/spine-pixi-v8';

const dragon = Spine.from({ skeleton: 'common/dragon-skeleton.json', atlas: 'common/dragon-skeleton.atlas' });
dragon.state.setAnimation(0, 'dragon-idle', true);
```

[`spine/README.md`](spine/README.md) has the licence terms, what is covered and checked, how the skeleton and atlas
files are named in a project, what a frame of a skeleton costs, and how to regenerate the port from upstream.

## Layout

```
lib/        the library; lib/pixi.as exports all of it
spine/      the Spine runtime, under its own licence; spine/index.as exports all of it
tools/      port.mjs, the porting tool; examples.mjs, the scoreboard
examples/   official PixiJS examples as the tool ported them, and their assets
samples/    TypeScript sources to try the tool on, and what finishes Bubbo Bubbo and Puzzling Potions by hand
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

`spine/` is the exception: it is derived from the Spine Runtimes and is under the Spine Runtimes License
(`spine/LICENSE`), not MIT.
