// What the porting tool knows of pixi-filters: the part lib/filters.as implements.
import { ColorSource, Filter, PointData } from 'pixi.js';

export interface DropShadowFilterOptions {
  offset?: PointData;
  color?: ColorSource;
  alpha?: number;
  shadowOnly?: boolean;
  blur?: number;
  quality?: number;
  kernels?: number[];
  pixelSize?: PointData;
  resolution?: number;
}

export class DropShadowFilter extends Filter {
  constructor(options?: DropShadowFilterOptions);
  offset: PointData;
  offsetX: number;
  offsetY: number;
  color: ColorSource;
  alpha: number;
  shadowOnly: boolean;
  blur: number;
  quality: number;
  kernels: number[];
  pixelSize: PointData;
}

export interface ShockwaveFilterOptions {
  center?: PointData;
  speed?: number;
  amplitude?: number;
  wavelength?: number;
  brightness?: number;
  radius?: number;
  time?: number;
}

export class ShockwaveFilter extends Filter {
  constructor(options?: ShockwaveFilterOptions);
  center: PointData;
  centerX: number;
  centerY: number;
  speed: number;
  amplitude: number;
  wavelength: number;
  brightness: number;
  radius: number;
  time: number;
}
