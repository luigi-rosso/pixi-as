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
// What spine/Spine.as and spine/SpineTexture.as offer of spine-pixi-v8, as the porting tool reads a game against.
import { Container, ContainerOptions, Texture as PixiTexture, Ticker } from 'pixi.js';
import { AnimationState, Skeleton, SkeletonData, Slot, Texture, TextureFilter, TextureWrap } from './core/index.js';

export * from './core/index.js';

// Accepted and not honoured, so it is declared without the method upstream gives it.
export interface SpineBoundsProvider {}

export interface SpineOptions extends ContainerOptions {
    skeletonData: SkeletonData;
    autoUpdate?: boolean;
    darkTint?: boolean;
    boundsProvider?: SpineBoundsProvider;
    ticker?: Ticker;
}

export interface SpineFromOptions {
    skeleton: string;
    atlas: string;
    scale?: number;
    autoUpdate?: boolean;
    darkTint?: boolean;
    boundsProvider?: SpineBoundsProvider;
    ticker?: Ticker;
}

export interface SlotObjectOptions {
    followAttachmentTimeline?: boolean;
    followSlotColor?: boolean;
}

export class Spine extends Container {
    constructor(options: SpineOptions | SkeletonData);
    static from(options: SpineFromOptions): Spine;
    skeleton: Skeleton;
    state: AnimationState;
    autoUpdate: boolean;
    beforeUpdateWorldTransforms: (object: Spine) => void;
    afterUpdateWorldTransforms: (object: Spine) => void;
    update(seconds: number): void;
    addSlotObject(slot: number | string | Slot, container: Container, options?: SlotObjectOptions): void;
    removeSlotObject(slot: number | string | Slot): void;
    getSlotObject(slot: number | string | Slot): Container | undefined;
}

export class SpineTexture extends Texture {
    constructor(texture: PixiTexture);
    texture: PixiTexture;
    setFilters(minFilter: TextureFilter, magFilter: TextureFilter): void;
    setWraps(uWrap: TextureWrap, vWrap: TextureWrap): void;
    dispose(): void;
}
