// description: This example demonstrates how to create and display animated sprites with different animation speeds using PixiJS.
import { AnimatedSprite, Application, Assets, document, FrameObject, PixiMain, str, Texture, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ autoStart: false, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        // Load the animation sprite sheet
        const spritesheet = await Assets.loadSpritesheet('https://pixijs.com/assets/spritesheet/0123456789.json');

        // Create an array to store the textures
        const textures: Array<FrameObject> = [];
        let i: f64 = 0;

        for (i = 0; i < 10; i++) {
            const framekey = `0123456789 ${str(i)}.ase`;
            const texture = Texture.from(framekey);
            const time = spritesheet.data.frames.get(framekey).duration;

            textures.push({ texture, time });
        }

        const scaling: f64 = 4;

        // Create a slow AnimatedSprite
        const slow = AnimatedSprite.of(textures);

        slow.anchor.set(0.5);
        slow.scale.set(scaling);
        slow.animationSpeed = 0.5;
        slow.x = (app.screen.width - slow.width) / 2;
        slow.y = app.screen.height / 2;
        slow.play();
        app.stage.addChild(slow);

        // Create a fast AnimatedSprite
        const fast = AnimatedSprite.of(textures);

        fast.anchor.set(0.5);
        fast.scale.set(scaling);
        fast.x = (app.screen.width + fast.width) / 2;
        fast.y = app.screen.height / 2;
        fast.play();
        app.stage.addChild(fast);

        // Start animating
        app.start();
    }
}
