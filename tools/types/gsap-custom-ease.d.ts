// GSAP's CustomEase as lib/gsap.as carries it: an ease goes by its name.
export class CustomEase {
  static create(id: string, data: string): string;
  static get(id: string): string;
}
export default CustomEase;
