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
import { at, int32, numberAt, resize, str } from '../../lib/pixi';
import { VertexAttachment, Attachment } from "./attachments/Attachment";
import { IkConstraint } from "./IkConstraint";
import { PathConstraint } from "./PathConstraint";
import { Skeleton } from "./Skeleton";
import { Slot } from "./Slot";
import { TransformConstraint } from "./TransformConstraint";
import { StringSet, Utils, MathUtils, NumberArrayLike } from "./Utils";
import { Event } from "./Event";
import { HasTextureRegion } from "./attachments/HasTextureRegion";
import { SequenceMode, SequenceModeValues } from "./attachments/Sequence";
import { PhysicsConstraint } from "./PhysicsConstraint";
import { PhysicsConstraintData } from "./PhysicsConstraintData";
import { Inherit } from "./BoneData";

class PropertyItem {
    rotate: f64 = 0;
    x: f64 = 0;
    y: f64 = 0;
    scaleX: f64 = 0;
    scaleY: f64 = 0;
    shearX: f64 = 0;
    shearY: f64 = 0;
    inherit: f64 = 0;
    rgb: f64 = 0;
    alpha: f64 = 0;
    rgb2: f64 = 0;
    attachment: f64 = 0;
    deform: f64 = 0;
    event: f64 = 0;
    drawOrder: f64 = 0;
    ikConstraint: f64 = 0;
    transformConstraint: f64 = 0;
    pathConstraintPosition: f64 = 0;
    pathConstraintSpacing: f64 = 0;
    pathConstraintMix: f64 = 0;
    physicsConstraintInertia: f64 = 0;
    physicsConstraintStrength: f64 = 0;
    physicsConstraintDamping: f64 = 0;
    physicsConstraintMass: f64 = 0;
    physicsConstraintWind: f64 = 0;
    physicsConstraintGravity: f64 = 0;
    physicsConstraintMix: f64 = 0;
    physicsConstraintReset: f64 = 0;
    sequence: f64 = 0;
}

/** A simple container for a list of timelines and a name. */
export class Animation {
    /** The animation's name, which is unique across all animations in the skeleton. */
    name: string;
    timelines: Array<Timeline> = [];
    timelineIds: StringSet = new StringSet();

    /** The duration of the animation in seconds, which is the highest time of all keys in the timeline. */
    duration: f64;

    constructor (name: string, timelines: Array<Timeline>, duration: f64) {
        if (!name) throw new Error("name cannot be null.");
        this.name = name;
        this.setTimelines(timelines);
        this.duration = duration;
    }

    setTimelines(timelines: Array<Timeline>) {
        if (!timelines) throw new Error("timelines cannot be null.");
        this.timelines = timelines;
        this.timelineIds.clear();
        for (let i = 0; i < timelines.length; i++)
            this.timelineIds.addAll(timelines[i].getPropertyIds());
    }

    hasTimeline(ids: Array<string>): bool {
        for (let i = 0; i < ids.length; i++)
            if (this.timelineIds.contains(ids[i])) return true;
        return false;
    }

    /** Applies all the animation's timelines to the specified skeleton.
    *
    * See Timeline {@link Timeline#apply(Skeleton, float, float, Array, float, MixBlend, MixDirection)}.
    * @param loop If true, the animation repeats after {@link #getDuration()}.
    * @param events May be null to ignore fired events. */
    apply(skeleton: Skeleton, lastTime: f64, time: f64, loop: bool, events: Array<Event>, alpha: f64, blend: MixBlend, direction: MixDirection) {
        if (!skeleton) throw new Error("skeleton cannot be null.");

        if (loop && this.duration != 0) {
            time %= this.duration;
            if (lastTime > 0) lastTime %= this.duration;
        }

        let timelines = this.timelines;
        for (let i = 0, n = timelines.length; i < n; i++)
            timelines[i].apply(skeleton, lastTime, time, events, alpha, blend, direction);
    }
}

/** Controls how a timeline value is mixed with the setup pose value or current pose value when a timeline's `alpha`
* < 1.
*
* See Timeline {@link Timeline#apply(Skeleton, float, float, Array, float, MixBlend, MixDirection)}. */
export enum MixBlend {
    /** Transitions from the setup value to the timeline value (the current value is not used). Before the first key, the setup
    * value is set. */
    setup,
    /** Transitions from the current value to the timeline value. Before the first key, transitions from the current value to
    * the setup value. Timelines which perform instant transitions, such as {@link DrawOrderTimeline} or
    * {@link AttachmentTimeline}, use the setup value before the first key.
    *
    * `first` is intended for the first animations applied, not for animations layered on top of those. */
    first,
    /** Transitions from the current value to the timeline value. No change is made before the first key (the current value is
    * kept until the first key).
    *
    * `replace` is intended for animations layered on top of others, not for the first animations applied. */
    replace,
    /** Transitions from the current value to the current value plus the timeline value. No change is made before the first key
    * (the current value is kept until the first key).
    *
    * `add` is intended for animations layered on top of others, not for the first animations applied. Properties
    * keyed by additive animations must be set manually or by another animation before applying the additive animations, else
    * the property values will increase continually. */
    add
}

/** Indicates whether a timeline's `alpha` is mixing out over time toward 0 (the setup or current pose value) or
* mixing in toward 1 (the timeline's value).
*
* See Timeline {@link Timeline#apply(Skeleton, float, float, Array, float, MixBlend, MixDirection)}. */
export enum MixDirection {
    mixIn, mixOut
}

const Property: PropertyItem = {
    rotate: 0,
    x: 1,
    y: 2,
    scaleX: 3,
    scaleY: 4,
    shearX: 5,
    shearY: 6,
    inherit: 7,

    rgb: 8,
    alpha: 9,
    rgb2: 10,

    attachment: 11,
    deform: 12,

    event: 13,
    drawOrder: 14,

    ikConstraint: 15,
    transformConstraint: 16,

    pathConstraintPosition: 17,
    pathConstraintSpacing: 18,
    pathConstraintMix: 19,

    physicsConstraintInertia: 20,
    physicsConstraintStrength: 21,
    physicsConstraintDamping: 22,
    physicsConstraintMass: 23,
    physicsConstraintWind: 24,
    physicsConstraintGravity: 25,
    physicsConstraintMix: 26,
    physicsConstraintReset: 27,

    sequence: 28,
}

/** The interface for all timelines. */
export abstract class Timeline {
    propertyIds: Array<string>;
    frames: NumberArrayLike;

    constructor (frameCount: f64, propertyIds: Array<string>) {
        this.propertyIds = propertyIds;
        this.frames = Utils.newFloatArray(frameCount * this.getFrameEntries());
    }

    getPropertyIds(): Array<string> {
        return this.propertyIds;
    }

    getFrameEntries(): f64 {
        return 1;
    }

    getFrameCount(): f64 {
        return this.frames.length / this.getFrameEntries();
    }

    getDuration(): f64 {
        return this.frames[<i32>(this.frames.length - this.getFrameEntries())];
    }

    abstract apply (skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection): void;

    static search1(frames: NumberArrayLike, time: f64): f64 {
        let n: f64 = frames.length;
        for (let i = 1; i < n; i++)
            if (frames[i] > time) return i - 1;
        return n - 1;
    }

    static search(frames: NumberArrayLike, time: f64, step: f64): f64 {
        let n: f64 = frames.length;
        for (let i: f64 = step; i < n; i += step)
            if (frames[<i32>i] > time) return i - step;
        return n - step;
    }
}

export interface BoneTimeline {
    /** The index of the bone in {@link Skeleton#bones} that will be changed. */
    boneIndex: f64;
}

export interface SlotTimeline {
    /** The index of the slot in {@link Skeleton#slots} that will be changed. */
    slotIndex: f64;
}

/** The base class for timelines that use interpolation between key frame values. */
export abstract class CurveTimeline extends Timeline {
    protected curves: NumberArrayLike; // type, x, y, ...

    constructor (frameCount: f64, bezierCount: f64, propertyIds: Array<string>) {
        super(frameCount, propertyIds);
        this.curves = Utils.newFloatArray(frameCount + bezierCount * 18/*BEZIER_SIZE*/);
        this.curves[<i32>(frameCount - 1)] = 1/*STEPPED*/;
    }

    /** Sets the specified key frame to linear interpolation. */
    setLinear(frame: f64) {
        this.curves[<i32>frame] = 0/*LINEAR*/;
    }

    /** Sets the specified key frame to stepped interpolation. */
    setStepped(frame: f64) {
        this.curves[<i32>frame] = 1/*STEPPED*/;
    }

    /** Shrinks the storage for Bezier curves, for use when <code>bezierCount</code> (specified in the constructor) was larger
    * than the actual number of Bezier curves. */
    shrink(bezierCount: f64) {
        let size: f64 = this.getFrameCount() + bezierCount * 18/*BEZIER_SIZE*/;
        if (this.curves.length > size) {
            let newCurves = Utils.newFloatArray(size);
            Utils.arrayCopy(this.curves, 0, newCurves, 0, size);
            this.curves = newCurves;
        }
    }

    /** Stores the segments for the specified Bezier curve. For timelines that modify multiple values, there may be more than
    * one curve per frame.
    * @param bezier The ordinal of this Bezier curve for this timeline, between 0 and <code>bezierCount - 1</code> (specified
    *           in the constructor), inclusive.
    * @param frame Between 0 and <code>frameCount - 1</code>, inclusive.
    * @param value The index of the value for this frame that this curve is used for.
    * @param time1 The time for the first key.
    * @param value1 The value for the first key.
    * @param cx1 The time for the first Bezier handle.
    * @param cy1 The value for the first Bezier handle.
    * @param cx2 The time of the second Bezier handle.
    * @param cy2 The value for the second Bezier handle.
    * @param time2 The time for the second key.
    * @param value2 The value for the second key. */
    setBezier(bezier: f64, frame: f64, value: f64, time1: f64, value1: f64, cx1: f64, cy1: f64, cx2: f64, cy2: f64, time2: f64, value2: f64) {
        let curves = this.curves;
        let i: f64 = this.getFrameCount() + bezier * 18/*BEZIER_SIZE*/;
        if (value == 0) curves[<i32>frame] = 2/*BEZIER*/ + i;
        let tmpx: f64 = (time1 - cx1 * 2 + cx2) * 0.03, tmpy: f64 = (value1 - cy1 * 2 + cy2) * 0.03;
        let dddx: f64 = ((cx1 - cx2) * 3 - time1 + time2) * 0.006, dddy: f64 = ((cy1 - cy2) * 3 - value1 + value2) * 0.006;
        let ddx: f64 = tmpx * 2 + dddx, ddy: f64 = tmpy * 2 + dddy;
        let dx: f64 = (cx1 - time1) * 0.3 + tmpx + dddx * 0.16666667, dy: f64 = (cy1 - value1) * 0.3 + tmpy + dddy * 0.16666667;
        let x: f64 = time1 + dx, y: f64 = value1 + dy;
        for (let n: f64 = i + 18/*BEZIER_SIZE*/; i < n; i += 2) {
            curves[<i32>i] = x;
            curves[<i32>(i + 1)] = y;
            dx += ddx;
            dy += ddy;
            ddx += dddx;
            ddy += dddy;
            x += dx;
            y += dy;
        }
    }

