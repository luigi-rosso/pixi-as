// description: This example demonstrates the use of DisplacementFilter to create a dynamic displacement effect on moving sprites
import { Application, Assets, Container, DisplacementFilter, document, FederatedPointerEvent, PixiMain, Point, Rectangle, Sprite, Texture, window } from '../lib/pixi';

class Maggot extends Sprite {
    direction: f64 = 0;
    speed: f64 = 0;
    turnSpeed: f64 = 0;
    original!: Point;
}

export class Main extends PixiMain {
    private ring!: Sprite;
    private displacementSprite!: Sprite;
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
            'https://pixijs.com/assets/maggot.png',
            'https://pixijs.com/assets/pixi-filters/displace.png',
            'https://pixijs.com/assets/pixi-filters/ring.png',
            'https://pixijs.com/assets/bg_grass.jpg',
        ]);

        app.stage.eventMode = 'static';

        const container = new Container();

        app.stage.addChild(container);

        const padding: f64 = 100;
        const bounds = new Rectangle(-padding, -padding, app.screen.width + (padding * 2), app.screen.height + (padding * 2));
        const maggots: Array<Maggot> = [];

        for (let i = 0; i < 20; i++) {
            const maggot = new Maggot({ texture: Texture.from('https://pixijs.com/assets/maggot.png') });

            maggot.anchor.set(0.5);
            container.addChild(maggot);

            maggot.direction = Math.random() * Math.PI * 2;
            maggot.speed = 1;
            maggot.turnSpeed = Math.random() - 0.8;

            maggot.x = Math.random() * bounds.width;
            maggot.y = Math.random() * bounds.height;

            maggot.scale.set(1 + (Math.random() * 0.3));
            maggot.original = new Point();
            maggot.original.copyFrom(maggot.scale);
            maggots.push(maggot);
        }

        this.displacementSprite = Sprite.from('https://pixijs.com/assets/pixi-filters/displace.png');

        // Create a displacement filter
        const displacementFilter = new DisplacementFilter({ sprite: this.displacementSprite, scale: new Point(150, 150) });

        app.stage.addChild(this.displacementSprite);

        // Apply the filter
        container.filters = [displacementFilter];

        this.displacementSprite.anchor.set(0.5);

        this.ring = Sprite.from('https://pixijs.com/assets/pixi-filters/ring.png');

        this.ring.anchor.set(0.5);

        this.ring.visible = false;

        app.stage.addChild(this.ring);

        const bg = Sprite.from('https://pixijs.com/assets/bg_grass.jpg');

        bg.width = app.screen.width;
        bg.height = app.screen.height;

        bg.alpha = 0.4;

        container.addChild(bg);

        app.stage.on('mousemove', (event) => this.onPointerMove(event)).on('touchmove', (event) => this.onPointerMove(event));

        this.count = 0;

        // Animate the maggots
        app.ticker.add((_ticker) => {
            this.count += 0.05;

            for (let i = 0; i < maggots.length; i++) {
                const maggot = maggots[i];

                maggot.direction += maggot.turnSpeed * 0.01;
                maggot.x += Math.sin(maggot.direction) * maggot.speed;
                maggot.y += Math.cos(maggot.direction) * maggot.speed;

                maggot.rotation = -maggot.direction - (Math.PI / 2);
                maggot.scale.x = maggot.original.x + (Math.sin(this.count) * 0.2);

                // wrap the maggots around as the crawl
                if (maggot.x < bounds.x) {
                    maggot.x += bounds.width;
                } else if (maggot.x > bounds.x + bounds.width) {
                    maggot.x -= bounds.width;
                }

                if (maggot.y < bounds.y) {
                    maggot.y += bounds.height;
                } else if (maggot.y > bounds.y + bounds.height) {
                    maggot.y -= bounds.height;
                }
            }
        });
    }

    private onPointerMove(eventData: FederatedPointerEvent): void {
        this.ring.visible = true;

        this.displacementSprite.position.set(eventData.data.global.x - 25, eventData.data.global.y);
        this.ring.position.copyFrom(this.displacementSprite.position);
    }
}
