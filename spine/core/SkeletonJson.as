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
import { int32, Json, jsonAt, numberAt } from '../../lib/pixi';
import { Animation, Timeline, InheritTimeline, AttachmentTimeline, RGBATimeline, RGBTimeline, AlphaTimeline, RGBA2Timeline, RGB2Timeline, RotateTimeline, TranslateTimeline, TranslateXTimeline, TranslateYTimeline, ScaleTimeline, ScaleXTimeline, ScaleYTimeline, ShearTimeline, ShearXTimeline, ShearYTimeline, IkConstraintTimeline, TransformConstraintTimeline, PathConstraintPositionTimeline, PathConstraintSpacingTimeline, PathConstraintMixTimeline, DeformTimeline, DrawOrderTimeline, EventTimeline, CurveTimeline1, CurveTimeline2, CurveTimeline, PhysicsConstraintResetTimeline, PhysicsConstraintInertiaTimeline, PhysicsConstraintStrengthTimeline, PhysicsConstraintDampingTimeline, PhysicsConstraintMassTimeline, PhysicsConstraintWindTimeline, PhysicsConstraintGravityTimeline, PhysicsConstraintMixTimeline } from "./Animation";
import { VertexAttachment, Attachment } from "./attachments/Attachment";
import { AttachmentLoader } from "./attachments/AttachmentLoader";
import { MeshAttachment } from "./attachments/MeshAttachment";
import { BoneData, Inherit } from "./BoneData";
import { EventData } from "./EventData";
import { Event } from "./Event";
import { IkConstraintData } from "./IkConstraintData";
import { PathConstraintData, PositionMode, SpacingMode, RotateMode } from "./PathConstraintData";
import { SkeletonData } from "./SkeletonData";
import { Skin } from "./Skin";
import { SlotData, BlendMode } from "./SlotData";
import { TransformConstraintData } from "./TransformConstraintData";
import { Utils, Color, NumberArrayLike } from "./Utils";
import { Sequence, SequenceMode } from "./attachments/Sequence";
import { SequenceTimeline } from "./Animation";
import { HasTextureRegion } from "./attachments/HasTextureRegion";
import { PhysicsConstraintData } from "./PhysicsConstraintData";
import { PhysicsConstraintTimeline } from './Animation';
import { InheritMembers } from './BoneData';
import { PositionModeMembers, RotateModeMembers, SpacingModeMembers } from './PathConstraintData';
import { BlendModeMembers } from './SlotData';
import { SequenceModeMembers } from './attachments/Sequence';

/** Loads skeleton data in the Spine JSON format.
*
* See [Spine JSON format](http://esotericsoftware.com/spine-json-format) and
* [JSON and binary data](http://esotericsoftware.com/spine-loading-skeleton-data#JSON-and-binary-data) in the Spine
* Runtimes Guide. */
export class SkeletonJson {
    attachmentLoader: AttachmentLoader;

    /** Scales bone positions, image sizes, and translations as they are loaded. This allows different size images to be used at
    * runtime than were used in Spine.
    *
    * See [Scaling](http://esotericsoftware.com/spine-loading-skeleton-data#Scaling) in the Spine Runtimes Guide. */
    scale: f64 = 1;
    private linkedMeshes: Array<LinkedMesh> = new Array<LinkedMesh>();

    constructor (attachmentLoader: AttachmentLoader) {
        this.attachmentLoader = attachmentLoader;
    }