    /** Returns the Bezier interpolated value for the specified time.
    * @param frameIndex The index into {@link #getFrames()} for the values of the frame before <code>time</code>.
    * @param valueOffset The offset from <code>frameIndex</code> to the value this curve is used for.
    * @param i The index of the Bezier segments. See {@link #getCurveType(int)}. */
    getBezierValue(time: f64, frameIndex: f64, valueOffset: f64, i: f64): f64 {
        let curves = this.curves;
        if (curves[<i32>i] > time) {
            let x: f64 = this.frames[<i32>frameIndex], y: f64 = this.frames[<i32>(frameIndex + valueOffset)];
            return y + (time - x) / (curves[<i32>i] - x) * (curves[<i32>(i + 1)] - y);
        }
        let n: f64 = i + 18/*BEZIER_SIZE*/;
        for (i += 2; i < n; i += 2) {
            if (curves[<i32>i] >= time) {
                let x: f64 = curves[<i32>(i - 2)], y: f64 = curves[<i32>(i - 1)];
                return y + (time - x) / (curves[<i32>i] - x) * (curves[<i32>(i + 1)] - y);
            }
        }
        frameIndex += this.getFrameEntries();
        let x: f64 = curves[<i32>(n - 2)], y: f64 = curves[<i32>(n - 1)];
        return y + (time - x) / (this.frames[<i32>frameIndex] - x) * (this.frames[<i32>(frameIndex + valueOffset)] - y);
    }
}

export abstract class CurveTimeline1 extends CurveTimeline {
    constructor (frameCount: f64, bezierCount: f64, propertyId: string) {
        super(frameCount, bezierCount, [propertyId]);
    }

    getFrameEntries(): f64 {
        return 2/*ENTRIES*/;
    }

    /** Sets the time and value for the specified frame.
    * @param frame Between 0 and <code>frameCount</code>, inclusive.
    * @param time The frame time in seconds. */
    setFrame(frame: f64, time: f64, value: f64) {
        frame = <f64>(int32(frame) << int32(1));
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = value;
    }

    /** Returns the interpolated value for the specified time. */
    getCurveValue(time: f64): f64 {
        let frames = this.frames;
        let i: f64 = frames.length - 2;
        for (let ii = 2; ii <= i; ii += 2) {
            if (frames[ii] > time) {
                i = ii - 2;
                break;
            }
        }

        let curveType: f64 = this.curves[<i32>(<f64>(int32(i) >> int32(1)))];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i], value: f64 = frames[<i32>(i + 1)];
                return value + (time - before) / (frames[<i32>(i + 2)] - before) * (frames[<i32>(i + 2/*ENTRIES*/ + 1)] - value);
            case 1/*STEPPED*/:
                return frames[<i32>(i + 1)];
        }
        return this.getBezierValue(time, i, 1/*VALUE*/, curveType - 2/*BEZIER*/);
    }

    getRelativeValue(time: f64, alpha: f64, blend: MixBlend, current: f64, setup: f64): f64 {
        if (time < this.frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    return setup;
                case MixBlend.first:
                    return current + (setup - current) * alpha;
            }
            return current;
        }
        let value: f64 = this.getCurveValue(time);
        switch (blend) {
            case MixBlend.setup:
                return setup + value * alpha;
            case MixBlend.first:
            case MixBlend.replace:
                value += setup - current;
        }
        return current + value * alpha;
    }

    getAbsoluteValue(time: f64, alpha: f64, blend: MixBlend, current: f64, setup: f64): f64 {
        if (time < this.frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    return setup;
                case MixBlend.first:
                    return current + (setup - current) * alpha;
            }
            return current;
        }
        let value: f64 = this.getCurveValue(time);
        if (blend == MixBlend.setup) return setup + (value - setup) * alpha;
        return current + (value - current) * alpha;
    }

    getAbsoluteValue2(time: f64, alpha: f64, blend: MixBlend, current: f64, setup: f64, value: f64): f64 {
        if (time < this.frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    return setup;
                case MixBlend.first:
                    return current + (setup - current) * alpha;
            }
            return current;
        }
        if (blend == MixBlend.setup) return setup + (value - setup) * alpha;
        return current + (value - current) * alpha;
    }

    getScaleValue(time: f64, alpha: f64, blend: MixBlend, direction: MixDirection, current: f64, setup: f64): f64 {
        const frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    return setup;
                case MixBlend.first:
                    return current + (setup - current) * alpha;
            }
            return current;
        }
        let value: f64 = this.getCurveValue(time) * setup;
        if (alpha == 1) {
            if (blend == MixBlend.add) return current + value - setup;
            return value;
        }
        // Mixing out uses sign of setup or current pose, else use sign of key.
        if (direction == MixDirection.mixOut) {
            switch (blend) {
                case MixBlend.setup:
                    return setup + (Math.abs(value) * MathUtils.signum(setup) - setup) * alpha;
                case MixBlend.first:
                case MixBlend.replace:
                    return current + (Math.abs(value) * MathUtils.signum(current) - current) * alpha;
            }
        } else {
            let s: f64 = 0;
            switch (blend) {
                case MixBlend.setup:
                    s = Math.abs(setup) * MathUtils.signum(value);
                    return s + (value - s) * alpha;
                case MixBlend.first:
                case MixBlend.replace:
                    s = Math.abs(current) * MathUtils.signum(value);
                    return s + (value - s) * alpha;
            }
        }
        return current + (value - setup) * alpha;
    }
}

/** The base class for a {@link CurveTimeline} which sets two properties. */
export abstract class CurveTimeline2 extends CurveTimeline {
    /** @param bezierCount The maximum number of Bezier curves. See {@link #shrink(int)}.
    * @param propertyIds Unique identifiers for the properties the timeline modifies. */
    constructor (frameCount: f64, bezierCount: f64, propertyId1: string, propertyId2: string) {
        super(frameCount, bezierCount, [propertyId1, propertyId2]);
    }

    getFrameEntries(): f64 {
        return 3/*ENTRIES*/;
    }

    /** Sets the time and values for the specified frame.
    * @param frame Between 0 and <code>frameCount</code>, inclusive.
    * @param time The frame time in seconds. */
    setFrame(frame: f64, time: f64, value1: f64, value2: f64) {
        frame *= 3/*ENTRIES*/;
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = value1;
        this.frames[<i32>(frame + 2)] = value2;
    }
}

/** Changes a bone's local {@link Bone#rotation}. */
export class RotateTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.rotate) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.rotation = this.getRelativeValue(time, alpha, blend, bone.rotation, bone.data.rotation);
    }
}

/** Changes a bone's local {@link Bone#x} and {@link Bone#y}. */
export class TranslateTimeline extends CurveTimeline2 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount,
            str(Property.x) + "|" + str(boneIndex),
            str(Property.y) + "|" + str(boneIndex),
        );
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (!bone.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    bone.x = bone.data.x;
                    bone.y = bone.data.y;
                    return;
                case MixBlend.first:
                    bone.x += (bone.data.x - bone.x) * alpha;
                    bone.y += (bone.data.y - bone.y) * alpha;
            }
            return;
        }

        let x: f64 = 0, y: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 3/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 3)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                let t: f64 = (time - before) / (frames[<i32>(i + 3)] - before);
                x += (frames[<i32>(i + 3/*ENTRIES*/ + 1)] - x) * t;
                y += (frames[<i32>(i + 3/*ENTRIES*/ + 2)] - y) * t;
                break;
            case 1/*STEPPED*/:
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                break;
            default:
                x = this.getBezierValue(time, i, 1/*VALUE1*/, curveType - 2/*BEZIER*/);
                y = this.getBezierValue(time, i, 2/*VALUE2*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
        }

        switch (blend) {
            case MixBlend.setup:
                bone.x = bone.data.x + x * alpha;
                bone.y = bone.data.y + y * alpha;
                break;
            case MixBlend.first:
            case MixBlend.replace:
                bone.x += (bone.data.x + x - bone.x) * alpha;
                bone.y += (bone.data.y + y - bone.y) * alpha;
                break;
            case MixBlend.add:
                bone.x += x * alpha;
                bone.y += y * alpha;
        }
    }
}

/** Changes a bone's local {@link Bone#x}. */
export class TranslateXTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.x) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.x = this.getRelativeValue(time, alpha, blend, bone.x, bone.data.x);
    }
}

/** Changes a bone's local {@link Bone#x}. */
export class TranslateYTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.y) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.y = this.getRelativeValue(time, alpha, blend, bone.y, bone.data.y);
    }
}

