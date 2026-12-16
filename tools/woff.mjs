// Web fonts unpacked into the TrueType or OpenType file they wrap, which is what a font asset is read as.
import zlib from 'node:zlib';

const KNOWN_TAGS = ['cmap', 'head', 'hhea', 'hmtx', 'maxp', 'name', 'OS/2', 'post', 'cvt ', 'fpgm', 'glyf', 'loca', 'prep', 'CFF ', 'VORG',
  'EBDT', 'EBLC', 'gasp', 'hdmx', 'kern', 'LTSH', 'PCLT', 'VDMX', 'vhea', 'vmtx', 'BASE', 'GDEF', 'GPOS', 'GSUB', 'EBSC', 'JSTF', 'MATH',
  'CBDT', 'CBLC', 'COLR', 'CPAL', 'SVG ', 'sbix', 'acnt', 'avar', 'bdat', 'bloc', 'bsln', 'cvar', 'fdsc', 'feat', 'fmtx', 'fvar', 'gvar',
  'hsty', 'just', 'lcar', 'mort', 'morx', 'opbd', 'prop', 'trak', 'Zapf', 'Silf', 'Glat', 'Gloc', 'Feat', 'Sill'];

class Reader {
  constructor(data, at = 0) {
    this.data = data;
    this.at = at;
  }
  u8() { return this.data[this.at++]; }
  u16() { this.at += 2; return this.data.readUInt16BE(this.at - 2); }
  i16() { this.at += 2; return this.data.readInt16BE(this.at - 2); }
  u32() { this.at += 4; return this.data.readUInt32BE(this.at - 4); }
  bytes(length) { this.at += length; return this.data.subarray(this.at - length, this.at); }
  tag() { return this.bytes(4).toString('latin1'); }
  base128() {
    let value = 0;
    for (let i = 0; i < 5; i++) {
      const byte = this.u8();
      value = value * 128 + (byte & 0x7f);
      if (!(byte & 0x80)) return value;
    }
    throw new Error('a number in the table directory runs too long');
  }
  count() {
    const code = this.u8();
    if (code === 253) return this.u16();
    if (code === 255) return this.u8() + 253;
    if (code === 254) return this.u8() + 506;
    return code;
  }
}

const padded = (length) => (length + 3) & ~3;

function checksum(data) {
  let sum = 0;
  const whole = data.length & ~3;
  for (let i = 0; i < whole; i += 4) sum = (sum + data.readUInt32BE(i)) >>> 0;
  if (whole < data.length) {
    const tail = Buffer.alloc(4);
    data.copy(tail, 0, whole);
    sum = (sum + tail.readUInt32BE(0)) >>> 0;
  }
  return sum;
}

// A font file written from its tables, with the checksums a reader may test.
function writeSfnt(flavor, tables) {
  const sorted = [...tables].sort((a, b) => (a.tag < b.tag ? -1 : 1));
  const count = sorted.length;
  const power = 2 ** Math.floor(Math.log2(count));
  const header = Buffer.alloc(12 + 16 * count);
  header.writeUInt32BE(flavor, 0);
  header.writeUInt16BE(count, 4);
  header.writeUInt16BE(power * 16, 6);
  header.writeUInt16BE(Math.log2(power), 8);
  header.writeUInt16BE(count * 16 - power * 16, 10);
  let offset = header.length;
  const parts = [header];
  let head = null;
  sorted.forEach((table, i) => {
    const data = Buffer.alloc(padded(table.data.length));
    table.data.copy(data);
    if (table.tag === 'head') {
      data.writeUInt32BE(0, 8);
      head = data;
    }
    header.write(table.tag, 12 + 16 * i, 'latin1');
    header.writeUInt32BE(checksum(data), 16 + 16 * i);
    header.writeUInt32BE(offset, 20 + 16 * i);
    header.writeUInt32BE(table.data.length, 24 + 16 * i);
    parts.push(data);
    offset += data.length;
  });
  const file = Buffer.concat(parts);
  if (head) head.writeUInt32BE((0xb1b0afba - checksum(file)) >>> 0, 8);
  return Buffer.concat(parts);
}

function fromWoff(file) {
  const reader = new Reader(file, 4);
  const flavor = reader.u32();
  reader.at = 12;
  const count = reader.u16();
  reader.at = 44;
  const tables = [];
  for (let i = 0; i < count; i++) {
    const tag = reader.tag();
    const offset = reader.u32();
    const packed = reader.u32();
    const length = reader.u32();
    reader.u32();
    const stored = file.subarray(offset, offset + packed);
    tables.push({ tag, data: packed < length ? zlib.inflateSync(stored) : Buffer.from(stored) });
  }
  return writeSfnt(flavor, tables);
}

