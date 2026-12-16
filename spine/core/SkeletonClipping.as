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
import { int32, numberAt, resize } from '../../lib/pixi';
import { ClippingAttachment } from "./attachments/ClippingAttachment";
import { Slot } from "./Slot";
import { Triangulator } from "./Triangulator";
import { Utils, Color, NumberArrayLike } from "./Utils";

export class SkeletonClipping {
    private triangulator: Triangulator = new Triangulator();
    private clippingPolygon: Array<f64> = new Array<f64>();
    private clipOutput: Array<f64> = new Array<f64>();
    clippedVertices: Array<f64> = new Array<f64>();
    clippedUVs: Array<f64> = new Array<f64>();
    clippedTriangles: Array<f64> = new Array<f64>();
    private scratch: Array<f64> = new Array<f64>();

    private clipAttachment: ClippingAttachment? = null;
    private clippingPolygons: Array<Array<f64>>? = null;

    clipStart(slot: Slot, clip: ClippingAttachment): f64 {
        if (this.clipAttachment) return 0;
        this.clipAttachment = clip;

        let n: f64 = clip.worldVerticesLength;
        let vertices = Utils.setArraySize(this.clippingPolygon, n);
        clip.computeWorldVertices(slot, 0, n, vertices, 0, 2);
        let clippingPolygon = this.clippingPolygon;
        SkeletonClipping.makeClockwise(clippingPolygon);
        let clippingPolygons = this.clippingPolygons = this.triangulator.decompose(clippingPolygon, this.triangulator.triangulate(clippingPolygon));
        for (let i = 0, n = clippingPolygons.length; i < n; i++) {
            let polygon = clippingPolygons[i];
            SkeletonClipping.makeClockwise(polygon);
            polygon.push(numberAt(polygon, 0));
            polygon.push(numberAt(polygon, 1));
        }

        return clippingPolygons.length;
    }

    clipEndWithSlot(slot: Slot) {
        if (this.clipAttachment != null && this.clipAttachment.endSlot == slot.data) this.clipEnd();
    }

    clipEnd() {
        if (!this.clipAttachment) return;
        this.clipAttachment = null;
        this.clippingPolygons = null;
        this.clippedVertices.length = 0;
        this.clippedTriangles.length = 0;
        this.clippingPolygon.length = 0;
    }

    isClipping(): bool {
        return this.clipAttachment != null;
    }

    /**
    * @deprecated Use clipTriangles without verticesLength parameter. Mark for removal in 4.3.
    */

    /**
    * @deprecated Use clipTriangles without verticesLength parameter. Mark for removal in 4.3.
    */

    clipTriangles(vertices: NumberArrayLike, triangles: NumberArrayLike, trianglesLength: f64, uvs: NumberArrayLike? = null, light: Color? = null, dark: Color? = null, twoColor: bool = false): void {
        if (uvs != null && light != null && dark != null) this.clipTrianglesRender(vertices, triangles, trianglesLength, uvs, light, dark, twoColor);
        else this.clipTrianglesNoRender(vertices, triangles, trianglesLength);
    }