    readSkeletonData(json: Json): SkeletonData {
        let scale: f64 = this.scale;
        let skeletonData = new SkeletonData();
        let root = (json).typeOf() == "string" ? Json.parse(json.text()) : json;

        // Skeleton
        let skeletonMap = root.get('skeleton');
        if (skeletonMap.truthy()) {
            skeletonData.hash = skeletonMap.get('hash').textOrNull();
            skeletonData.version = skeletonMap.get('spine').textOrNull();
            skeletonData.x = skeletonMap.get('x').num();
            skeletonData.y = skeletonMap.get('y').num();
            skeletonData.width = skeletonMap.get('width').num();
            skeletonData.height = skeletonMap.get('height').num();
            skeletonData.referenceScale = getValue(skeletonMap, "referenceScale", Json.of(100)).num() * scale;
            skeletonData.fps = skeletonMap.get('fps').num();
            skeletonData.imagesPath = skeletonMap.get('images').textOrNull();
            skeletonData.audioPath = skeletonMap.get('audio').textOrNull();
        }

        // Bones
        if (root.get('bones').truthy()) {
            for (let i = 0; i < root.get('bones').get('length').num(); i++) {
                let boneMap = root.get('bones').at(i);

                let parent: BoneData? = null;
                let parentName: string = getValue(boneMap, "parent", Json.NULL).text();
                if (parentName) parent = skeletonData.findBone(parentName);
                let data = new BoneData(skeletonData.bones.length, boneMap.get('name').text(), parent);
                data.length = getValue(boneMap, "length", Json.of(0)).num() * scale;
                data.x = getValue(boneMap, "x", Json.of(0)).num() * scale;
                data.y = getValue(boneMap, "y", Json.of(0)).num() * scale;
                data.rotation = getValue(boneMap, "rotation", Json.of(0)).num();
                data.scaleX = getValue(boneMap, "scaleX", Json.of(1)).num();
                data.scaleY = getValue(boneMap, "scaleY", Json.of(1)).num();
                data.shearX = getValue(boneMap, "shearX", Json.of(0)).num();
                data.shearY = getValue(boneMap, "shearY", Json.of(0)).num();
                data.inherit = <Inherit><i32>Utils.enumValue(Json.of(InheritMembers), getValue(boneMap, "inherit", Json.of("Normal")).text()).num();
                data.skinRequired = getValue(boneMap, "skin", Json.of(false)).flag();

                let color = getValue(boneMap, "color", Json.NULL);
                if (color.truthy()) data.color.setFromString(color.text());

                skeletonData.bones.push(data);
            }
        }

        // Slots.
        if (root.get('slots').truthy()) {
            for (let i = 0; i < root.get('slots').get('length').num(); i++) {
                let slotMap = root.get('slots').at(i);
                let slotName = slotMap.get('name');

                let boneData = skeletonData.findBone(slotMap.get('bone').text());
                if (!boneData) throw new Error(`Couldn't find bone ${slotMap.get('bone').text()} for slot ${slotName.text()}`);
                let data = new SlotData(skeletonData.slots.length, slotName.text(), boneData);

                let color: string = getValue(slotMap, "color", Json.NULL).text();
                if (color) data.color.setFromString(color);

                let dark: string = getValue(slotMap, "dark", Json.NULL).text();
                if (dark) data.darkColor = Color.fromString(dark);

                data.attachmentName = getValue(slotMap, "attachment", Json.NULL).textOrNull();
                data.blendMode = <BlendMode><i32>Utils.enumValue(Json.of(BlendModeMembers), getValue(slotMap, "blend", Json.of("normal")).text()).num();
                data.visible = getValue(slotMap, "visible", Json.of(true)).flag();
                skeletonData.slots.push(data);
            }
        }

        // IK constraints
        if (root.get('ik').truthy()) {
            for (let i = 0; i < root.get('ik').get('length').num(); i++) {
                let constraintMap = root.get('ik').at(i);
                let data = new IkConstraintData(constraintMap.get('name').text());
                data.order = getValue(constraintMap, "order", Json.of(0)).num();
                data.skinRequired = getValue(constraintMap, "skin", Json.of(false)).flag();

                for (let ii = 0; ii < constraintMap.get('bones').get('length').num(); ii++) {
                    let bone = skeletonData.findBone(constraintMap.get('bones').at(ii).text());
                    if (!bone) throw new Error(`Couldn't find bone ${constraintMap.get('bones').at(ii).text()} for IK constraint ${constraintMap.get('name').text()}.`);
                    data.bones.push(bone);
                }

                let target = skeletonData.findBone(constraintMap.get('target').text());;
                if (!target) throw new Error(`Couldn't find target bone ${constraintMap.get('target').text()} for IK constraint ${constraintMap.get('name').text()}.`);
                data.target = target;

                data.mix = getValue(constraintMap, "mix", Json.of(1)).num();
                data.softness = getValue(constraintMap, "softness", Json.of(0)).num() * scale;
                data.bendDirection = getValue(constraintMap, "bendPositive", Json.of(true)).truthy() ? 1 : -1;
                data.compress = getValue(constraintMap, "compress", Json.of(false)).flag();
                data.stretch = getValue(constraintMap, "stretch", Json.of(false)).flag();
                data.uniform = getValue(constraintMap, "uniform", Json.of(false)).flag();

                skeletonData.ikConstraints.push(data);
            }
        }

        // Transform constraints.
        if (root.get('transform').truthy()) {
            for (let i = 0; i < root.get('transform').get('length').num(); i++) {
                let constraintMap = root.get('transform').at(i);
                let data = new TransformConstraintData(constraintMap.get('name').text());
                data.order = getValue(constraintMap, "order", Json.of(0)).num();
                data.skinRequired = getValue(constraintMap, "skin", Json.of(false)).flag();

                for (let ii = 0; ii < constraintMap.get('bones').get('length').num(); ii++) {
                    let boneName = constraintMap.get('bones').at(ii);
                    let bone = skeletonData.findBone(boneName.text());
                    if (!bone) throw new Error(`Couldn't find bone ${boneName.text()} for transform constraint ${constraintMap.get('name').text()}.`);
                    data.bones.push(bone);
                }

                let targetName: string = constraintMap.get('target').text();
                let target = skeletonData.findBone(targetName);
                if (!target) throw new Error(`Couldn't find target bone ${targetName} for transform constraint ${constraintMap.get('name').text()}.`);
                data.target = target;

                data.local = getValue(constraintMap, "local", Json.of(false)).flag();
                data.relative = getValue(constraintMap, "relative", Json.of(false)).flag();
                data.offsetRotation = getValue(constraintMap, "rotation", Json.of(0)).num();
                data.offsetX = getValue(constraintMap, "x", Json.of(0)).num() * scale;
                data.offsetY = getValue(constraintMap, "y", Json.of(0)).num() * scale;
                data.offsetScaleX = getValue(constraintMap, "scaleX", Json.of(0)).num();
                data.offsetScaleY = getValue(constraintMap, "scaleY", Json.of(0)).num();
                data.offsetShearY = getValue(constraintMap, "shearY", Json.of(0)).num();

                data.mixRotate = getValue(constraintMap, "mixRotate", Json.of(1)).num();
                data.mixX = getValue(constraintMap, "mixX", Json.of(1)).num();
                data.mixY = getValue(constraintMap, "mixY", Json.of(data.mixX)).num();
                data.mixScaleX = getValue(constraintMap, "mixScaleX", Json.of(1)).num();
                data.mixScaleY = getValue(constraintMap, "mixScaleY", Json.of(data.mixScaleX)).num();
                data.mixShearY = getValue(constraintMap, "mixShearY", Json.of(1)).num();

                skeletonData.transformConstraints.push(data);
            }
        }

        // Path constraints.
        if (root.get('path').truthy()) {
            for (let i = 0; i < root.get('path').get('length').num(); i++) {
                let constraintMap = root.get('path').at(i);
                let data = new PathConstraintData(constraintMap.get('name').text());
                data.order = getValue(constraintMap, "order", Json.of(0)).num();
                data.skinRequired = getValue(constraintMap, "skin", Json.of(false)).flag();

                for (let ii = 0; ii < constraintMap.get('bones').get('length').num(); ii++) {
                    let boneName = constraintMap.get('bones').at(ii);
                    let bone = skeletonData.findBone(boneName.text());
                    if (!bone) throw new Error(`Couldn't find bone ${boneName.text()} for path constraint ${constraintMap.get('name').text()}.`);
                    data.bones.push(bone);
                }

                let targetName: string = constraintMap.get('target').text();
                let target = skeletonData.findSlot(targetName);
                if (!target) throw new Error(`Couldn't find target slot ${targetName} for path constraint ${constraintMap.get('name').text()}.`);
                data.target = target;

                data.positionMode = <PositionMode><i32>Utils.enumValue(Json.of(PositionModeMembers), getValue(constraintMap, "positionMode", Json.of("Percent")).text()).num();
                data.spacingMode = <SpacingMode><i32>Utils.enumValue(Json.of(SpacingModeMembers), getValue(constraintMap, "spacingMode", Json.of("Length")).text()).num();
                data.rotateMode = <RotateMode><i32>Utils.enumValue(Json.of(RotateModeMembers), getValue(constraintMap, "rotateMode", Json.of("Tangent")).text()).num();
                data.offsetRotation = getValue(constraintMap, "rotation", Json.of(0)).num();
                data.position = getValue(constraintMap, "position", Json.of(0)).num();
                if (data.positionMode == PositionMode.Fixed) data.position *= scale;
                data.spacing = getValue(constraintMap, "spacing", Json.of(0)).num();
                if (data.spacingMode == SpacingMode.Length || data.spacingMode == SpacingMode.Fixed) data.spacing *= scale;
                data.mixRotate = getValue(constraintMap, "mixRotate", Json.of(1)).num();
                data.mixX = getValue(constraintMap, "mixX", Json.of(1)).num();
                data.mixY = getValue(constraintMap, "mixY", Json.of(data.mixX)).num();

                skeletonData.pathConstraints.push(data);
            }
        }

        // Physics constraints.
        if (root.get('physics').truthy()) {
            for (let i = 0; i < root.get('physics').get('length').num(); i++) {
                const constraintMap = root.get('physics').at(i);
                const data = new PhysicsConstraintData(constraintMap.get('name').text());
                data.order = getValue(constraintMap, "order", Json.of(0)).num();
                data.skinRequired = getValue(constraintMap, "skin", Json.of(false)).flag();

                const boneName = constraintMap.get('bone');
                const bone = skeletonData.findBone(boneName.text());
                if (bone == null) throw new Error("Physics bone not found: " + boneName.text());
                data.bone = bone;

                data.x = getValue(constraintMap, "x", Json.of(0)).num();
                data.y = getValue(constraintMap, "y", Json.of(0)).num();
                data.rotate = getValue(constraintMap, "rotate", Json.of(0)).num();
                data.scaleX = getValue(constraintMap, "scaleX", Json.of(0)).num();
                data.shearX = getValue(constraintMap, "shearX", Json.of(0)).num();
                data.limit = getValue(constraintMap, "limit", Json.of(5000)).num() * scale;
                data.step = 1 / getValue(constraintMap, "fps", Json.of(60)).num();
                data.inertia = getValue(constraintMap, "inertia", Json.of(1)).num();
                data.strength = getValue(constraintMap, "strength", Json.of(100)).num();
                data.damping = getValue(constraintMap, "damping", Json.of(1)).num();
                data.massInverse = 1 / getValue(constraintMap, "mass", Json.of(1)).num();
                data.wind = getValue(constraintMap, "wind", Json.of(0)).num();
                data.gravity = getValue(constraintMap, "gravity", Json.of(0)).num();
                data.mix = getValue(constraintMap, "mix", Json.of(1)).num();
                data.inertiaGlobal = getValue(constraintMap, "inertiaGlobal", Json.of(false)).flag();
                data.strengthGlobal = getValue(constraintMap, "strengthGlobal", Json.of(false)).flag();
                data.dampingGlobal = getValue(constraintMap, "dampingGlobal", Json.of(false)).flag();
                data.massGlobal = getValue(constraintMap, "massGlobal", Json.of(false)).flag();
                data.windGlobal = getValue(constraintMap, "windGlobal", Json.of(false)).flag();
                data.gravityGlobal = getValue(constraintMap, "gravityGlobal", Json.of(false)).flag();
                data.mixGlobal = getValue(constraintMap, "mixGlobal", Json.of(false)).flag();

                skeletonData.physicsConstraints.push(data);
            }
        }

        // Skins.
        if (root.get('skins').truthy()) {
            for (let i = 0; i < root.get('skins').get('length').num(); i++) {
                let skinMap = root.get('skins').at(i)
                let skin = new Skin(skinMap.get('name').text());

                if (skinMap.get('bones').truthy()) {
                    for (let ii = 0; ii < skinMap.get('bones').get('length').num(); ii++) {
                        let boneName = skinMap.get('bones').at(ii);
                        let bone = skeletonData.findBone(boneName.text());
                        if (!bone) throw new Error(`Couldn't find bone ${boneName.text()} for skin ${skinMap.get('name').text()}.`);
                        skin.bones.push(bone);
                    }
                }

                if (skinMap.get('ik').truthy()) {
                    for (let ii = 0; ii < skinMap.get('ik').get('length').num(); ii++) {
                        let constraintName = skinMap.get('ik').at(ii);
                        let constraint = skeletonData.findIkConstraint(constraintName.text());
                        if (!constraint) throw new Error(`Couldn't find IK constraint ${constraintName.text()} for skin ${skinMap.get('name').text()}.`);
                        skin.constraints.push(constraint);
                    }
                }

                if (skinMap.get('transform').truthy()) {
                    for (let ii = 0; ii < skinMap.get('transform').get('length').num(); ii++) {
                        let constraintName = skinMap.get('transform').at(ii);
                        let constraint = skeletonData.findTransformConstraint(constraintName.text());
                        if (!constraint) throw new Error(`Couldn't find transform constraint ${constraintName.text()} for skin ${skinMap.get('name').text()}.`);
                        skin.constraints.push(constraint);
                    }
                }

                if (skinMap.get('path').truthy()) {
                    for (let ii = 0; ii < skinMap.get('path').get('length').num(); ii++) {
                        let constraintName = skinMap.get('path').at(ii);
                        let constraint = skeletonData.findPathConstraint(constraintName.text());
                        if (!constraint) throw new Error(`Couldn't find path constraint ${constraintName.text()} for skin ${skinMap.get('name').text()}.`);
                        skin.constraints.push(constraint);
                    }
                }

                if (skinMap.get('physics').truthy()) {
                    for (let ii = 0; ii < skinMap.get('physics').get('length').num(); ii++) {
                        let constraintName = skinMap.get('physics').at(ii);
                        let constraint = skeletonData.findPhysicsConstraint(constraintName.text());
                        if (!constraint) throw new Error(`Couldn't find physics constraint ${constraintName.text()} for skin ${skinMap.get('name').text()}.`);
                        skin.constraints.push(constraint);
                    }
                }

                for (let slotName of skinMap.get('attachments').keys()) {
                    let slot = skeletonData.findSlot(slotName);
                    if (!slot) throw new Error(`Couldn't find slot ${slotName} for skin ${skinMap.get('name').text()}.`);
                    let slotMap = skinMap.get('attachments').get(slotName);
                    for (let entryName of slotMap.keys()) {
                        let attachment = this.readAttachment(slotMap.get(entryName), skin, slot.index, entryName, skeletonData);
                        if (attachment) skin.setAttachment(slot.index, entryName, attachment);
                    }
                }
                skeletonData.skins.push(skin);
                if (skin.name == "default") skeletonData.defaultSkin = skin;
            }
        }

        // Linked meshes.
        for (let i = 0, n = this.linkedMeshes.length; i < n; i++) {
            let linkedMesh = this.linkedMeshes[i];
            let skin = !linkedMesh.skin ? skeletonData.defaultSkin : skeletonData.findSkin(linkedMesh.skin);
            if (!skin) throw new Error(`Skin not found: ${linkedMesh.skin}`);
            let parent = skin.getAttachment(linkedMesh.slotIndex, linkedMesh.parent);
            if (!parent) throw new Error(`Parent mesh not found: ${linkedMesh.parent}`);
            linkedMesh.mesh.timelineAttachment = linkedMesh.inheritTimeline ? <VertexAttachment>parent : <VertexAttachment>linkedMesh.mesh;
            linkedMesh.mesh.setParentMesh(<MeshAttachment>parent);
            if (linkedMesh.mesh.region != null) linkedMesh.mesh.updateRegion();
        }
        this.linkedMeshes.length = 0;

        // Events.
        if (root.get('events').truthy()) {
            for (let eventName of root.get('events').keys()) {
                let eventMap = root.get('events').get(eventName);
                let data = new EventData(eventName);
                data.intValue = getValue(eventMap, "int", Json.of(0)).num();
                data.floatValue = getValue(eventMap, "float", Json.of(0)).num();
                data.stringValue = getValue(eventMap, "string", Json.of("")).textOrNull();
                data.audioPath = getValue(eventMap, "audio", Json.NULL).textOrNull();
                if (data.audioPath) {
                    data.volume = getValue(eventMap, "volume", Json.of(1)).num();
                    data.balance = getValue(eventMap, "balance", Json.of(0)).num();
                }
                skeletonData.events.push(data);
            }
        }

        // Animations.
        if (root.get('animations').truthy()) {
            for (let animationName of root.get('animations').keys()) {
                let animationMap = root.get('animations').get(animationName);
                this.readAnimation(animationMap, animationName, skeletonData);
            }
        }

        return skeletonData;
    }

