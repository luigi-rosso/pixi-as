import { Class, Container, Ticker } from './lib/pixi';
import { app } from './main';

// What a screen is shown with. AnimaScript has no `any`, so each screen's data extends this.
export class ScreenData {}

export class AppScreen extends Container {
    prepare(data: ScreenData? = null): void {}
    async show(): Promise<void> {}
    async hide(): Promise<void> {}
    update(time: Ticker): void {}
    resize(w: f64, h: f64): void {}
}

class Navigation {
    public screenView: Container = new Container();
    public overlayView: Container = new Container();

    private currentScreen: AppScreen? = null;
    private currentOverlay: AppScreen? = null;
    private loadScreen: AppScreen? = null;
    private _w: f64 = 0;
    private _h: f64 = 0;
    private readonly _screenMap: Map<string, AppScreen> = new Map<string, AppScreen>();
    // Screens on stage, updated from one ticker callback since a method cannot be removed from the ticker by identity.
    private readonly _updating: Array<AppScreen> = [];
    private _ticking: bool = false;

    public init(): void {
        app.stage.addChild(this.screenView);
        app.stage.addChild(this.overlayView);
        if (this._ticking) return;
        this._ticking = true;
        app.ticker.add((time: Ticker): void => {
            for (const screen of this._updating.slice()) screen.update(time);
        });
    }

    public setLoadScreen<S extends AppScreen>(Ctor: Class<S>): void {
        this.loadScreen = this._getScreen(Ctor);
    }

    public async showOverlay<S extends AppScreen>(Ctor: Class<S>, data: ScreenData? = null): Promise<void> {
        await this._showScreen(this._getScreen(Ctor), true, data);
    }

    public async goToScreen<S extends AppScreen>(Ctor: Class<S>, data: ScreenData? = null): Promise<void> {
        await this._showScreen(this._getScreen(Ctor), false, data);
    }

    public async hideOverlay(): Promise<void> {
        const overlay = this.currentOverlay;
        if (overlay == null) return;
        await this._removeScreen(overlay);
    }

    private _getScreen<S extends AppScreen>(Ctor: Class<S>): AppScreen {
        if (!this._screenMap.has(Ctor.name)) this._screenMap.set(Ctor.name, Ctor.create());
        return this._screenMap.get(Ctor.name);
    }

    private async _addScreen(screen: AppScreen, isOverlay: bool): Promise<void> {
        (isOverlay ? this.overlayView : this.screenView).addChild(screen);
        screen.resize(this._w, this._h);
        if (!this._updating.includes(screen)) this._updating.push(screen);
        await screen.show();
    }

    private async _removeScreen(screen: AppScreen): Promise<void> {
        await screen.hide();
        const index = this._updating.indexOf(screen);
        if (index >= 0) this._updating.splice(index, 1);
        const parent = screen.parent;
        if (parent != null) parent.removeChild(screen);
    }

    private async _showScreen(screen: AppScreen, isOverlay: bool, data: ScreenData?): Promise<void> {
        const current = isOverlay ? this.currentOverlay : this.currentScreen;
        if (current != null) await this._removeScreen(current);
        if (isOverlay) this.currentOverlay = screen;
        else this.currentScreen = screen;
        screen.prepare(data);
        await this._addScreen(screen, isOverlay);
    }

    public resize(w: f64, h: f64): void {
        this._w = w;
        this._h = h;
        this.currentScreen?.resize(w, h);
        this.currentOverlay?.resize(w, h);
    }
}

export const navigation = new Navigation();
