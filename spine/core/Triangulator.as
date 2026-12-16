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
import { int32, numberAt } from '../../lib/pixi';
import { NumberArrayLike, Pool } from "./Utils";

export class Triangulator {
    private convexPolygons: Array<Array<f64>> = new Array<Array<f64>>();
    private convexPolygonsIndices: Array<Array<f64>> = new Array<Array<f64>>();

    private indicesArray: Array<f64> = new Array<f64>();
    private isConcaveArray: Array<bool> = new Array<bool>();
    private triangles: Array<f64> = new Array<f64>();

    private polygonPool: Pool<Array<f64>> = new Pool<Array<f64>>(() => {
        return new Array<f64>();
    });

    private polygonIndicesPool: Pool<Array<f64>> = new Pool<Array<f64>>(() => {
        return new Array<f64>();
    });

    public triangulate(verticesArray: NumberArrayLike): Array<f64> {
        let vertices = verticesArray;
        let vertexCount: f64 = <f64>(int32(verticesArray.length) >> int32(1));

        let indices = this.indicesArray;
        indices.length = 0;
        for (let i = 0; i < vertexCount; i++)
            indices[i] = i;

        let isConcave = this.isConcaveArray;
        isConcave.length = 0;
        for (let i = 0, n: f64 = vertexCount; i < n; ++i)
            isConcave[i] = Triangulator.isConcave(i, vertexCount, vertices, indices);

        let triangles = this.triangles;
        triangles.length = 0;

        while (vertexCount > 3) {
            // Find ear tip.
            let previous: f64 = vertexCount - 1, i: f64 = 0, next: f64 = 1;
            while (true) {
                let outerBreak_: bool = false;
                if (!isConcave[<i32>i]) {
                    let p1: f64 = <f64>(int32(numberAt(indices, previous)) << int32(1)), p2: f64 = <f64>(int32(numberAt(indices, i)) << int32(1)), p3: f64 = <f64>(int32(numberAt(indices, next)) << int32(1));
                    let p1x: f64 = vertices[<i32>p1], p1y: f64 = vertices[<i32>(p1 + 1)];
                    let p2x: f64 = vertices[<i32>p2], p2y: f64 = vertices[<i32>(p2 + 1)];
                    let p3x: f64 = vertices[<i32>p3], p3y: f64 = vertices[<i32>(p3 + 1)];
                    for (let ii: f64 = (next + 1) % vertexCount; ii != previous; ii = (ii + 1) % vertexCount) {
                        if (!isConcave[<i32>ii]) continue;
                        let v: f64 = <f64>(int32(numberAt(indices, ii)) << int32(1));
                        let vx: f64 = vertices[<i32>v], vy: f64 = vertices[<i32>(v + 1)];
                        if (Triangulator.positiveArea(p3x, p3y, p1x, p1y, vx, vy)) {
                            if (Triangulator.positiveArea(p1x, p1y, p2x, p2y, vx, vy)) {
                                if (Triangulator.positiveArea(p2x, p2y, p3x, p3y, vx, vy)) { outerBreak_ = true; break; }
                            }
                        }
                    }
                    if (!outerBreak_) {
                    break;
                    }
                }

                if (next == 0) {
                    do {
                        if (!isConcave[<i32>i]) break;
                        i--;
                    } while (i > 0);
                    break;
                }

                previous = i;
                i = next;
                next = (next + 1) % vertexCount;
            }

            // Cut ear tip.
            triangles.push(numberAt(indices, (vertexCount + i - 1) % vertexCount));
            triangles.push(numberAt(indices, i));
            triangles.push(numberAt(indices, (i + 1) % vertexCount));
            indices.splice(<i32>(i), 1);
            isConcave.splice(<i32>(i), 1);
            vertexCount--;

            let previousIndex: f64 = (vertexCount + i - 1) % vertexCount;
            let nextIndex: f64 = i == vertexCount ? 0 : i;
            isConcave[<i32>previousIndex] = Triangulator.isConcave(previousIndex, vertexCount, vertices, indices);
            isConcave[<i32>nextIndex] = Triangulator.isConcave(nextIndex, vertexCount, vertices, indices);
        }

        if (vertexCount == 3) {
            triangles.push(numberAt(indices, 2));
            triangles.push(numberAt(indices, 0));
            triangles.push(numberAt(indices, 1));
        }

        return triangles;
    }