    readAttachment(map: Json, skin: Skin, slotIndex: f64, name: string, skeletonData: SkeletonData): Attachment? {
        let scale: f64 = this.scale;
        name = getValue(map, "name", Json.of(name)).text();

        switch (getValue(map, "type", Json.of("region")).text()) {
            case "region": {
                let path = getValue(map, "path", Json.of(name));
                let sequence = this.readSequence(getValue(map, "sequence", Json.NULL));
                let region = this.attachmentLoader.newRegionAttachment(skin, name, path.text(), sequence);
                if (!region) return null;
                region.path = path.text();
                region.x = getValue(map, "x", Json.of(0)).num() * scale;
                region.y = getValue(map, "y", Json.of(0)).num() * scale;
                region.scaleX = getValue(map, "scaleX", Json.of(1)).num();
                region.scaleY = getValue(map, "scaleY", Json.of(1)).num();
                region.rotation = getValue(map, "rotation", Json.of(0)).num();
                region.width = map.get('width').num() * scale;
                region.height = map.get('height').num() * scale;
                region.sequence = sequence;

                let color: string = getValue(map, "color", Json.NULL).text();
                if (color) region.color.setFromString(color);

                if (region.region != null) region.updateRegion();
                return region;
            }
            case "boundingbox": {
                let box = this.attachmentLoader.newBoundingBoxAttachment(skin, name);
                if (!box) return null;
                this.readVertices(map, box, <f64>(int32(map.get('vertexCount').num()) << int32(1)));
                let color: string = getValue(map, "color", Json.NULL).text();
                if (color) box.color.setFromString(color);
                return box;
            }
            case "mesh":
            case "linkedmesh": {
                let path = getValue(map, "path", Json.of(name));
                let sequence = this.readSequence(getValue(map, "sequence", Json.NULL));
                let mesh = this.attachmentLoader.newMeshAttachment(skin, name, path.text(), sequence);
                if (!mesh) return null;
                mesh.path = path.text();

                let color = getValue(map, "color", Json.NULL);
                if (color.truthy()) mesh.color.setFromString(color.text());

                mesh.width = getValue(map, "width", Json.of(0)).num() * scale;
                mesh.height = getValue(map, "height", Json.of(0)).num() * scale;
                mesh.sequence = sequence;

                let parent: string = getValue(map, "parent", Json.NULL).text();
                if (parent) {
                    this.linkedMeshes.push(new LinkedMesh(mesh, <string>getValue(map, "skin", Json.NULL).text(), slotIndex, parent, getValue(map, "timelines", Json.of(true)).flag()));
                    return mesh;
                }

                let uvs: Array<f64> = map.get('uvs').numbers();
                this.readVertices(map, mesh, uvs.length);
                mesh.triangles = map.get('triangles').numbers();
                mesh.regionUVs = uvs;
                if (mesh.region != null) mesh.updateRegion();

                mesh.edges = getValue(map, "edges", Json.NULL).numbers();
                mesh.hullLength = getValue(map, "hull", Json.of(0)).num() * 2;
                return mesh;
            }
            case "path": {
                let path = this.attachmentLoader.newPathAttachment(skin, name);
                if (!path) return null;
                path.closed = getValue(map, "closed", Json.of(false)).flag();
                path.constantSpeed = getValue(map, "constantSpeed", Json.of(true)).flag();

                let vertexCount = map.get('vertexCount');
                this.readVertices(map, path, <f64>(int32(vertexCount.num()) << int32(1)));

                let lengths: Array<f64> = Utils.newArray(vertexCount.num() / 3, <f64>0);
                for (let i = 0; i < map.get('lengths').get('length').num(); i++)
                    lengths[i] = map.get('lengths').at(i).num() * scale;
                path.lengths = lengths;

                let color: string = getValue(map, "color", Json.NULL).text();
                if (color) path.color.setFromString(color);
                return path;
            }
            case "point": {
                let point = this.attachmentLoader.newPointAttachment(skin, name);
                if (!point) return null;
                point.x = getValue(map, "x", Json.of(0)).num() * scale;
                point.y = getValue(map, "y", Json.of(0)).num() * scale;
                point.rotation = getValue(map, "rotation", Json.of(0)).num();

                let color = getValue(map, "color", Json.NULL);
                if (color.truthy()) point.color.setFromString(color.text());
                return point;
            }
            case "clipping": {
                let clip = this.attachmentLoader.newClippingAttachment(skin, name);
                if (!clip) return null;

                let end = getValue(map, "end", Json.NULL);
                if (end.truthy()) clip.endSlot = skeletonData.findSlot(end.text());

                let vertexCount = map.get('vertexCount');
                this.readVertices(map, clip, <f64>(int32(vertexCount.num()) << int32(1)));

                let color: string = getValue(map, "color", Json.NULL).text();
                if (color) clip.color.setFromString(color);
                return clip;
            }
        }
        return null;
    }

