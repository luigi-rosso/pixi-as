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
import { Dict, Json, splitAny, textAt } from '../../lib/pixi';
import { TextureFilter, TextureWrap, Texture, TextureRegion } from "./Texture";
import { Disposable, Utils } from "./Utils";
import { TextureFilterMembers } from './Texture';

export class TextureAtlas implements Disposable {
    pages: Array<TextureAtlasPage> = new Array<TextureAtlasPage>();
    regions: Array<TextureAtlasRegion> = new Array<TextureAtlasRegion>();

    constructor (atlasText: string) {
        let reader = new TextureAtlasReader(atlasText);
        let entry = new Array<string>(4);

        let pageFields: Dict<(page: TextureAtlasPage) => void> = new Dict<(page: TextureAtlasPage) => void>();
        pageFields["size"] = (page: TextureAtlasPage): void => {
            page!.width = parseInt(textAt(entry, 1));
            page!.height = parseInt(textAt(entry, 2));
        };
        pageFields["format"] = (): void => {
            // page.format = Format[tuple[0]]; we don't need format in WebGL
        };
        pageFields["filter"] = (page: TextureAtlasPage): void => {
            page!.minFilter = <TextureFilter><i32>Utils.enumValue(Json.of(TextureFilterMembers), textAt(entry, 1)).num();
            page!.magFilter = <TextureFilter><i32>Utils.enumValue(Json.of(TextureFilterMembers), textAt(entry, 2)).num();
        };
        pageFields["repeat"] = (page: TextureAtlasPage): void => {
            if (textAt(entry, 1).indexOf('x') != -1) page!.uWrap = TextureWrap.Repeat;
            if (textAt(entry, 1).indexOf('y') != -1) page!.vWrap = TextureWrap.Repeat;
        };
        pageFields["pma"] = (page: TextureAtlasPage): void => {
            page!.pma = textAt(entry, 1) == "true";
        };

        let regionFields: Dict<(region: TextureAtlasRegion) => void> = new Dict<(region: TextureAtlasRegion) => void>();
        regionFields["xy"] = (region: TextureAtlasRegion): void => { // Deprecated, use bounds.
            region.x = parseInt(textAt(entry, 1));
            region.y = parseInt(textAt(entry, 2));
        };
        regionFields["size"] = (region: TextureAtlasRegion): void => { // Deprecated, use bounds.
            region.width = parseInt(textAt(entry, 1));
            region.height = parseInt(textAt(entry, 2));
        };
        regionFields["bounds"] = (region: TextureAtlasRegion): void => {
            region.x = parseInt(textAt(entry, 1));
            region.y = parseInt(textAt(entry, 2));
            region.width = parseInt(textAt(entry, 3));
            region.height = parseInt(textAt(entry, 4));
        };
        regionFields["offset"] = (region: TextureAtlasRegion): void => { // Deprecated, use offsets.
            region.offsetX = parseInt(textAt(entry, 1));
            region.offsetY = parseInt(textAt(entry, 2));
        };
        regionFields["orig"] = (region: TextureAtlasRegion): void => { // Deprecated, use offsets.
            region.originalWidth = parseInt(textAt(entry, 1));
            region.originalHeight = parseInt(textAt(entry, 2));
        };
        regionFields["offsets"] = (region: TextureAtlasRegion): void => {
            region.offsetX = parseInt(textAt(entry, 1));
            region.offsetY = parseInt(textAt(entry, 2));
            region.originalWidth = parseInt(textAt(entry, 3));
            region.originalHeight = parseInt(textAt(entry, 4));
        };
        regionFields["rotate"] = (region: TextureAtlasRegion): void => {
            let value = textAt(entry, 1);
            if (value == "true")
                region.degrees = 90;
            else if (value != "false")
                region.degrees = parseInt(value);
        };
        regionFields["index"] = (region: TextureAtlasRegion): void => {
            region.index = parseInt(textAt(entry, 1));
        };

        let line = reader.readLine();
        // Ignore empty lines before first entry.
        while ((line != null && line != '') && line.trim().length == 0)
            line = reader.readLine();
        // Header entries.
        while (true) {
            if (!line || line.trim().length == 0) break;
            if (reader.readEntry(entry, line) == 0) break; // Silently ignore all header fields.
            line = reader.readLine();
        }

        // Page and region entries.
        let page: TextureAtlasPage? = null;
        let names: Array<string>? = null;
        let values: Array<Array<f64>>? = null;
        while (true) {
            if (line == null) break;
            if (line.trim().length == 0) {
                page = null;
                line = reader.readLine();
            } else if (!page) {
                page = new TextureAtlasPage(line.trim());
                while (true) {
                    if (reader.readEntry(entry, line = reader.readLine()) == 0) break;
                    let field = pageFields[textAt(entry, 0)];
                    if (field) field(page);
                }
                this.pages.push(page);
            } else {
                let region = new TextureAtlasRegion(page, line);

                while (true) {
                    let count: f64 = reader.readEntry(entry, line = reader.readLine());
                    if (count == 0) break;
                    let field = regionFields[textAt(entry, 0)];
                    if (field)
                        field(region);
                    else {
                        if (!names) names = [];
                        if (!values) values = [];
                        names.push(textAt(entry, 0));
                        let entryValues: Array<f64> = [];
                        for (let i = 0; i < count; i++)
                            entryValues.push(parseInt(textAt(entry, i + 1)));
                        values.push(entryValues);
                    }
                }
                if (region.originalWidth == 0 && region.originalHeight == 0) {
                    region.originalWidth = region.width;
                    region.originalHeight = region.height;
                }
                if (names != null && names.length > 0 && values != null && values.length > 0) {
                    region.names = names;
                    region.values = values;
                    names = null;
                    values = null;
                }
                region.u = region.x / page.width;
                region.v = region.y / page.height;
                if (region.degrees == 90) {
                    region.u2 = (region.x + region.height) / page.width;
                    region.v2 = (region.y + region.width) / page.height;
                } else {
                    region.u2 = (region.x + region.width) / page.width;
                    region.v2 = (region.y + region.height) / page.height;
                }
                this.regions.push(region);
            }
        }
    }

