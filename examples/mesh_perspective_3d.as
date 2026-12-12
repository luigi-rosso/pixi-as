// description: This example demonstrates how to create a perspective mesh that responds to mouse movement, simulating 3D rotation using PixiJS.
import { Application, Assets, document, PerspectiveMesh, PixiMain, Point, Texture, window } from '../lib/pixi';

export class Main extends PixiMain {
    private texture!: Texture;
    private angleX: f64 = 0;
    private angleY: f64 = 0;

    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ background: 0x1099bb, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        this.texture = await Assets.load('https://pixijs.com/assets/eggHead.png');

        const points: Array<Point> = [
            { x: 0, y: 0 },
            { x: this.texture.width, y: 0 },
            { x: this.texture.width, y: this.texture.height },
            { x: 0, y: this.texture.height },
        ];

        const outPoints = points.map((p): Point => ({ x: p.x, y: p.y }));

        const mesh = app.stage.addChild(
            new PerspectiveMesh({
                texture: this.texture,
                pivot: {
                    x: this.texture.width / 2,
                    y: this.texture.height / 2,
                },
                x: app.screen.width / 2,
                y: app.screen.height / 2,
                width: this.texture.width,
                height: this.texture.height,
            }),
        );

        mesh.scale.set(2);

        this.angleX = 0;
        this.angleY = 0;

        app.ticker.add((_ticker) => {
            this.rotate3D(points, outPoints, this.angleX, this.angleY, 300);
            mesh.setCorners(
                outPoints[0].x,
                outPoints[0].y,
                outPoints[1].x,
                outPoints[1].y,
                outPoints[2].x,
                outPoints[2].y,
                outPoints[3].x,
                outPoints[3].y,
            );
        });

        app.stage.hitArea = app.screen;
        app.stage.eventMode = 'static';
        app.stage.on('pointermove', (e) => {
            const x: f64 = e.global.x;
            const y: f64 = e.global.y;

            this.angleY = -(x - mesh.x) / 10;
            this.angleX = -(y - mesh.y) / 10;
        });
    }

    // Function to apply 3D rotation to the points
    private rotate3D(points: Array<Point>, outPoints: Array<Point>, angleX: f64, angleY: f64, perspective: f64): void {
        const radX: f64 = (angleX * Math.PI) / 180;
        const radY: f64 = (angleY * Math.PI) / 180;
        const cosX: f64 = Math.cos(radX);
        const sinX: f64 = Math.sin(radX);
        const cosY: f64 = Math.cos(radY);
        const sinY: f64 = Math.sin(radY);

        for (let i = 0; i < points.length; i++) {
            const src = points[i];
            const out = outPoints[i];
            const x: f64 = src.x - (this.texture.width / 2);
            const y: f64 = src.y - (this.texture.height / 2);
            let z: f64 = 0; // Assume initial z is 0 for this 2D plane

            // Rotate around Y axis
            const xY: f64 = (cosY * x) - (sinY * z);

            z = (sinY * x) + (cosY * z);

            // Rotate around X axis
            const yX: f64 = (cosX * y) - (sinX * z);

            z = (sinX * y) + (cosX * z);

            // Apply perspective projection
            const scale: f64 = perspective / (perspective - z);

            out.x = (xY * scale) + (this.texture.width / 2);
            out.y = (yX * scale) + (this.texture.height / 2);
        }
    }
}
