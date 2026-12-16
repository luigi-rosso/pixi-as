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
import { BoundingBoxAttachment } from "./attachments/BoundingBoxAttachment";
import { Skeleton } from "./Skeleton";
import { NumberArrayLike, Pool, Utils } from "./Utils";

/** Collects each visible {@link BoundingBoxAttachment} and computes the world vertices for its polygon. The polygon vertices are
* provided along with convenience methods for doing hit detection. */
export class SkeletonBounds {

    /** The left edge of the axis aligned bounding box. */
    minX: f64 = 0;

    /** The bottom edge of the axis aligned bounding box. */
    minY: f64 = 0;

    /** The right edge of the axis aligned bounding box. */
    maxX: f64 = 0;

    /** The top edge of the axis aligned bounding box. */
    maxY: f64 = 0;

    /** The visible bounding boxes. */
    boundingBoxes: Array<BoundingBoxAttachment> = new Array<BoundingBoxAttachment>();

    /** The world vertices for the bounding box polygons. */
    polygons: Array<Array<f64>> = new Array<NumberArrayLike>();

    private polygonPool: Pool<Array<f64>> = new Pool<NumberArrayLike>(() => {
        return Utils.newFloatArray(16);
    });

    /** Clears any previous polygons, finds all visible bounding box attachments, and computes the world vertices for each bounding
    * box's polygon.
    * @param updateAabb If true, the axis aligned bounding box containing all the polygons is computed. If false, the
    *           SkeletonBounds AABB methods will always return true. */
    update(skeleton: Skeleton, updateAabb: bool) {
        if (!skeleton) throw new Error("skeleton cannot be null.");
        let boundingBoxes = this.boundingBoxes;
        let polygons = this.polygons;
        let polygonPool = this.polygonPool;
        let slots = skeleton.slots;
        let slotCount: f64 = slots.length;

        boundingBoxes.length = 0;
        polygonPool.freeAll(polygons);
        polygons.length = 0;

        for (let i = 0; i < slotCount; i++) {
            let slot = slots[i];
            if (!slot.bone.active) continue;
            let attachment = slot.getAttachment();
            if (attachment instanceof BoundingBoxAttachment) {
                let boundingBox = attachment! as BoundingBoxAttachment;
                boundingBoxes.push(boundingBox);

                let polygon = polygonPool.obtain();
                if (polygon.length != boundingBox.worldVerticesLength) {
                    polygon = Utils.newFloatArray(boundingBox.worldVerticesLength);
                }
                polygons.push(polygon);
                boundingBox.computeWorldVertices(slot, 0, boundingBox.worldVerticesLength, polygon, 0, 2);
            }
        }

        if (updateAabb) {
            this.aabbCompute();
        } else {
            this.minX = Number.POSITIVE_INFINITY;
            this.minY = Number.POSITIVE_INFINITY;
            this.maxX = Number.NEGATIVE_INFINITY;
            this.maxY = Number.NEGATIVE_INFINITY;
        }
    }

    aabbCompute() {
        let minX: f64 = Number.POSITIVE_INFINITY, minY: f64 = Number.POSITIVE_INFINITY, maxX: f64 = Number.NEGATIVE_INFINITY, maxY: f64 = Number.NEGATIVE_INFINITY;
        let polygons = this.polygons;
        for (let i = 0, n = polygons.length; i < n; i++) {
            let polygon = polygons[i];
            let vertices = polygon;
            for (let ii = 0, nn = polygon.length; ii < nn; ii += 2) {
                let x: f64 = vertices[ii];
                let y: f64 = vertices[ii + 1];
                minX = Math.min(minX, x);
                minY = Math.min(minY, y);
                maxX = Math.max(maxX, x);
                maxY = Math.max(maxY, y);
            }
        }
        this.minX = minX;
        this.minY = minY;
        this.maxX = maxX;
        this.maxY = maxY;
    }

    /** Returns true if the axis aligned bounding box contains the point. */
    aabbContainsPoint(x: f64, y: f64): bool {
        return x >= this.minX && x <= this.maxX && y >= this.minY && y <= this.maxY;
    }

    /** Returns true if the axis aligned bounding box intersects the line segment. */
    aabbIntersectsSegment(x1: f64, y1: f64, x2: f64, y2: f64): bool {
        let minX: f64 = this.minX;
        let minY: f64 = this.minY;
        let maxX: f64 = this.maxX;
        let maxY: f64 = this.maxY;
        if ((x1 <= minX && x2 <= minX) || (y1 <= minY && y2 <= minY) || (x1 >= maxX && x2 >= maxX) || (y1 >= maxY && y2 >= maxY))
            return false;
        let m: f64 = (y2 - y1) / (x2 - x1);
        let y: f64 = m * (minX - x1) + y1;
        if (y > minY && y < maxY) return true;
        y = m * (maxX - x1) + y1;
        if (y > minY && y < maxY) return true;
        let x: f64 = (minY - y1) / m + x1;
        if (x > minX && x < maxX) return true;
        x = (maxY - y1) / m + x1;
        if (x > minX && x < maxX) return true;
        return false;
    }

