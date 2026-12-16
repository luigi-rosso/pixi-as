import { Gradient, GradientStop } from "rive/paint";
import { Vector } from "rive/vector";
import { colorOf, toRiveColor } from "./color";
import { Bounds, Point } from "./math";
import { Runtime } from "./runtime";

export class ColorStop {
    offset: f64 = 0;
    color: f64 = 0xffffff;
    alpha: f64 = 1;
}

export class FillGradientOptions {
    type: string = "linear";
    start: Point? = null;
    end: Point? = null;
    center: Point? = null;
    innerRadius: f64 = 0;
    outerCenter: Point? = null;
    outerRadius: f64 = 0.5;
    colorStops: Array<ColorStop> = [];
    // local measures in the filled shape's bounds, 0 to 1; global in pixels.
    textureSpace: string = "local";
    // A radial gradient's squash and turn, which are not drawn here.
    scale: f64 = NaN;
    rotation: f64 = NaN;
}

export class FillGradient {
    type: string = "linear";
    start: Point = new Point(0, 0);
    end: Point = new Point(0, 1);
    center: Point = new Point(0.5, 0.5);
    innerRadius: f64 = 0;
    outerRadius: f64 = 0.5;
    colorStops: Array<ColorStop> = [];
    textureSpace: string = "local";

    // A gradient holds no texture here, so there is nothing to free.
    destroy(): void {}

    constructor(options: FillGradientOptions? = null) {
        if (options == null) return;
        this.type = options.type;
        if (options.start != null) this.start.copyFrom(options.start!);
        if (options.end != null) this.end.copyFrom(options.end!);
        if (options.outerCenter != null) this.center.copyFrom(options.outerCenter!);
        else if (options.center != null) this.center.copyFrom(options.center!);
        this.innerRadius = options.innerRadius;
        this.outerRadius = options.outerRadius;
        this.colorStops = options.colorStops;
        this.textureSpace = options.textureSpace;
        if ((!isNaN(options.scale) && options.scale != 1) || (!isNaN(options.rotation) && options.rotation != 0)) {
            Runtime.unsupported("a radial gradient's scale and rotation");
        }
    }

    addColorStop<T>(offset: f64, color: T): FillGradient {
        this.colorStops.push({ offset, color: colorOf<T>(color) });
        return this;
    }

    build(bounds: Bounds): Gradient {
        let local = this.textureSpace == "local";
        let x = local ? bounds.x : 0;
        let y = local ? bounds.y : 0;
        let w = local ? bounds.width : 1;
        let h = local ? bounds.height : 1;
        let sorted = this.colorStops.slice(0);
        sorted.sort((a, b) => <i32>Math.sign(a.offset - b.offset));
        // Rive's radial gradient starts at its centre, so an inner radius
        // moves the stops outward instead.
        let radial = this.type == "radial";
        let inner = radial && this.outerRadius > 0 ? Math.min(1, this.innerRadius / this.outerRadius) : 0;
        let stops: Array<GradientStop> = [];
        for (let i = 0; i < sorted.length; i++) {
            let offset = inner + sorted[i].offset * (1 - inner);
            stops.push(GradientStop(<f32>offset, toRiveColor(sorted[i].color, sorted[i].alpha)));
        }
        if (radial) {
            return Gradient.radial(
                Vector.xy(<f32>(x + this.center.x * w), <f32>(y + this.center.y * h)),
                <f32>(this.outerRadius * Math.max(w, h)), stops);
        }
        return Gradient.linear(
            Vector.xy(<f32>(x + this.start.x * w), <f32>(y + this.start.y * h)),
            Vector.xy(<f32>(x + this.end.x * w), <f32>(y + this.end.y * h)), stops);
    }
}
