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
import { Dict, int32, Json, numberAt, performance, resize, str, textAt } from '../../lib/pixi';
import { Skeleton } from "./Skeleton";
import { MixBlend } from "./Animation";

export class IntSet {
    array: Array<f64> = new Array<f64>();

    add(value: f64): bool {
        let contains = this.contains(value);
        this.array[<i32>(<f64><i32>value)] = <f64><i32>value;
        return !contains;
    }

    contains(value: f64): bool {
        return !isNaN(numberAt(this.array, <f64><i32>value));
    }

    remove(value: f64) {
        this.array[<i32>(<f64><i32>value)] = NaN;
    }

    clear() {
        this.array.length = 0;
    }
}

export class StringSet {
    entries: Dict<bool> = new Dict<bool>();
    size: f64 = 0;

    add(value: string): bool {
        let contains = this.entries[value];
        this.entries[value] = true;
        if (!contains) {
            this.size++;
            return true;
        }
        return false;
    }

    addAll(values: Array<string>): bool {
        let oldSize: f64 = this.size;
        for (let i = 0, n = values.length; i < n; i++)
            this.add(textAt(values, i));
        return oldSize != this.size;
    }

    contains(value: string): bool {
        return this.entries[value];
    }

    clear() {
        this.entries = new Dict<bool>();
        this.size = 0;
    }
}

export type NumberArrayLike = Array<f64>;

export type IntArrayLike = Array<f64>;

export interface Disposable {
    dispose (): void;
}

export interface Restorable {
    restore (): void;
}

export class Color {
    public static WHITE: Color = new Color(1, 1, 1, 1);
    public static RED: Color = new Color(1, 0, 0, 1);
    public static GREEN: Color = new Color(0, 1, 0, 1);
    public static BLUE: Color = new Color(0, 0, 1, 1);
    public static MAGENTA: Color = new Color(1, 0, 1, 1);

    constructor (public r: f64 = 0, public g: f64 = 0, public b: f64 = 0, public a: f64 = 0) {
    }

    set(r: f64, g: f64, b: f64, a: f64): Color {
        this.r = r;
        this.g = g;
        this.b = b;
        this.a = a;
        return this.clamp();
    }

    setFromColor(c: Color): Color {
        this.r = c.r;
        this.g = c.g;
        this.b = c.b;
        this.a = c.a;
        return this;
    }

    setFromString(hex: string): Color {
        hex = hex.charAt(0) == '#' ? hex.substr(1) : hex;
        this.r = parseInt(hex.substr(0, 2), 16) / 255;
        this.g = parseInt(hex.substr(2, 2), 16) / 255;
        this.b = parseInt(hex.substr(4, 2), 16) / 255;
        this.a = hex.length != 8 ? 1 : parseInt(hex.substr(6, 2), 16) / 255;
        return this;
    }

    add(r: f64, g: f64, b: f64, a: f64): Color {
        this.r += r;
        this.g += g;
        this.b += b;
        this.a += a;
        return this.clamp();
    }

    clamp(): Color {
        if (this.r < 0) this.r = 0;
        else if (this.r > 1) this.r = 1;

        if (this.g < 0) this.g = 0;
        else if (this.g > 1) this.g = 1;

        if (this.b < 0) this.b = 0;
        else if (this.b > 1) this.b = 1;

        if (this.a < 0) this.a = 0;
        else if (this.a > 1) this.a = 1;
        return this;
    }

    static rgba8888ToColor(color: Color, value: f64) {
        color.r = (<f64>(<u32>int32((<f64>(int32(value) & int32(0xff000000)))) >>> <u32>int32(24))) / 255;
        color.g = (<f64>(<u32>int32((<f64>(int32(value) & int32(0x00ff0000)))) >>> <u32>int32(16))) / 255;
        color.b = (<f64>(<u32>int32((<f64>(int32(value) & int32(0x0000ff00)))) >>> <u32>int32(8))) / 255;
        color.a = ((<f64>(int32(value) & int32(0x000000ff)))) / 255;
    }

    static rgb888ToColor(color: Color, value: f64) {
        color.r = (<f64>(<u32>int32((<f64>(int32(value) & int32(0x00ff0000)))) >>> <u32>int32(16))) / 255;
        color.g = (<f64>(<u32>int32((<f64>(int32(value) & int32(0x0000ff00)))) >>> <u32>int32(8))) / 255;
        color.b = ((<f64>(int32(value) & int32(0x000000ff)))) / 255;
    }

