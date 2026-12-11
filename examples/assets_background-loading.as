// description: This example demonstrates how to load assets in the background using PixiJS's Assets module
import { Application, Assets, document, PixiMain, Sprite, then, window } from '../lib/pixi';
import { Box } from 'rive/box';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        then(app.init({ background: 0x1099bb, resizeTo: window }), () => {
            // Append the application canvas to the document body
            document.body.appendChild(app.canvas);

            // Add the assets to load
            Assets.add({ alias: 'flowerTop', src: 'https://pixijs.com/assets/flowerTop.png' });
            Assets.add({ alias: 'eggHead', src: 'https://pixijs.com/assets/eggHead.png' });

            // Allow the assets to load in the background
            Assets.backgroundLoad(['flowerTop', 'eggHead']);

            // If the background load hasn't loaded this asset yet, calling load forces this asset to load now.
            then(Assets.load('eggHead'), (texture) => {
                // Auxiliary flag for toggling the texture
                const isEggHead = new Box<bool>(true);

                // Create a new Sprite from the resolved loaded texture
                const character = Sprite.from(texture);

                character.anchor.set(0.5);
                character.x = app.screen.width / 2;
                character.y = app.screen.height / 2;
                character.eventMode = 'static';
                character.cursor = 'pointer';

                app.stage.addChild(character);

                character.on('pointertap', async (_event) => {
                    isEggHead.value = !isEggHead.value;
                    // These promise are already resolved in the cache.
                    character.texture = await Assets.load(isEggHead.value ? 'eggHead' : 'flowerTop');
                });
            });
        });
    }
}
