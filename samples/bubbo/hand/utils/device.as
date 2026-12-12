class Device {
    // A Rive script cannot ask what it runs on.
    isMobileDevice(): bool {
        return false;
    }
}

export const device = new Device();
