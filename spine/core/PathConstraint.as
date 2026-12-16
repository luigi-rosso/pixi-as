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
import { numberAt } from '../../lib/pixi';
import { PathAttachment } from "./attachments/PathAttachment";
import { Bone } from "./Bone";
import { PathConstraintData, RotateMode, SpacingMode, PositionMode } from "./PathConstraintData";
import { Physics, Skeleton } from "./Skeleton";
import { Slot } from "./Slot";
import { Updatable } from "./Updatable";
import { Utils, MathUtils } from "./Utils";

/** Stores the current pose for a path constraint. A path constraint adjusts the rotation, translation, and scale of the
* constrained bones so they follow a {@link PathAttachment}.
*
* See [Path constraints](http://esotericsoftware.com/spine-path-constraints) in the Spine User Guide. */
export class PathConstraint implements Updatable {
    static NONE: f64 = -1; static BEFORE: f64 = -2; static AFTER: f64 = -3;
    static epsilon: f64 = 0.00001;

    /** The path constraint's setup pose data. */
    data: PathConstraintData;

    /** The bones that will be modified by this path constraint. */
    bones: Array<Bone>;

    /** The slot whose path attachment will be used to constrained the bones. */
    target: Slot;

    /** The position along the path. */
    position: f64 = 0;

    /** The spacing between bones. */
    spacing: f64 = 0;

    mixRotate: f64 = 0;

    mixX: f64 = 0;

    mixY: f64 = 0;

    spaces: Array<f64> = new Array<f64>(); positions: Array<f64> = new Array<f64>();
    world: Array<f64> = new Array<f64>(); curves: Array<f64> = new Array<f64>(); lengths: Array<f64> = new Array<f64>();
    segments: Array<f64> = new Array<f64>();

    active: bool = false;

    constructor (data: PathConstraintData, skeleton: Skeleton) {
        if (!data) throw new Error("data cannot be null.");
        if (!skeleton) throw new Error("skeleton cannot be null.");
        this.data = data;

        this.bones = new Array<Bone>();
        for (let i = 0, n = data.bones.length; i < n; i++) {
            let bone = skeleton.findBone(data.bones[i].name);
            if (!bone) throw new Error(`Couldn't find bone ${data.bones[i].name}.`);
            this.bones.push(bone);
        }
        let target = skeleton.findSlot(data.target.name);
        if (!target) throw new Error(`Couldn't find target bone ${data.target.name}`);
        this.target = target;

        this.position = data.position;
        this.spacing = data.spacing;
        this.mixRotate = data.mixRotate;
        this.mixX = data.mixX;
        this.mixY = data.mixY;
    }

    isActive(): bool {
        return this.active;
    }

    setToSetupPose() {
        const data = this.data;
        this.position = data.position;
        this.spacing = data.spacing;
        this.mixRotate = data.mixRotate;
        this.mixX = data.mixX;
        this.mixY = data.mixY;
    }