/** Changes a bone's local {@link Bone#scaleX)} and {@link Bone#scaleY}. */
export class ScaleTimeline extends CurveTimeline2 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount,
            str(Property.scaleX) + "|" + str(boneIndex),
            str(Property.scaleY) + "|" + str(boneIndex)
        );
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (!bone.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    bone.scaleX = bone.data.scaleX;
                    bone.scaleY = bone.data.scaleY;
                    return;
                case MixBlend.first:
                    bone.scaleX += (bone.data.scaleX - bone.scaleX) * alpha;
                    bone.scaleY += (bone.data.scaleY - bone.scaleY) * alpha;
            }
            return;
        }

        let x: f64 = 0, y: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 3/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 3)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                let t: f64 = (time - before) / (frames[<i32>(i + 3)] - before);
                x += (frames[<i32>(i + 3/*ENTRIES*/ + 1)] - x) * t;
                y += (frames[<i32>(i + 3/*ENTRIES*/ + 2)] - y) * t;
                break;
            case 1/*STEPPED*/:
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                break;
            default:
                x = this.getBezierValue(time, i, 1/*VALUE1*/, curveType - 2/*BEZIER*/);
                y = this.getBezierValue(time, i, 2/*VALUE2*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
        }
        x *= bone.data.scaleX;
        y *= bone.data.scaleY;

        if (alpha == 1) {
            if (blend == MixBlend.add) {
                bone.scaleX += x - bone.data.scaleX;
                bone.scaleY += y - bone.data.scaleY;
            } else {
                bone.scaleX = x;
                bone.scaleY = y;
            }
        } else {
            let bx: f64 = 0, by: f64 = 0;
            if (direction == MixDirection.mixOut) {
                switch (blend) {
                    case MixBlend.setup:
                        bx = bone.data.scaleX;
                        by = bone.data.scaleY;
                        bone.scaleX = bx + (Math.abs(x) * MathUtils.signum(bx) - bx) * alpha;
                        bone.scaleY = by + (Math.abs(y) * MathUtils.signum(by) - by) * alpha;
                        break;
                    case MixBlend.first:
                    case MixBlend.replace:
                        bx = bone.scaleX;
                        by = bone.scaleY;
                        bone.scaleX = bx + (Math.abs(x) * MathUtils.signum(bx) - bx) * alpha;
                        bone.scaleY = by + (Math.abs(y) * MathUtils.signum(by) - by) * alpha;
                        break;
                    case MixBlend.add:
                        bone.scaleX += (x - bone.data.scaleX) * alpha;
                        bone.scaleY += (y - bone.data.scaleY) * alpha;
                }
            } else {
                switch (blend) {
                    case MixBlend.setup:
                        bx = Math.abs(bone.data.scaleX) * MathUtils.signum(x);
                        by = Math.abs(bone.data.scaleY) * MathUtils.signum(y);
                        bone.scaleX = bx + (x - bx) * alpha;
                        bone.scaleY = by + (y - by) * alpha;
                        break;
                    case MixBlend.first:
                    case MixBlend.replace:
                        bx = Math.abs(bone.scaleX) * MathUtils.signum(x);
                        by = Math.abs(bone.scaleY) * MathUtils.signum(y);
                        bone.scaleX = bx + (x - bx) * alpha;
                        bone.scaleY = by + (y - by) * alpha;
                        break;
                    case MixBlend.add:
                        bone.scaleX += (x - bone.data.scaleX) * alpha;
                        bone.scaleY += (y - bone.data.scaleY) * alpha;
                }
            }
        }
    }
}

/** Changes a bone's local {@link Bone#scaleX)} and {@link Bone#scaleY}. */
export class ScaleXTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.scaleX) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.scaleX = this.getScaleValue(time, alpha, blend, direction, bone.scaleX, bone.data.scaleX);
    }
}

/** Changes a bone's local {@link Bone#scaleX)} and {@link Bone#scaleY}. */
export class ScaleYTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.scaleY) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.scaleY = this.getScaleValue(time, alpha, blend, direction, bone.scaleY, bone.data.scaleY);
    }
}

/** Changes a bone's local {@link Bone#shearX} and {@link Bone#shearY}. */
export class ShearTimeline extends CurveTimeline2 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount,
            str(Property.shearX) + "|" + str(boneIndex),
            str(Property.shearY) + "|" + str(boneIndex)
        );
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (!bone.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    bone.shearX = bone.data.shearX;
                    bone.shearY = bone.data.shearY;
                    return;
                case MixBlend.first:
                    bone.shearX += (bone.data.shearX - bone.shearX) * alpha;
                    bone.shearY += (bone.data.shearY - bone.shearY) * alpha;
            }
            return;
        }

        let x: f64 = 0, y: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 3/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 3)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                let t: f64 = (time - before) / (frames[<i32>(i + 3)] - before);
                x += (frames[<i32>(i + 3/*ENTRIES*/ + 1)] - x) * t;
                y += (frames[<i32>(i + 3/*ENTRIES*/ + 2)] - y) * t;
                break;
            case 1/*STEPPED*/:
                x = frames[<i32>(i + 1)];
                y = frames[<i32>(i + 2)];
                break;
            default:
                x = this.getBezierValue(time, i, 1/*VALUE1*/, curveType - 2/*BEZIER*/);
                y = this.getBezierValue(time, i, 2/*VALUE2*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
        }

        switch (blend) {
            case MixBlend.setup:
                bone.shearX = bone.data.shearX + x * alpha;
                bone.shearY = bone.data.shearY + y * alpha;
                break;
            case MixBlend.first:
            case MixBlend.replace:
                bone.shearX += (bone.data.shearX + x - bone.shearX) * alpha;
                bone.shearY += (bone.data.shearY + y - bone.shearY) * alpha;
                break;
            case MixBlend.add:
                bone.shearX += x * alpha;
                bone.shearY += y * alpha;
        }
    }
}

/** Changes a bone's local {@link Bone#shearX} and {@link Bone#shearY}. */
export class ShearXTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.shearX) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.shearX = this.getRelativeValue(time, alpha, blend, bone.shearX, bone.data.shearX);
    }
}

/** Changes a bone's local {@link Bone#shearX} and {@link Bone#shearY}. */
export class ShearYTimeline extends CurveTimeline1 implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, boneIndex: f64) {
        super(frameCount, bezierCount, str(Property.shearY) + "|" + str(boneIndex));
        this.boneIndex = boneIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (bone.active) bone.shearY = this.getRelativeValue(time, alpha, blend, bone.shearY, bone.data.shearY);
    }
}

export class InheritTimeline extends Timeline implements BoneTimeline {
    boneIndex: f64 = 0;

    constructor (frameCount: f64, boneIndex: f64) {
        super(frameCount, [str(Property.inherit) + "|" + str(boneIndex)]);
        this.boneIndex = boneIndex;
    }

    public getFrameEntries(): f64 {
        return 2/*ENTRIES*/;
    }

    /** Sets the transform mode for the specified frame.
    * @param frame Between 0 and <code>frameCount</code>, inclusive.
    * @param time The frame time in seconds. */
    public setFrame(frame: f64, time: f64, inherit: Inherit) {
        frame *= 2/*ENTRIES*/;
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = inherit;
    }

    public apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let bone = skeleton.bones[<i32>this.boneIndex];
        if (!bone.active) return;

        if (direction == MixDirection.mixOut) {
            if (blend == MixBlend.setup) bone.inherit = bone.data.inherit;
            return;
        }

        let frames = this.frames;
        if (time < frames[0]) {
            if (blend == MixBlend.setup || blend == MixBlend.first) bone.inherit = bone.data.inherit;
            return;
        }
        bone.inherit = <Inherit>(this.frames[<i32>(Timeline.search(frames, time, 2/*ENTRIES*/) + 1)]);
    }
}

/** Changes a slot's {@link Slot#color}. */
export class RGBATimeline extends CurveTimeline implements SlotTimeline {
    slotIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.rgb) + "|" + str(slotIndex),
            str(Property.alpha) + "|" + str(slotIndex)
        ]);
        this.slotIndex = slotIndex;
    }

    getFrameEntries(): f64 {
        return 5/*ENTRIES*/;
    }

    /** Sets the time in seconds, red, green, blue, and alpha for the specified key frame. */
    setFrame(frame: f64, time: f64, r: f64, g: f64, b: f64, a: f64) {
        frame *= 5/*ENTRIES*/;
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = r;
        this.frames[<i32>(frame + 2)] = g;
        this.frames[<i32>(frame + 3)] = b;
        this.frames[<i32>(frame + 4)] = a;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        let frames = this.frames;
        let color = slot.color;
        if (time < frames[0]) {
            let setup = slot.data.color;
            switch (blend) {
                case MixBlend.setup:
                    color.setFromColor(setup);
                    return;
                case MixBlend.first:
                    color.add((setup.r - color.r) * alpha, (setup.g - color.g) * alpha, (setup.b - color.b) * alpha,
                        (setup.a - color.a) * alpha);
            }
            return;
        }

        let r: f64 = 0, g: f64 = 0, b: f64 = 0, a: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 5/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 5)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                a = frames[<i32>(i + 4)];
                let t: f64 = (time - before) / (frames[<i32>(i + 5)] - before);
                r += (frames[<i32>(i + 5/*ENTRIES*/ + 1)] - r) * t;
                g += (frames[<i32>(i + 5/*ENTRIES*/ + 2)] - g) * t;
                b += (frames[<i32>(i + 5/*ENTRIES*/ + 3)] - b) * t;
                a += (frames[<i32>(i + 5/*ENTRIES*/ + 4)] - a) * t;
                break;
            case 1/*STEPPED*/:
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                a = frames[<i32>(i + 4)];
                break;
            default:
                r = this.getBezierValue(time, i, 1/*R*/, curveType - 2/*BEZIER*/);
                g = this.getBezierValue(time, i, 2/*G*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                b = this.getBezierValue(time, i, 3/*B*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
                a = this.getBezierValue(time, i, 4/*A*/, curveType + 18/*BEZIER_SIZE*/ * 3 - 2/*BEZIER*/);
        }
        if (alpha == 1)
            color.set(r, g, b, a);
        else {
            if (blend == MixBlend.setup) color.setFromColor(slot.data.color);
            color.add((r - color.r) * alpha, (g - color.g) * alpha, (b - color.b) * alpha, (a - color.a) * alpha);
        }
    }
}