    decompose(verticesArray: Array<f64>, triangles: Array<f64>): Array<Array<f64>> {
        let vertices = verticesArray;
        let convexPolygons = this.convexPolygons;
        this.polygonPool.freeAll(convexPolygons);
        convexPolygons.length = 0;

        let convexPolygonsIndices = this.convexPolygonsIndices;
        this.polygonIndicesPool.freeAll(convexPolygonsIndices);
        convexPolygonsIndices.length = 0;

        let polygonIndices = this.polygonIndicesPool.obtain();
        polygonIndices.length = 0;

        let polygon = this.polygonPool.obtain();
        polygon.length = 0;

        // Merge subsequent triangles if they form a triangle fan.
        let fanBaseIndex: f64 = -1, lastWinding: f64 = 0;
        for (let i = 0, n = triangles.length; i < n; i += 3) {
            let t1: f64 = <f64>(int32(numberAt(triangles, i)) << int32(1)), t2: f64 = <f64>(int32(numberAt(triangles, i + 1)) << int32(1)), t3: f64 = <f64>(int32(numberAt(triangles, i + 2)) << int32(1));
            let x1: f64 = numberAt(vertices, t1), y1: f64 = numberAt(vertices, t1 + 1);
            let x2: f64 = numberAt(vertices, t2), y2: f64 = numberAt(vertices, t2 + 1);
            let x3: f64 = numberAt(vertices, t3), y3: f64 = numberAt(vertices, t3 + 1);

            // If the base of the last triangle is the same as this triangle, check if they form a convex polygon (triangle fan).
            let merged = false;
            if (fanBaseIndex == t1) {
                let o: f64 = polygon.length - 4;
                let winding1: f64 = Triangulator.winding(numberAt(polygon, o), numberAt(polygon, o + 1), numberAt(polygon, o + 2), numberAt(polygon, o + 3), x3, y3);
                let winding2: f64 = Triangulator.winding(x3, y3, numberAt(polygon, 0), numberAt(polygon, 1), numberAt(polygon, 2), numberAt(polygon, 3));
                if (winding1 == lastWinding && winding2 == lastWinding) {
                    polygon.push(x3);
                    polygon.push(y3);
                    polygonIndices.push(t3);
                    merged = true;
                }
            }

            // Otherwise make this triangle the new base.
            if (!merged) {
                if (polygon.length > 0) {
                    convexPolygons.push(polygon);
                    convexPolygonsIndices.push(polygonIndices);
                } else {
                    this.polygonPool.free(polygon)
                    this.polygonIndicesPool.free(polygonIndices);
                }
                polygon = this.polygonPool.obtain();
                polygon.length = 0;
                polygon.push(x1);
                polygon.push(y1);
                polygon.push(x2);
                polygon.push(y2);
                polygon.push(x3);
                polygon.push(y3);
                polygonIndices = this.polygonIndicesPool.obtain();
                polygonIndices.length = 0;
                polygonIndices.push(t1);
                polygonIndices.push(t2);
                polygonIndices.push(t3);
                lastWinding = Triangulator.winding(x1, y1, x2, y2, x3, y3);
                fanBaseIndex = t1;
            }
        }

        if (polygon.length > 0) {
            convexPolygons.push(polygon);
            convexPolygonsIndices.push(polygonIndices);
        }

        // Go through the list of polygons and try to merge the remaining triangles with the found triangle fans.
        for (let i = 0, n = convexPolygons.length; i < n; i++) {
            polygonIndices = convexPolygonsIndices[i];
            if (polygonIndices.length == 0) continue;
            let firstIndex: f64 = numberAt(polygonIndices, 0);
            let lastIndex: f64 = numberAt(polygonIndices, polygonIndices.length - 1);

            polygon = convexPolygons[i];
            let o: f64 = polygon.length - 4;
            let prevPrevX: f64 = numberAt(polygon, o), prevPrevY: f64 = numberAt(polygon, o + 1);
            let prevX: f64 = numberAt(polygon, o + 2), prevY: f64 = numberAt(polygon, o + 3);
            let firstX: f64 = numberAt(polygon, 0), firstY: f64 = numberAt(polygon, 1);
            let secondX: f64 = numberAt(polygon, 2), secondY: f64 = numberAt(polygon, 3);
            let winding: f64 = Triangulator.winding(prevPrevX, prevPrevY, prevX, prevY, firstX, firstY);

            for (let ii = 0; ii < n; ii++) {
                if (ii == i) continue;
                let otherIndices = convexPolygonsIndices[ii];
                if (otherIndices.length != 3) continue;
                let otherFirstIndex: f64 = numberAt(otherIndices, 0);
                let otherSecondIndex: f64 = numberAt(otherIndices, 1);
                let otherLastIndex: f64 = numberAt(otherIndices, 2);

                let otherPoly = convexPolygons[ii];
                let x3: f64 = numberAt(otherPoly, otherPoly.length - 2), y3: f64 = numberAt(otherPoly, otherPoly.length - 1);

                if (otherFirstIndex != firstIndex || otherSecondIndex != lastIndex) continue;
                let winding1: f64 = Triangulator.winding(prevPrevX, prevPrevY, prevX, prevY, x3, y3);
                let winding2: f64 = Triangulator.winding(x3, y3, firstX, firstY, secondX, secondY);
                if (winding1 == winding && winding2 == winding) {
                    otherPoly.length = 0;
                    otherIndices.length = 0;
                    polygon.push(x3);
                    polygon.push(y3);
                    polygonIndices.push(otherLastIndex);
                    prevPrevX = prevX;
                    prevPrevY = prevY;
                    prevX = x3;
                    prevY = y3;
                    ii = 0;
                }
            }
        }

        // Remove empty polygons that resulted from the merge step above.
        for (let i = convexPolygons.length - 1; i >= 0; i--) {
            polygon = convexPolygons[i];
            if (polygon.length == 0) {
                convexPolygons.splice(i, 1);
                this.polygonPool.free(polygon);
                polygonIndices = convexPolygonsIndices[i]
                convexPolygonsIndices.splice(i, 1)
                this.polygonIndicesPool.free(polygonIndices);
            }
        }

        return convexPolygons;
    }