    toRgb888(): f64 {
        const hex = (x: f64): string => ("0" + (x * 255).toString(16)).slice(-2);
        return parseFloat("0x" + hex(this.r) + hex(this.g) + hex(this.b));
    }

    static fromString(hex: string, color: Color = new Color()): Color {
        return color.setFromString(hex);
    }
}

export class MathUtils {
    static PI: f64 = 3.1415927;
    static PI2: f64 = MathUtils.PI * 2;
    static invPI2: f64 = 1 / MathUtils.PI2;
    static radiansToDegrees: f64 = 180 / MathUtils.PI;
    static radDeg: f64 = MathUtils.radiansToDegrees;
    static degreesToRadians: f64 = MathUtils.PI / 180;
    static degRad: f64 = MathUtils.degreesToRadians;

    static clamp(value: f64, min: f64, max: f64): f64 {
        if (value < min) return min;
        if (value > max) return max;
        return value;
    }

    static cosDeg(degrees: f64): f64 {
        return Math.cos(degrees * MathUtils.degRad);
    }

    static sinDeg(degrees: f64): f64 {
        return Math.sin(degrees * MathUtils.degRad);
    }

    static atan2Deg(y: f64, x: f64): f64 {
        return Math.atan2(y, x) * MathUtils.degRad;
    }

    static signum(value: f64): f64 {
        return value > 0 ? 1 : value < 0 ? -1 : 0;
    }

    static toInt(x: f64): f64 {
        return x > 0 ? Math.floor(x) : Math.ceil(x);
    }

    static cbrt(x: f64): f64 {
        let y: f64 = Math.pow(Math.abs(x), <f64>1 / 3);
        return x < 0 ? -y : y;
    }

    static randomTriangular(min: f64, max: f64): f64 {
        return MathUtils.randomTriangularWith(min, max, (min + max) * 0.5);
    }

    static randomTriangularWith(min: f64, max: f64, mode: f64): f64 {
        let u: f64 = Math.random();
        let d: f64 = max - min;
        if (u <= (mode - min) / d) return min + Math.sqrt(u * d * (mode - min));
        return max - Math.sqrt((1 - u) * d * (max - mode));
    }

    static isPowerOfTwo(value: f64): bool {
        return value != 0 && (<f64>(int32(value) & int32((value - 1)))) == 0;
    }
}

export abstract class Interpolation {
    protected abstract applyInternal (a: f64): f64;
    apply(start: f64, end: f64, a: f64): f64 {
        return start + (end - start) * this.applyInternal(a);
    }
}

export class Pow extends Interpolation {
    protected power: f64 = 2;

    constructor (power: f64) {
        super();
        this.power = power;
    }

    applyInternal(a: f64): f64 {
        if (a <= 0.5) return Math.pow(a * 2, this.power) / 2;
        return Math.pow((a - 1) * 2, this.power) / (this.power % 2 == 0 ? -2 : 2) + 1;
    }
}

export class PowOut extends Pow {
    constructor (power: f64) {
        super(power);
    }

    applyInternal(a: f64): f64 {
        return Math.pow(a - 1, this.power) * (this.power % 2 == 0 ? -1 : 1) + 1;
    }
}

export class Utils {
    static SUPPORTS_TYPED_ARRAYS: bool = false;

    static arrayCopy<T>(source: Array<T>, sourceStart: f64, dest: Array<T>, destStart: f64, numElements: f64) {
        for (let i: f64 = sourceStart, j: f64 = destStart; i < sourceStart + numElements; i++, j++) {
            dest[<i32>j] = source[<i32>i];
        }
    }

    static arrayFill<T>(array: Array<T>, fromIndex: f64, toIndex: f64, value: T) {
        for (let i: f64 = fromIndex; i < toIndex; i++)
            array[<i32>i] = value;
    }

    static setArraySize(array: Array<f64>, size: f64, value: f64 = 0): Array<f64> {
        resize(array, size, value);
        return array;
    }

    static ensureArrayCapacity<T>(array: Array<T>, size: f64, value: T): Array<T> {
        if (array.length < size) resize(array, size, value);
        return array;
    }

    static newArray<T>(size: f64, defaultValue: T): Array<T> {
        let array = new Array<T>(<i32>size);
        for (let i = 0; i < size; i++) array[i] = defaultValue;
        return array;
    }