    /** Returns true if the axis aligned bounding box intersects the axis aligned bounding box of the specified bounds. */
    aabbIntersectsSkeleton(bounds: SkeletonBounds): bool {
        return this.minX < bounds.maxX && this.maxX > bounds.minX && this.minY < bounds.maxY && this.maxY > bounds.minY;
    }

    /** Returns the first bounding box attachment that contains the point, or null. When doing many checks, it is usually more
    * efficient to only call this method if {@link #aabbContainsPoint(float, float)} returns true. */
    containsPoint(x: f64, y: f64): BoundingBoxAttachment? {
        let polygons = this.polygons;
        for (let i = 0, n = polygons.length; i < n; i++)
            if (this.containsPointPolygon(polygons[i], x, y)) return this.boundingBoxes[i];
        return null;
    }

    /** Returns true if the polygon contains the point. */
    containsPointPolygon(polygon: NumberArrayLike, x: f64, y: f64): bool {
        let vertices = polygon;
        let nn: f64 = polygon.length;

        let prevIndex: f64 = nn - 2;
        let inside = false;
        for (let ii = 0; ii < nn; ii += 2) {
            let vertexY: f64 = vertices[ii + 1];
            let prevY: f64 = vertices[<i32>(prevIndex + 1)];
            if ((vertexY < y && prevY >= y) || (prevY < y && vertexY >= y)) {
                let vertexX: f64 = vertices[ii];
                if (vertexX + (y - vertexY) / (prevY - vertexY) * (vertices[<i32>prevIndex] - vertexX) < x) inside = !inside;
            }
            prevIndex = ii;
        }
        return inside;
    }

    /** Returns the first bounding box attachment that contains any part of the line segment, or null. When doing many checks, it
    * is usually more efficient to only call this method if {@link #aabbIntersectsSegment()} returns
    * true. */
    intersectsSegment(x1: f64, y1: f64, x2: f64, y2: f64): BoundingBoxAttachment? {
        let polygons = this.polygons;
        for (let i = 0, n = polygons.length; i < n; i++)
            if (this.intersectsSegmentPolygon(polygons[i], x1, y1, x2, y2)) return this.boundingBoxes[i];
        return null;
    }

    /** Returns true if the polygon contains any part of the line segment. */
    intersectsSegmentPolygon(polygon: NumberArrayLike, x1: f64, y1: f64, x2: f64, y2: f64): bool {
        let vertices = polygon;
        let nn: f64 = polygon.length;

        let width12: f64 = x1 - x2, height12: f64 = y1 - y2;
        let det1: f64 = x1 * y2 - y1 * x2;
        let x3: f64 = vertices[<i32>(nn - 2)], y3: f64 = vertices[<i32>(nn - 1)];
        for (let ii = 0; ii < nn; ii += 2) {
            let x4: f64 = vertices[ii], y4: f64 = vertices[ii + 1];
            let det2: f64 = x3 * y4 - y3 * x4;
            let width34: f64 = x3 - x4, height34: f64 = y3 - y4;
            let det3: f64 = width12 * height34 - height12 * width34;
            let x: f64 = (det1 * width34 - width12 * det2) / det3;
            if (((x >= x3 && x <= x4) || (x >= x4 && x <= x3)) && ((x >= x1 && x <= x2) || (x >= x2 && x <= x1))) {
                let y: f64 = (det1 * height34 - height12 * det2) / det3;
                if (((y >= y3 && y <= y4) || (y >= y4 && y <= y3)) && ((y >= y1 && y <= y2) || (y >= y2 && y <= y1))) return true;
            }
            x3 = x4;
            y3 = y4;
        }
        return false;
    }

    /** Returns the polygon for the specified bounding box, or null. */
    getPolygon(boundingBox: BoundingBoxAttachment): Array<f64>? {
        if (!boundingBox) throw new Error("boundingBox cannot be null.");
        let index: f64 = this.boundingBoxes.indexOf(boundingBox);
        return index == -1 ? null : this.polygons[<i32>index];
    }

    /** The width of the axis aligned bounding box. */
    getWidth(): f64 {
        return this.maxX - this.minX;
    }

    /** The height of the axis aligned bounding box. */
    getHeight(): f64 {
        return this.maxY - this.minY;
    }
}

