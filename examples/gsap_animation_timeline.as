// description: This example demonstrates how to create a sequenced GSAP animation timeline with PixiJS, animating multiple boxes in a coordinated manner.
import { Application, Container, document, DropShadowFilter, Graphics, gsap, PixiMain, window } from '../lib/pixi';

export class Main extends PixiMain {
    override async main(): Promise<void> {
        // Create a new application
        const app = new Application();

        // Initialize the application
        await app.init({ background: 0x1099bb, resizeTo: window, antialias: true });

        // Append the application canvas to the document body
        document.body.appendChild(app.canvas);

        // create 4 boxes in a row
        const boxes: Array<Graphics> = [];
        const wrapper = new Container();
        const size: f64 = 75;

        for (let i = 0; i < 3; i++) {
            const box = new Graphics()
                .roundRect(-size / 2, -size / 2, size, size, 8)
                .fill(0xed427c)
                .stroke({ color: 0xffffff, width: 4 });

            box.filters = [
                new DropShadowFilter({
                    color: 0x000000,
                    alpha: 0.25,
                    blur: 4,
                    offset: { x: 0, y: 10 },
                }),
            ];

            box.y = i * 120;

            boxes.push(box);
            wrapper.addChild(box);
        }

        wrapper.x = (app.screen.width / 2) - (wrapper.width / 2) + (size / 2);
        wrapper.y = (app.screen.height / 2) - (wrapper.height / 2) + (size / 2);

        app.stage.addChild(wrapper);

        const tl = gsap.timeline({ delay: 2, repeat: -1, yoyo: true, repeatDelay: 1 });

        // sequenced one-after-the-other
        tl.to(boxes[0], { duration: 2, angle: -360 })
            .to(boxes[1], { duration: 1, x: -100, ease: 'elastic.out' })
            .to(boxes[2], { duration: 2, angle: 360, x: 100, ease: 'expo.out' });
    }
}
