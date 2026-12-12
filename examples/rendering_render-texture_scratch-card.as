// description: Scratch card effect using RenderTexture and masking
import { Application, Assets, document, FederatedPointerEvent, Graphics, PixiMain, Point, RenderTexture, RenderTextureOptions, Sprite, window } from '../lib/pixi';

export class Main extends PixiMain {
    private dragging: bool = false;
    private brush!: Graphics;
    private app!: Application;
    private renderTexture!: RenderTexture;
    private lastDrawnPoint: Point? = null;
    private line!: Graphics;

    override async main(): Promise<void> {
        // Create a new application
        this.app = new Application();

        // Initialize the application
        await this.app.init({ resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(this.app.canvas);

        // prepare circle texture, that will be our brush
        this.brush = new Graphics().circle(0, 0, 50).fill({ color: 0xffffff });

        // Create a line that will interpolate the drawn points
        this.line = new Graphics();

        // Load the textures
        await Assets.loadAll(['https://pixijs.com/assets/bg_grass.jpg', 'https://pixijs.com/assets/bg_rotate.jpg']);

        const width: f64 = this.app.screen.width;
        const height: f64 = this.app.screen.height;
        const stageSize: RenderTextureOptions = { width, height };

        const background = Sprite.from('https://pixijs.com/assets/bg_grass.jpg');
        background.width = stageSize.width;
        background.height = stageSize.height;
        const imageToReveal = Sprite.from('https://pixijs.com/assets/bg_rotate.jpg');
        imageToReveal.width = stageSize.width;
        imageToReveal.height = stageSize.height;
        this.renderTexture = RenderTexture.create(stageSize);
        const renderTextureSprite = Sprite.from(this.renderTexture);

        imageToReveal.mask = renderTextureSprite;

        this.app.stage.addChild(background);
        this.app.stage.addChild(imageToReveal);
        this.app.stage.addChild(renderTextureSprite);

        this.app.stage.eventMode = 'static';
        this.app.stage.hitArea = this.app.screen;
        this.app.stage
            .on('pointerdown', (event) => this.pointerDown_(event))
            .on('pointerup', (event) => this.pointerUp_())
            .on('pointerupoutside', (event) => this.pointerUp_())
            .on('pointermove', (event) => this.pointerMove_(event));

        this.dragging = false;
        this.lastDrawnPoint = null;
    }

    private pointerMove_(input: FederatedPointerEvent): void {
        const x = input.global.x;
        const y = input.global.y;
        if (this.dragging) {
            this.brush.position.set(x, y);
            this.app.renderer.render({
                container: this.brush,
                target: this.renderTexture,
                clear: false,
            });
            // Smooth out the drawing a little bit to make it look nicer
            // this connects the previous drawn point to the current one
            // using a line
            if (this.lastDrawnPoint) {
                this.line.clear().moveTo(this.lastDrawnPoint!.x, this.lastDrawnPoint!.y).lineTo(x, y).stroke({ width: 100, color: 0xffffff });
                this.app.renderer.render({
                    container: this.line,
                    target: this.renderTexture,
                    clear: false,
                });
            }
            this.lastDrawnPoint = this.lastDrawnPoint || new Point();
            this.lastDrawnPoint!.set(x, y);
        }
    }

    private pointerDown_(event: FederatedPointerEvent): void {
        this.dragging = true;
        this.pointerMove_(event);
    }

    private pointerUp_(): void {
        this.dragging = false;
        this.lastDrawnPoint = null;
    }
}
