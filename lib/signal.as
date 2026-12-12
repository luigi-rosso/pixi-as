export class SignalConnection {
    enabled: bool = true;

    disconnect(): bool {
        return false;
    }
}

class SignalLink<F> extends SignalConnection {
    callback: F;
    order: f64;
    owner: SignalBase<F>?;

    constructor(callback: F, order: f64, owner: SignalBase<F>) {
        super();
        this.callback = callback;
        this.order = order;
        this.owner = owner;
    }

    get live(): bool {
        return this.enabled && this.owner != null;
    }

    override disconnect(): bool {
        let owner = this.owner;
        return owner != null && owner.unlink(this);
    }
}

// typed-signals' Signal without its emit, which each arity adds below.
class SignalBase<F> {
    protected links: Array<SignalLink<F>> = [];

    // Handlers run by rising order, and in the order connected within one.
    connect(callback: F, order: f64 = 0): SignalConnection {
        let link = new SignalLink<F>(callback, order, this);
        let at = this.links.length;
        while (at > 0 && this.links[at - 1].order > order) at--;
        this.links.push(link);
        for (let i = this.links.length - 1; i > at; i--) this.links[i] = this.links[i - 1];
        this.links[at] = link;
        return link;
    }

    disconnect(callback: F): bool {
        for (let i = 0; i < this.links.length; i++) {
            if (this.links[i].callback == callback) return this.unlink(this.links[i]);
        }
        return false;
    }

    disconnectAll(): void {
        for (let i = 0; i < this.links.length; i++) this.links[i].owner = null;
        this.links = [];
    }

    getConnectionsCount(): f64 {
        return this.links.length;
    }

    hasConnections(): bool {
        return this.links.length > 0;
    }

    unlink(link: SignalLink<F>): bool {
        let index = this.links.indexOf(link);
        if (index < 0) return false;
        this.links.splice(index, 1);
        link.owner = null;
        return true;
    }

    // A handler connected during an emit waits for the next one.
    protected each(call: (callback: F) => void): void {
        let links = this.links.slice(0);
        for (let i = 0; i < links.length; i++) {
            if (links[i].live) call(links[i].callback);
        }
    }
}

export class Signal0 extends SignalBase<() => void> {
    emit(): void {
        this.each((callback) => callback());
    }
}

export class Signal1<A> extends SignalBase<(a: A) => void> {
    emit(a: A): void {
        this.each((callback) => callback(a));
    }
}

export class Signal2<A, B> extends SignalBase<(a: A, b: B) => void> {
    emit(a: A, b: B): void {
        this.each((callback) => callback(a, b));
    }
}

export class Signal3<A, B, C> extends SignalBase<(a: A, b: B, c: C) => void> {
    emit(a: A, b: B, c: C): void {
        this.each((callback) => callback(a, b, c));
    }
}