/** Changes a slot's {@link Slot#color}. */
export class RGBTimeline extends CurveTimeline implements SlotTimeline {
    slotIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.rgb) + "|" + str(slotIndex)
        ]);
        this.slotIndex = slotIndex;
    }

    getFrameEntries(): f64 {
        return 4/*ENTRIES*/;
    }

    /** Sets the time in seconds, red, green, blue, and alpha for the specified key frame. */
    setFrame(frame: f64, time: f64, r: f64, g: f64, b: f64) {
        frame = <f64>(int32(frame) << int32(2));
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = r;
        this.frames[<i32>(frame + 2)] = g;
        this.frames[<i32>(frame + 3)] = b;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        let frames = this.frames;
        let color = slot.color;
        if (time < frames[0]) {
            let setup = slot.data.color;
            switch (blend) {
                case MixBlend.setup:
                    color.r = setup.r;
                    color.g = setup.g;
                    color.b = setup.b;
                    return;
                case MixBlend.first:
                    color.r += (setup.r - color.r) * alpha;
                    color.g += (setup.g - color.g) * alpha;
                    color.b += (setup.b - color.b) * alpha;
            }
            return;
        }

        let r: f64 = 0, g: f64 = 0, b: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 4/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(<f64>(int32(i) >> int32(2)))];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                let t: f64 = (time - before) / (frames[<i32>(i + 4)] - before);
                r += (frames[<i32>(i + 4/*ENTRIES*/ + 1)] - r) * t;
                g += (frames[<i32>(i + 4/*ENTRIES*/ + 2)] - g) * t;
                b += (frames[<i32>(i + 4/*ENTRIES*/ + 3)] - b) * t;
                break;
            case 1/*STEPPED*/:
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                break;
            default:
                r = this.getBezierValue(time, i, 1/*R*/, curveType - 2/*BEZIER*/);
                g = this.getBezierValue(time, i, 2/*G*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                b = this.getBezierValue(time, i, 3/*B*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
        }
        if (alpha == 1) {
            color.r = r;
            color.g = g;
            color.b = b;
        } else {
            if (blend == MixBlend.setup) {
                let setup = slot.data.color;
                color.r = setup.r;
                color.g = setup.g;
                color.b = setup.b;
            }
            color.r += (r - color.r) * alpha;
            color.g += (g - color.g) * alpha;
            color.b += (b - color.b) * alpha;
        }
    }
}

/** Changes a bone's local {@link Bone#shearX} and {@link Bone#shearY}. */
export class AlphaTimeline extends CurveTimeline1 implements SlotTimeline {
    slotIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64) {
        super(frameCount, bezierCount, str(Property.alpha) + "|" + str(slotIndex));
        this.slotIndex = slotIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        let color = slot.color;
        if (time < this.frames[0]) {
            let setup = slot.data.color;
            switch (blend) {
                case MixBlend.setup:
                    color.a = setup.a;
                    return;
                case MixBlend.first:
                    color.a += (setup.a - color.a) * alpha;
            }
            return;
        }

        let a: f64 = this.getCurveValue(time);
        if (alpha == 1)
            color.a = a;
        else {
            if (blend == MixBlend.setup) color.a = slot.data.color.a;
            color.a += (a - color.a) * alpha;
        }
    }
}

/** Changes a slot's {@link Slot#color} and {@link Slot#darkColor} for two color tinting. */
export class RGBA2Timeline extends CurveTimeline implements SlotTimeline {
    slotIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.rgb) + "|" + str(slotIndex),
            str(Property.alpha) + "|" + str(slotIndex),
            str(Property.rgb2) + "|" + str(slotIndex)
        ]);
        this.slotIndex = slotIndex;
    }

    getFrameEntries(): f64 {
        return 8/*ENTRIES*/;
    }

    /** Sets the time in seconds, light, and dark colors for the specified key frame. */
    setFrame(frame: f64, time: f64, r: f64, g: f64, b: f64, a: f64, r2: f64, g2: f64, b2: f64) {
        frame = <f64>(int32(frame) << int32(3));
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = r;
        this.frames[<i32>(frame + 2)] = g;
        this.frames[<i32>(frame + 3)] = b;
        this.frames[<i32>(frame + 4)] = a;
        this.frames[<i32>(frame + 5)] = r2;
        this.frames[<i32>(frame + 6)] = g2;
        this.frames[<i32>(frame + 7)] = b2;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        let frames = this.frames;
        let light = slot.color, dark = slot.darkColor!;
        if (time < frames[0]) {
            let setupLight = slot.data.color, setupDark = slot.data.darkColor!;
            switch (blend) {
                case MixBlend.setup:
                    light.setFromColor(setupLight);
                    dark.r = setupDark.r;
                    dark.g = setupDark.g;
                    dark.b = setupDark.b;
                    return;
                case MixBlend.first:
                    light.add((setupLight.r - light.r) * alpha, (setupLight.g - light.g) * alpha, (setupLight.b - light.b) * alpha,
                        (setupLight.a - light.a) * alpha);
                    dark.r += (setupDark.r - dark.r) * alpha;
                    dark.g += (setupDark.g - dark.g) * alpha;
                    dark.b += (setupDark.b - dark.b) * alpha;
            }
            return;
        }

        let r: f64 = 0, g: f64 = 0, b: f64 = 0, a: f64 = 0, r2: f64 = 0, g2: f64 = 0, b2: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 8/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(<f64>(int32(i) >> int32(3)))];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                a = frames[<i32>(i + 4)];
                r2 = frames[<i32>(i + 5)];
                g2 = frames[<i32>(i + 6)];
                b2 = frames[<i32>(i + 7)];
                let t: f64 = (time - before) / (frames[<i32>(i + 8)] - before);
                r += (frames[<i32>(i + 8/*ENTRIES*/ + 1)] - r) * t;
                g += (frames[<i32>(i + 8/*ENTRIES*/ + 2)] - g) * t;
                b += (frames[<i32>(i + 8/*ENTRIES*/ + 3)] - b) * t;
                a += (frames[<i32>(i + 8/*ENTRIES*/ + 4)] - a) * t;
                r2 += (frames[<i32>(i + 8/*ENTRIES*/ + 5)] - r2) * t;
                g2 += (frames[<i32>(i + 8/*ENTRIES*/ + 6)] - g2) * t;
                b2 += (frames[<i32>(i + 8/*ENTRIES*/ + 7)] - b2) * t;
                break;
            case 1/*STEPPED*/:
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                a = frames[<i32>(i + 4)];
                r2 = frames[<i32>(i + 5)];
                g2 = frames[<i32>(i + 6)];
                b2 = frames[<i32>(i + 7)];
                break;
            default:
                r = this.getBezierValue(time, i, 1/*R*/, curveType - 2/*BEZIER*/);
                g = this.getBezierValue(time, i, 2/*G*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                b = this.getBezierValue(time, i, 3/*B*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
                a = this.getBezierValue(time, i, 4/*A*/, curveType + 18/*BEZIER_SIZE*/ * 3 - 2/*BEZIER*/);
                r2 = this.getBezierValue(time, i, 5/*R2*/, curveType + 18/*BEZIER_SIZE*/ * 4 - 2/*BEZIER*/);
                g2 = this.getBezierValue(time, i, 6/*G2*/, curveType + 18/*BEZIER_SIZE*/ * 5 - 2/*BEZIER*/);
                b2 = this.getBezierValue(time, i, 7/*B2*/, curveType + 18/*BEZIER_SIZE*/ * 6 - 2/*BEZIER*/);
        }

        if (alpha == 1) {
            light.set(r, g, b, a);
            dark.r = r2;
            dark.g = g2;
            dark.b = b2;
        } else {
            if (blend == MixBlend.setup) {
                light.setFromColor(slot.data.color);
                let setupDark = slot.data.darkColor!;
                dark.r = setupDark.r;
                dark.g = setupDark.g;
                dark.b = setupDark.b;
            }
            light.add((r - light.r) * alpha, (g - light.g) * alpha, (b - light.b) * alpha, (a - light.a) * alpha);
            dark.r += (r2 - dark.r) * alpha;
            dark.g += (g2 - dark.g) * alpha;
            dark.b += (b2 - dark.b) * alpha;
        }
    }
}

/** Changes a slot's {@link Slot#color} and {@link Slot#darkColor} for two color tinting. */
export class RGB2Timeline extends CurveTimeline implements SlotTimeline {
    slotIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.rgb) + "|" + str(slotIndex),
            str(Property.rgb2) + "|" + str(slotIndex)
        ]);
        this.slotIndex = slotIndex;
    }

    getFrameEntries(): f64 {
        return 7/*ENTRIES*/;
    }

    /** Sets the time in seconds, light, and dark colors for the specified key frame. */
    setFrame(frame: f64, time: f64, r: f64, g: f64, b: f64, r2: f64, g2: f64, b2: f64) {
        frame *= 7/*ENTRIES*/;
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = r;
        this.frames[<i32>(frame + 2)] = g;
        this.frames[<i32>(frame + 3)] = b;
        this.frames[<i32>(frame + 4)] = r2;
        this.frames[<i32>(frame + 5)] = g2;
        this.frames[<i32>(frame + 6)] = b2;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        let frames = this.frames;
        let light = slot.color, dark = slot.darkColor!;
        if (time < frames[0]) {
            let setupLight = slot.data.color, setupDark = slot.data.darkColor!;
            switch (blend) {
                case MixBlend.setup:
                    light.r = setupLight.r;
                    light.g = setupLight.g;
                    light.b = setupLight.b;
                    dark.r = setupDark.r;
                    dark.g = setupDark.g;
                    dark.b = setupDark.b;
                    return;
                case MixBlend.first:
                    light.r += (setupLight.r - light.r) * alpha;
                    light.g += (setupLight.g - light.g) * alpha;
                    light.b += (setupLight.b - light.b) * alpha;
                    dark.r += (setupDark.r - dark.r) * alpha;
                    dark.g += (setupDark.g - dark.g) * alpha;
                    dark.b += (setupDark.b - dark.b) * alpha;
            }
            return;
        }

        let r: f64 = 0, g: f64 = 0, b: f64 = 0, a: f64 = 0, r2: f64 = 0, g2: f64 = 0, b2: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 7/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 7)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                r2 = frames[<i32>(i + 4)];
                g2 = frames[<i32>(i + 5)];
                b2 = frames[<i32>(i + 6)];
                let t: f64 = (time - before) / (frames[<i32>(i + 7)] - before);
                r += (frames[<i32>(i + 7/*ENTRIES*/ + 1)] - r) * t;
                g += (frames[<i32>(i + 7/*ENTRIES*/ + 2)] - g) * t;
                b += (frames[<i32>(i + 7/*ENTRIES*/ + 3)] - b) * t;
                r2 += (frames[<i32>(i + 7/*ENTRIES*/ + 4)] - r2) * t;
                g2 += (frames[<i32>(i + 7/*ENTRIES*/ + 5)] - g2) * t;
                b2 += (frames[<i32>(i + 7/*ENTRIES*/ + 6)] - b2) * t;
                break;
            case 1/*STEPPED*/:
                r = frames[<i32>(i + 1)];
                g = frames[<i32>(i + 2)];
                b = frames[<i32>(i + 3)];
                r2 = frames[<i32>(i + 4)];
                g2 = frames[<i32>(i + 5)];
                b2 = frames[<i32>(i + 6)];
                break;
            default:
                r = this.getBezierValue(time, i, 1/*R*/, curveType - 2/*BEZIER*/);
                g = this.getBezierValue(time, i, 2/*G*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                b = this.getBezierValue(time, i, 3/*B*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
                r2 = this.getBezierValue(time, i, 4/*R2*/, curveType + 18/*BEZIER_SIZE*/ * 3 - 2/*BEZIER*/);
                g2 = this.getBezierValue(time, i, 5/*G2*/, curveType + 18/*BEZIER_SIZE*/ * 4 - 2/*BEZIER*/);
                b2 = this.getBezierValue(time, i, 6/*B2*/, curveType + 18/*BEZIER_SIZE*/ * 5 - 2/*BEZIER*/);
        }

        if (alpha == 1) {
            light.r = r;
            light.g = g;
            light.b = b;
            dark.r = r2;
            dark.g = g2;
            dark.b = b2;
        } else {
            if (blend == MixBlend.setup) {
                let setupLight = slot.data.color, setupDark = slot.data.darkColor!;
                light.r = setupLight.r;
                light.g = setupLight.g;
                light.b = setupLight.b;
                dark.r = setupDark.r;
                dark.g = setupDark.g;
                dark.b = setupDark.b;
            }
            light.r += (r - light.r) * alpha;
            light.g += (g - light.g) * alpha;
            light.b += (b - light.b) * alpha;
            dark.r += (r2 - dark.r) * alpha;
            dark.g += (g2 - dark.g) * alpha;
            dark.b += (b2 - dark.b) * alpha;
        }
    }
}

