/******************************************************************************
 * Spine Runtimes License Agreement
 * Last updated April 5, 2025. Replaces all prior versions.
 *
 * Copyright (c) 2013-2025, Esoteric Software LLC
 *
 * Integration of the Spine Runtimes into software or otherwise creating
 * derivative works of the Spine Runtimes is permitted under the terms and
 * conditions of Section 2 of the Spine Editor License Agreement:
 * http://esotericsoftware.com/spine-editor-license
 *
 * Otherwise, it is permitted to integrate the Spine Runtimes into software
 * or otherwise create derivative works of the Spine Runtimes (collectively,
 * "Products"), provided that each user of the Products must obtain their own
 * Spine Editor license and redistribution of the Products in any form must
 * include this license and copyright notice.
 *
 * THE SPINE RUNTIMES ARE PROVIDED BY ESOTERIC SOFTWARE LLC "AS IS" AND ANY
 * EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 * WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 * DISCLAIMED. IN NO EVENT SHALL ESOTERIC SOFTWARE LLC BE LIABLE FOR ANY
 * DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 * (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES,
 * BUSINESS INTERRUPTION, OR LOSS OF USE, DATA, OR PROFITS) HOWEVER CAUSED AND
 * ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
 * THE SPINE RUNTIMES, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 *****************************************************************************/
// What the porting tool leaves for a person in spine-core, as edits over its output.
// An edit is [old, new], replaced wherever it stands, old a text or a pattern, or { from, to, with }: the first stretch from one text through the other.

// Not ported: loading over the network and polyfills for old browsers.
export const SKIP = ['AssetManagerBase', 'polyfills'];

// Written by hand in spine/core, and left alone by regen.
export const HAND = [];

export const EVERYWHERE = [];

