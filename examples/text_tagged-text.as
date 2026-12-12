// description: This example demonstrates how to use tagged text to style individual parts of a text string.
import { Application, Dict, document, PixiMain, TagStyle, Text, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        const app = new Application();

        await app.init({ background: 0x1a1a2e, resizeTo: window, antialias: true });
        document.body.appendChild(app.canvas);

        const text = new Text({
            text: '<bold>PixiJS v8.16</bold> ships with <highlight>tagged text</highlight>, letting you apply <italic>per-word styling</italic> using simple <bold><highlight>inline tags</highlight></bold>.',
            style: {
                fontFamily: 'Arial',
                fontSize: 28,
                fill: 0xe0e0e0,
                wordWrap: true,
                wordWrapWidth: app.screen.width - 80,
                lineHeight: 42,
                tagStyles: new Dict<TagStyle>().set('bold', {
                        fontWeight: 'bold',
                        fill: 0xffffff,
                    }).set('highlight', {
                        fill: 0x00d4ff,
                        fontSize: 30,
                    }).set('italic', {
                        fontStyle: 'italic',
                        fill: 0xffd700,
                    }),
            },
        });

        text.x = 40;
        text.y = (app.screen.height / 2) - (text.height / 2);
        app.stage.addChild(text);
    }
}