    readSequence(map: Json): Sequence? {
        if (map.absent) return null;
        let sequence = new Sequence(getValue(map, "count", Json.of(0)).num());
        sequence.start = getValue(map, "start", Json.of(1)).num();
        sequence.digits = getValue(map, "digits", Json.of(0)).num();
        sequence.setupIndex = getValue(map, "setup", Json.of(0)).num();
        return sequence;
    }

    readVertices(map: Json, attachment: VertexAttachment, verticesLength: f64) {
        let scale: f64 = this.scale;
        attachment.worldVerticesLength = verticesLength;
        let vertices: Array<f64> = map.get('vertices').numbers();
        if (verticesLength == vertices.length) {
            let scaledVertices = Utils.toFloatArray(vertices);
            if (scale != 1) {
                for (let i = 0, n = vertices.length; i < n; i++)
                    scaledVertices[i] *= scale;
            }
            attachment.vertices = scaledVertices;
            return;
        }
        let weights = new Array<f64>();
        let bones = new Array<f64>();
        for (let i = 0, n = vertices.length; i < n;) {
            let boneCount: f64 = numberAt(vertices, i++);
            bones.push(boneCount);
            for (let nn: f64 = i + boneCount * 4; i < nn; i += 4) {
                bones.push(numberAt(vertices, i));
                weights.push(numberAt(vertices, i + 1) * scale);
                weights.push(numberAt(vertices, i + 2) * scale);
                weights.push(numberAt(vertices, i + 3));
            }
        }
        attachment.bones = bones;
        attachment.vertices = Utils.toFloatArray(weights);
    }

