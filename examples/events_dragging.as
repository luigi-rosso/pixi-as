// description: This example demonstrates how to implement dragging functionality for sprites using pointer events
import { Application, Assets, document, FederatedPointerEvent, PixiMain, SCALE_MODES, Sprite, Texture, window } from '../lib/pixi';

export class Main extends PixiMain {
    private texture!: Texture;
    private app!: Application;
    private dragTarget: Sprite? = null;
    private onDragMoveRef!: (event: FederatedPointerEvent) => void;

    override async main(): Promise<void> {
        this.onDragMoveRef = (event) => this.onDragMove(event);
        // Create a new application
        this.app = new Application();

        // Initialize the application
        await this.app.init({ background: 0x1099bb, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(this.app.canvas);

        // Load the bunny texture
        this.texture = await Assets.load('https://pixijs.com/assets/bunny.png');

        // Set the texture's scale mode to nearest to preserve pixelation
        this.texture.baseTexture.scaleMode = SCALE_MODES.NEAREST;

        for (let i = 0; i < 10; i++) {
            this.createBunny(Math.floor(Math.random() * this.app.screen.width), Math.floor(Math.random() * this.app.screen.height));
        }

        this.dragTarget = null;

        this.app.stage.eventMode = 'static';
        this.app.stage.hitArea = this.app.screen;
        this.app.stage.on('pointerup', (event) => this.onDragEnd());
        this.app.stage.on('pointerupoutside', (event) => this.onDragEnd());
    }

    private createBunny(x: f64, y: f64): void {
        // Create our little bunny friend..
        const bunny = Sprite.from(this.texture);

        // Enable the bunny to be interactive... this will allow it to respond to mouse and touch events
        bunny.eventMode = 'static';

        // This button mode will mean the hand cursor appears when you roll over the bunny with your mouse
        bunny.cursor = 'pointer';

        // Center the bunny's anchor point
        bunny.anchor.set(0.5);

        // Make it a bit bigger, so it's easier to grab
        bunny.scale.set(3);

        // Setup events for mouse + touch using the pointer events
        bunny.on('pointerdown', (event) => this.onDragStart(bunny));

        // Move the sprite to its designated position
        bunny.x = x;
        bunny.y = y;

        // Add it to the stage
        this.app.stage.addChild(bunny);
    }

    private onDragMove(event: FederatedPointerEvent): void {
        if (this.dragTarget) {
            this.dragTarget!.parent!.toLocal(event.global, null, this.dragTarget!.position);
        }
    }

    private onDragStart(self: Sprite): void {
        // Store a reference to the data
        // * The reason for this is because of multitouch *
        // * We want to track the movement of this particular touch *
        self.alpha = 0.5;
        this.dragTarget = self;
        this.app.stage.on('pointermove', this.onDragMoveRef);
    }

    private onDragEnd(): void {
        if (this.dragTarget) {
            this.app.stage.off('pointermove', this.onDragMoveRef);
            this.dragTarget!.alpha = 1;
            this.dragTarget = null;
        }
    }
}