    private clipTrianglesNoRender(vertices: NumberArrayLike, triangles: NumberArrayLike, trianglesLength: f64) {

        let clipOutput = this.clipOutput, clippedVertices = this.clippedVertices;
        let clippedTriangles = this.clippedTriangles;
        let polygons = this.clippingPolygons!;
        let polygonsCount: f64 = polygons.length;

        let index: f64 = 0;
        clippedVertices.length = 0;
        clippedTriangles.length = 0;
        for (let i = 0; i < trianglesLength; i += 3) {
            let vertexOffset: f64 = <f64>(int32(triangles[i]) << int32(1));
            let x1: f64 = vertices[<i32>vertexOffset], y1: f64 = vertices[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 1]) << int32(1));
            let x2: f64 = vertices[<i32>vertexOffset], y2: f64 = vertices[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 2]) << int32(1));
            let x3: f64 = vertices[<i32>vertexOffset], y3: f64 = vertices[<i32>(vertexOffset + 1)];

            for (let p = 0; p < polygonsCount; p++) {
                let s: f64 = clippedVertices.length;
                if (this.clip(x1, y1, x2, y2, x3, y3, polygons[p], clipOutput)) {
                    let clipOutputLength: f64 = clipOutput.length;
                    if (clipOutputLength == 0) continue;

                    let clipOutputCount: f64 = <f64>(int32(clipOutputLength) >> int32(1));
                    let clipOutputItems = this.clipOutput;
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + clipOutputCount * 2);
                    for (let ii = 0; ii < clipOutputLength; ii += 2, s += 2) {
                        let x: f64 = numberAt(clipOutputItems, ii), y: f64 = numberAt(clipOutputItems, ii + 1);
                        clippedVerticesItems[<i32>s] = x;
                        clippedVerticesItems[<i32>(s + 1)] = y;
                    }

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3 * (clipOutputCount - 2));
                    clipOutputCount--;
                    for (let ii = 1; ii < clipOutputCount; ii++, s += 3) {
                        clippedTrianglesItems[<i32>s] = index;
                        clippedTrianglesItems[<i32>(s + 1)] = (index + ii);
                        clippedTrianglesItems[<i32>(s + 2)] = (index + ii + 1);
                    }
                    index += clipOutputCount + 1;

                } else {
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + 3 * 2);
                    clippedVerticesItems[<i32>s] = x1;
                    clippedVerticesItems[<i32>(s + 1)] = y1;

                    clippedVerticesItems[<i32>(s + 2)] = x2;
                    clippedVerticesItems[<i32>(s + 3)] = y2;

                    clippedVerticesItems[<i32>(s + 4)] = x3;
                    clippedVerticesItems[<i32>(s + 5)] = y3;

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3);
                    clippedTrianglesItems[<i32>s] = index;
                    clippedTrianglesItems[<i32>(s + 1)] = (index + 1);
                    clippedTrianglesItems[<i32>(s + 2)] = (index + 2);
                    index += 3;
                    break;
                }
            }
        }
    }

    private clipTrianglesRender(vertices: NumberArrayLike, triangles: NumberArrayLike, trianglesLength: f64, uvs: NumberArrayLike, light: Color, dark: Color, twoColor: bool) {

        let clipOutput = this.clipOutput, clippedVertices = this.clippedVertices;
        let clippedTriangles = this.clippedTriangles;
        let polygons = this.clippingPolygons!;
        let polygonsCount: f64 = polygons.length;
        let vertexSize: f64 = twoColor ? 12 : 8;

        let index: f64 = 0;
        clippedVertices.length = 0;
        clippedTriangles.length = 0;
        for (let i = 0; i < trianglesLength; i += 3) {
            let vertexOffset: f64 = <f64>(int32(triangles[i]) << int32(1));
            let x1: f64 = vertices[<i32>vertexOffset], y1: f64 = vertices[<i32>(vertexOffset + 1)];
            let u1: f64 = uvs[<i32>vertexOffset], v1: f64 = uvs[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 1]) << int32(1));
            let x2: f64 = vertices[<i32>vertexOffset], y2: f64 = vertices[<i32>(vertexOffset + 1)];
            let u2: f64 = uvs[<i32>vertexOffset], v2: f64 = uvs[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 2]) << int32(1));
            let x3: f64 = vertices[<i32>vertexOffset], y3: f64 = vertices[<i32>(vertexOffset + 1)];
            let u3: f64 = uvs[<i32>vertexOffset], v3: f64 = uvs[<i32>(vertexOffset + 1)];

            for (let p = 0; p < polygonsCount; p++) {
                let s: f64 = clippedVertices.length;
                if (this.clip(x1, y1, x2, y2, x3, y3, polygons[p], clipOutput)) {
                    let clipOutputLength: f64 = clipOutput.length;
                    if (clipOutputLength == 0) continue;
                    let d0: f64 = y2 - y3, d1: f64 = x3 - x2, d2: f64 = x1 - x3, d4: f64 = y3 - y1;
                    let d: f64 = 1 / (d0 * d2 + d1 * (y1 - y3));

                    let clipOutputCount: f64 = <f64>(int32(clipOutputLength) >> int32(1));
                    let clipOutputItems = this.clipOutput;
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + clipOutputCount * vertexSize);
                    for (let ii = 0; ii < clipOutputLength; ii += 2, s += vertexSize) {
                        let x: f64 = numberAt(clipOutputItems, ii), y: f64 = numberAt(clipOutputItems, ii + 1);
                        clippedVerticesItems[<i32>s] = x;
                        clippedVerticesItems[<i32>(s + 1)] = y;
                        clippedVerticesItems[<i32>(s + 2)] = light.r;
                        clippedVerticesItems[<i32>(s + 3)] = light.g;
                        clippedVerticesItems[<i32>(s + 4)] = light.b;
                        clippedVerticesItems[<i32>(s + 5)] = light.a;
                        let c0: f64 = x - x3, c1: f64 = y - y3;
                        let a: f64 = (d0 * c0 + d1 * c1) * d;
                        let b: f64 = (d4 * c0 + d2 * c1) * d;
                        let c: f64 = 1 - a - b;
                        clippedVerticesItems[<i32>(s + 6)] = u1 * a + u2 * b + u3 * c;
                        clippedVerticesItems[<i32>(s + 7)] = v1 * a + v2 * b + v3 * c;
                        if (twoColor) {
                            clippedVerticesItems[<i32>(s + 8)] = dark.r;
                            clippedVerticesItems[<i32>(s + 9)] = dark.g;
                            clippedVerticesItems[<i32>(s + 10)] = dark.b;
                            clippedVerticesItems[<i32>(s + 11)] = dark.a;
                        }
                    }

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3 * (clipOutputCount - 2));
                    clipOutputCount--;
                    for (let ii = 1; ii < clipOutputCount; ii++, s += 3) {
                        clippedTrianglesItems[<i32>s] = index;
                        clippedTrianglesItems[<i32>(s + 1)] = (index + ii);
                        clippedTrianglesItems[<i32>(s + 2)] = (index + ii + 1);
                    }
                    index += clipOutputCount + 1;

                } else {
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + 3 * vertexSize);
                    clippedVerticesItems[<i32>s] = x1;
                    clippedVerticesItems[<i32>(s + 1)] = y1;
                    clippedVerticesItems[<i32>(s + 2)] = light.r;
                    clippedVerticesItems[<i32>(s + 3)] = light.g;
                    clippedVerticesItems[<i32>(s + 4)] = light.b;
                    clippedVerticesItems[<i32>(s + 5)] = light.a;
                    if (!twoColor) {
                        clippedVerticesItems[<i32>(s + 6)] = u1;
                        clippedVerticesItems[<i32>(s + 7)] = v1;

                        clippedVerticesItems[<i32>(s + 8)] = x2;
                        clippedVerticesItems[<i32>(s + 9)] = y2;
                        clippedVerticesItems[<i32>(s + 10)] = light.r;
                        clippedVerticesItems[<i32>(s + 11)] = light.g;
                        clippedVerticesItems[<i32>(s + 12)] = light.b;
                        clippedVerticesItems[<i32>(s + 13)] = light.a;
                        clippedVerticesItems[<i32>(s + 14)] = u2;
                        clippedVerticesItems[<i32>(s + 15)] = v2;

                        clippedVerticesItems[<i32>(s + 16)] = x3;
                        clippedVerticesItems[<i32>(s + 17)] = y3;
                        clippedVerticesItems[<i32>(s + 18)] = light.r;
                        clippedVerticesItems[<i32>(s + 19)] = light.g;
                        clippedVerticesItems[<i32>(s + 20)] = light.b;
                        clippedVerticesItems[<i32>(s + 21)] = light.a;
                        clippedVerticesItems[<i32>(s + 22)] = u3;
                        clippedVerticesItems[<i32>(s + 23)] = v3;
                    } else {
                        clippedVerticesItems[<i32>(s + 6)] = u1;
                        clippedVerticesItems[<i32>(s + 7)] = v1;
                        clippedVerticesItems[<i32>(s + 8)] = dark.r;
                        clippedVerticesItems[<i32>(s + 9)] = dark.g;
                        clippedVerticesItems[<i32>(s + 10)] = dark.b;
                        clippedVerticesItems[<i32>(s + 11)] = dark.a;

                        clippedVerticesItems[<i32>(s + 12)] = x2;
                        clippedVerticesItems[<i32>(s + 13)] = y2;
                        clippedVerticesItems[<i32>(s + 14)] = light.r;
                        clippedVerticesItems[<i32>(s + 15)] = light.g;
                        clippedVerticesItems[<i32>(s + 16)] = light.b;
                        clippedVerticesItems[<i32>(s + 17)] = light.a;
                        clippedVerticesItems[<i32>(s + 18)] = u2;
                        clippedVerticesItems[<i32>(s + 19)] = v2;
                        clippedVerticesItems[<i32>(s + 20)] = dark.r;
                        clippedVerticesItems[<i32>(s + 21)] = dark.g;
                        clippedVerticesItems[<i32>(s + 22)] = dark.b;
                        clippedVerticesItems[<i32>(s + 23)] = dark.a;

                        clippedVerticesItems[<i32>(s + 24)] = x3;
                        clippedVerticesItems[<i32>(s + 25)] = y3;
                        clippedVerticesItems[<i32>(s + 26)] = light.r;
                        clippedVerticesItems[<i32>(s + 27)] = light.g;
                        clippedVerticesItems[<i32>(s + 28)] = light.b;
                        clippedVerticesItems[<i32>(s + 29)] = light.a;
                        clippedVerticesItems[<i32>(s + 30)] = u3;
                        clippedVerticesItems[<i32>(s + 31)] = v3;
                        clippedVerticesItems[<i32>(s + 32)] = dark.r;
                        clippedVerticesItems[<i32>(s + 33)] = dark.g;
                        clippedVerticesItems[<i32>(s + 34)] = dark.b;
                        clippedVerticesItems[<i32>(s + 35)] = dark.a;
                    }

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3);
                    clippedTrianglesItems[<i32>s] = index;
                    clippedTrianglesItems[<i32>(s + 1)] = (index + 1);
                    clippedTrianglesItems[<i32>(s + 2)] = (index + 2);
                    index += 3;
                    break;
                }
            }
        }
    }

    public clipTrianglesUnpacked(vertices: NumberArrayLike, triangles: NumberArrayLike, trianglesLength: f64, uvs: NumberArrayLike) {
        let clipOutput = this.clipOutput, clippedVertices = this.clippedVertices, clippedUVs = this.clippedUVs;
        let clippedTriangles = this.clippedTriangles;
        let polygons = this.clippingPolygons!;
        let polygonsCount: f64 = polygons.length;

        let index: f64 = 0;
        clippedVertices.length = 0;
        clippedUVs.length = 0;
        clippedTriangles.length = 0;
        for (let i = 0; i < trianglesLength; i += 3) {
            let vertexOffset: f64 = <f64>(int32(triangles[i]) << int32(1));
            let x1: f64 = vertices[<i32>vertexOffset], y1: f64 = vertices[<i32>(vertexOffset + 1)];
            let u1: f64 = uvs[<i32>vertexOffset], v1: f64 = uvs[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 1]) << int32(1));
            let x2: f64 = vertices[<i32>vertexOffset], y2: f64 = vertices[<i32>(vertexOffset + 1)];
            let u2: f64 = uvs[<i32>vertexOffset], v2: f64 = uvs[<i32>(vertexOffset + 1)];

            vertexOffset = <f64>(int32(triangles[i + 2]) << int32(1));
            let x3: f64 = vertices[<i32>vertexOffset], y3: f64 = vertices[<i32>(vertexOffset + 1)];
            let u3: f64 = uvs[<i32>vertexOffset], v3: f64 = uvs[<i32>(vertexOffset + 1)];

            for (let p = 0; p < polygonsCount; p++) {
                let s: f64 = clippedVertices.length;
                if (this.clip(x1, y1, x2, y2, x3, y3, polygons[p], clipOutput)) {
                    let clipOutputLength: f64 = clipOutput.length;
                    if (clipOutputLength == 0) continue;
                    let d0: f64 = y2 - y3, d1: f64 = x3 - x2, d2: f64 = x1 - x3, d4: f64 = y3 - y1;
                    let d: f64 = 1 / (d0 * d2 + d1 * (y1 - y3));

                    let clipOutputCount: f64 = <f64>(int32(clipOutputLength) >> int32(1));
                    let clipOutputItems = this.clipOutput;
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + clipOutputCount * 2);
                    let clippedUVsItems = Utils.setArraySize(clippedUVs, s + clipOutputCount * 2);
                    for (let ii = 0; ii < clipOutputLength; ii += 2, s += 2) {
                        let x: f64 = numberAt(clipOutputItems, ii), y: f64 = numberAt(clipOutputItems, ii + 1);
                        clippedVerticesItems[<i32>s] = x;
                        clippedVerticesItems[<i32>(s + 1)] = y;
                        let c0: f64 = x - x3, c1: f64 = y - y3;
                        let a: f64 = (d0 * c0 + d1 * c1) * d;
                        let b: f64 = (d4 * c0 + d2 * c1) * d;
                        let c: f64 = 1 - a - b;
                        clippedUVsItems[<i32>s] = u1 * a + u2 * b + u3 * c;
                        clippedUVsItems[<i32>(s + 1)] = v1 * a + v2 * b + v3 * c;
                    }

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3 * (clipOutputCount - 2));
                    clipOutputCount--;
                    for (let ii = 1; ii < clipOutputCount; ii++, s += 3) {
                        clippedTrianglesItems[<i32>s] = index;
                        clippedTrianglesItems[<i32>(s + 1)] = (index + ii);
                        clippedTrianglesItems[<i32>(s + 2)] = (index + ii + 1);
                    }
                    index += clipOutputCount + 1;

                } else {
                    let clippedVerticesItems = Utils.setArraySize(clippedVertices, s + 3 * 2);
                    clippedVerticesItems[<i32>s] = x1;
                    clippedVerticesItems[<i32>(s + 1)] = y1;
                    clippedVerticesItems[<i32>(s + 2)] = x2;
                    clippedVerticesItems[<i32>(s + 3)] = y2;
                    clippedVerticesItems[<i32>(s + 4)] = x3;
                    clippedVerticesItems[<i32>(s + 5)] = y3;

                    let clippedUVSItems = Utils.setArraySize(clippedUVs, s + 3 * 2);
                    clippedUVSItems[<i32>s] = u1;
                    clippedUVSItems[<i32>(s + 1)] = v1;
                    clippedUVSItems[<i32>(s + 2)] = u2;
                    clippedUVSItems[<i32>(s + 3)] = v2;
                    clippedUVSItems[<i32>(s + 4)] = u3;
                    clippedUVSItems[<i32>(s + 5)] = v3;

                    s = clippedTriangles.length;
                    let clippedTrianglesItems = Utils.setArraySize(clippedTriangles, s + 3);
                    clippedTrianglesItems[<i32>s] = index;
                    clippedTrianglesItems[<i32>(s + 1)] = (index + 1);
                    clippedTrianglesItems[<i32>(s + 2)] = (index + 2);
                    index += 3;
                    break;
                }
            }
        }
    }

    /** Clips the input triangle against the convex, clockwise clipping area. If the triangle lies entirely within the clipping
    * area, false is returned. The clipping area must duplicate the first vertex at the end of the vertices list. */
    clip(x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64, clippingArea: Array<f64>, output: Array<f64>): bool {
        let originalOutput = output;
        let clipped = false;

        // Avoid copy at the end.
        let input: Array<f64>;
        if (clippingArea.length % 4 >= 2) {
            input = output;
            output = this.scratch;
        } else
            input = this.scratch;

        input.length = 0;
        input.push(x1);
        input.push(y1);
        input.push(x2);
        input.push(y2);
        input.push(x3);
        input.push(y3);
        input.push(x1);
        input.push(y1);
        output.length = 0;

        let clippingVerticesLast: f64 = clippingArea.length - 4;
        let clippingVertices = clippingArea;
        for (let i = 0; ; i += 2) {
            let edgeX: f64 = numberAt(clippingVertices, i), edgeY: f64 = numberAt(clippingVertices, i + 1);
            let ex: f64 = edgeX - numberAt(clippingVertices, i + 2), ey: f64 = edgeY - numberAt(clippingVertices, i + 3);

            let outputStart: f64 = output.length;
            let inputVertices = input;
            for (let ii = 0, nn = input.length - 2; ii < nn;) {
                let inputX: f64 = numberAt(inputVertices, ii), inputY: f64 = numberAt(inputVertices, ii + 1);
                ii += 2;
                let inputX2: f64 = numberAt(inputVertices, ii), inputY2: f64 = numberAt(inputVertices, ii + 1);
                let s2 = ey * (edgeX - inputX2) > ex * (edgeY - inputY2);
                let s1: f64 = ey * (edgeX - inputX) - ex * (edgeY - inputY);
                if (s1 > 0) {
                    if (s2) { // v1 inside, v2 inside
                        output.push(inputX2);
                        output.push(inputY2);
                        continue;
                    }
                    // v1 inside, v2 outside
                    let ix: f64 = inputX2 - inputX, iy: f64 = inputY2 - inputY, t: f64 = s1 / (ix * ey - iy * ex);
                    if (t >= 0 && t <= 1) {
                        output.push(inputX + ix * t);
                        output.push(inputY + iy * t);
                    } else {
                        output.push(inputX2);
                        output.push(inputY2);
                        continue;
                    }
                } else if (s2) { // v1 outside, v2 inside
                    let ix: f64 = inputX2 - inputX, iy: f64 = inputY2 - inputY, t: f64 = s1 / (ix * ey - iy * ex);
                    if (t >= 0 && t <= 1) {
                        output.push(inputX + ix * t);
                        output.push(inputY + iy * t);
                        output.push(inputX2);
                        output.push(inputY2);
                    } else {
                        output.push(inputX2);
                        output.push(inputY2);
                        continue;
                    }
                }
                clipped = true;
            }

            if (outputStart == output.length) { // All edges outside.
                originalOutput.length = 0;
                return true;
            }

            output.push(numberAt(output, 0));
            output.push(numberAt(output, 1));

            if (i == clippingVerticesLast) break;
            let temp = output;
            output = input;
            output.length = 0;
            input = temp;
        }

        if (originalOutput != output) {
            originalOutput.length = 0;
            for (let i = 0, n = output.length - 2; i < n; i++)
                originalOutput[i] = numberAt(output, i);
        } else
            resize(originalOutput, originalOutput.length - 2, NaN);

        return clipped;
    }

    public static makeClockwise(polygon: NumberArrayLike) {
        let vertices = polygon;
        let verticeslength: f64 = polygon.length;

        let area: f64 = vertices[<i32>(verticeslength - 2)] * vertices[1] - vertices[0] * vertices[<i32>(verticeslength - 1)], p1x: f64 = 0, p1y: f64 = 0, p2x: f64 = 0, p2y: f64 = 0;
        for (let i = 0, n: f64 = verticeslength - 3; i < n; i += 2) {
            p1x = vertices[i];
            p1y = vertices[i + 1];
            p2x = vertices[i + 2];
            p2y = vertices[i + 3];
            area += p1x * p2y - p2x * p1y;
        }
        if (area < 0) return;

        for (let i = 0, lastX: f64 = verticeslength - 2, n: f64 = <f64>(int32(verticeslength) >> int32(1)); i < n; i += 2) {
            let x: f64 = vertices[i], y: f64 = vertices[i + 1];
            let other: f64 = lastX - i;
            vertices[i] = vertices[<i32>other];
            vertices[i + 1] = vertices[<i32>(other + 1)];
            vertices[<i32>other] = x;
            vertices[<i32>(other + 1)] = y;
        }
    }
}