/** Changes a slot's {@link Slot#attachment}. */
export class AttachmentTimeline extends Timeline implements SlotTimeline {
    slotIndex: f64 = 0;

    /** The attachment name for each key frame. May contain null values to clear the attachment. */
    attachmentNames: Array<string?>;

    constructor (frameCount: f64, slotIndex: f64) {
        super(frameCount, [
            str(Property.attachment) + "|" + str(slotIndex)
        ]);
        this.slotIndex = slotIndex;
        this.attachmentNames = new Array<string?>(<i32>frameCount);
    }

    getFrameCount(): f64 {
        return this.frames.length;
    }

    /** Sets the time in seconds and the attachment name for the specified key frame. */
    setFrame(frame: f64, time: f64, attachmentName: string?) {
        this.frames[<i32>frame] = time;
        this.attachmentNames[<i32>frame] = attachmentName;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;

        if (direction == MixDirection.mixOut) {
            if (blend == MixBlend.setup) this.setAttachment(skeleton, slot, slot.data.attachmentName);
            return;
        }

        if (time < this.frames[0]) {
            if (blend == MixBlend.setup || blend == MixBlend.first) this.setAttachment(skeleton, slot, slot.data.attachmentName);
            return;
        }

        this.setAttachment(skeleton, slot, at(this.attachmentNames, Timeline.search1(this.frames, time)));
    }

    setAttachment(skeleton: Skeleton, slot: Slot, attachmentName: string?) {
        slot.setAttachment(!attachmentName ? null : skeleton.getAttachment(this.slotIndex, attachmentName));
    }
}

/** Changes a slot's {@link Slot#deform} to deform a {@link VertexAttachment}. */
export class DeformTimeline extends CurveTimeline implements SlotTimeline {
    slotIndex: f64 = 0;

    /** The attachment that will be deformed. */
    attachment: VertexAttachment;

    /** The vertices for each key frame. */
    vertices: Array<NumberArrayLike>;

    constructor (frameCount: f64, bezierCount: f64, slotIndex: f64, attachment: VertexAttachment) {
        super(frameCount, bezierCount, [
            str(Property.deform) + "|" + str(slotIndex) + "|" + str(attachment.id)
        ]);
        this.slotIndex = slotIndex;
        this.attachment = attachment;
        this.vertices = new Array<NumberArrayLike>(<i32>frameCount);
    }

    getFrameCount(): f64 {
        return this.frames.length;
    }

    /** Sets the time in seconds and the vertices for the specified key frame.
    * @param vertices Vertex positions for an unweighted VertexAttachment, or deform offsets if it has weights. */
    setFrame(frame: f64, time: f64, vertices: NumberArrayLike) {
        this.frames[<i32>frame] = time;
        this.vertices[<i32>frame] = vertices;
    }

    /** @param value1 Ignored (0 is used for a deform timeline).
    * @param value2 Ignored (1 is used for a deform timeline). */
    setBezier(bezier: f64, frame: f64, value: f64, time1: f64, value1: f64, cx1: f64, cy1: f64, cx2: f64, cy2: f64, time2: f64, value2: f64) {
        let curves = this.curves;
        let i: f64 = this.getFrameCount() + bezier * 18/*BEZIER_SIZE*/;
        if (value == 0) curves[<i32>frame] = 2/*BEZIER*/ + i;
        let tmpx: f64 = (time1 - cx1 * 2 + cx2) * 0.03, tmpy: f64 = cy2 * 0.03 - cy1 * 0.06;
        let dddx: f64 = ((cx1 - cx2) * 3 - time1 + time2) * 0.006, dddy: f64 = (cy1 - cy2 + 0.33333333) * 0.018;
        let ddx: f64 = tmpx * 2 + dddx, ddy: f64 = tmpy * 2 + dddy;
        let dx: f64 = (cx1 - time1) * 0.3 + tmpx + dddx * 0.16666667, dy: f64 = cy1 * 0.3 + tmpy + dddy * 0.16666667;
        let x: f64 = time1 + dx, y: f64 = dy;
        for (let n: f64 = i + 18/*BEZIER_SIZE*/; i < n; i += 2) {
            curves[<i32>i] = x;
            curves[<i32>(i + 1)] = y;
            dx += ddx;
            dy += ddy;
            ddx += dddx;
            ddy += dddy;
            x += dx;
            y += dy;
        }
    }

    getCurvePercent(time: f64, frame: f64): f64 {
        let curves = this.curves;
        let i: f64 = curves[<i32>frame];
        switch (i) {
            case 0/*LINEAR*/:
                let x: f64 = this.frames[<i32>frame];
                return (time - x) / (this.frames[<i32>(frame + this.getFrameEntries())] - x);
            case 1/*STEPPED*/:
                return 0;
        }
        i -= 2/*BEZIER*/;
        if (curves[<i32>i] > time) {
            let x: f64 = this.frames[<i32>frame];
            return curves[<i32>(i + 1)] * (time - x) / (curves[<i32>i] - x);
        }
        let n: f64 = i + 18/*BEZIER_SIZE*/;
        for (i += 2; i < n; i += 2) {
            if (curves[<i32>i] >= time) {
                let x: f64 = curves[<i32>(i - 2)], y: f64 = curves[<i32>(i - 1)];
                return y + (time - x) / (curves[<i32>i] - x) * (curves[<i32>(i + 1)] - y);
            }
        }
        let x: f64 = curves[<i32>(n - 2)], y: f64 = curves[<i32>(n - 1)];
        return y + (1 - y) * (time - x) / (this.frames[<i32>(frame + this.getFrameEntries())] - x);
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot: Slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;
        let slotAttachment: Attachment? = slot.getAttachment();
        if (!slotAttachment) return;
        if (!(slotAttachment instanceof VertexAttachment) || (<VertexAttachment>(slotAttachment as VertexAttachment)).timelineAttachment != this.attachment) return;

        let deform: Array<f64> = slot.deform;
        if (deform.length == 0) blend = MixBlend.setup;

        let vertices = this.vertices;
        let vertexCount: f64 = vertices[0].length;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    deform.length = 0;
                    return;
                case MixBlend.first:
                    if (alpha == 1) {
                        deform.length = 0;
                        return;
                    }
                    resize(deform, vertexCount, NaN);
                    let vertexAttachment = <VertexAttachment>(slotAttachment as VertexAttachment);
                    if (!vertexAttachment.bones) {
                        // Unweighted vertex positions.
                        let setupVertices = vertexAttachment.vertices;
                        for (let i = 0; i < vertexCount; i++)
                            deform[i] += (setupVertices[i] - numberAt(deform, i)) * alpha;
                    } else {
                        // Weighted deform offsets.
                        alpha = 1 - alpha;
                        for (let i = 0; i < vertexCount; i++)
                            deform[i] *= alpha;
                    }
            }
            return;
        }

        resize(deform, vertexCount, NaN);
        if (time >= frames[frames.length - 1]) {
            let lastVertices = vertices[frames.length - 1];
            if (alpha == 1) {
                if (blend == MixBlend.add) {
                    let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                    if (!vertexAttachment.bones) {
                        // Unweighted vertex positions, with alpha.
                        let setupVertices = vertexAttachment.vertices;
                        for (let i = 0; i < vertexCount; i++)
                            deform[i] += lastVertices[i] - setupVertices[i];
                    } else {
                        // Weighted deform offsets, with alpha.
                        for (let i = 0; i < vertexCount; i++)
                            deform[i] += lastVertices[i];
                    }
                } else
                    Utils.arrayCopy(lastVertices, 0, deform, 0, vertexCount);
            } else {
                switch (blend) {
                    case MixBlend.setup: {
                        let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                        if (!vertexAttachment.bones) {
                            // Unweighted vertex positions, with alpha.
                            let setupVertices = vertexAttachment.vertices;
                            for (let i = 0; i < vertexCount; i++) {
                                let setup: f64 = setupVertices[i];
                                deform[i] = setup + (lastVertices[i] - setup) * alpha;
                            }
                        } else {
                            // Weighted deform offsets, with alpha.
                            for (let i = 0; i < vertexCount; i++)
                                deform[i] = lastVertices[i] * alpha;
                        }
                        break;
                    }
                    case MixBlend.first:
                    case MixBlend.replace:
                        for (let i = 0; i < vertexCount; i++)
                            deform[i] += (lastVertices[i] - numberAt(deform, i)) * alpha;
                        break;
                    case MixBlend.add:
                        let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                        if (!vertexAttachment.bones) {
                            // Unweighted vertex positions, with alpha.
                            let setupVertices = vertexAttachment.vertices;
                            for (let i = 0; i < vertexCount; i++)
                                deform[i] += (lastVertices[i] - setupVertices[i]) * alpha;
                        } else {
                            // Weighted deform offsets, with alpha.
                            for (let i = 0; i < vertexCount; i++)
                                deform[i] += lastVertices[i] * alpha;
                        }
                }
            }
            return;
        }

        // Interpolate between the previous frame and the current frame.
        let frame: f64 = Timeline.search1(frames, time);
        let percent: f64 = this.getCurvePercent(time, frame);
        let prevVertices = vertices[<i32>frame];
        let nextVertices = vertices[<i32>(frame + 1)];

        if (alpha == 1) {
            if (blend == MixBlend.add) {
                let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                if (!vertexAttachment.bones) {
                    // Unweighted vertex positions, with alpha.
                    let setupVertices = vertexAttachment.vertices;
                    for (let i = 0; i < vertexCount; i++) {
                        let prev: f64 = prevVertices[i];
                        deform[i] += prev + (nextVertices[i] - prev) * percent - setupVertices[i];
                    }
                } else {
                    // Weighted deform offsets, with alpha.
                    for (let i = 0; i < vertexCount; i++) {
                        let prev: f64 = prevVertices[i];
                        deform[i] += prev + (nextVertices[i] - prev) * percent;
                    }
                }
            } else {
                for (let i = 0; i < vertexCount; i++) {
                    let prev: f64 = prevVertices[i];
                    deform[i] = prev + (nextVertices[i] - prev) * percent;
                }
            }
        } else {
            switch (blend) {
                case MixBlend.setup: {
                    let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                    if (!vertexAttachment.bones) {
                        // Unweighted vertex positions, with alpha.
                        let setupVertices = vertexAttachment.vertices;
                        for (let i = 0; i < vertexCount; i++) {
                            let prev: f64 = prevVertices[i], setup: f64 = setupVertices[i];
                            deform[i] = setup + (prev + (nextVertices[i] - prev) * percent - setup) * alpha;
                        }
                    } else {
                        // Weighted deform offsets, with alpha.
                        for (let i = 0; i < vertexCount; i++) {
                            let prev: f64 = prevVertices[i];
                            deform[i] = (prev + (nextVertices[i] - prev) * percent) * alpha;
                        }
                    }
                    break;
                }
                case MixBlend.first:
                case MixBlend.replace:
                    for (let i = 0; i < vertexCount; i++) {
                        let prev: f64 = prevVertices[i];
                        deform[i] += (prev + (nextVertices[i] - prev) * percent - numberAt(deform, i)) * alpha;
                    }
                    break;
                case MixBlend.add:
                    let vertexAttachment = (slotAttachment as VertexAttachment) as VertexAttachment;
                    if (!vertexAttachment.bones) {
                        // Unweighted vertex positions, with alpha.
                        let setupVertices = vertexAttachment.vertices;
                        for (let i = 0; i < vertexCount; i++) {
                            let prev: f64 = prevVertices[i];
                            deform[i] += (prev + (nextVertices[i] - prev) * percent - setupVertices[i]) * alpha;
                        }
                    } else {
                        // Weighted deform offsets, with alpha.
                        for (let i = 0; i < vertexCount; i++) {
                            let prev: f64 = prevVertices[i];
                            deform[i] += (prev + (nextVertices[i] - prev) * percent) * alpha;
                        }
                    }
            }
        }
    }
}