    readAnimation(map: Json, name: string, skeletonData: SkeletonData) {
        let scale: f64 = this.scale;
        let timelines = new Array<Timeline>();

        // Slot timelines.
        if (map.get('slots').truthy()) {
            for (let slotName of map.get('slots').keys()) {
                let slotMap = map.get('slots').get(slotName);
                let slot = skeletonData.findSlot(slotName);
                if (!slot) throw new Error("Slot not found: " + slotName);
                let slotIndex: f64 = slot.index;
                for (let timelineName of slotMap.keys()) {
                    let timelineMap = slotMap.get(timelineName);
                    if (!timelineMap.truthy()) continue;
                    let frames = timelineMap.get('length');
                    if (timelineName == "attachment") {
                        let timeline = new AttachmentTimeline(frames.num(), slotIndex);
                        for (let frame = 0; frame < frames.num(); frame++) {
                            let keyMap = timelineMap.at(frame);
                            timeline.setFrame(frame, getValue(keyMap, "time", Json.of(0)).num(), getValue(keyMap, "name", Json.NULL).textOrNull());
                        }
                        timelines.push(timeline);

                    } else if (timelineName == "rgba") {
                        let timeline = new RGBATimeline(frames.num(), <f64>(int32(frames.num()) << int32(2)), slotIndex);
                        let keyMap = timelineMap.at(0);
                        let time = getValue(keyMap, "time", Json.of(0));
                        let color = Color.fromString(keyMap.get('color').text());

                        for (let frame = 0, bezier: f64 = 0; ; frame++) {
                            timeline.setFrame(frame, time.num(), color.r, color.g, color.b, color.a);
                            let nextMap = timelineMap.at(frame + 1);
                            if (!nextMap.truthy()) {
                                timeline.shrink(bezier);
                                break;
                            }
                            let time2 = getValue(nextMap, "time", Json.of(0));
                            let newColor = Color.fromString(nextMap.get('color').text());
                            let curve = keyMap.get('curve');
                            if (curve.truthy()) {
                                bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), color.r, newColor.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), color.g, newColor.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), color.b, newColor.b, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 3, time.num(), time2.num(), color.a, newColor.a, 1);
                            }
                            time = time2;
                            color = newColor;
                            keyMap = nextMap;
                        }

                        timelines.push(timeline);

                    } else if (timelineName == "rgb") {
                        let timeline = new RGBTimeline(frames.num(), frames.num() * 3, slotIndex);
                        let keyMap = timelineMap.at(0);
                        let time = getValue(keyMap, "time", Json.of(0));
                        let color = Color.fromString(keyMap.get('color').text());

                        for (let frame = 0, bezier: f64 = 0; ; frame++) {
                            timeline.setFrame(frame, time.num(), color.r, color.g, color.b);
                            let nextMap = timelineMap.at(frame + 1);
                            if (!nextMap.truthy()) {
                                timeline.shrink(bezier);
                                break;
                            }
                            let time2 = getValue(nextMap, "time", Json.of(0));
                            let newColor = Color.fromString(nextMap.get('color').text());
                            let curve = keyMap.get('curve');
                            if (curve.truthy()) {
                                bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), color.r, newColor.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), color.g, newColor.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), color.b, newColor.b, 1);
                            }
                            time = time2;
                            color = newColor;
                            keyMap = nextMap;
                        }

                        timelines.push(timeline);

                    } else if (timelineName == "alpha") {
                        timelines.push(readTimeline1(timelineMap.list(), new AlphaTimeline(frames.num(), frames.num(), slotIndex), 0, 1));
                    } else if (timelineName == "rgba2") {
                        let timeline = new RGBA2Timeline(frames.num(), frames.num() * 7, slotIndex);

                        let keyMap = timelineMap.at(0);
                        let time = getValue(keyMap, "time", Json.of(0));
                        let color = Color.fromString(keyMap.get('light').text());
                        let color2 = Color.fromString(keyMap.get('dark').text());

                        for (let frame = 0, bezier: f64 = 0; ; frame++) {
                            timeline.setFrame(frame, time.num(), color.r, color.g, color.b, color.a, color2.r, color2.g, color2.b);
                            let nextMap = timelineMap.at(frame + 1);
                            if (!nextMap.truthy()) {
                                timeline.shrink(bezier);
                                break;
                            }
                            let time2 = getValue(nextMap, "time", Json.of(0));
                            let newColor = Color.fromString(nextMap.get('light').text());
                            let newColor2 = Color.fromString(nextMap.get('dark').text());
                            let curve = keyMap.get('curve');
                            if (curve.truthy()) {
                                bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), color.r, newColor.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), color.g, newColor.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), color.b, newColor.b, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 3, time.num(), time2.num(), color.a, newColor.a, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 4, time.num(), time2.num(), color2.r, newColor2.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 5, time.num(), time2.num(), color2.g, newColor2.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 6, time.num(), time2.num(), color2.b, newColor2.b, 1);
                            }
                            time = time2;
                            color = newColor;
                            color2 = newColor2;
                            keyMap = nextMap;
                        }

                        timelines.push(timeline);

                    } else if (timelineName == "rgb2") {
                        let timeline = new RGB2Timeline(frames.num(), frames.num() * 6, slotIndex);

                        let keyMap = timelineMap.at(0);
                        let time = getValue(keyMap, "time", Json.of(0));
                        let color = Color.fromString(keyMap.get('light').text());
                        let color2 = Color.fromString(keyMap.get('dark').text());

                        for (let frame = 0, bezier: f64 = 0; ; frame++) {
                            timeline.setFrame(frame, time.num(), color.r, color.g, color.b, color2.r, color2.g, color2.b);
                            let nextMap = timelineMap.at(frame + 1);
                            if (!nextMap.truthy()) {
                                timeline.shrink(bezier);
                                break;
                            }
                            let time2 = getValue(nextMap, "time", Json.of(0));
                            let newColor = Color.fromString(nextMap.get('light').text());
                            let newColor2 = Color.fromString(nextMap.get('dark').text());
                            let curve = keyMap.get('curve');
                            if (curve.truthy()) {
                                bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), color.r, newColor.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), color.g, newColor.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), color.b, newColor.b, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 3, time.num(), time2.num(), color2.r, newColor2.r, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 4, time.num(), time2.num(), color2.g, newColor2.g, 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 5, time.num(), time2.num(), color2.b, newColor2.b, 1);
                            }
                            time = time2;
                            color = newColor;
                            color2 = newColor2;
                            keyMap = nextMap;
                        }

                        timelines.push(timeline);
                    }
                }
            }
        }

        // Bone timelines.
        if (map.get('bones').truthy()) {
            for (let boneName of map.get('bones').keys()) {
                let boneMap = map.get('bones').get(boneName);
                let bone = skeletonData.findBone(boneName);
                if (!bone) throw new Error("Bone not found: " + boneName);
                let boneIndex: f64 = bone.index;
                for (let timelineName of boneMap.keys()) {
                    let timelineMap = boneMap.get(timelineName);
                    let frames = timelineMap.get('length');
                    if (frames.num() == 0) continue;

                    if (timelineName == "rotate") {
                        timelines.push(readTimeline1(timelineMap.list(), new RotateTimeline(frames.num(), frames.num(), boneIndex), 0, 1));
                    } else if (timelineName == "translate") {
                        let timeline = new TranslateTimeline(frames.num(), <f64>(int32(frames.num()) << int32(1)), boneIndex);
                        timelines.push(readTimeline2(timelineMap.list(), timeline, "x", "y", 0, scale));
                    } else if (timelineName == "translatex") {
                        let timeline = new TranslateXTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, scale));
                    } else if (timelineName == "translatey") {
                        let timeline = new TranslateYTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, scale));
                    } else if (timelineName == "scale") {
                        let timeline = new ScaleTimeline(frames.num(), <f64>(int32(frames.num()) << int32(1)), boneIndex);
                        timelines.push(readTimeline2(timelineMap.list(), timeline, "x", "y", 1, 1));
                    } else if (timelineName == "scalex") {
                        let timeline = new ScaleXTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 1, 1));
                    } else if (timelineName == "scaley") {
                        let timeline = new ScaleYTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 1, 1));
                    } else if (timelineName == "shear") {
                        let timeline = new ShearTimeline(frames.num(), <f64>(int32(frames.num()) << int32(1)), boneIndex);
                        timelines.push(readTimeline2(timelineMap.list(), timeline, "x", "y", 0, 1));
                    } else if (timelineName == "shearx") {
                        let timeline = new ShearXTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, 1));
                    } else if (timelineName == "sheary") {
                        let timeline = new ShearYTimeline(frames.num(), frames.num(), boneIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, 1));
                    } else if (timelineName == "inherit") {
                        let timeline = new InheritTimeline(frames.num(), bone.index);
                        for (let frame = 0; frame < timelineMap.get('length').num(); frame++) {
                            let aFrame = timelineMap.at(frame);
                            timeline.setFrame(frame, getValue(aFrame, "time", Json.of(0)).num(), <Inherit><i32>Utils.enumValue(Json.of(InheritMembers), getValue(aFrame, "inherit", Json.of("Normal")).text()).num());
                        }
                        timelines.push(timeline);
                    }
                }
            }
        }

        // IK constraint timelines.
        if (map.get('ik').truthy()) {
            for (let constraintName of map.get('ik').keys()) {
                let constraintMap = map.get('ik').get(constraintName);
                let keyMap = constraintMap.at(0);
                if (!keyMap.truthy()) continue;

                let constraint = skeletonData.findIkConstraint(constraintName);
                if (!constraint) throw new Error("IK Constraint not found: " + constraintName);
                let constraintIndex: f64 = skeletonData.ikConstraints.indexOf(constraint);
                let timeline = new IkConstraintTimeline(constraintMap.get('length').num(), <f64>(int32(constraintMap.get('length').num()) << int32(1)), constraintIndex);

                let time = getValue(keyMap, "time", Json.of(0));
                let mix = getValue(keyMap, "mix", Json.of(1));
                let softness: f64 = getValue(keyMap, "softness", Json.of(0)).num() * scale;

                for (let frame = 0, bezier: f64 = 0; ; frame++) {
                    timeline.setFrame(frame, time.num(), mix.num(), softness, getValue(keyMap, "bendPositive", Json.of(true)).truthy() ? 1 : -1, getValue(keyMap, "compress", Json.of(false)).flag(), getValue(keyMap, "stretch", Json.of(false)).flag());
                    let nextMap = constraintMap.at(frame + 1);
                    if (!nextMap.truthy()) {
                        timeline.shrink(bezier);
                        break;
                    }

                    let time2 = getValue(nextMap, "time", Json.of(0));
                    let mix2 = getValue(nextMap, "mix", Json.of(1));
                    let softness2: f64 = getValue(nextMap, "softness", Json.of(0)).num() * scale;
                    let curve = keyMap.get('curve');
                    if (curve.truthy()) {
                        bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), mix.num(), mix2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), softness, softness2, scale);
                    }

                    time = time2;
                    mix = mix2;
                    softness = softness2;
                    keyMap = nextMap;
                }
                timelines.push(timeline);
            }
        }

        // Transform constraint timelines.
        if (map.get('transform').truthy()) {
            for (let constraintName of map.get('transform').keys()) {
                let timelineMap = map.get('transform').get(constraintName);
                let keyMap = timelineMap.at(0);
                if (!keyMap.truthy()) continue;

                let constraint = skeletonData.findTransformConstraint(constraintName);
                if (!constraint) throw new Error("Transform constraint not found: " + constraintName);
                let constraintIndex: f64 = skeletonData.transformConstraints.indexOf(constraint);
                let timeline = new TransformConstraintTimeline(timelineMap.get('length').num(), timelineMap.get('length').num() * 6, constraintIndex);

                let time = getValue(keyMap, "time", Json.of(0));
                let mixRotate = getValue(keyMap, "mixRotate", Json.of(1));
                let mixX = getValue(keyMap, "mixX", Json.of(1));
                let mixY = getValue(keyMap, "mixY", mixX);
                let mixScaleX = getValue(keyMap, "mixScaleX", Json.of(1));
                let mixScaleY = getValue(keyMap, "mixScaleY", mixScaleX);
                let mixShearY = getValue(keyMap, "mixShearY", Json.of(1));

                for (let frame = 0, bezier: f64 = 0; ; frame++) {
                    timeline.setFrame(frame, time.num(), mixRotate.num(), mixX.num(), mixY.num(), mixScaleX.num(), mixScaleY.num(), mixShearY.num());
                    let nextMap = timelineMap.at(frame + 1);
                    if (!nextMap.truthy()) {
                        timeline.shrink(bezier);
                        break;
                    }

                    let time2 = getValue(nextMap, "time", Json.of(0));
                    let mixRotate2 = getValue(nextMap, "mixRotate", Json.of(1));
                    let mixX2 = getValue(nextMap, "mixX", Json.of(1));
                    let mixY2 = getValue(nextMap, "mixY", mixX2);
                    let mixScaleX2 = getValue(nextMap, "mixScaleX", Json.of(1));
                    let mixScaleY2 = getValue(nextMap, "mixScaleY", mixScaleX2);
                    let mixShearY2 = getValue(nextMap, "mixShearY", Json.of(1));
                    let curve = keyMap.get('curve');
                    if (curve.truthy()) {
                        bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), mixRotate.num(), mixRotate2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), mixX.num(), mixX2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), mixY.num(), mixY2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 3, time.num(), time2.num(), mixScaleX.num(), mixScaleX2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 4, time.num(), time2.num(), mixScaleY.num(), mixScaleY2.num(), 1);
                        bezier = readCurve(curve, timeline, bezier, frame, 5, time.num(), time2.num(), mixShearY.num(), mixShearY2.num(), 1);
                    }

                    time = time2;
                    mixRotate = mixRotate2;
                    mixX = mixX2;
                    mixY = mixY2;
                    mixScaleX = mixScaleX2;
                    mixScaleY = mixScaleY2;
                    mixShearY = mixShearY2;
                    keyMap = nextMap;
                }
                timelines.push(timeline);
            }
        }

        // Path constraint timelines.
        if (map.get('path').truthy()) {
            for (let constraintName of map.get('path').keys()) {
                let constraintMap = map.get('path').get(constraintName);
                let constraint = skeletonData.findPathConstraint(constraintName);
                if (!constraint) throw new Error("Path constraint not found: " + constraintName);
                let constraintIndex: f64 = skeletonData.pathConstraints.indexOf(constraint);
                for (let timelineName of constraintMap.keys()) {
                    let timelineMap = constraintMap.get(timelineName);
                    let keyMap = timelineMap.at(0);
                    if (!keyMap.truthy()) continue;

                    let frames = timelineMap.get('length');
                    if (timelineName == "position") {
                        let timeline = new PathConstraintPositionTimeline(frames.num(), frames.num(), constraintIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, constraint.positionMode == PositionMode.Fixed ? scale : 1));
                    } else if (timelineName == "spacing") {
                        let timeline = new PathConstraintSpacingTimeline(frames.num(), frames.num(), constraintIndex);
                        timelines.push(readTimeline1(timelineMap.list(), timeline, 0, constraint.spacingMode == SpacingMode.Length || constraint.spacingMode == SpacingMode.Fixed ? scale : 1));
                    } else if (timelineName == "mix") {
                        let timeline = new PathConstraintMixTimeline(frames.num(), frames.num() * 3, constraintIndex);
                        let time = getValue(keyMap, "time", Json.of(0));
                        let mixRotate = getValue(keyMap, "mixRotate", Json.of(1));
                        let mixX = getValue(keyMap, "mixX", Json.of(1));
                        let mixY = getValue(keyMap, "mixY", mixX);
                        for (let frame = 0, bezier: f64 = 0; ; frame++) {
                            timeline.setFrame(frame, time.num(), mixRotate.num(), mixX.num(), mixY.num());
                            let nextMap = timelineMap.at(frame + 1);
                            if (!nextMap.truthy()) {
                                timeline.shrink(bezier);
                                break;
                            }
                            let time2 = getValue(nextMap, "time", Json.of(0));
                            let mixRotate2 = getValue(nextMap, "mixRotate", Json.of(1));
                            let mixX2 = getValue(nextMap, "mixX", Json.of(1));
                            let mixY2 = getValue(nextMap, "mixY", mixX2);
                            let curve = keyMap.get('curve');
                            if (curve.truthy()) {
                                bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), mixRotate.num(), mixRotate2.num(), 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), mixX.num(), mixX2.num(), 1);
                                bezier = readCurve(curve, timeline, bezier, frame, 2, time.num(), time2.num(), mixY.num(), mixY2.num(), 1);
                            }
                            time = time2;
                            mixRotate = mixRotate2;
                            mixX = mixX2;
                            mixY = mixY2;
                            keyMap = nextMap;
                        }
                        timelines.push(timeline);
                    }
                }
            }
        }

        // Physics constraint timelines.
        if (map.get('physics').truthy()) {
            for (let constraintName of map.get('physics').keys()) {
                let constraintMap = map.get('physics').get(constraintName);
                let constraintIndex: f64 = -1;
                if (constraintName.length > 0) {
                    let constraint = skeletonData.findPhysicsConstraint(constraintName);
                    if (!constraint) throw new Error("Physics constraint not found: " + constraintName);
                    constraintIndex = skeletonData.physicsConstraints.indexOf(constraint);
                }
                for (let timelineName of constraintMap.keys()) {
                    let timelineMap = constraintMap.get(timelineName);
                    let keyMap = timelineMap.at(0);
                    if (!keyMap.truthy()) continue;

                    let frames = timelineMap.get('length');
                    if (timelineName == "reset") {
                        const timeline = new PhysicsConstraintResetTimeline(frames.num(), constraintIndex);
                        for (let frame = 0; !keyMap.absent; keyMap = timelineMap.at(frame + 1), frame++)
                            timeline.setFrame(frame, getValue(keyMap, "time", Json.of(0)).num());
                        timelines.push(timeline);
                        continue;
                    }

                    let timeline: PhysicsConstraintTimeline? = null;
                    if (timelineName == "inertia")
                        timeline = new PhysicsConstraintInertiaTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "strength")
                        timeline = new PhysicsConstraintStrengthTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "damping")
                        timeline = new PhysicsConstraintDampingTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "mass")
                        timeline = new PhysicsConstraintMassTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "wind")
                        timeline = new PhysicsConstraintWindTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "gravity")
                        timeline = new PhysicsConstraintGravityTimeline(frames.num(), frames.num(), constraintIndex);
                    else if (timelineName == "mix") //
                        timeline = new PhysicsConstraintMixTimeline(frames.num(), frames.num(), constraintIndex);
                    else
                        continue;
                    timelines.push(readTimeline1(timelineMap.list(), timeline, 0, 1));
                }
            }
        }

        // Attachment timelines.
        if (map.get('attachments').truthy()) {
            for (let attachmentsName of map.get('attachments').keys()) {
                let attachmentsMap = map.get('attachments').get(attachmentsName);
                let skin = skeletonData.findSkin(attachmentsName);
                if (!skin) throw new Error("Skin not found: " + attachmentsName);
                for (let slotMapName of attachmentsMap.keys()) {
                    let slotMap = attachmentsMap.get(slotMapName);
                    let slot = skeletonData.findSlot(slotMapName);
                    if (!slot) throw new Error("Slot not found: " + slotMapName);
                    let slotIndex: f64 = slot.index;
                    for (let attachmentMapName of slotMap.keys()) {
                        let attachmentMap = slotMap.get(attachmentMapName);
                        let attachment = <VertexAttachment>skin.getAttachment(slotIndex, attachmentMapName);

                        for (let timelineMapName of attachmentMap.keys()) {
                            let timelineMap = attachmentMap.get(timelineMapName);
                            let keyMap = timelineMap.at(0);
                            if (!keyMap.truthy()) continue;

                            if (timelineMapName == "deform") {
                                let weighted = attachment.bones;
                                let vertices = attachment.vertices;
                                let deformLength: f64 = weighted ? <f64>vertices.length / 3 * 2 : vertices.length;

                                let timeline = new DeformTimeline(timelineMap.get('length').num(), timelineMap.get('length').num(), slotIndex, attachment);
                                let time = getValue(keyMap, "time", Json.of(0));
                                for (let frame = 0, bezier: f64 = 0; ; frame++) {
                                    let deform: NumberArrayLike;
                                    let verticesValue: Array<f64> = getValue(keyMap, "vertices", Json.NULL).numbers();
                                    if (!verticesValue)
                                        deform = weighted ? Utils.newFloatArray(deformLength) : vertices;
                                    else {
                                        deform = Utils.newFloatArray(deformLength);
                                        let start: f64 = <f64>getValue(keyMap, "offset", Json.of(0)).num();
                                        Utils.arrayCopy(verticesValue, 0, deform, start, verticesValue.length);
                                        if (scale != 1) {
                                            for (let i: f64 = start, n: f64 = i + verticesValue.length; i < n; i++)
                                                deform[<i32>i] *= scale;
                                        }
                                        if (!weighted) {
                                            for (let i = 0; i < deformLength; i++)
                                                deform[i] += vertices[i];
                                        }
                                    }

                                    timeline.setFrame(frame, time.num(), deform);
                                    let nextMap = timelineMap.at(frame + 1);
                                    if (!nextMap.truthy()) {
                                        timeline.shrink(bezier);
                                        break;
                                    }
                                    let time2 = getValue(nextMap, "time", Json.of(0));
                                    let curve = keyMap.get('curve');
                                    if (curve.truthy()) bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), 0, 1, 1);
                                    time = time2;
                                    keyMap = nextMap;
                                }
                                timelines.push(timeline);
                            } else if (timelineMapName == "sequence") {
                                let timeline = new SequenceTimeline(timelineMap.get('length').num(), slotIndex, changetype<HasTextureRegion>(attachment));
                                let lastDelay: f64 = 0;
                                for (let frame = 0; frame < timelineMap.get('length').num(); frame++) {
                                    let delay = getValue(keyMap, "delay", Json.of(lastDelay));
                                    let time = getValue(keyMap, "time", Json.of(0));
                                    let mode: f64 = SequenceModeMembers[getValue(keyMap, "mode", Json.of("hold")).text()] as f64;
                                    let index = getValue(keyMap, "index", Json.of(0));
                                    timeline.setFrame(frame, time.num(), <SequenceMode><i32>(mode), index.num(), delay.num());
                                    lastDelay = delay.num();
                                    keyMap = timelineMap.at(frame + 1);
                                }
                                timelines.push(timeline);
                            }
                        }
                    }
                }
            }
        }

        // Draw order timelines.
        if (map.get('drawOrder').truthy()) {
            let timeline = new DrawOrderTimeline(map.get('drawOrder').get('length').num());
            let slotCount: f64 = skeletonData.slots.length;
            let frame: f64 = 0;
            for (let i = 0; i < map.get('drawOrder').get('length').num(); i++, frame++) {
                let drawOrderMap = map.get('drawOrder').at(i);
                let drawOrder: Array<f64>? = null;
                let offsets = getValue(drawOrderMap, "offsets", Json.NULL);
                if (offsets.truthy()) {
                    drawOrder = Utils.newArray<f64>(slotCount, -1);
                    let unchanged = Utils.newArray<f64>(slotCount - offsets.get('length').num(), 0);
                    let originalIndex: f64 = 0, unchangedIndex: f64 = 0;
                    for (let ii = 0; ii < offsets.get('length').num(); ii++) {
                        let offsetMap = offsets.at(ii);
                        let slot = skeletonData.findSlot(offsetMap.get('slot').text());
                        if (!slot) throw new Error("Slot not found: " + 'null');
                        let slotIndex: f64 = slot.index;
                        // Collect unchanged items.
                        while (originalIndex != slotIndex)
                            unchanged[<i32>(unchangedIndex++)] = originalIndex++;
                        // Set changed items.
                        drawOrder[<i32>(originalIndex + offsetMap.get('offset').num())] = originalIndex++;
                    }
                    // Collect remaining unchanged items.
                    while (originalIndex < slotCount)
                        unchanged[<i32>(unchangedIndex++)] = originalIndex++;
                    // Fill in unchanged items.
                    for (let ii: f64 = slotCount - 1; ii >= 0; ii--)
                        if (numberAt(drawOrder, ii) == -1) drawOrder[<i32>ii] = numberAt(unchanged, --unchangedIndex);
                }
                timeline.setFrame(frame, getValue(drawOrderMap, "time", Json.of(0)).num(), drawOrder);
            }
            timelines.push(timeline);
        }

        // Event timelines.
        if (map.get('events').truthy()) {
            let timeline = new EventTimeline(map.get('events').get('length').num());
            let frame: f64 = 0;
            for (let i = 0; i < map.get('events').get('length').num(); i++, frame++) {
                let eventMap = map.get('events').at(i);
                let eventData = skeletonData.findEvent(eventMap.get('name').text());
                if (!eventData) throw new Error("Event not found: " + eventMap.get('name').text());
                let event = new Event(Utils.toSinglePrecision(getValue(eventMap, "time", Json.of(0)).num()), eventData);
                event.intValue = getValue(eventMap, "int", Json.of(eventData.intValue)).num();
                event.floatValue = getValue(eventMap, "float", Json.of(eventData.floatValue)).num();
                event.stringValue = getValue(eventMap, "string", Json.of(eventData.stringValue)).textOrNull();
                if (event.data.audioPath) {
                    event.volume = getValue(eventMap, "volume", Json.of(1)).num();
                    event.balance = getValue(eventMap, "balance", Json.of(0)).num();
                }
                timeline.setFrame(frame, event);
            }
            timelines.push(timeline);
        }

        let duration: f64 = 0;
        for (let i = 0, n = timelines.length; i < n; i++)
            duration = Math.max(duration, timelines[i].getDuration());
        skeletonData.animations.push(new Animation(name, timelines, duration));
    }
}

