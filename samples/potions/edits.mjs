// What the porting tool leaves for a person in Puzzling Potions, as text replacements over its output.

// The game's smallest layout; Rive draws at the artboard's size, not a window's.
export const ARTBOARD = [428, 925];

export const EVERYWHERE = [];

export const EDITS = {
    // The game picks from a list or from an object's values; only lists are picked from here.
    "utils/random.as": [
        [`export function randomItem<T>(obj: T, random: () => f64 = (): f64 => Math.random()): T[keyof T] {
    if (Array.isArray(obj)) {
        return obj[Math.floor(random() * obj.length)];
    }

    const keys = Object.keys(obj as Dict<unknown>);
    const key = textAt(keys, Math.floor(random() * keys.length));
    return obj[key as keyof T];
}`, `export function randomItem<T>(obj: Array<T>, random: () => f64 = (): f64 => Math.random()): T {
    return obj[<i32>Math.floor(random() * obj.length)];
}`],
    ],
    // The game reaches into a tween for the function that settles its promise.
    "utils/animation.as": [
        ["if ((tween)['_prom']) (tween)['_prom']();", "tween.settle();"],
    ],
    // The specials are built from a table of classes that take arguments, which a class value cannot here.
    "match3/Match3Special.as": [
        ["const availableSpecials: Dict<Class<Match3SpecialHandler>> = new Dict<Class<Match3SpecialHandler>>().set('special-row', Match3SpecialRow).set('special-column', Match3SpecialColumn).set('special-colour', Match3SpecialColour).set('special-blast', Match3SpecialBlast);", `const availableSpecials = ['special-row', 'special-column', 'special-colour', 'special-blast'];

function makeSpecial(name: string, match3: Match3, pieceType: Match3Type): Match3SpecialHandler {
    if (name == 'special-row') return new Match3SpecialRow(match3, pieceType);
    if (name == 'special-column') return new Match3SpecialColumn(match3, pieceType);
    if (name == 'special-colour') return new Match3SpecialColour(match3, pieceType);
    return new Match3SpecialBlast(match3, pieceType);
}`],
        ["return !!availableSpecials[name];", "return availableSpecials.includes(name);"],
        ["if (!availableSpecials[name]) return;", "if (!availableSpecials.includes(name)) return;"],
        ["new availableSpecials[name](this.match3, pieceType)", "makeSpecial(name, this.match3, pieceType)"],
    ],
    // A screen's bundles are a static of its class, which a class value does not carry here.
    "utils/navigation.as": [
        ["if (ctor.assetBundles != null && !areBundlesLoaded(ctor.assetBundles)) {", "if (!areBundlesLoaded(bundlesOf(ctor.name))) {"],
        ["await loadBundles(ctor.assetBundles);", "await loadBundles(bundlesOf(ctor.name));"],
        ["class Navigation {", `function bundlesOf(screen: string): Array<string> {
    if (screen == 'LoadScreen') return ['preload'];
    if (screen == 'HomeScreen') return ['home', 'common'];
    if (screen == 'GameScreen') return ['game', 'common'];
    if (screen == 'ResultScreen') return ['result', 'common'];
    return [];
}

class Navigation {`],
    ],
    // The game reads its texts by a name made at run time.
    "screens/ResultScreen.as": [
        ["const readableMode = (i18n)[mode + 'Mode'];", "const readableMode = mode == 'easy' ? i18n.easyMode : mode == 'hard' ? i18n.hardMode : mode == 'test' ? i18n.testMode : i18n.normalMode;"],
        [`const messages = i18n as Dict<string>;
        const message = 'grade' + str(grade);
        this.message.text = messages[message];`, "this.message.text = [i18n.grade0, i18n.grade1, i18n.grade2, i18n.grade3][<i32>grade];"],
    ],
    // The library's containers already have a name.
    "match3/Match3Piece.as": [
        ["    public name: string = '';\n", ""],
    ],
    // A container's tint already reaches its children, where the game forwards it to the image.
    "ui/Cloud.as": [
        [`
    public get tint(): f64 {
        return this.image.tint;
    }

    public set tint(v: f64) {
        this.image.tint = v;
    }
`, ""],
    ],
    // The version comes from the build's configuration.
    "popups/SettingsPopup.as": [
        ["${APP_VERSION}", "0.0.1"],
    ],
    // Our storage answers the stats themselves, where the game parses them from JSON.
    "utils/userStats.as": [
        ["if (!obj.truthy()) {", "if (!obj) {"],
    ],
    "ui/TiledBackground.as": [
        ["this.sprite.tileTransform.rotation", "this.sprite.tileRotation"],
    ],
};