/** Fires an {@link Event} when specific animation times are reached. */
export class EventTimeline extends Timeline {
    static propertyIds: Array<string> = ["" + str(Property.event)];

    /** The event for each key frame. */
    events: Array<Event>;

    constructor (frameCount: f64) {
        super(frameCount, EventTimeline.propertyIds);

        this.events = new Array<Event>(<i32>frameCount);
    }

    getFrameCount(): f64 {
        return this.frames.length;
    }

    /** Sets the time in seconds and the event for the specified key frame. */
    setFrame(frame: f64, event: Event) {
        this.frames[<i32>frame] = event.time;
        this.events[<i32>frame] = event;
    }

    /** Fires events for frames > `lastTime` and <= `time`. */
    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        if (!firedEvents) return;

        let frames = this.frames;
        let frameCount: f64 = this.frames.length;

        if (lastTime > time) { // Apply after lastTime for looped animations.
            this.apply(skeleton, lastTime, Number.MAX_VALUE, firedEvents, alpha, blend, direction);
            lastTime = -1;
        } else if (lastTime >= frames[<i32>(frameCount - 1)]) // Last time is after last frame.
            return;
        if (time < frames[0]) return;

        let i: f64 = 0;
        if (lastTime < frames[0])
            i = 0;
        else {
            i = Timeline.search1(frames, lastTime) + 1;
            let frameTime: f64 = frames[<i32>i];
            while (i > 0) { // Fire multiple events with the same frame.
                if (frames[<i32>(i - 1)] != frameTime) break;
                i--;
            }
        }
        for (; i < frameCount && time >= frames[<i32>i]; i++)
            firedEvents.push(this.events[<i32>i]);
    }
}

/** Changes a skeleton's {@link Skeleton#drawOrder}. */
export class DrawOrderTimeline extends Timeline {
    static propertyIds: Array<string> = ["" + str(Property.drawOrder)];

    /** The draw order for each key frame. See {@link #setFrame(int, float, int[])}. */
    drawOrders: Array<Array<f64>?>;

    constructor (frameCount: f64) {
        super(frameCount, DrawOrderTimeline.propertyIds);
        this.drawOrders = new Array<Array<f64>?>(<i32>frameCount);
    }

    getFrameCount(): f64 {
        return this.frames.length;
    }

    /** Sets the time in seconds and the draw order for the specified key frame.
    * @param drawOrder For each slot in {@link Skeleton#slots}, the index of the new draw order. May be null to use setup pose
    *           draw order. */
    setFrame(frame: f64, time: f64, drawOrder: Array<f64>?) {
        this.frames[<i32>frame] = time;
        this.drawOrders[<i32>frame] = drawOrder;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        if (direction == MixDirection.mixOut) {
            if (blend == MixBlend.setup) Utils.arrayCopy(skeleton.slots, 0, skeleton.drawOrder, 0, skeleton.slots.length);
            return;
        }

        if (time < this.frames[0]) {
            if (blend == MixBlend.setup || blend == MixBlend.first) Utils.arrayCopy(skeleton.slots, 0, skeleton.drawOrder, 0, skeleton.slots.length);
            return;
        }

        let idx: f64 = Timeline.search1(this.frames, time);
        let drawOrderToSetupIndex = at(this.drawOrders, idx);
        if (!drawOrderToSetupIndex)
            Utils.arrayCopy(skeleton.slots, 0, skeleton.drawOrder, 0, skeleton.slots.length);
        else {
            let drawOrder: Array<Slot> = skeleton.drawOrder;
            let slots: Array<Slot> = skeleton.slots;
            for (let i = 0, n = drawOrderToSetupIndex.length; i < n; i++)
                drawOrder[i] = slots[<i32>(numberAt(drawOrderToSetupIndex, i))];
        }
    }
}