class LinkedMesh {
    parent: string; skin: string;
    slotIndex: f64;
    mesh: MeshAttachment;
    inheritTimeline: bool;

    constructor (mesh: MeshAttachment, skin: string, slotIndex: f64, parent: string, inheritDeform: bool) {
        this.mesh = mesh;
        this.skin = skin;
        this.slotIndex = slotIndex;
        this.parent = parent;
        this.inheritTimeline = inheritDeform;
    }
}

function readTimeline1(keys: Array<Json>, timeline: CurveTimeline1, defaultValue: f64, scale: f64): CurveTimeline1 {
    let keyMap = jsonAt(keys, 0);
    let time = getValue(keyMap, "time", Json.of(0));
    let value: f64 = getValue(keyMap, "value", Json.of(defaultValue)).num() * scale;
    let bezier: f64 = 0;
    for (let frame = 0; ; frame++) {
        timeline.setFrame(frame, time.num(), value);
        let nextMap = jsonAt(keys, frame + 1);
        if (!nextMap.truthy()) {
            timeline.shrink(bezier);
            return timeline;
        }
        let time2 = getValue(nextMap, "time", Json.of(0));
        let value2: f64 = getValue(nextMap, "value", Json.of(defaultValue)).num() * scale;
        if (keyMap.get('curve').truthy()) bezier = readCurve(keyMap.get('curve'), timeline, bezier, frame, 0, time.num(), time2.num(), value, value2, scale);
        time = time2;
        value = value2;
        keyMap = nextMap;
    }
}