// One step from a point to the next, packed into a flag and one to four bytes.
function readStep(flag, data) {
  const sign = (bit, value) => ((flag >> bit) & 1 ? value : -value);
  if (flag < 10) return [0, sign(0, ((flag & 14) << 7) + data.u8())];
  if (flag < 20) return [sign(0, (((flag - 10) & 14) << 7) + data.u8()), 0];
  if (flag < 84) {
    const high = flag - 20;
    const low = data.u8();
    return [sign(0, 1 + (high & 0x30) + (low >> 4)), sign(1, 1 + ((high & 0x0c) << 2) + (low & 0x0f))];
  }
  if (flag < 120) {
    const high = flag - 84;
    return [sign(0, 1 + (Math.floor(high / 12) << 8) + data.u8()), sign(1, 1 + (((high % 12) >> 2) << 8) + data.u8())];
  }
  if (flag < 124) {
    const [a, b, c] = [data.u8(), data.u8(), data.u8()];
    return [sign(0, (a << 4) + (b >> 4)), sign(1, ((b & 0x0f) << 8) + c)];
  }
  return [sign(0, data.u16()), sign(1, data.u16())];
}

// A glyph with outlines, written the way a glyf table holds one.
function simpleGlyph(ends, points, instructions, box, overlaps) {
  const flags = [];
  const xs = [];
  const ys = [];
  let last = [0, 0];
  points.forEach(([x, y, onCurve], i) => {
    let flag = (onCurve ? 1 : 0) | (i === 0 && overlaps ? 0x40 : 0);
    [[x - last[0], xs, 0x02, 0x10], [y - last[1], ys, 0x04, 0x20]].forEach(([step, out, short, same]) => {
      if (step === 0) flag |= same;
      else if (step > -256 && step < 256) {
        flag |= short | (step > 0 ? same : 0);
        out.push(Buffer.from([Math.abs(step)]));
      } else {
        const wide = Buffer.alloc(2);
        wide.writeInt16BE(step);
        out.push(wide);
      }
    });
    flags.push(flag);
    last = [x, y];
  });
  const head = Buffer.alloc(10 + 2 * ends.length + 2);
  head.writeInt16BE(ends.length, 0);
  box.forEach((value, i) => head.writeInt16BE(value, 2 + 2 * i));
  ends.forEach((end, i) => head.writeUInt16BE(end, 10 + 2 * i));
  head.writeUInt16BE(instructions.length, 10 + 2 * ends.length);
  return Buffer.concat([head, instructions, Buffer.from(flags), ...xs, ...ys]);
}

// The glyf and loca tables, which WOFF2 stores as streams of each kind of value.
function restoreGlyphs(data) {
  const header = new Reader(data);
  header.u16();
  const options = header.u16();
  const count = header.u16();
  const indexFormat = header.u16();
  const sizes = Array.from({ length: 7 }, () => header.u32());
  let at = header.at;
  const [contours, pointCounts, flags, glyphs, composites, boxes, instructions] = sizes.map((size) => {
    at += size;
    return new Reader(data, at - size);
  });
  const boxFlags = boxes.bytes(4 * Math.ceil(count / 32));
  const overlaps = options & 1 ? data.subarray(at, at + Math.ceil(count / 8)) : null;
  const bit = (bits, i) => !!(bits[i >> 3] & (0x80 >> (i & 7)));
  const written = [];
  const xMins = [];
  for (let glyph = 0; glyph < count; glyph++) {
    const kind = contours.i16();
    const explicit = bit(boxFlags, glyph);
    const box = explicit ? [boxes.i16(), boxes.i16(), boxes.i16(), boxes.i16()] : null;
    if (kind === 0) {
      written.push(Buffer.alloc(0));
      xMins.push(0);
    } else if (kind > 0) {
      const ends = [];
      let total = 0;
      for (let i = 0; i < kind; i++) {
        total += pointCounts.count();
        ends.push(total - 1);
      }
      const points = [];
      let [x, y] = [0, 0];
      for (let i = 0; i < total; i++) {
        const flag = flags.u8();
        const [dx, dy] = readStep(flag & 0x7f, glyphs);
        x += dx;
        y += dy;
        points.push([x, y, !(flag & 0x80)]);
      }
      const code = instructions.bytes(glyphs.count());
      const bounds = box ?? [Math.min(...points.map((p) => p[0])), Math.min(...points.map((p) => p[1])),
        Math.max(...points.map((p) => p[0])), Math.max(...points.map((p) => p[1]))];
      written.push(simpleGlyph(ends, points, code, bounds, overlaps && bit(overlaps, glyph)));
      xMins.push(bounds[0]);
    } else {
      const start = composites.at;
      let more = true;
      let coded = false;
      while (more) {
        const flag = composites.u16();
        composites.at += 2 + (flag & 0x0001 ? 4 : 2) + (flag & 0x0008 ? 2 : flag & 0x0040 ? 4 : flag & 0x0080 ? 8 : 0);
        more = !!(flag & 0x0020);
        coded ||= !!(flag & 0x0100);
      }
      const parts = data.subarray(start, composites.at);
      const head = Buffer.alloc(10);
      head.writeInt16BE(-1, 0);
      box.forEach((value, i) => head.writeInt16BE(value, 2 + 2 * i));
      const tail = [];
      if (coded) {
        const code = instructions.bytes(glyphs.count());
        const length = Buffer.alloc(2);
        length.writeUInt16BE(code.length);
        tail.push(length, code);
      }
      written.push(Buffer.concat([head, parts, ...tail]));
      xMins.push(box[0]);
    }
  }
  const loca = Buffer.alloc((count + 1) * (indexFormat ? 4 : 2));
  const chunks = [];
  let offset = 0;
  written.forEach((glyph, i) => {
    if (indexFormat) loca.writeUInt32BE(offset, 4 * i);
    else loca.writeUInt16BE(offset / 2, 2 * i);
    const chunk = Buffer.alloc(indexFormat ? padded(glyph.length) : (glyph.length + 1) & ~1);
    glyph.copy(chunk);
    chunks.push(chunk);
    offset += chunk.length;
  });
  if (indexFormat) loca.writeUInt32BE(offset, 4 * count);
  else loca.writeUInt16BE(offset / 2, 2 * count);
  return { glyf: Buffer.concat(chunks), loca, xMins };
}

