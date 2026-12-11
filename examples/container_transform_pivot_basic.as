// description: This example demonstrates how to use a Container to group and manipulate multiple sprites
import { Application, Assets, Container, document, PixiMain, Sprite, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ background: 0x1099bb, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        // Create and add a container to the stage
        const container = new Container();

        app.stage.addChild(container);

        // Load the bunny texture
        const texture = await Assets.load('https://pixijs.com/assets/bunny.png');

        // Create a 5x5 grid of bunnies in the container
        for (let i = 0; i < 25; i++) {
            const bunny = Sprite.from(texture);

            bunny.x = (i % 5) * 40;
            bunny.y = Math.floor(<f64>i / 5) * 40;
            container.addChild(bunny);
        }

        // Move the container to the center
        container.x = app.screen.width / 2;
        container.y = app.screen.height / 2;

        // Center the bunny sprites in local container coordinates
        container.pivot.x = container.width / 2;
        container.pivot.y = container.height / 2;

        // Listen for animate update
        app.ticker.add((time) => {
            // Continuously rotate the container!
            // * use delta to create frame-independent transform *
            container.rotation -= 0.01 * time.deltaTime;
        });
    }
}