function readTimeline2(keys: Array<Json>, timeline: CurveTimeline2, name1: string, name2: string, defaultValue: f64, scale: f64): CurveTimeline2 {
    let keyMap = jsonAt(keys, 0);
    let time = getValue(keyMap, "time", Json.of(0));
    let value1: f64 = getValue(keyMap, name1, Json.of(defaultValue)).num() * scale;
    let value2: f64 = getValue(keyMap, name2, Json.of(defaultValue)).num() * scale;
    let bezier: f64 = 0;
    for (let frame = 0; ; frame++) {
        timeline.setFrame(frame, time.num(), value1, value2);
        let nextMap = jsonAt(keys, frame + 1);
        if (!nextMap.truthy()) {
            timeline.shrink(bezier);
            return timeline;
        }
        let time2 = getValue(nextMap, "time", Json.of(0));
        let nvalue1: f64 = getValue(nextMap, name1, Json.of(defaultValue)).num() * scale;
        let nvalue2: f64 = getValue(nextMap, name2, Json.of(defaultValue)).num() * scale;
        let curve = keyMap.get('curve');
        if (curve.truthy()) {
            bezier = readCurve(curve, timeline, bezier, frame, 0, time.num(), time2.num(), value1, nvalue1, scale);
            bezier = readCurve(curve, timeline, bezier, frame, 1, time.num(), time2.num(), value2, nvalue2, scale);
        }
        time = time2;
        value1 = nvalue1;
        value2 = nvalue2;
        keyMap = nextMap;
    }
}

function readCurve(curve: Json, timeline: CurveTimeline, bezier: f64, frame: f64, value: f64, time1: f64, time2: f64, value1: f64, value2: f64, scale: f64): f64 {
    if (curve.text() == "stepped") {
        timeline.setStepped(frame);
        return bezier;
    }
    let i: f64 = <f64>(int32(value) << int32(2));
    let cx1 = curve.at(i);
    let cy1: f64 = curve.at(i + 1).num() * scale;
    let cx2 = curve.at(i + 2);
    let cy2: f64 = curve.at(i + 3).num() * scale;
    timeline.setBezier(bezier, frame, value, time1, value1, cx1.num(), cy1, cx2.num(), cy2, time2, value2);
    return bezier + 1;
}

function getValue(map: Json, property: string, defaultValue: Json): Json {
    return map.get(property).defined ? map.get(property) : defaultValue;
}

