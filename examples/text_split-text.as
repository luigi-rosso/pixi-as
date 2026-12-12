// description: This example demonstrates SplitText with style reactivity and character-level animation.
import { Application, Container, document, gsap, PixiMain, SplitText, window } from '../lib/pixi';

export class Main extends PixiMain {
    private splitText!: SplitText;

    override async main(): Promise<void> {
        const app = new Application();

        await app.init({ background: 0x1a1a2e, resizeTo: window, antialias: true });
        document.body.appendChild(app.canvas);

        const scene = new Container();
        scene.position.set(app.screen.width / 2, app.screen.height / 2);
        app.stage.addChild(scene);

        this.splitText = new SplitText({
            text: 'PixiJS SplitText',
            style: {
                fontFamily: 'Arial',
                fontSize: 64,
                fontWeight: 'bold',
                fill: 0xffffff,
            },
        });

        this.splitText.x = -this.splitText.width / 2;
        this.splitText.y = -this.splitText.height / 2;
        scene.addChild(this.splitText);

        this.playAnimation();
    }

    // Animate each character with a wave effect
    private playAnimation(): void {
        gsap.fromTo(this.splitText.chars, {
                y: 0,
                rotation: 0,
                alpha: 0,
                scale: 0,
            }, {
                y: 0,
                rotation: Math.PI * 2,
                alpha: 1,
                scale: 1,
                duration: 0.8,
                ease: 'back.out(1.7)',
                stagger: 0.05,
                onComplete: (): void => {
                    // After the intro, run a continuous wave
                    gsap.to(this.splitText.chars, {
                        y: -20,
                        duration: 0.4,
                        ease: 'sine.inOut',
                        stagger: 0.08,
                        staggerRepeat: -1,
                        staggerYoyo: true,
                    });
                },
            });
    }
}
