// description: This example demonstrates how to use textures within shapes using the Graphics and GraphicsContext classes
import { Application, Assets, document, Graphics, GraphicsContext, PixiMain, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({
            antialias: true,
            backgroundColor: 0xffffff,
            resizeTo: window,
        });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        const pandaTexture = await Assets.load(`https://pixijs.com/assets/panda.png`);

        const pandasContext = new GraphicsContext()
            .circle(0, 0, 120)
            .fill(0x008000)
            .texture(pandaTexture, 0xffffff, -pandaTexture.width / 2, -pandaTexture.height / 2).translateTransform(100, 100).scaleTransform(0.4)
            .texture(pandaTexture, 0xffff00);

        const graphics = Graphics.from(pandasContext);

        const graphics2 = Graphics.from(pandasContext);

        app.stage.addChild(graphics);
        app.stage.addChild(graphics2);

        graphics.x = app.screen.width / 2;
        graphics.y = app.screen.height / 2;

        graphics2.x = (app.screen.width / 2) - 200;
        graphics2.y = (app.screen.height / 2) - 200;
        graphics2.rotation = 0.5;
    }
}
