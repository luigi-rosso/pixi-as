export class StorageData {
    muted: bool = false;
    highscore: f64 = 0;
}

// Kept for the session only: a Rive script has no localStorage.
class Storage {
    private data: StorageData = new StorageData();

    readyStorage(): void {}

    getStorage(): StorageData {
        return this.data;
    }

    setStorage(data: StorageData): void {
        this.data = data;
    }
}

export const storage = new Storage();
