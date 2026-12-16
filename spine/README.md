# Spine for pixi-as

This directory is a port of Esoteric Software's Spine Runtimes to AnimaScript: `spine-core` 4.2, and a `Spine`
display object for pixi-as that does what `@esotericsoftware/spine-pixi-v8` does.

**It is not under pixi-as's MIT licence.** Everything here is derived from the Spine Runtimes and is under the
Spine Runtimes License Agreement in [`LICENSE`](LICENSE), which every file here carries. Under it, each user of a product
that includes this code must have their own [Spine Editor licence](https://esotericsoftware.com/spine-editor-license),
and a redistribution in any form must include the licence and copyright notice. Nothing in `lib/` depends on this
directory, and the porting tool copies it into a project only when the project's source imports Spine.

## What is here

```
core/            spine-core, as the porting tool wrote it from spine-ts/spine-core/src (generated, do not edit)
Spine.as         the display object: a pixi-as Container that poses and draws a skeleton (written by hand)
SpineTexture.as  an atlas page's image as a pixi-as texture (written by hand)
index.as         exports all of it; a ported project imports from here
port/regen.mjs   regenerates core/ and port/types/core/
port/edits.mjs   what the tool leaves for a person, as edits over its output and over the declarations
port/types/      the declarations the porting tool reads a game's use of Spine against
```

## Use

A game that imports from `@esotericsoftware/spine-pixi-v8` or `@esotericsoftware/spine-core` ports as it is: the
tool points the imports at `spine/index` and copies this directory into the project. By hand, copy `LICENSE`,
`README.md`, the `.as` files and `core/` into a project beside `lib/`.

```ts
const dragon = Spine.from({ skeleton: 'dragon-skeleton.json', atlas: 'dragon-skeleton.atlas', scale: 0.5 });
dragon.state.setAnimation(0, 'dragon-idle', true);
stage.addChild(dragon);
```

Assets are the project's files. The Rive CLI names a file without its last extension, so a skeleton's JSON and its
atlas would share a name; the tool's `--assets` copy renames them apart, and by hand the same naming is needed:

| Upstream file | In the project | Read as |
| --- | --- | --- |
| `name.json` | `name.json` | the skeleton's JSON |
| `name.skel` | `name.skel.bin` | the skeleton's binary |
| `name.atlas` | `name.atlas.txt` | the atlas |
| `name.png` | `name.png` | the page the atlas names |

An atlas page saved with premultiplied alpha (`pma:true`) is drawn here as straight alpha, so its edges would come
out dark. The tool's `--assets` copy rewrites such a page's PNG as straight alpha and marks the atlas `pma:false`;
a page that reaches the runtime still premultiplied is drawn as it is and says so once in the log.

## What works

Checked by posing skeletons here and in upstream's JavaScript and comparing every bone's world transform, every
region, mesh, path and clipping attachment's world vertices, every slot's colour, the draw order and the events
fired: skeleton JSON and binary, atlases, bone, slot, deform, draw order and event timelines, IK, transform, path
and physics constraints, skins, clipping, and `AnimationState` with queued animations and mixing.

Numbers are kept in plain lists of `f64`, the path spine-core itself takes where typed arrays are missing, so the
results match upstream run that way to about 1e-13. Upstream with `Float32Array` differs from both by its own
rounding, up to about 1e-4.

The display object draws region and mesh attachments through the atlas with slot colour and alpha, the four blend
modes, draw order and clipping, and has `Spine.from`, `skeleton`, `state`, `autoUpdate`, `update`,
`beforeUpdateWorldTransforms`, `afterUpdateWorldTransforms`, and `addSlotObject`, `removeSlotObject` and
`getSlotObject`. An object added to a slot follows the slot's bone, alpha and colour and is drawn at the slot's
place in the draw order, between the slots under it and the slots over it.

`new Spine(options)` takes upstream's options: `skeletonData`, `autoUpdate`, `ticker` and a container's own (`x`,
`alpha`, ...). Upstream also takes the skeleton data alone, `new Spine(skeletonData)`; the tool writes that as
`new Spine({ skeletonData })`, which is how to write it by hand.

Not here:

- Dark tint (two colour tinting): a skeleton with dark colours, or `darkTint: true`, draws without them and says so
  once in the log.
- `boundsProvider`: the option is taken and says once in the log that it is not honoured; a skeleton's bounds are
  those of what its pose draws. Upstream's provider classes are not ported.
- The debug renderer, and the bone position helpers of upstream's display object.
- `AssetManagerBase`, `TextureAtlas.setTextures` and the polyfills: assets come from the project through pixi-as's
  `Assets`.
- `AnimationStateAdapter`: a listener is an object of the callbacks it wants (`{ complete: (entry) => ... }`), not
  a class with methods.

The declarations in `port/types/` leave these out too, so the tool names a game's use of one where it stands
(`the Spine port has no 'AnimationStateAdapter'`) instead of leaving it to fail in the compile.

## Cost

Milliseconds for one frame of one skeleton (`update` and the pose that fills its triangles), timed in the headless
Rive CLI on an Apple M5 Max that other work was loading, as the least of five or six runs of 300 frames. The cost
for each skeleton is the same from 1 to 50 of them. Nothing was timed on a phone or in a browser.

| Skeleton | Interpreted (the CLI's default) | Compiled ahead of time (`RIVE_WAMRC`) |
| --- | --- | --- |
| Potions' dragon (18 bones, 17 meshes, 68 vertices) | 0.029 | 0.002 |
| spineboy-pro (67 bones, 52 slots, 322 mesh vertices) | 0.11 | 0.010 |
| raptor-pro (76 bones, 36 slots, 583 mesh vertices) | 0.23 | 0.025 |

Interpreted, `state.apply` is about a tenth of it, `updateWorldTransform` a sixth to a quarter, the attachments'
world vertices a quarter to two fifths, and filling the vertex, uv and triangle buffers a third. Compiled, the buffer
fill is over half, because each vertex is a call to the host. The draw calls themselves are 0.003 to 0.007 more
interpreted and 0.001 to 0.002 compiled; what the GPU then does is not in these figures.

Timelines and world vertices held in `Float64Array` instead of lists were tried: the vertex computation alone came
out 10 to 15% quicker and the frame 0 to 5%, inside the noise of the machine, so the port keeps upstream's lists.
Bone matrices are fields of each bone upstream, not arrays, so there is nothing to change there.

## Regenerating

```sh
git clone --depth 1 -b 4.2 https://github.com/EsotericSoftware/spine-runtimes vendor/spine-runtimes
node spine/port/regen.mjs
```

This runs `tools/port.mjs` over every file of `spine-ts/spine-core/src`, applies the edits recorded in
`port/edits.mjs`, puts the licence header on any file upstream left without one, and writes `core/` and
`port/types/core/`. The declarations get edits of their own there (`TYPE_EDITS`), which take out what the port does
not have. It says how many edits applied and names any that no longer match. `--out=<dir>` writes the
port somewhere else to compare, and `--diagnostics` lists what the tool marked.