    static newFloatArray(size: f64): NumberArrayLike {
        {
            let array = new Array<f64>(<i32>size);
            for (let i = 0; i < array.length; i++) array[i] = 0;
            return array;
        }
    }

    static newShortArray(size: f64): IntArrayLike {
        {
            let array = new Array<f64>(<i32>size);
            for (let i = 0; i < array.length; i++) array[i] = 0;
            return array;
        }
    }

    static toFloatArray(array: Array<f64>): Array<f64> {
        return array;
    }

    static toSinglePrecision(value: f64): f64 {
        return Utils.SUPPORTS_TYPED_ARRAYS ? Math.fround(value) : value;
    }

    // This function is used to fix WebKit 602 specific issue described at http://esotericsoftware.com/forum/iOS-10-disappearing-graphics-10109
    static webkit602BugfixHelper(alpha: f64, blend: MixBlend) {
    }

    static contains<T>(array: Array<T>, element: T, identity: bool = true): bool {
        for (let i = 0; i < array.length; i++)
            if (array[i] == element) return true;
        return false;
    }

    static enumValue(type: Json, name: string): Json {
        return type.get(name.charAt(0).toUpperCase() + name.slice(1));
    }
}

export class DebugUtils {
    static logBones(skeleton: Skeleton) {
        for (let i = 0; i < skeleton.bones.length; i++) {
            let bone = skeleton.bones[i];
            console.log(bone.data.name + ", " + str(bone.a) + ", " + str(bone.b) + ", " + str(bone.c) + ", " + str(bone.d) + ", " + str(bone.worldX) + ", " + str(bone.worldY));
        }
    }
}

export class Pool<T> {
    private items: Array<T> = new Array<T>();
    private instantiator: () => T;

    constructor (instantiator: () => T) {
        this.instantiator = instantiator;
    }

    obtain(): T {
        return this.items.length > 0 ? this.items.pop()! : this.instantiator();
    }

    free(item: T) {
        this.items.push(item);
    }

    freeAll(items: Array<T>) {
        for (let i = 0; i < items.length; i++)
            this.free(items[i]);
    }

    clear() {
        this.items.length = 0;
    }
}

export class Vector2 {
    constructor (public x: f64 = 0, public y: f64 = 0) {
    }

    set(x: f64, y: f64): Vector2 {
        this.x = x;
        this.y = y;
        return this;
    }

    length(): f64 {
        let x: f64 = this.x;
        let y: f64 = this.y;
        return Math.sqrt(x * x + y * y);
    }

    normalize(): Vector2 {
        let len: f64 = this.length();
        if (len != 0) {
            this.x /= len;
            this.y /= len;
        }
        return this;
    }
}

export class TimeKeeper {
    maxDelta: f64 = 0.064;
    framesPerSecond: f64 = 0;
    delta: f64 = 0;
    totalTime: f64 = 0;

    private lastTime: f64 = performance.now() / 1000;
    private frameCount: f64 = 0;
    private frameTime: f64 = 0;

    update() {
        let now: f64 = performance.now() / 1000;
        this.delta = now - this.lastTime;
        this.frameTime += this.delta;
        this.totalTime += this.delta;
        if (this.delta > this.maxDelta) this.delta = this.maxDelta;
        this.lastTime = now;

        this.frameCount++;
        if (this.frameTime > 1) {
            this.framesPerSecond = this.frameCount / this.frameTime;
            this.frameTime = 0;
            this.frameCount = 0;
        }
    }
}

export interface ArrayLike<T> {
    length: f64;
    [n: f64]: T;
}

export class WindowedMean {
    values: Array<f64>;
    addedValues: f64 = 0;
    lastValue: f64 = 0;
    mean: f64 = 0;
    dirty: bool = true;

    constructor (windowSize: f64 = 32) {
        this.values = new Array<f64>(<i32>windowSize);
    }

    hasEnoughData(): bool {
        return this.addedValues >= this.values.length;
    }

    addValue(value: f64) {
        if (this.addedValues < this.values.length) this.addedValues++;
        this.values[<i32>(this.lastValue++)] = value;
        if (this.lastValue > this.values.length - 1) this.lastValue = 0;
        this.dirty = true;
    }

    getMean(): f64 {
        if (this.hasEnoughData()) {
            if (this.dirty) {
                let mean: f64 = 0;
                for (let i = 0; i < this.values.length; i++)
                    mean += this.values[i];
                this.mean = mean / this.values.length;
                this.dirty = false;
            }
            return this.mean;
        }
        return 0;
    }
}