    update(physics: Physics) {
        let attachment = this.target.getAttachment();
        if (!(attachment instanceof PathAttachment)) return;

        let mixRotate: f64 = this.mixRotate, mixX: f64 = this.mixX, mixY: f64 = this.mixY;
        if (mixRotate == 0 && mixX == 0 && mixY == 0) return;

        let data = this.data;
        let tangents = data.rotateMode == RotateMode.Tangent, scale = data.rotateMode == RotateMode.ChainScale;

        let bones = this.bones;
        let boneCount: f64 = bones.length, spacesCount: f64 = tangents ? boneCount : boneCount + 1;
        let spaces = Utils.setArraySize(this.spaces, spacesCount), lengths: Array<f64> = scale ? this.lengths = Utils.setArraySize(this.lengths, boneCount) : [];
        let spacing: f64 = this.spacing;

        switch (data.spacingMode) {
            case SpacingMode.Percent:
                if (scale) {
                    for (let i = 0, n: f64 = spacesCount - 1; i < n; i++) {
                        let bone = bones[i];
                        let setupLength: f64 = bone.data.length;
                        let x: f64 = setupLength * bone.a, y: f64 = setupLength * bone.c;
                        lengths[i] = Math.sqrt(x * x + y * y);
                    }
                }
                Utils.arrayFill(spaces, 1, spacesCount, spacing);
                break;
            case SpacingMode.Proportional:
                let sum: f64 = 0;
                for (let i = 0, n: f64 = spacesCount - 1; i < n;) {
                    let bone = bones[i];
                    let setupLength: f64 = bone.data.length;
                    if (setupLength < PathConstraint.epsilon) {
                        if (scale) lengths[i] = 0;
                        spaces[<i32>(++i)] = spacing;
                    } else {
                        let x: f64 = setupLength * bone.a, y: f64 = setupLength * bone.c;
                        let length: f64 = Math.sqrt(x * x + y * y);
                        if (scale) lengths[i] = length;
                        spaces[<i32>(++i)] = length;
                        sum += length;
                    }
                }
                if (sum > 0) {
                    sum = spacesCount / sum * spacing;
                    for (let i = 1; i < spacesCount; i++)
                        spaces[i] *= sum;
                }
                break;
            default:
                let lengthSpacing = data.spacingMode == SpacingMode.Length;
                for (let i = 0, n: f64 = spacesCount - 1; i < n;) {
                    let bone = bones[i];
                    let setupLength: f64 = bone.data.length;
                    if (setupLength < PathConstraint.epsilon) {
                        if (scale) lengths[i] = 0;
                        spaces[<i32>(++i)] = spacing;
                    } else {
                        let x: f64 = setupLength * bone.a, y: f64 = setupLength * bone.c;
                        let length: f64 = Math.sqrt(x * x + y * y);
                        if (scale) lengths[i] = length;
                        spaces[<i32>(++i)] = (lengthSpacing ? setupLength + spacing : spacing) * length / setupLength;
                    }
                }
        }

        let positions = this.computeWorldPositions(<PathAttachment>(attachment as PathAttachment), spacesCount, tangents);
        let boneX: f64 = numberAt(positions, 0), boneY: f64 = numberAt(positions, 1), offsetRotation: f64 = data.offsetRotation;
        let tip = false;
        if (offsetRotation == 0)
            tip = data.rotateMode == RotateMode.Chain;
        else {
            tip = false;
            let p = this.target.bone;
            offsetRotation *= p.a * p.d - p.b * p.c > 0 ? MathUtils.degRad : -MathUtils.degRad;
        }
        for (let i = 0, p = 3; i < boneCount; i++, p += 3) {
            let bone = bones[i];
            bone.worldX += (boneX - bone.worldX) * mixX;
            bone.worldY += (boneY - bone.worldY) * mixY;
            let x: f64 = numberAt(positions, p), y: f64 = numberAt(positions, p + 1), dx: f64 = x - boneX, dy: f64 = y - boneY;
            if (scale) {
                let length: f64 = numberAt(lengths, i);
                if (length != 0) {
                    let s: f64 = (Math.sqrt(dx * dx + dy * dy) / length - 1) * mixRotate + 1;
                    bone.a *= s;
                    bone.c *= s;
                }
            }
            boneX = x;
            boneY = y;
            if (mixRotate > 0) {
                let a: f64 = bone.a, b: f64 = bone.b, c: f64 = bone.c, d: f64 = bone.d, r: f64 = 0, cos: f64 = 0, sin: f64 = 0;
                if (tangents)
                    r = numberAt(positions, p - 1);
                else if (numberAt(spaces, i + 1) == 0)
                    r = numberAt(positions, p + 2);
                else
                    r = Math.atan2(dy, dx);
                r -= Math.atan2(c, a);
                if (tip) {
                    cos = Math.cos(r);
                    sin = Math.sin(r);
                    let length: f64 = bone.data.length;
                    boneX += (length * (cos * a - sin * c) - dx) * mixRotate;
                    boneY += (length * (sin * a + cos * c) - dy) * mixRotate;
                } else {
                    r += offsetRotation;
                }
                if (r > MathUtils.PI)
                    r -= MathUtils.PI2;
                else if (r < -MathUtils.PI) //
                    r += MathUtils.PI2;
                r *= mixRotate;
                cos = Math.cos(r);
                sin = Math.sin(r);
                bone.a = cos * a - sin * c;
                bone.b = cos * b - sin * d;
                bone.c = sin * a + cos * c;
                bone.d = sin * b + cos * d;
            }
            bone.updateAppliedTransform();
        }
    }