/** Changes an IK constraint's {@link IkConstraint#mix}, {@link IkConstraint#softness},
* {@link IkConstraint#bendDirection}, {@link IkConstraint#stretch}, and {@link IkConstraint#compress}. */
export class IkConstraintTimeline extends CurveTimeline {
    /** The index of the IK constraint in {@link Skeleton#getIkConstraints()} that will be changed when this timeline is applied */
    constraintIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, ikConstraintIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.ikConstraint) + "|" + str(ikConstraintIndex)
        ]);
        this.constraintIndex = ikConstraintIndex;
    }

    getFrameEntries(): f64 {
        return 6/*ENTRIES*/;
    }

    /** Sets the time in seconds, mix, softness, bend direction, compress, and stretch for the specified key frame. */
    setFrame(frame: f64, time: f64, mix: f64, softness: f64, bendDirection: f64, compress: bool, stretch: bool) {
        frame *= 6/*ENTRIES*/;
        this.frames[<i32>frame] = time;
        this.frames[<i32>(frame + 1)] = mix;
        this.frames[<i32>(frame + 2)] = softness;
        this.frames[<i32>(frame + 3)] = bendDirection;
        this.frames[<i32>(frame + 4)] = compress ? 1 : 0;
        this.frames[<i32>(frame + 5)] = stretch ? 1 : 0;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: IkConstraint = skeleton.ikConstraints[<i32>this.constraintIndex];
        if (!constraint.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    constraint.mix = constraint.data.mix;
                    constraint.softness = constraint.data.softness;
                    constraint.bendDirection = constraint.data.bendDirection;
                    constraint.compress = constraint.data.compress;
                    constraint.stretch = constraint.data.stretch;
                    return;
                case MixBlend.first:
                    constraint.mix += (constraint.data.mix - constraint.mix) * alpha;
                    constraint.softness += (constraint.data.softness - constraint.softness) * alpha;
                    constraint.bendDirection = constraint.data.bendDirection;
                    constraint.compress = constraint.data.compress;
                    constraint.stretch = constraint.data.stretch;
            }
            return;
        }

        let mix: f64 = 0, softness: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 6/*ENTRIES*/)
        let curveType: f64 = this.curves[<i32>(i / 6)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                mix = frames[<i32>(i + 1)];
                softness = frames[<i32>(i + 2)];
                let t: f64 = (time - before) / (frames[<i32>(i + 6)] - before);
                mix += (frames[<i32>(i + 6/*ENTRIES*/ + 1)] - mix) * t;
                softness += (frames[<i32>(i + 6/*ENTRIES*/ + 2)] - softness) * t;
                break;
            case 1/*STEPPED*/:
                mix = frames[<i32>(i + 1)];
                softness = frames[<i32>(i + 2)];
                break;
            default:
                mix = this.getBezierValue(time, i, 1/*MIX*/, curveType - 2/*BEZIER*/);
                softness = this.getBezierValue(time, i, 2/*SOFTNESS*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
        }

        if (blend == MixBlend.setup) {
            constraint.mix = constraint.data.mix + (mix - constraint.data.mix) * alpha;
            constraint.softness = constraint.data.softness + (softness - constraint.data.softness) * alpha;

            if (direction == MixDirection.mixOut) {
                constraint.bendDirection = constraint.data.bendDirection;
                constraint.compress = constraint.data.compress;
                constraint.stretch = constraint.data.stretch;
            } else {
                constraint.bendDirection = frames[<i32>(i + 3)];
                constraint.compress = frames[<i32>(i + 4)] != 0;
                constraint.stretch = frames[<i32>(i + 5)] != 0;
            }
        } else {
            constraint.mix += (mix - constraint.mix) * alpha;
            constraint.softness += (softness - constraint.softness) * alpha;
            if (direction == MixDirection.mixIn) {
                constraint.bendDirection = frames[<i32>(i + 3)];
                constraint.compress = frames[<i32>(i + 4)] != 0;
                constraint.stretch = frames[<i32>(i + 5)] != 0;
            }
        }
    }
}

/** Changes a transform constraint's {@link TransformConstraint#rotateMix}, {@link TransformConstraint#translateMix},
* {@link TransformConstraint#scaleMix}, and {@link TransformConstraint#shearMix}. */
export class TransformConstraintTimeline extends CurveTimeline {
    /** The index of the transform constraint slot in {@link Skeleton#transformConstraints} that will be changed. */
    constraintIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, transformConstraintIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.transformConstraint) + "|" + str(transformConstraintIndex)
        ]);
        this.constraintIndex = transformConstraintIndex;
    }

    getFrameEntries(): f64 {
        return 7/*ENTRIES*/;
    }

    /** The time in seconds, rotate mix, translate mix, scale mix, and shear mix for the specified key frame. */
    setFrame(frame: f64, time: f64, mixRotate: f64, mixX: f64, mixY: f64, mixScaleX: f64, mixScaleY: f64, mixShearY: f64) {
        let frames = this.frames;
        frame *= 7/*ENTRIES*/;
        frames[<i32>frame] = time;
        frames[<i32>(frame + 1)] = mixRotate;
        frames[<i32>(frame + 2)] = mixX;
        frames[<i32>(frame + 3)] = mixY;
        frames[<i32>(frame + 4)] = mixScaleX;
        frames[<i32>(frame + 5)] = mixScaleY;
        frames[<i32>(frame + 6)] = mixShearY;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: TransformConstraint = skeleton.transformConstraints[<i32>this.constraintIndex];
        if (!constraint.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            let data = constraint.data;
            switch (blend) {
                case MixBlend.setup:
                    constraint.mixRotate = data.mixRotate;
                    constraint.mixX = data.mixX;
                    constraint.mixY = data.mixY;
                    constraint.mixScaleX = data.mixScaleX;
                    constraint.mixScaleY = data.mixScaleY;
                    constraint.mixShearY = data.mixShearY;
                    return;
                case MixBlend.first:
                    constraint.mixRotate += (data.mixRotate - constraint.mixRotate) * alpha;
                    constraint.mixX += (data.mixX - constraint.mixX) * alpha;
                    constraint.mixY += (data.mixY - constraint.mixY) * alpha;
                    constraint.mixScaleX += (data.mixScaleX - constraint.mixScaleX) * alpha;
                    constraint.mixScaleY += (data.mixScaleY - constraint.mixScaleY) * alpha;
                    constraint.mixShearY += (data.mixShearY - constraint.mixShearY) * alpha;
            }
            return;
        }

        let rotate: f64 = 0, x: f64 = 0, y: f64 = 0, scaleX: f64 = 0, scaleY: f64 = 0, shearY: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 7/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(i / 7)];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                rotate = frames[<i32>(i + 1)];
                x = frames[<i32>(i + 2)];
                y = frames[<i32>(i + 3)];
                scaleX = frames[<i32>(i + 4)];
                scaleY = frames[<i32>(i + 5)];
                shearY = frames[<i32>(i + 6)];
                let t: f64 = (time - before) / (frames[<i32>(i + 7)] - before);
                rotate += (frames[<i32>(i + 7/*ENTRIES*/ + 1)] - rotate) * t;
                x += (frames[<i32>(i + 7/*ENTRIES*/ + 2)] - x) * t;
                y += (frames[<i32>(i + 7/*ENTRIES*/ + 3)] - y) * t;
                scaleX += (frames[<i32>(i + 7/*ENTRIES*/ + 4)] - scaleX) * t;
                scaleY += (frames[<i32>(i + 7/*ENTRIES*/ + 5)] - scaleY) * t;
                shearY += (frames[<i32>(i + 7/*ENTRIES*/ + 6)] - shearY) * t;
                break;
            case 1/*STEPPED*/:
                rotate = frames[<i32>(i + 1)];
                x = frames[<i32>(i + 2)];
                y = frames[<i32>(i + 3)];
                scaleX = frames[<i32>(i + 4)];
                scaleY = frames[<i32>(i + 5)];
                shearY = frames[<i32>(i + 6)];
                break;
            default:
                rotate = this.getBezierValue(time, i, 1/*ROTATE*/, curveType - 2/*BEZIER*/);
                x = this.getBezierValue(time, i, 2/*X*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                y = this.getBezierValue(time, i, 3/*Y*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
                scaleX = this.getBezierValue(time, i, 4/*SCALEX*/, curveType + 18/*BEZIER_SIZE*/ * 3 - 2/*BEZIER*/);
                scaleY = this.getBezierValue(time, i, 5/*SCALEY*/, curveType + 18/*BEZIER_SIZE*/ * 4 - 2/*BEZIER*/);
                shearY = this.getBezierValue(time, i, 6/*SHEARY*/, curveType + 18/*BEZIER_SIZE*/ * 5 - 2/*BEZIER*/);
        }

        if (blend == MixBlend.setup) {
            let data = constraint.data;
            constraint.mixRotate = data.mixRotate + (rotate - data.mixRotate) * alpha;
            constraint.mixX = data.mixX + (x - data.mixX) * alpha;
            constraint.mixY = data.mixY + (y - data.mixY) * alpha;
            constraint.mixScaleX = data.mixScaleX + (scaleX - data.mixScaleX) * alpha;
            constraint.mixScaleY = data.mixScaleY + (scaleY - data.mixScaleY) * alpha;
            constraint.mixShearY = data.mixShearY + (shearY - data.mixShearY) * alpha;
        } else {
            constraint.mixRotate += (rotate - constraint.mixRotate) * alpha;
            constraint.mixX += (x - constraint.mixX) * alpha;
            constraint.mixY += (y - constraint.mixY) * alpha;
            constraint.mixScaleX += (scaleX - constraint.mixScaleX) * alpha;
            constraint.mixScaleY += (scaleY - constraint.mixScaleY) * alpha;
            constraint.mixShearY += (shearY - constraint.mixShearY) * alpha;
        }
    }
}

/** Changes a path constraint's {@link PathConstraint#position}. */
export class PathConstraintPositionTimeline extends CurveTimeline1 {
    /** The index of the path constraint in {@link Skeleton#getPathConstraints()} that will be changed when this timeline is
    * applied. */
    constraintIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, pathConstraintIndex: f64) {
        super(frameCount, bezierCount, str(Property.pathConstraintPosition) + "|" + str(pathConstraintIndex));
        this.constraintIndex = pathConstraintIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: PathConstraint = skeleton.pathConstraints[<i32>this.constraintIndex];
        if (constraint.active)
            constraint.position = this.getAbsoluteValue(time, alpha, blend, constraint.position, constraint.data.position);
    }
}

/** Changes a path constraint's {@link PathConstraint#spacing}. */
export class PathConstraintSpacingTimeline extends CurveTimeline1 {
    /** The index of the path constraint in {@link Skeleton#getPathConstraints()} that will be changed when this timeline is
    * applied. */
    constraintIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, pathConstraintIndex: f64) {
        super(frameCount, bezierCount, str(Property.pathConstraintSpacing) + "|" + str(pathConstraintIndex));
        this.constraintIndex = pathConstraintIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: PathConstraint = skeleton.pathConstraints[<i32>this.constraintIndex];
        if (constraint.active)
            constraint.spacing = this.getAbsoluteValue(time, alpha, blend, constraint.spacing, constraint.data.spacing);
    }
}

/** Changes a transform constraint's {@link PathConstraint#getMixRotate()}, {@link PathConstraint#getMixX()}, and
* {@link PathConstraint#getMixY()}. */
export class PathConstraintMixTimeline extends CurveTimeline {
    /** The index of the path constraint in {@link Skeleton#getPathConstraints()} that will be changed when this timeline is
    * applied. */
    constraintIndex: f64 = 0;

    constructor (frameCount: f64, bezierCount: f64, pathConstraintIndex: f64) {
        super(frameCount, bezierCount, [
            str(Property.pathConstraintMix) + "|" + str(pathConstraintIndex)
        ]);
        this.constraintIndex = pathConstraintIndex;
    }

    getFrameEntries(): f64 {
        return 4/*ENTRIES*/;
    }

    setFrame(frame: f64, time: f64, mixRotate: f64, mixX: f64, mixY: f64) {
        let frames = this.frames;
        frame = <f64>(int32(frame) << int32(2));
        frames[<i32>frame] = time;
        frames[<i32>(frame + 1)] = mixRotate;
        frames[<i32>(frame + 2)] = mixX;
        frames[<i32>(frame + 3)] = mixY;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: PathConstraint = skeleton.pathConstraints[<i32>this.constraintIndex];
        if (!constraint.active) return;

        let frames = this.frames;
        if (time < frames[0]) {
            switch (blend) {
                case MixBlend.setup:
                    constraint.mixRotate = constraint.data.mixRotate;
                    constraint.mixX = constraint.data.mixX;
                    constraint.mixY = constraint.data.mixY;
                    return;
                case MixBlend.first:
                    constraint.mixRotate += (constraint.data.mixRotate - constraint.mixRotate) * alpha;
                    constraint.mixX += (constraint.data.mixX - constraint.mixX) * alpha;
                    constraint.mixY += (constraint.data.mixY - constraint.mixY) * alpha;
            }
            return;
        }

        let rotate: f64 = 0, x: f64 = 0, y: f64 = 0;
        let i: f64 = Timeline.search(frames, time, 4/*ENTRIES*/);
        let curveType: f64 = this.curves[<i32>(<f64>(int32(i) >> int32(2)))];
        switch (curveType) {
            case 0/*LINEAR*/:
                let before: f64 = frames[<i32>i];
                rotate = frames[<i32>(i + 1)];
                x = frames[<i32>(i + 2)];
                y = frames[<i32>(i + 3)];
                let t: f64 = (time - before) / (frames[<i32>(i + 4)] - before);
                rotate += (frames[<i32>(i + 4/*ENTRIES*/ + 1)] - rotate) * t;
                x += (frames[<i32>(i + 4/*ENTRIES*/ + 2)] - x) * t;
                y += (frames[<i32>(i + 4/*ENTRIES*/ + 3)] - y) * t;
                break;
            case 1/*STEPPED*/:
                rotate = frames[<i32>(i + 1)];
                x = frames[<i32>(i + 2)];
                y = frames[<i32>(i + 3)];
                break;
            default:
                rotate = this.getBezierValue(time, i, 1/*ROTATE*/, curveType - 2/*BEZIER*/);
                x = this.getBezierValue(time, i, 2/*X*/, curveType + 18/*BEZIER_SIZE*/ - 2/*BEZIER*/);
                y = this.getBezierValue(time, i, 3/*Y*/, curveType + 18/*BEZIER_SIZE*/ * 2 - 2/*BEZIER*/);
        }

        if (blend == MixBlend.setup) {
            let data = constraint.data;
            constraint.mixRotate = data.mixRotate + (rotate - data.mixRotate) * alpha;
            constraint.mixX = data.mixX + (x - data.mixX) * alpha;
            constraint.mixY = data.mixY + (y - data.mixY) * alpha;
        } else {
            constraint.mixRotate += (rotate - constraint.mixRotate) * alpha;
            constraint.mixX += (x - constraint.mixX) * alpha;
            constraint.mixY += (y - constraint.mixY) * alpha;
        }
    }
}