    private static isConcave(index: f64, vertexCount: f64, vertices: NumberArrayLike, indices: NumberArrayLike): bool {
        let previous: f64 = <f64>(int32(indices[<i32>((vertexCount + index - 1) % vertexCount)]) << int32(1));
        let current: f64 = <f64>(int32(indices[<i32>index]) << int32(1));
        let next: f64 = <f64>(int32(indices[<i32>((index + 1) % vertexCount)]) << int32(1));
        return !this.positiveArea(vertices[<i32>previous], vertices[<i32>(previous + 1)], vertices[<i32>current], vertices[<i32>(current + 1)], vertices[<i32>next],
            vertices[<i32>(next + 1)]);
    }

    private static positiveArea(p1x: f64, p1y: f64, p2x: f64, p2y: f64, p3x: f64, p3y: f64): bool {
        return p1x * (p3y - p2y) + p2x * (p1y - p3y) + p3x * (p2y - p1y) >= 0;
    }

    private static winding(p1x: f64, p1y: f64, p2x: f64, p2y: f64, p3x: f64, p3y: f64): f64 {
        let px: f64 = p2x - p1x, py: f64 = p2y - p1y;
        return p3x * py - p3y * px + px * p1y - p1x * py >= 0 ? 1 : -1;
    }
}

