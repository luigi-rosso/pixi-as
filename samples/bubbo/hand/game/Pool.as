import { Class, Constructed } from '../lib/pixi';

// Spare objects by class name: AnimaScript has no map from a class to anything.
class PoolManager {
    private readonly spare: Map<string, Array<Constructed>> = new Map<string, Array<Constructed>>();

    public get<T extends Constructed>(type: Class<T>): T {
        const list = this.listOf(type.name);
        return list.length > 0 ? list.pop() as T : type.create();
    }

    public return(item: Constructed): void {
        const list = this.listOf(item.classOf().name);
        if (!list.includes(item)) list.push(item);
    }

    private listOf(name: string): Array<Constructed> {
        if (!this.spare.has(name)) this.spare.set(name, []);
        return this.spare.get(name);
    }
}

export const pool = new PoolManager();
