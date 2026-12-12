// What the porting tool leaves for a person in Bubbo Bubbo, as text replacements over its output.

// The game's smallest layout; Rive draws at the artboard's size, not a window's.
export const ARTBOARD = [428, 925];

export const EVERYWHERE = [
    // Storage is read by a key whose type picks the value's type; here it is a class with fields.
    ["storage.getStorageItem('muted')", "storage.getStorage().muted"],
    // `getLine` takes a row or the words 'top' and 'bottom'.
    ["getLine('bottom')", "bottomLine()"],
];

export const EDITS = {
    "ui/buttons/AudioSecondaryButton.as": [
        ["const isMuted = storage.setStorageItem('muted', !storage.getStorage().muted);", "const isMuted = !storage.getStorage().muted;\n        storage.getStorage().muted = isMuted;"],
    ],
    "ui/buttons/AudioButton.as": [
        ["storage.setStorageItem('muted', !isMuted);", "storage.getStorage().muted = !isMuted;"],
    ],
    "game/systems/ScoreSystem.as": [
        ["storage.setStorageItem('highscore', score);", "storage.getStorage().highscore = score;"],
    ],
    // A system is found by a static its class carries, which a class value does not have here.
    "game/SystemRunner.as": [
        ["Class.SYSTEM_ID", "Class.name"],
    ],
    // The game casts its stand-in bubble to a real one, which TypeScript does not check and AnimaScript does.
    "game/systems/LevelSystem.as": [
        ["const spoof = this._spoofBubble as Bubble;", "const spoof = this._spoofBubble;"],
        ["public calculateBubbleX(bubble: Bubble)", "public calculateBubbleX(bubble: SpoofBubble)"],
        ["public calculateBubbleY(bubble: Bubble)", "public calculateBubbleY(bubble: SpoofBubble)"],
        ["        // Return the first element of the array\n        if (j == 'top') return this.lines[0];\n        // Return the last element of the array\n        else if (j == 'bottom') return this.lines[this.lines.length - 1];\n\n        // Return a specific element based on the index\n        return this.lines[<i32>j];\n    }\n", "        return this.lines[<i32>j];\n    }\n\n    public bottomLine(): BubbleLine {\n        return this.lines[this.lines.length - 1];\n    }\n"],
    ],
    // Screen data is `any` in the game; here each screen's data extends one base class.
    "screens/ResultScreen.as": [
        ["import { AppScreen, navigation } from '../navigation';", "import { AppScreen, navigation, ScreenData } from '../navigation';"],
        ["export class ResultsData {", "export class ResultsData extends ScreenData {"],
        ["public prepare(data: ResultsData) {", "public prepare(base: ScreenData? = null) {\n        const data = base! as ResultsData;"],
    ],
    "screens/overlays/PauseOverlay.as": [
        ["import { AppScreen } from '../../navigation';", "import { AppScreen, ScreenData } from '../../navigation';"],
        ["class Data {", "export class PauseData extends ScreenData {"],
        ["public prepare(data: Data) {", "public prepare(base: ScreenData? = null) {\n        const data = base! as PauseData;"],
    ],
    "screens/TitleScreen.as": [
        ["import { AppScreen } from '../navigation';", "import { AppScreen, ScreenData } from '../navigation';"],
        ["public prepare() {", "public prepare(data: ScreenData? = null) {"],
    ],
    "game/Game.as": [
        ["import { ResultScreen } from '../screens/ResultScreen';", "import { ResultsData } from '../screens/ResultScreen';"],
        ["                highscore: this.stats.get('highscore'),\n            });", "                highscore: this.stats.get('highscore'),\n            } as ResultsData);"],
    ],
    // Rive has no page visibility to listen for.
    "game/systems/PauseSystem.as": [
        ["import { PauseOverlay } from '../../screens/overlays/PauseOverlay';", "import { PauseData } from '../../screens/overlays/PauseOverlay';"],
        ["            callback: (state: string): Promise<void> => this._pauseCallback(state),\n        });", "            callback: (state: string): void => { this._pauseCallback(state); },\n        } as PauseData);"],
        ["        document.addEventListener('visibilitychange', this._visibilityPauseBound);\n", ""],
        ["        document.removeEventListener('visibilitychange', this._visibilityPauseBound);\n", ""],
    ],
    // The decor list holds two unrelated classes, which get a base class; the game never says this class is a System.
    "game/systems/SpaceDecorSystem.as": [
        ["class Satellite implements Constructed {", "class Decor implements Constructed {\n    view: Container = new Container();\n    changeView(): void {}\n    update(delta: f64): void {}\n    classOf(): ClassBase {\n        return new ClassBase('Decor');\n    }\n}\n\nclass Satellite extends Decor {"],
        ["    constructor() {\n        // Create visuals\n        const satellite", "    constructor() {\n        super();\n        // Create visuals\n        const satellite"],
        ["class BubbleOrbit implements Constructed {", "class BubbleOrbit extends Decor {"],
        ["private _decor: Array<(BubbleOrbit)> = [];", "private _decor: Array<Decor> = [];"],
        ["            const type = Math.random() < 0.4 ? SatelliteClass : BubbleOrbitClass;\n\n            // Get a decor element from the pool\n            const decor = pool.get(type);", "            const decor: Decor = Math.random() < 0.4 ? (pool.get(SatelliteClass) as Decor) : (pool.get(BubbleOrbitClass) as Decor);"],
        ["export class SpaceDecorSystem implements Constructed {", "export class SpaceDecorSystem extends System implements Constructed {"],
        ["import { Game } from '../Game';", "import { Game } from '../Game';\nimport { System } from '../SystemRunner';"],
    ],
    // The game hands the pool the class where it means the toaster, which TypeScript's `any` lets through.
    "game/systems/HudSystem.as": [
        ["pool.return(PointToasterClass);", "pool.return(toaster);"],
    ],
    // Another class TypeScript takes for a screen by shape alone.
    "screens/LoadScreen.as": [
        ["export class LoadScreen extends Container implements Constructed {", "export class LoadScreen extends AppScreen implements Constructed {"],
        ["import { i18n } from '../utils/i18n';", "import { i18n } from '../utils/i18n';\nimport { AppScreen } from '../navigation';"],
    ],
    "main.as": [
        ["await Assets.loadBundle(TitleScreen.assetBundles);", ""],
    ],
};
