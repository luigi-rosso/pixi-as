import { formatNumber } from "rive/format";

// A number as JavaScript prints it, so 3 reads "3" where toString gives "3.0".
export function str(value: f64): string {
    if (isNaN(value)) return "NaN";
    if (value == Infinity) return "Infinity";
    if (value == -Infinity) return "-Infinity";
    return formatNumber(value);
}