export const EDITS = {
    "index": [
        ["export * from './AssetManagerBase';\n", ""],
        ["export * from './polyfills';\n", ""],
    ],
    // Pages get their textures from the display object, not from an asset manager.
    "TextureAtlas": [
        ["import { AssetManagerBase } from \"./AssetManagerBase\";\n", ""],
        { from: "    setTextures(assetManager: AssetManagerBase", to: "    }\n\n", with: "" },
    ],
    // The list of each slot's attachments is grown with gaps, which a list of dictionaries cannot hold: empty ones fill them.
    "Skin": [
        ["if (slotIndex >= attachments.length) attachments.length = <i32>(slotIndex + 1);", "while (attachments.length <= slotIndex) attachments.push(new Dict<Attachment>());"],
    ],
    "Utils": [
        // Numbers are kept in plain lists, as spine-core does where typed arrays are missing.
        ["static SUPPORTS_TYPED_ARRAYS: bool = typeof (Float32Array) != \"undefined\";", "static SUPPORTS_TYPED_ARRAYS: bool = false;"],
        ["        if (Utils.SUPPORTS_TYPED_ARRAYS)\n            return new Float32Array(<i32>size)\n        else {", "        {"],
        ["        if (Utils.SUPPORTS_TYPED_ARRAYS)\n            return new Int16Array(<i32>size)\n        else {", "        {"],
        ["return Utils.SUPPORTS_TYPED_ARRAYS ? new Float32Array(array) : array;", "return array;"],
        // The fill value is `any` with a default of 0, which no one type parameter can be: lists of numbers are sized
        // with a zero and other lists name what fills them.
        {
            from: "    static setArraySize<T>",
            to: "return Utils.setArraySize(array, size, value);\n    }",
            with: `    static setArraySize(array: Array<f64>, size: f64, value: f64 = 0): Array<f64> {
        resize(array, size, value);
        return array;
    }

    static ensureArrayCapacity<T>(array: Array<T>, size: f64, value: T): Array<T> {
        if (array.length < size) resize(array, size, value);
        return array;
    }`,
        },
        // A pooled item is asked for a reset method it may not have; track entries are reset when they are obtained.
        ["        if ((item).reset) (item).reset();\n", ""],
    ],
    "Skeleton": [
        ["Utils.setArraySize(temp, verticesLength, Json.of(0))", "Utils.setArraySize(temp, verticesLength)"],
    ],
    "AnimationState": [
        // A game gives a listener as an object of the callbacks it wants, so they are fields to set here, not methods to override.
        [/^    (\w+)(\(entry: TrackEntry(?:, event: Event)?\)): void \{\}$/gm, "    $1: ($2 => void)? = null;"],
        [/if \(true\) listener\.(\w+)\(/g, "if (listener.$1 != null) listener.$1("],
        [/if \(entry\.listener != null && true\) entry\.listener\.(\w+)\(/g, "if (entry.listener != null && entry.listener.$1 != null) entry.listener.$1("],
        { from: "export abstract class AnimationStateAdapter", to: "    }\n}\n\n", with: "" },
        ["Utils.ensureArrayCapacity(this.tracks, index + 1, Json.NULL);", "Utils.ensureArrayCapacity(this.tracks, index + 1, null);"],
        // The queue is one list of event types, entries and events side by side; here it is a list of each.
        ["objects: Array<Json> = [];", "types: Array<EventType> = [];\n    entries: Array<TrackEntry> = [];\n    events: Array<Event?> = [];"],
        ["this.objects.push(EventType.", "this.events.push(null);\n        this.types.push(EventType."],
        ["this.objects.push(entry);", "this.entries.push(entry);"],
        ["this.objects.push(event);", "this.events[this.events.length - 1] = event;"],
        {
            from: "        let objects = this.objects;",
            to: "let entry = objects[i + 1] as TrackEntry;",
            with: "        for (let i = 0; i < this.types.length; i++) {\n            let type = this.types[i];\n            let entry = this.entries[i];",
        },
        ["let event = objects[<i32>(i++ + 2)] as Event;", "let event = this.events[i]!;"],
        ["this.objects.length = 0;", "this.types.length = 0;\n        this.entries.length = 0;\n        this.events.length = 0;"],
    ],
    "SkeletonBinary": [
        // A variable nothing assigns or reads.
        ["for (let i = 0, nn; i < n; i++) {", "for (let i = 0; i < n; i++) {"],
        // The skins list is sized before it is filled, which a list that grows as it is stored to does not need.
        ["Utils.setArraySize(skeletonData.skins, n = i + input.readInt(true));", "n = i + input.readInt(true);"],
        // The skin starts as an untyped null, so the checker does not see its list.
        ["skin.bones.length = input.readInt(true);", "skin.bones.length = <i32>input.readInt(true);"],
        // A parameter's default cannot read an earlier parameter here.
        {
            from: "    constructor (data: Uint8Array, public strings",
            to: "    }\n",
            with: `    public strings: Array<string> = new Array<string>();
    private index: f64 = 0;
    private buffer: DataView;

    constructor (data: Uint8Array) {
        this.buffer = new DataView(data.buffer);
    }
`,
        },
    ],
    // One method stands for two signatures told apart at run time by the type of an argument; only the current one is kept.
    "SkeletonClipping": [
        {
            from: "    clipTriangles(vertices: NumberArrayLike, verticesLengthOrTriangles",
            to: "this.clipTrianglesNoRender(vertices, triangles, trianglesLength);\n    }",
            with: `    clipTriangles(vertices: NumberArrayLike, triangles: NumberArrayLike, trianglesLength: f64, uvs: NumberArrayLike? = null, light: Color? = null, dark: Color? = null, twoColor: bool = false): void {
        if (uvs != null && light != null && dark != null) this.clipTrianglesRender(vertices, triangles, trianglesLength, uvs, light, dark, twoColor);
        else this.clipTrianglesNoRender(vertices, triangles, trianglesLength);
    }`,
        },
    ],
};

// The same over the declarations the tool reads a game against, so they offer what the port offers and no more.
export const TYPE_EDITS = {
    "index": [
        ["export * from './AssetManagerBase.js';\n", ""],
        ["export * from './polyfills.js';\n", ""],
    ],
    "TextureAtlas": [
        ["import { AssetManagerBase } from \"./AssetManagerBase.js\";\n", ""],
        ["    setTextures(assetManager: AssetManagerBase, pathPrefix?: string): void;\n", ""],
    ],
    "AnimationState": [
        ["export interface AnimationStateListener {", "export declare class AnimationStateListener {"],
        { from: "export declare abstract class AnimationStateAdapter", to: "}\n", with: "" },
        ["    objects: Array<any>;", "    types: Array<EventType>;\n    entries: Array<TrackEntry>;\n    events: Array<Event | null>;"],
    ],
    "Utils": [
        ["export type NumberArrayLike = Array<number> | Float32Array;", "export type NumberArrayLike = Array<number>;"],
        ["export type IntArrayLike = Array<number> | Int16Array;", "export type IntArrayLike = Array<number>;"],
        ["static toFloatArray(array: Array<number>): number[] | Float32Array<ArrayBuffer>;", "static toFloatArray(array: Array<number>): number[];"],
        ["static setArraySize<T>(array: Array<T>, size: number, value?: any): Array<T>;", "static setArraySize(array: Array<number>, size: number, value?: number): Array<number>;"],
        ["static ensureArrayCapacity<T>(array: Array<T>, size: number, value?: any): Array<T>;", "static ensureArrayCapacity<T>(array: Array<T>, size: number, value: T): Array<T>;"],
    ],
    "SkeletonBinary": [
        ["readSkeletonData(binary: Uint8Array | ArrayBuffer): SkeletonData;", "readSkeletonData(binary: Uint8Array): SkeletonData;"],
        ["constructor(data: Uint8Array | ArrayBuffer, strings?: string[], index?: number, buffer?: DataView<ArrayBufferLike>);", "constructor(data: Uint8Array);"],
    ],
    "SkeletonClipping": [
        [/^    \/\*\*\n +\* @deprecated .*\n +\*\/\n    clipTriangles\(vertices: NumberArrayLike, verticesLength: number, .*\n/gm, ""],
    ],
};
