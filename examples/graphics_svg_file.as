// description: This example demonstrates loading and displaying SVG graphics using the Graphics class
import { Application, Assets, document, Graphics, PixiMain, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ antialias: true, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        const tigerSvg = await Assets.loadGraphicsContext({
            src: 'https://pixijs.com/assets/tiger.svg',
            data: {
                parseAsGraphicsContext: true,
            },
        });

        const graphics = Graphics.from(tigerSvg);

        // line it up as this svg is not centered
        const bounds = graphics.getLocalBounds();

        graphics.pivot.set((bounds.x + bounds.width) / 2, (bounds.y + bounds.height) / 2);

        graphics.position.set(app.screen.width / 2, app.screen.height / 2);

        app.stage.addChild(graphics);

        app.ticker.add((_ticker) => {
            graphics.rotation += 0.01;
            graphics.scale.set(2 + Math.sin(graphics.rotation));
        });
    }
}
