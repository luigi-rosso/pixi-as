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
import { Dict, str } from '../../../lib/pixi';
import { TextureRegion } from "../Texture";
import { Slot } from "../Slot";
import { HasTextureRegion } from "./HasTextureRegion";
import { Utils } from "../Utils";

export class Sequence {
    private static _nextID: f64 = 0;

    id: f64 = Sequence.nextID();
    regions: Array<TextureRegion>;
    start: f64 = 0;
    digits: f64 = 0;
    /** The index of the region to show for the setup pose. */
    setupIndex: f64 = 0;

    constructor (count: f64) {
        this.regions = new Array<TextureRegion>(<i32>count);
    }

    copy(): Sequence {
        let copy = new Sequence(this.regions.length);
        Utils.arrayCopy(this.regions, 0, copy.regions, 0, this.regions.length);
        copy.start = this.start;
        copy.digits = this.digits;
        copy.setupIndex = this.setupIndex;
        return copy;
    }

    apply(slot: Slot, attachment: HasTextureRegion) {
        let index: f64 = slot.sequenceIndex;
        if (index == -1) index = this.setupIndex;
        if (index >= this.regions.length) index = this.regions.length - 1;
        let region = this.regions[<i32>index];
        if (attachment.region != region) {
            attachment.region = region;
            attachment.updateRegion();
        }
    }

    getPath(basePath: string, index: f64): string {
        let result = basePath;
        let frame = str((this.start + index));
        for (let i: f64 = this.digits - frame.length; i > 0; i--)
            result += "0";
        result += frame;
        return result;
    }

    private static nextID(): f64 {
        return Sequence._nextID++;
    }
}

export enum SequenceMode {
    hold = 0,
    once = 1,
    loop = 2,
    pingpong = 3,
    onceReverse = 4,
    loopReverse = 5,
    pingpongReverse = 6
}

export const SequenceModeMembers: Dict<f64> = new Dict<f64>().set('hold', SequenceMode.hold).set('once', SequenceMode.once).set('loop', SequenceMode.loop).set('pingpong', SequenceMode.pingpong).set('onceReverse', SequenceMode.onceReverse).set('loopReverse', SequenceMode.loopReverse).set('pingpongReverse', SequenceMode.pingpongReverse);

export const SequenceModeValues: Array<SequenceMode> = [
    SequenceMode.hold,
    SequenceMode.once,
    SequenceMode.loop,
    SequenceMode.pingpong,
    SequenceMode.onceReverse,
    SequenceMode.loopReverse,
    SequenceMode.pingpongReverse
];

