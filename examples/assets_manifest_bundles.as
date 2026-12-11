// description: This example demonstrates how to use asset bundles with PixiJS to manage and load groups of assets
import { Application, Assets, AssetsManifest, document, PixiMain, Sprite, window } from '../lib/pixi';

export class Main extends PixiMain {
    private app!: Application;

    override async main(): Promise<void> {
        // Create a new application
        this.app = new Application();

        this.init_();
    }

    private async init_(): Promise<void> {
        // Initialize the application
        await this.app.init({ background: 0x1099bb, resizeTo: window });

        // Append the application canvas to the document body
        document.body.appendChild(this.app.canvas);

        // Manifest example
        const manifestExample: AssetsManifest = {
            bundles: [
                {
                    name: 'load-screen',
                    assets: [
                        {
                            alias: 'flowerTop',
                            src: 'https://pixijs.com/assets/flowerTop.png',
                        },
                    ],
                },
                {
                    name: 'game-screen',
                    assets: [
                        {
                            alias: 'eggHead',
                            src: 'https://pixijs.com/assets/eggHead.png',
                        },
                    ],
                },
            ],
        };

        await Assets.init({ manifest: manifestExample });

        // Bundles can be loaded in the background too!
        Assets.backgroundLoadBundle(['load-screen', 'game-screen']);

        this.makeLoadScreen();
    }

    private async makeLoadScreen(): Promise<void> {
        // Get the assets from the load screen bundle.
        // If the bundle was already downloaded the promise resolves instantly!
        const loadScreenAssets = await Assets.loadBundle('load-screen');

        // Create a new Sprite from the resolved loaded texture
        const goNext = Sprite.from(loadScreenAssets.get('flowerTop'));

        goNext.anchor.set(0.5);
        goNext.x = this.app.screen.width / 2;
        goNext.y = this.app.screen.height / 2;
        this.app.stage.addChild(goNext);

        goNext.eventMode = 'static';
        goNext.cursor = 'pointer';

        goNext.on('pointertap', async (_event) => {
            goNext.destroy();
            this.makeGameScreen();
        });
    }

    private async makeGameScreen(): Promise<void> {
        // Wait here until you get the assets
        // If the user spends enough time in the load screen by the time they reach the game screen
        // the assets are completely loaded and the promise resolves instantly!
        const loadScreenAssets = await Assets.loadBundle('game-screen');

        // Create a new Sprite from the resolved loaded texture
        const goBack = Sprite.from(loadScreenAssets.get('eggHead'));

        goBack.anchor.set(0.5);
        goBack.x = this.app.screen.width / 2;
        goBack.y = this.app.screen.height / 2;
        this.app.stage.addChild(goBack);

        goBack.eventMode = 'static';
        goBack.cursor = 'pointer';

        goBack.on('pointertap', async (_event) => {
            goBack.destroy();
            // The user can go back and the files are already downloaded
            this.makeLoadScreen();
        });
    }
}
