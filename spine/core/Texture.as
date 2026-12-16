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
import { Dict, Json } from '../../lib/pixi';

export abstract class Texture {
    protected _image: Json;

    constructor (image: Json) {
        this._image = image;
    }

    getImage(): Json {
        return this._image;
    }

    abstract setFilters (minFilter: TextureFilter, magFilter: TextureFilter): void;
    abstract setWraps (uWrap: TextureWrap, vWrap: TextureWrap): void;
    abstract dispose (): void;
}

export enum TextureFilter {
    Nearest = 9728, // WebGLRenderingContext.NEAREST
    Linear = 9729, // WebGLRenderingContext.LINEAR
    MipMap = 9987, // WebGLRenderingContext.LINEAR_MIPMAP_LINEAR
    MipMapNearestNearest = 9984, // WebGLRenderingContext.NEAREST_MIPMAP_NEAREST
    MipMapLinearNearest = 9985, // WebGLRenderingContext.LINEAR_MIPMAP_NEAREST
    MipMapNearestLinear = 9986, // WebGLRenderingContext.NEAREST_MIPMAP_LINEAR
    MipMapLinearLinear = 9987 // WebGLRenderingContext.LINEAR_MIPMAP_LINEAR
}

export const TextureFilterMembers: Dict<f64> = new Dict<f64>().set('Nearest', TextureFilter.Nearest).set('Linear', TextureFilter.Linear).set('MipMap', TextureFilter.MipMap).set('MipMapNearestNearest', TextureFilter.MipMapNearestNearest).set('MipMapLinearNearest', TextureFilter.MipMapLinearNearest).set('MipMapNearestLinear', TextureFilter.MipMapNearestLinear).set('MipMapLinearLinear', TextureFilter.MipMapLinearLinear);

export enum TextureWrap {
    MirroredRepeat = 33648, // WebGLRenderingContext.MIRRORED_REPEAT
    ClampToEdge = 33071, // WebGLRenderingContext.CLAMP_TO_EDGE
    Repeat = 10497 // WebGLRenderingContext.REPEAT
}

export class TextureRegion {
    texture: Texture?;
    u: f64 = 0; v: f64 = 0;
    u2: f64 = 0; v2: f64 = 0;
    width: f64 = 0; height: f64 = 0;
    degrees: f64 = 0;
    offsetX: f64 = 0; offsetY: f64 = 0;
    originalWidth: f64 = 0; originalHeight: f64 = 0;
}

export class FakeTexture extends Texture {
    setFilters(minFilter: TextureFilter, magFilter: TextureFilter) { }
    setWraps(uWrap: TextureWrap, vWrap: TextureWrap) { }
    dispose() { }
}