/** The base class for most {@link PhysicsConstraint} timelines. */
export abstract class PhysicsConstraintTimeline extends CurveTimeline1 {
    /** The index of the physics constraint in {@link Skeleton#getPhysicsConstraints()} that will be changed when this timeline
    * is applied, or -1 if all physics constraints in the skeleton will be changed. */
    constraintIndex: f64 = 0;

    /** @param physicsConstraintIndex -1 for all physics constraints in the skeleton. */
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64, property: f64) {
        super(frameCount, bezierCount, str(property) + "|" + str(physicsConstraintIndex));
        this.constraintIndex = physicsConstraintIndex;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let constraint: PhysicsConstraint;
        if (this.constraintIndex == -1) {
            const value: f64 = time >= this.frames[0] ? this.getCurveValue(time) : 0;

            for (const constraint of skeleton.physicsConstraints) {
                if (constraint.active && this.global(constraint.data))
                    this.set(constraint, this.getAbsoluteValue2(time, alpha, blend, this.get(constraint), this.setup(constraint), value));
            }
        } else {
            constraint = skeleton.physicsConstraints[<i32>this.constraintIndex];
            if (constraint.active) this.set(constraint, this.getAbsoluteValue(time, alpha, blend, this.get(constraint), this.setup(constraint)));
        }
    }

    abstract setup (constraint: PhysicsConstraint): f64;

    abstract get (constraint: PhysicsConstraint): f64;

    abstract set (constraint: PhysicsConstraint, value: f64): void;

    abstract global (constraint: PhysicsConstraintData): bool;
}

/** Changes a physics constraint's {@link PhysicsConstraint#getInertia()}. */
export class PhysicsConstraintInertiaTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintInertia);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.inertia;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.inertia;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.inertia = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.inertiaGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getStrength()}. */
export class PhysicsConstraintStrengthTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintStrength);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.strength;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.strength;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.strength = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.strengthGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getDamping()}. */
export class PhysicsConstraintDampingTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintDamping);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.damping;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.damping;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.damping = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.dampingGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getMassInverse()}. The timeline values are not inverted. */
export class PhysicsConstraintMassTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintMass);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return 1 / constraint.data.massInverse;
    }

    get(constraint: PhysicsConstraint): f64 {
        return 1 / constraint.massInverse;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.massInverse = 1 / value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.massGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getWind()}. */
export class PhysicsConstraintWindTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintWind);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.wind;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.wind;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.wind = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.windGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getGravity()}. */
export class PhysicsConstraintGravityTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintGravity);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.gravity;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.gravity;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.gravity = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.gravityGlobal;
    }
}

/** Changes a physics constraint's {@link PhysicsConstraint#getMix()}. */
export class PhysicsConstraintMixTimeline extends PhysicsConstraintTimeline {
    constructor (frameCount: f64, bezierCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, bezierCount, physicsConstraintIndex, Property.physicsConstraintMix);
    }

    setup(constraint: PhysicsConstraint): f64 {
        return constraint.data.mix;
    }

    get(constraint: PhysicsConstraint): f64 {
        return constraint.mix;
    }

    set(constraint: PhysicsConstraint, value: f64): void {
        constraint.mix = value;
    }

    global(constraint: PhysicsConstraintData): bool {
        return constraint.mixGlobal;
    }
}

/** Resets a physics constraint when specific animation times are reached. */
export class PhysicsConstraintResetTimeline extends Timeline {
    private static propertyIds: Array<string> = [str(Property.physicsConstraintReset)];

    /** The index of the physics constraint in {@link Skeleton#getPhysicsConstraints()} that will be reset when this timeline is
    * applied, or -1 if all physics constraints in the skeleton will be reset. */
    constraintIndex: f64;

    /** @param physicsConstraintIndex -1 for all physics constraints in the skeleton. */
    constructor (frameCount: f64, physicsConstraintIndex: f64) {
        super(frameCount, PhysicsConstraintResetTimeline.propertyIds);
        this.constraintIndex = physicsConstraintIndex;
    }

    getFrameCount(): f64 {
        return this.frames.length;
    }

    /** Sets the time for the specified frame.
    * @param frame Between 0 and <code>frameCount</code>, inclusive. */
    setFrame(frame: f64, time: f64) {
        this.frames[<i32>frame] = time;
    }

    /** Resets the physics constraint when frames > <code>lastTime</code> and <= <code>time</code>. */
    apply(skeleton: Skeleton, lastTime: f64, time: f64, firedEvents: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {

        let constraint: PhysicsConstraint?;
        if (this.constraintIndex != -1) {
            constraint = skeleton.physicsConstraints[<i32>this.constraintIndex];
            if (!constraint.active) return;
        }

        const frames = this.frames;

        if (lastTime > time) { // Apply after lastTime for looped animations.
            this.apply(skeleton, lastTime, Number.MAX_VALUE, [], alpha, blend, direction);
            lastTime = -1;
        } else if (lastTime >= frames[frames.length - 1]) // Last time is after last frame.
            return;
        if (time < frames[0]) return;

        if (lastTime < frames[0] || time >= frames[<i32>(Timeline.search1(frames, lastTime) + 1)]) {
            if (constraint != null)
                constraint.reset();
            else {
                for (const constraint of skeleton.physicsConstraints) {
                    if (constraint.active) constraint.reset();
                }
            }
        }
    }
}

/** Changes a slot's {@link Slot#getSequenceIndex()} for an attachment's {@link Sequence}. */
export class SequenceTimeline extends Timeline implements SlotTimeline {
    static ENTRIES: f64 = 3;
    static MODE: f64 = 1;
    static DELAY: f64 = 2;

    slotIndex: f64;
    attachment: HasTextureRegion;

    constructor (frameCount: f64, slotIndex: f64, attachment: HasTextureRegion) {
        super(frameCount, [
            str(Property.sequence) + "|" + str(slotIndex) + "|" + str(attachment.sequence!.id)
        ]);
        this.slotIndex = slotIndex;
        this.attachment = attachment;
    }

    getFrameEntries(): f64 {
        return SequenceTimeline.ENTRIES;
    }

    getSlotIndex(): f64 {
        return this.slotIndex;
    }

    getAttachment(): Attachment {
        return this.attachment as Attachment;
    }

    /** Sets the time, mode, index, and frame time for the specified frame.
    * @param frame Between 0 and <code>frameCount</code>, inclusive.
    * @param time Seconds between frames. */
    setFrame(frame: f64, time: f64, mode: SequenceMode, index: f64, delay: f64) {
        let frames = this.frames;
        frame *= SequenceTimeline.ENTRIES;
        frames[<i32>frame] = time;
        frames[<i32>(frame + SequenceTimeline.MODE)] = <f64>(int32(mode) | int32((<f64>(int32(index) << int32(4)))));
        frames[<i32>(frame + SequenceTimeline.DELAY)] = delay;
    }

    apply(skeleton: Skeleton, lastTime: f64, time: f64, events: Array<Event>?, alpha: f64, blend: MixBlend, direction: MixDirection) {
        let slot = skeleton.slots[<i32>this.slotIndex];
        if (!slot.bone.active) return;
        let slotAttachment = slot.attachment;
        let attachment = this.attachment as Attachment;
        if (slotAttachment != attachment) {
            if (!(slotAttachment instanceof VertexAttachment)
                || ((slotAttachment as VertexAttachment) as VertexAttachment).timelineAttachment != attachment) return;
        }

        if (direction == MixDirection.mixOut) {
            if (blend == MixBlend.setup) slot.sequenceIndex = -1;
            return;
        }

        let frames = this.frames;
        if (time < frames[0]) {
            if (blend == MixBlend.setup || blend == MixBlend.first) slot.sequenceIndex = -1;
            return;
        }

        let i: f64 = Timeline.search(frames, time, SequenceTimeline.ENTRIES);
        let before: f64 = frames[<i32>i];
        let modeAndIndex: f64 = frames[<i32>(i + SequenceTimeline.MODE)];
        let delay: f64 = frames[<i32>(i + SequenceTimeline.DELAY)];

        if (!this.attachment.sequence) return;
        let index: f64 = <f64>(int32(modeAndIndex) >> int32(4)), count: f64 = this.attachment.sequence!.regions.length;
        let mode = SequenceModeValues[<i32>(<f64>(int32(modeAndIndex) & int32(0xf)))];
        if (mode != SequenceMode.hold) {
            index += (<f64><i32>((time - before) / delay + 0.00001));
            switch (mode) {
                case SequenceMode.once:
                    index = Math.min(count - 1, index);
                    break;
                case SequenceMode.loop:
                    index %= count;
                    break;
                case SequenceMode.pingpong: {
                    let n: f64 = (<f64>(int32(count) << int32(1))) - 2;
                    index = n == 0 ? 0 : index % n;
                    if (index >= count) index = n - index;
                    break;
                }
                case SequenceMode.onceReverse:
                    index = Math.max(count - 1 - index, 0);
                    break;
                case SequenceMode.loopReverse:
                    index = count - 1 - (index % count);
                    break;
                case SequenceMode.pingpongReverse: {
                    let n: f64 = (<f64>(int32(count) << int32(1))) - 2;
                    index = n == 0 ? 0 : (index + count - 1) % n;
                    if (index >= count) index = n - index;
                }
            }
        }
        slot.sequenceIndex = index;
    }
}

