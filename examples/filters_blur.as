// description: This example demonstrates the use of BlurFilter to create dynamic blur effects on sprites
import { Application, Assets, BlurFilter, document, PixiMain, Sprite, window } from '../lib/pixi';

export class Main extends PixiMain {
    private count: f64 = 0;

    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        // Load the textures
        await Assets.loadAll([
            'https://pixijs.com/assets/pixi-filters/bg_depth_blur.jpg',
            'https://pixijs.com/assets/pixi-filters/depth_blur_dudes.jpg',
            'https://pixijs.com/assets/pixi-filters/depth_blur_moby.jpg',
        ]);

        const bg = Sprite.from('https://pixijs.com/assets/pixi-filters/bg_depth_blur.jpg');

        bg.width = app.screen.width;
        bg.height = app.screen.height;
        app.stage.addChild(bg);

        const littleDudes = Sprite.from('https://pixijs.com/assets/pixi-filters/depth_blur_dudes.jpg');

        littleDudes.x = (app.screen.width / 2) - 315;
        littleDudes.y = 200;
        app.stage.addChild(littleDudes);

        const littleRobot = Sprite.from('https://pixijs.com/assets/pixi-filters/depth_blur_moby.jpg');

        littleRobot.x = (app.screen.width / 2) - 200;
        littleRobot.y = 100;
        app.stage.addChild(littleRobot);

        // Create the blur filters
        const blurFilter1 = new BlurFilter();
        const blurFilter2 = new BlurFilter();

        // Apply the filters to the sprites
        littleDudes.filters = [blurFilter1];
        littleRobot.filters = [blurFilter2];

        this.count = 0;

        // Animate the blur filters
        app.ticker.add((_ticker) => {
            this.count += 0.005;

            const blurAmount: f64 = Math.cos(this.count);
            const blurAmount2: f64 = Math.sin(this.count);

            blurFilter1.blur = 20 * blurAmount;
            blurFilter2.blur = 20 * blurAmount2;
        });
    }
}
