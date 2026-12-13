import { Text, TextStyle } from '../lib/pixi';

export type LabelOptions = TextStyle;

// The game spreads its defaults under the caller's style; here they go where the caller left the library's.
function labelStyle(style: TextStyle?): TextStyle {
    const merged = style ?? new TextStyle();
    if (merged.fontFamily == 'Arial') merged.fontFamily = 'Arial Rounded MT Bold';
    if (merged.align == 'left') merged.align = 'center';
    return merged;
}

/**
* A Text extension pre-formatted for this app, starting centered by default,
* because it is the most common use in the app.
*/
export class Label extends Text {
    constructor(text: string = '', style: TextStyle? = null) {
        super({ text, style: labelStyle(style) });
        // Label is always centered, but this can be changed in instance afterwards
        this.anchor.set(0.5);
    }
}
