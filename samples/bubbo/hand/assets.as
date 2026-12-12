import { Assets } from './lib/pixi';
import { manifest } from './manifest';

// Assets ship in the Rive file, so the game's URL resolver is gone and every bundle is waited for up front.
export async function initAssets(): Promise<void> {
    await Assets.init({ manifest });
    for (const bundle of manifest.bundles) await Assets.loadBundle(bundle.name);
}

export function isBundleLoaded(bundle: string): bool {
    for (const item of manifest.bundles) {
        if (item.name != bundle) continue;
        for (const asset of item.assets) {
            if (!Assets.get(asset.alias).source.loaded) return false;
        }
        return true;
    }
    return false;
}

export function areBundlesLoaded(bundles: Array<string>): bool {
    for (const name of bundles) {
        if (!isBundleLoaded(name)) return false;
    }
    return true;
}
