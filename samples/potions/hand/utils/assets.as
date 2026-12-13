import { Assets } from '../lib/pixi';
import { manifest } from '../manifest';

const loadedBundles: Array<string> = [];

// Assets ship in the Rive file, so there is no manifest to fetch and nothing to load in the background.
export async function initAssets(): Promise<void> {
    await Assets.init({ manifest });
    await loadBundles(['preload']);
}

export async function loadBundles(bundles: Array<string>): Promise<void> {
    for (const bundle of bundles) {
        if (loadedBundles.includes(bundle)) continue;
        await Assets.loadBundle(bundle);
        loadedBundles.push(bundle);
    }
}

export function areBundlesLoaded(bundles: Array<string>): bool {
    for (const name of bundles) {
        if (!loadedBundles.includes(name)) return false;
    }
    return true;
}