    findRegion(name: string): TextureAtlasRegion? {
        for (let i = 0; i < this.regions.length; i++) {
            if (this.regions[i].name == name) {
                return this.regions[i];
            }
        }
        return null;
    }

    dispose() {
        for (let i = 0; i < this.pages.length; i++) {
            this.pages[i].texture?.dispose();
        }
    }
}

class TextureAtlasReader {
    lines: Array<string>;
    index: f64 = 0;

    constructor (text: string) {
        this.lines = splitAny(text, ['\r\n', '\r', '\n']);
    }

    readLine(): string? {
        if (this.index >= this.lines.length)
            return null;
        return textAt(this.lines, this.index++);
    }

    readEntry(entry: Array<string>, line: string?): f64 {
        if (!line) return 0;
        line = line.trim();
        if (line.length == 0) return 0;

        let colon: f64 = line.indexOf(':');
        if (colon == -1) return 0;
        entry[0] = line.substr(0, <i32>(colon)).trim();
        for (let i = 1, lastMatch: f64 = colon + 1; ; i++) {
            let comma: f64 = line.indexOf(',', <i32>(lastMatch));
            if (comma == -1) {
                entry[i] = line.substr(<i32>(lastMatch)).trim();
                return i;
            }
            entry[i] = line.substr(<i32>(lastMatch), <i32>(comma - lastMatch)).trim();
            lastMatch = comma + 1;
            if (i == 4) return 4;
        }
    }
}

export class TextureAtlasPage {
    name: string;
    minFilter: TextureFilter = TextureFilter.Nearest;
    magFilter: TextureFilter = TextureFilter.Nearest;
    uWrap: TextureWrap = TextureWrap.ClampToEdge;
    vWrap: TextureWrap = TextureWrap.ClampToEdge;
    texture: Texture? = null;
    width: f64 = 0;
    height: f64 = 0;
    pma: bool = false;
    regions: Array<TextureAtlasRegion> = new Array<TextureAtlasRegion>();

    constructor (name: string) {
        this.name = name;
    }

    setTexture(texture: Texture) {
        this.texture = texture;
        texture.setFilters(this.minFilter, this.magFilter);
        texture.setWraps(this.uWrap, this.vWrap);
        for (let region of this.regions)
            region.texture = texture;
    }
}

export class TextureAtlasRegion extends TextureRegion {
    page: TextureAtlasPage;
    name: string;
    x: f64 = 0;
    y: f64 = 0;
    offsetX: f64 = 0;
    offsetY: f64 = 0;
    originalWidth: f64 = 0;
    originalHeight: f64 = 0;
    index: f64 = 0;
    degrees: f64 = 0;
    names: Array<string>? = null;
    values: Array<Array<f64>>? = null;

    constructor (page: TextureAtlasPage, name: string) {
        super();
        this.page = page;
        this.name = name;
        page.regions.push(this);
    }
}