    computeWorldPositions(path: PathAttachment, spacesCount: f64, tangents: bool): Array<f64> {
        let target = this.target;
        let position: f64 = this.position;
        let spaces = this.spaces, out = Utils.setArraySize(this.positions, spacesCount * 3 + 2), world: Array<f64> = this.world;
        let closed = path.closed;
        let verticesLength: f64 = path.worldVerticesLength, curveCount: f64 = verticesLength / 6, prevCurve: f64 = PathConstraint.NONE;

        if (!path.constantSpeed) {
            let lengths = path.lengths;
            curveCount -= closed ? 1 : 2;
            let pathLength: f64 = numberAt(lengths, curveCount);
            if (this.data.positionMode == PositionMode.Percent) position *= pathLength;

            let multiplier: f64 = 0;
            switch (this.data.spacingMode) {
                case SpacingMode.Percent:
                    multiplier = pathLength;
                    break;
                case SpacingMode.Proportional:
                    multiplier = pathLength / spacesCount;
                    break;
                default:
                    multiplier = 1;
            }
            world = Utils.setArraySize(this.world, 8);
            for (let i = 0, o = 0, curve = 0; i < spacesCount; i++, o += 3) {
                let space: f64 = numberAt(spaces, i) * multiplier;
                position += space;
                let p: f64 = position;

                if (closed) {
                    p %= pathLength;
                    if (p < 0) p += pathLength;
                    curve = 0;
                } else if (p < 0) {
                    if (prevCurve != PathConstraint.BEFORE) {
                        prevCurve = PathConstraint.BEFORE;
                        path.computeWorldVertices(target, 2, 4, world, 0, 2);
                    }
                    this.addBeforePosition(p, world, 0, out, o);
                    continue;
                } else if (p > pathLength) {
                    if (prevCurve != PathConstraint.AFTER) {
                        prevCurve = PathConstraint.AFTER;
                        path.computeWorldVertices(target, verticesLength - 6, 4, world, 0, 2);
                    }
                    this.addAfterPosition(p - pathLength, world, 0, out, o);
                    continue;
                }

                // Determine curve containing position.
                for (; ; curve++) {
                    let length: f64 = numberAt(lengths, curve);
                    if (p > length) continue;
                    if (curve == 0)
                        p /= length;
                    else {
                        let prev: f64 = numberAt(lengths, curve - 1);
                        p = (p - prev) / (length - prev);
                    }
                    break;
                }
                if (curve != prevCurve) {
                    prevCurve = curve;
                    if (closed && curve == curveCount) {
                        path.computeWorldVertices(target, verticesLength - 4, 4, world, 0, 2);
                        path.computeWorldVertices(target, 0, 4, world, 4, 2);
                    } else
                        path.computeWorldVertices(target, curve * 6 + 2, 8, world, 0, 2);
                }
                this.addCurvePosition(p, numberAt(world, 0), numberAt(world, 1), numberAt(world, 2), numberAt(world, 3), numberAt(world, 4), numberAt(world, 5), numberAt(world, 6), numberAt(world, 7), out, o,
                    tangents || (i > 0 && space == 0));
            }
            return out;
        }

        // World vertices.
        if (closed) {
            verticesLength += 2;
            world = Utils.setArraySize(this.world, verticesLength);
            path.computeWorldVertices(target, 2, verticesLength - 4, world, 0, 2);
            path.computeWorldVertices(target, 0, 2, world, verticesLength - 4, 2);
            world[<i32>(verticesLength - 2)] = numberAt(world, 0);
            world[<i32>(verticesLength - 1)] = numberAt(world, 1);
        } else {
            curveCount--;
            verticesLength -= 4;
            world = Utils.setArraySize(this.world, verticesLength);
            path.computeWorldVertices(target, 2, verticesLength, world, 0, 2);
        }

        // Curve lengths.
        let curves = Utils.setArraySize(this.curves, curveCount);
        let pathLength: f64 = 0;
        let x1: f64 = numberAt(world, 0), y1: f64 = numberAt(world, 1), cx1: f64 = 0, cy1: f64 = 0, cx2: f64 = 0, cy2: f64 = 0, x2: f64 = 0, y2: f64 = 0;
        let tmpx: f64 = 0, tmpy: f64 = 0, dddfx: f64 = 0, dddfy: f64 = 0, ddfx: f64 = 0, ddfy: f64 = 0, dfx: f64 = 0, dfy: f64 = 0;
        for (let i = 0, w = 2; i < curveCount; i++, w += 6) {
            cx1 = numberAt(world, w);
            cy1 = numberAt(world, w + 1);
            cx2 = numberAt(world, w + 2);
            cy2 = numberAt(world, w + 3);
            x2 = numberAt(world, w + 4);
            y2 = numberAt(world, w + 5);
            tmpx = (x1 - cx1 * 2 + cx2) * 0.1875;
            tmpy = (y1 - cy1 * 2 + cy2) * 0.1875;
            dddfx = ((cx1 - cx2) * 3 - x1 + x2) * 0.09375;
            dddfy = ((cy1 - cy2) * 3 - y1 + y2) * 0.09375;
            ddfx = tmpx * 2 + dddfx;
            ddfy = tmpy * 2 + dddfy;
            dfx = (cx1 - x1) * 0.75 + tmpx + dddfx * 0.16666667;
            dfy = (cy1 - y1) * 0.75 + tmpy + dddfy * 0.16666667;
            pathLength += Math.sqrt(dfx * dfx + dfy * dfy);
            dfx += ddfx;
            dfy += ddfy;
            ddfx += dddfx;
            ddfy += dddfy;
            pathLength += Math.sqrt(dfx * dfx + dfy * dfy);
            dfx += ddfx;
            dfy += ddfy;
            pathLength += Math.sqrt(dfx * dfx + dfy * dfy);
            dfx += ddfx + dddfx;
            dfy += ddfy + dddfy;
            pathLength += Math.sqrt(dfx * dfx + dfy * dfy);
            curves[i] = pathLength;
            x1 = x2;
            y1 = y2;
        }

        if (this.data.positionMode == PositionMode.Percent) position *= pathLength;

        let multiplier: f64 = 0;
        switch (this.data.spacingMode) {
            case SpacingMode.Percent:
                multiplier = pathLength;
                break;
            case SpacingMode.Proportional:
                multiplier = pathLength / spacesCount;
                break;
            default:
                multiplier = 1;
        }

        let segments = this.segments;
        let curveLength: f64 = 0;
        for (let i = 0, o = 0, curve = 0, segment = 0; i < spacesCount; i++, o += 3) {
            let space: f64 = numberAt(spaces, i) * multiplier;
            position += space;
            let p: f64 = position;

            if (closed) {
                p %= pathLength;
                if (p < 0) p += pathLength;
                curve = 0;
            } else if (p < 0) {
                this.addBeforePosition(p, world, 0, out, o);
                continue;
            } else if (p > pathLength) {
                this.addAfterPosition(p - pathLength, world, verticesLength - 4, out, o);
                continue;
            }

            // Determine curve containing position.
            for (; ; curve++) {
                let length: f64 = numberAt(curves, curve);
                if (p > length) continue;
                if (curve == 0)
                    p /= length;
                else {
                    let prev: f64 = numberAt(curves, curve - 1);
                    p = (p - prev) / (length - prev);
                }
                break;
            }

            // Curve segment lengths.
            if (curve != prevCurve) {
                prevCurve = curve;
                let ii: f64 = curve * 6;
                x1 = numberAt(world, ii);
                y1 = numberAt(world, ii + 1);
                cx1 = numberAt(world, ii + 2);
                cy1 = numberAt(world, ii + 3);
                cx2 = numberAt(world, ii + 4);
                cy2 = numberAt(world, ii + 5);
                x2 = numberAt(world, ii + 6);
                y2 = numberAt(world, ii + 7);
                tmpx = (x1 - cx1 * 2 + cx2) * 0.03;
                tmpy = (y1 - cy1 * 2 + cy2) * 0.03;
                dddfx = ((cx1 - cx2) * 3 - x1 + x2) * 0.006;
                dddfy = ((cy1 - cy2) * 3 - y1 + y2) * 0.006;
                ddfx = tmpx * 2 + dddfx;
                ddfy = tmpy * 2 + dddfy;
                dfx = (cx1 - x1) * 0.3 + tmpx + dddfx * 0.16666667;
                dfy = (cy1 - y1) * 0.3 + tmpy + dddfy * 0.16666667;
                curveLength = Math.sqrt(dfx * dfx + dfy * dfy);
                segments[0] = curveLength;
                for (ii = 1; ii < 8; ii++) {
                    dfx += ddfx;
                    dfy += ddfy;
                    ddfx += dddfx;
                    ddfy += dddfy;
                    curveLength += Math.sqrt(dfx * dfx + dfy * dfy);
                    segments[<i32>ii] = curveLength;
                }
                dfx += ddfx;
                dfy += ddfy;
                curveLength += Math.sqrt(dfx * dfx + dfy * dfy);
                segments[8] = curveLength;
                dfx += ddfx + dddfx;
                dfy += ddfy + dddfy;
                curveLength += Math.sqrt(dfx * dfx + dfy * dfy);
                segments[9] = curveLength;
                segment = 0;
            }

            // Weight by segment length.
            p *= curveLength;
            for (; ; segment++) {
                let length: f64 = numberAt(segments, segment);
                if (p > length) continue;
                if (segment == 0)
                    p /= length;
                else {
                    let prev: f64 = numberAt(segments, segment - 1);
                    p = segment + (p - prev) / (length - prev);
                }
                break;
            }
            this.addCurvePosition(p * 0.1, x1, y1, cx1, cy1, cx2, cy2, x2, y2, out, o, tangents || (i > 0 && space == 0));
        }
        return out;
    }

