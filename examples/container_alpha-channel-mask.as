// description: Demonstrates how different mask channels produce different results from the same mask texture. The mask has a red star shape and a blue circle with soft alpha edges. The 'red' channel reads the red component, revealing only the star. The 'alpha' channel reads opacity, revealing the full circular shape.
import { Application, Assets, Container, document, Graphics, PixiMain, Sprite, Text, TextStyle, Texture, window } from '../lib/pixi';

export class Main extends PixiMain {
    private photo!: Texture;
    private cardSize: f64 = 0;
    private app!: Application;

    override async main(): Promise<void> {
        this.app = new Application();

        await this.app.init({ background: 0x0e0e2c, resizeTo: window, antialias: true });
        document.body.appendChild(this.app.canvas);

        this.photo = await Assets.load('https://pixijs.com/assets/bg_grass.jpg');

        const cx: f64 = this.app.screen.width / 2;
        const cy: f64 = this.app.screen.height / 2;
        this.cardSize = Math.min(this.app.screen.width * 0.3, 280);
        const gap: f64 = 60;
        const maskR: f64 = this.cardSize * 0.48;

        // --- Mask texture: blue circle (R=0, A>0) + red star (R>0, A>0) ---
        const maskGfx = new Graphics();

        // Soft blue circle (no red, but fully opaque)
        for (let i = 24; i >= 0; i--) {
            const t: f64 = <f64>i / 24;
            const r: f64 = maskR * (0.25 + (t * 0.75));
            const a: f64 = 1 - (t * t * 0.5);

            maskGfx.circle(0, 0, r).fill({ color: 0x0055EE, alpha: a });
        }
        maskGfx.circle(0, 0, maskR * 0.25).fill({ color: 0x0077CC });

        // Red/warm star on top
        maskGfx.star(0, 0, 6, maskR * 0.75, maskR * 0.38).fill({ color: 0xDD2200 });

        const maskTexture = this.app.renderer.generateTexture({ target: maskGfx });

        // --- Layout ---
        const leftX: f64 = cx - (this.cardSize / 2) - (gap / 2);
        const rightX: f64 = cx + (this.cardSize / 2) + (gap / 2);
        const panelY: f64 = cy - 50;

        // Title
        const title = new Text({
            text: 'Alpha Channel Mask',
            style: {
                fontFamily: 'Arial, Helvetica, sans-serif',
                fontSize: 28,
                fontWeight: 'bold',
                fill: 0xFFFFFF,
                letterSpacing: 1,
            },
        });

        title.anchor.set(0.5, 1);
        title.position.set(cx, panelY - (this.cardSize / 2) - 56);
        this.app.stage.addChild(title);

        const subtitle = new Text({
            text: 'Same mask texture, different channel reads',
            style: { fontFamily: 'Arial, Helvetica, sans-serif', fontSize: 14, fill: 0xFFFFFF },
        });

        subtitle.anchor.set(0.5, 1);
        subtitle.position.set(cx, panelY - (this.cardSize / 2) - 32);
        this.app.stage.addChild(subtitle);

        // --- Left panel: channel 'red' ---
        this.createCard(leftX, panelY);
        const leftContent = this.createContent();

        leftContent.position.set(leftX, panelY);
        this.app.stage.addChild(leftContent);

        const leftMask = Sprite.from(maskTexture);

        leftMask.anchor.set(0.5);
        leftMask.position.set(leftX, panelY);
        this.app.stage.addChild(leftMask);
        leftContent.setMask({ mask: leftMask, channel: 'red' });

        // --- Right panel: channel 'alpha' ---
        this.createCard(rightX, panelY);
        const rightContent = this.createContent();

        rightContent.position.set(rightX, panelY);
        this.app.stage.addChild(rightContent);

        const rightMask = Sprite.from(maskTexture);

        rightMask.anchor.set(0.5);
        rightMask.position.set(rightX, panelY);
        this.app.stage.addChild(rightMask);
        rightContent.setMask({ mask: rightMask, channel: 'alpha' });

        // --- Labels below panels ---
        const titleStyle: TextStyle = {
            fontFamily: 'Arial, Helvetica, sans-serif',
            fontSize: 18,
            fontWeight: 'bold',
            fill: 0xFFFFFF,
            align: 'center',
        };
        const subStyle: TextStyle = {
            fontFamily: 'Arial, Helvetica, sans-serif',
            fontSize: 12,
            fill: 0xFFFFFF,
            align: 'center',
        };

        const labelY: f64 = panelY + (this.cardSize / 2) + 32;

        this.addText('channel: \'red\'', leftX, labelY, titleStyle);
        this.addText('Reads the red component', leftX, labelY + 24, subStyle);
        this.addText('Star shape only (R > 0 there)', leftX, labelY + 40, { fontFamily: subStyle.fontFamily, fontSize: subStyle.fontSize, fill: 0xFFFFFF, align: subStyle.align });

        this.addText('channel: \'alpha\'', rightX, labelY, titleStyle);
        this.addText('Reads the alpha component', rightX, labelY + 24, subStyle);
        this.addText('Full circle (A > 0 everywhere)', rightX, labelY + 40, { fontFamily: subStyle.fontFamily, fontSize: subStyle.fontSize, fill: 0xFFFFFF, align: subStyle.align });

        // --- Mask preview (centered between label columns) ---
        const previewScale: f64 = 0.28;
        const previewCx: f64 = cx;
        const previewCy: f64 = labelY + 20;

        const maskPreview = Sprite.from(maskTexture);

        maskPreview.anchor.set(0.5);
        maskPreview.scale.set(previewScale);
        maskPreview.position.set(previewCx, previewCy);
        this.app.stage.addChild(maskPreview);

        const previewBorder = new Graphics();

        previewBorder.circle(0, 0, (maskR * previewScale) + 3)
            .stroke({ color: 0x334466, alpha: 0.5, width: 1 });
        previewBorder.position.set(previewCx, previewCy);
        this.app.stage.addChild(previewBorder);

        this.addText('mask texture', previewCx, previewCy + (maskR * previewScale) + 8, {
            fontFamily: 'Arial, Helvetica, sans-serif',
            fontSize: 10,
            fill: 0xFFFFFF,
            letterSpacing: 1,
        });
    }

    // --- Scene content: photo background ---
    private createContent(): Container {
        const c = new Container();

        const bg = Sprite.from(this.photo);

        bg.width = this.cardSize;
        bg.height = this.cardSize;
        bg.anchor.set(0.5);
        c.addChild(bg);

        return c;
    }

    // --- Card panel ---
    private createCard(x: f64, y: f64): void {
        const pad: f64 = 16;
        const bg = new Graphics();

        bg.roundRect((-this.cardSize / 2) - pad, (-this.cardSize / 2) - pad, this.cardSize + (pad * 2), this.cardSize + (pad * 2), 14)
            .fill({ color: 0x16163a, alpha: 0.9 });
        bg.roundRect((-this.cardSize / 2) - pad, (-this.cardSize / 2) - pad, this.cardSize + (pad * 2), this.cardSize + (pad * 2), 14)
            .stroke({ color: 0x2a2a66, alpha: 0.6, width: 1 });
        bg.position.set(x, y);
        this.app.stage.addChild(bg);
    }

    private addText(text: string, x: f64, y: f64, style: TextStyle): Text {
        const t = new Text({ text, style });

        t.anchor.set(0.5, 0);
        t.position.set(x, y);
        this.app.stage.addChild(t);

        return t;
    }
}
