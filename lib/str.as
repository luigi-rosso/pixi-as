import { formatNumber } from "rive/format";

// A number as JavaScript prints it, so 3 reads "3" where toString gives "3.0".
export function str(value: f64): string {
    if (isNaN(value)) return "NaN";
    if (value == Infinity) return "Infinity";
    if (value == -Infinity) return "-Infinity";
    return formatNumber(value);
}

// A whole number with a comma between its thousands, as the en-US locale prints it.
export function toLocaleString(value: f64): string {
    let digits = str(Math.abs(Math.round(value)));
    let out = "";
    for (let i = 0; i < digits.length; i++) {
        if (i > 0 && (digits.length - i) % 3 == 0) out += ",";
        out += digits.charAt(i);
    }
    return value < 0 ? "-" + out : out;
}