// The hmtx table, stored without the side bearings that equal each glyph's left edge.
function restoreMetrics(data, glyphCount, metricCount, xMins) {
  const reader = new Reader(data);
  const flags = reader.u8();
  const advances = Array.from({ length: metricCount }, () => reader.u16());
  const bearings = xMins.map((xMin, i) => {
    const left = i < metricCount ? flags & 1 : flags & 2;
    return left ? xMin : reader.i16();
  });
  const out = Buffer.alloc(4 * metricCount + 2 * (glyphCount - metricCount));
  for (let i = 0; i < glyphCount; i++) {
    if (i < metricCount) {
      out.writeUInt16BE(advances[i], 4 * i);
      out.writeInt16BE(bearings[i], 4 * i + 2);
    } else {
      out.writeInt16BE(bearings[i], 4 * metricCount + 2 * (i - metricCount));
    }
  }
  return out;
}

function fromWoff2(file) {
  const reader = new Reader(file, 4);
  const flavor = reader.u32();
  if (flavor === 0x74746366) throw new Error('a font collection holds several fonts; unpack the one to use');
  reader.at = 12;
  const count = reader.u16();
  reader.at = 20;
  const packedSize = reader.u32();
  reader.at = 48;
  const entries = [];
  for (let i = 0; i < count; i++) {
    const flags = reader.u8();
    const tag = (flags & 0x3f) === 0x3f ? reader.tag() : KNOWN_TAGS[flags & 0x3f];
    const version = flags >> 6;
    const length = reader.base128();
    const changed = tag === 'glyf' || tag === 'loca' ? version === 0 : version !== 0;
    entries.push({ tag, changed, stored: changed ? reader.base128() : length });
  }
  const stream = zlib.brotliDecompressSync(file.subarray(reader.at, reader.at + packedSize));
  let at = 0;
  for (const entry of entries) {
    entry.data = stream.subarray(at, at + entry.stored);
    at += entry.stored;
  }
  const table = (tag) => entries.find((entry) => entry.tag === tag);
  const glyf = table('glyf');
  let xMins = [];
  if (glyf?.changed) {
    const restored = restoreGlyphs(glyf.data);
    glyf.data = restored.glyf;
    table('loca').data = restored.loca;
    xMins = restored.xMins;
  }
  const hmtx = table('hmtx');
  if (hmtx?.changed) {
    hmtx.data = restoreMetrics(hmtx.data, table('maxp').data.readUInt16BE(4), table('hhea').data.readUInt16BE(34), xMins);
  }
  return writeSfnt(flavor, entries);
}

// The font inside a WOFF or WOFF2 file and the extension its kind of outlines goes by, or null for any other file.
export function unpackWebFont(file) {
  const kind = file.subarray(0, 4).toString('latin1');
  if (kind !== 'wOFF' && kind !== 'wOF2') return null;
  const data = kind === 'wOFF' ? fromWoff(file) : fromWoff2(file);
  return { data, extension: data.readUInt32BE(0) === 0x4f54544f ? '.otf' : '.ttf' };
}