    addBeforePosition(p: f64, temp: Array<f64>, i: f64, out: Array<f64>, o: f64) {
        let x1: f64 = numberAt(temp, i), y1: f64 = numberAt(temp, i + 1), dx: f64 = numberAt(temp, i + 2) - x1, dy: f64 = numberAt(temp, i + 3) - y1, r: f64 = Math.atan2(dy, dx);
        out[<i32>o] = x1 + p * Math.cos(r);
        out[<i32>(o + 1)] = y1 + p * Math.sin(r);
        out[<i32>(o + 2)] = r;
    }

    addAfterPosition(p: f64, temp: Array<f64>, i: f64, out: Array<f64>, o: f64) {
        let x1: f64 = numberAt(temp, i + 2), y1: f64 = numberAt(temp, i + 3), dx: f64 = x1 - numberAt(temp, i), dy: f64 = y1 - numberAt(temp, i + 1), r: f64 = Math.atan2(dy, dx);
        out[<i32>o] = x1 + p * Math.cos(r);
        out[<i32>(o + 1)] = y1 + p * Math.sin(r);
        out[<i32>(o + 2)] = r;
    }

    addCurvePosition(p: f64, x1: f64, y1: f64, cx1: f64, cy1: f64, cx2: f64, cy2: f64, x2: f64, y2: f64, out: Array<f64>, o: f64, tangents: bool) {
        if (p == 0 || isNaN(p)) {
            out[<i32>o] = x1;
            out[<i32>(o + 1)] = y1;
            out[<i32>(o + 2)] = Math.atan2(cy1 - y1, cx1 - x1);
            return;
        }
        let tt: f64 = p * p, ttt: f64 = tt * p, u: f64 = 1 - p, uu: f64 = u * u, uuu: f64 = uu * u;
        let ut: f64 = u * p, ut3: f64 = ut * 3, uut3: f64 = u * ut3, utt3: f64 = ut3 * p;
        let x: f64 = x1 * uuu + cx1 * uut3 + cx2 * utt3 + x2 * ttt, y: f64 = y1 * uuu + cy1 * uut3 + cy2 * utt3 + y2 * ttt;
        out[<i32>o] = x;
        out[<i32>(o + 1)] = y;
        if (tangents) {
            if (p < 0.001)
                out[<i32>(o + 2)] = Math.atan2(cy1 - y1, cx1 - x1);
            else
                out[<i32>(o + 2)] = Math.atan2(y - (y1 * uu + cy1 * ut * 2 + cy2 * tt), x - (x1 * uu + cx1 * ut * 2 + cx2 * tt));
        }
    }
}

