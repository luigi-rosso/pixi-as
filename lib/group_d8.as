// Pixi's groupD8: the eight turns and eight mirrored turns a texture can
// be stored at, numbered as Pixi numbers them.
const UX: Array<f64> = [1, 1, 0, -1, -1, -1, 0, 1, 1, 1, 0, -1, -1, -1, 0, 1];
const UY: Array<f64> = [0, 1, 1, 1, 0, -1, -1, -1, 0, 1, 1, 1, 0, -1, -1, -1];
const VX: Array<f64> = [0, -1, -1, -1, 0, 1, 1, 1, 0, 1, 1, 1, 0, -1, -1, -1];
const VY: Array<f64> = [1, 1, 0, -1, -1, -1, 0, 1, -1, -1, 0, 1, 1, 1, 0, -1];

export class GroupD8 {
    E: f64 = 0;
    SE: f64 = 1;
    S: f64 = 2;
    SW: f64 = 3;
    W: f64 = 4;
    NW: f64 = 5;
    N: f64 = 6;
    NE: f64 = 7;
    MIRROR_VERTICAL: f64 = 8;
    MAIN_DIAGONAL: f64 = 10;
    MIRROR_HORIZONTAL: f64 = 12;
    REVERSE_DIAGONAL: f64 = 14;

    uX(rotation: f64): f64 { return UX[<i32>rotation]; }
    uY(rotation: f64): f64 { return UY[<i32>rotation]; }
    vX(rotation: f64): f64 { return VX[<i32>rotation]; }
    vY(rotation: f64): f64 { return VY[<i32>rotation]; }

    inv(rotation: f64): f64 {
        let r = <i32>rotation;
        return <f64>((r & 8) != 0 ? r & 15 : -r & 7);
    }

    // The one turn that does what `first` then `second` do.
    add(second: f64, first: f64): f64 {
        let i = <i32>second;
        let j = <i32>first;
        let ux = Math.sign(UX[i] * UX[j] + VX[i] * UY[j]);
        let uy = Math.sign(UY[i] * UX[j] + VY[i] * UY[j]);
        let vx = Math.sign(UX[i] * VX[j] + VX[i] * VY[j]);
        let vy = Math.sign(UY[i] * VX[j] + VY[i] * VY[j]);
        for (let k = 0; k < 16; k++) {
            if (UX[k] == ux && UY[k] == uy && VX[k] == vx && VY[k] == vy) return <f64>k;
        }
        return 0;
    }

    sub(second: f64, first: f64): f64 {
        return this.add(second, this.inv(first));
    }

    rotate180(rotation: f64): f64 {
        return <f64>(<i32>rotation ^ 4);
    }

    isVertical(rotation: f64): bool {
        return (<i32>rotation & 3) == 2;
    }

    byDirection(dx: f64, dy: f64): f64 {
        if (Math.abs(dx) * 2 <= Math.abs(dy)) return dy >= 0 ? this.S : this.N;
        if (Math.abs(dy) * 2 <= Math.abs(dx)) return dx > 0 ? this.E : this.W;
        if (dy > 0) return dx > 0 ? this.SE : this.SW;
        return dx > 0 ? this.NE : this.NW;
    }
}

export const groupD8 = new GroupD8();
