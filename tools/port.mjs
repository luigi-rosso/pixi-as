// Ports a PixiJS TypeScript or JavaScript source file to AnimaScript over
// the pixi-as library. It rewrites what can be rewritten mechanically and
// reports every place that needs a person or an agent.
//
// usage: node port.mjs <input.ts> <output.as> [--lib=<path to lib/pixi from the output>]

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';
import ts from 'typescript';
import { cssColor } from './colors.mjs';

const TOOLS_DIR = path.dirname(fileURLToPath(import.meta.url));
const PIXI_TYPES = path.join(TOOLS_DIR, 'node_modules/pixi.js/lib/index.d.ts');
const LIB_DIR = path.join(TOOLS_DIR, '../lib');
const SPINE_DIR = path.join(TOOLS_DIR, '../spine');
const SPINE_TYPES = path.join(SPINE_DIR, 'port/types');
const GSAP_TYPES = path.join(TOOLS_DIR, 'types/gsap.d.ts');
const GLOBAL_TYPES = path.join(TOOLS_DIR, 'types/globals.d.ts');
const FILTERS_TYPES = path.join(TOOLS_DIR, 'types/pixi-filters.d.ts');
const SOUND_TYPES = path.join(TOOLS_DIR, 'types/pixi-sound.d.ts');
const UI_TYPES = path.join(TOOLS_DIR, 'types/pixi-ui.d.ts');
const SIGNALS_TYPES = path.join(TOOLS_DIR, 'types/typed-signals.d.ts');

// Pixi type names that go by another name in the library.
const TYPE_NAMES = new Map([
  ['PointData', 'Point'],
  ['ObservablePoint', 'Point'],
  ['PointLike', 'Point'],
  ['ContainerChild', 'Container'],
  ['Renderable', 'Container'],
  ['ViewContainer', 'Container'],
  ['FederatedEvent', 'FederatedPointerEvent'],
  ['FederatedMouseEvent', 'FederatedPointerEvent'],
  ['FederatedWheelEvent', 'FederatedPointerEvent'],
  ['ColorSource', 'f64'],
  ['Renderer', 'RendererInfo'],
  ['TextStyleOptions', 'TextStyle'],
  ['TweenTarget', 'Tweenable'],
]);

// JavaScript's typed arrays, which AnimaScript has under the same names.
const TYPED_ARRAYS = new Set(['Float32Array', 'Float64Array', 'Int8Array', 'Int16Array', 'Int32Array', 'Uint8Array', 'Uint8ClampedArray',
  'Uint16Array', 'Uint32Array']);

// JavaScript's object forms of its plain values, written as types where the plain one is meant.
const BOXED = new Map([['Number', 'f64'], ['String', 'string'], ['Boolean', 'bool']]);

// Browser event types, which are all one class in the library.
const DOM_EVENTS = new Set(['Event', 'UIEvent', 'KeyboardEvent', 'MouseEvent', 'PointerEvent', 'TouchEvent', 'WheelEvent']);

// What GSAP's PixiPlugin calls a property, and whether it counts in degrees.
const PIXI_PLUGIN_NAMES = new Map([['rotation', 'angle'], ['positionX', 'x'], ['positionY', 'y']]);
const PIXI_PLUGIN_DEGREES = new Set(['skewX', 'skewY']);

let tweenFieldsCache = null;
// The names lib/gsap.as takes in a tween's vars.
function tweenFields() {
  if (tweenFieldsCache) return tweenFieldsCache;
  const text = fs.readFileSync(path.join(LIB_DIR, 'gsap.as'), 'utf8');
  const body = text.slice(text.indexOf('export class TweenVars {'));
  tweenFieldsCache = new Set([...body.slice(0, body.indexOf('\n}')).matchAll(/^ {4}(\w+)!?:/gm)].map((m) => m[1]));
  return tweenFieldsCache;
}

// Members the library types as nullable where Pixi's declarations do not.
const NULLABLE_MEMBERS = new Set(['parent', 'mask', 'hitArea']);
// Members Pixi lets a number stand in for a point.
const POINT_FIELDS = new Set(['scale', 'anchor', 'pivot', 'position', 'skew', 'origin']);
// Object shapes the library already has a class for, by their field names.
const LIBRARY_SHAPES = new Map([['texture,time', 'FrameObject']]);
// Pixi 7 names for a Graphics shape, which v8 still answers to.
const GRAPHICS_V7 = new Map([['drawCircle', 'circle'], ['drawEllipse', 'ellipse'], ['drawPolygon', 'poly'], ['drawRect', 'rect'],
  ['drawRoundedRect', 'roundRect'], ['drawStar', 'star']]);
const CONTEXT_TRANSFORMS = new Set(['scale', 'translate', 'rotate']);
// JavaScript's bitwise operators work on 32 bit integers and answer a number.
const BITWISE = new Map([
  [ts.SyntaxKind.AmpersandToken, '&'], [ts.SyntaxKind.BarToken, '|'], [ts.SyntaxKind.CaretToken, '^'],
  [ts.SyntaxKind.LessThanLessThanToken, '<<'], [ts.SyntaxKind.GreaterThanGreaterThanToken, '>>'],
  [ts.SyntaxKind.GreaterThanGreaterThanGreaterThanToken, '>>>'],
  [ts.SyntaxKind.AmpersandEqualsToken, '&='], [ts.SyntaxKind.BarEqualsToken, '|='], [ts.SyntaxKind.CaretEqualsToken, '^='],
  [ts.SyntaxKind.LessThanLessThanEqualsToken, '<<='], [ts.SyntaxKind.GreaterThanGreaterThanEqualsToken, '>>='],
  [ts.SyntaxKind.GreaterThanGreaterThanGreaterThanEqualsToken, '>>>='],
].map(([kind, text]) => [kind, { operator: text.replace(/=$/, ''), assigns: text.endsWith('='), unsigned: text.startsWith('>>>') }]));
const MISSING_FLAG = 'a missing flag reads as false here, so this cannot tell missing from false; give the flag a default';
const LISTEN_METHODS = new Set(['on', 'once', 'addListener', 'addEventListener']);
// Calls that find a listener again by its identity.
const UNLISTEN_METHODS = new Set(['off', 'removeListener', 'removeEventListener', 'remove']);
// Names the host class already uses.
const HOST_MEMBERS = new Set(['main', 'init', 'resize', 'advance', 'draw', 'begin', 'begun', 'pointerDown', 'pointerMove',
  'pointerUp', 'pointerExit', 'pointerScroll', 'keyboardEvent', 'textEvent', 'gamepadConnected', 'gamepadEvent',
  'gamepadDisconnected']);

let libExportsCache = null;
let libGenericsCache = null;

// Library classes with a static merge, which is how `{ ...defaults, ...options }` of one is written.
let libMergesCache = null;

function libMerges() {
  if (libMergesCache) return libMergesCache;
  libMergesCache = new Set();
  for (const file of fs.readdirSync(LIB_DIR)) {
    if (!file.endsWith('.as')) continue;
    let current = null;
    for (const line of fs.readFileSync(path.join(LIB_DIR, file), 'utf8').split('\n')) {
      current = line.match(/^export class (\w+)/)?.[1] ?? current;
      if (current && /^\s+static merge\(/.test(line)) libMergesCache.add(current);
    }
  }
  return libMergesCache;
}

function libGenerics() {
  if (!libGenericsCache) libExports();
  return libGenericsCache;
}

function libExports() {
  if (libExportsCache) return libExportsCache;
  const names = new Set();
  libGenericsCache = new Set();
  for (const file of fs.readdirSync(LIB_DIR)) {
    if (!file.endsWith('.as')) continue;
    const text = fs.readFileSync(path.join(LIB_DIR, file), 'utf8');
    for (const m of text.matchAll(/^export (?:abstract )?(?:class|function|const|type|interface|enum)\s+([A-Za-z_$][\w$]*)(<?)/gm)) {
      names.add(m[1]);
      if (m[2]) libGenericsCache.add(m[1]);
    }
  }
  libExportsCache = names;
  return names;
}

const projectFacts = new WeakMap();

function isAbsent(node) {
  return node.kind === ts.SyntaxKind.NullKeyword || (ts.isIdentifier(node) && node.text === 'undefined');
}

function aliased(checker, symbol) {
  return symbol && symbol.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(symbol) : symbol;
}

// A class named where a value goes, as in `pool.get(Bubble)`, or null.
function classValue(node, checker) {
  const parent = node.parent;
  if (!parent || ts.isClassLike(parent) || ts.isPropertyAccessExpression(parent) || ts.isExpressionWithTypeArguments(parent)
    || ts.isTypeReferenceNode(parent) || ts.isQualifiedName(parent) || ts.isTypeQueryNode(parent) || ts.isImportSpecifier(parent)
    || ts.isExportSpecifier(parent) || ts.isImportClause(parent) || (ts.isNewExpression(parent) && parent.expression === node)
    || (ts.isBinaryExpression(parent) && parent.operatorToken.kind === ts.SyntaxKind.InstanceOfKeyword)) return null;
  const symbol = aliased(checker, checker.getSymbolAtLocation(node));
  return symbol && symbol.flags & ts.SymbolFlags.Class && symbol.valueDeclaration ? symbol : null;
}

// Whether a written type is `any`, alone or among others.
function writesAny(type) {
  return !!type && (type.kind === ts.SyntaxKind.AnyKeyword || (ts.isUnionTypeNode(type) && type.types.some(writesAny)));
}

// An enum named where a value goes, as in `Kind[name]` or `lookup(Kind, name)`, or null.
function enumValue(node, checker) {
  const parent = node.parent;
  if (!parent || !ts.isExpression(node) || ts.isPropertyAccessExpression(parent) || ts.isTypeNode(parent) || ts.isQualifiedName(parent)
    || ts.isEnumDeclaration(parent) || ts.isImportSpecifier(parent) || ts.isExportSpecifier(parent) || ts.isTypeQueryNode(parent)) return null;
  const symbol = aliased(checker, checker.getSymbolAtLocation(node));
  return symbol && symbol.flags & ts.SymbolFlags.Enum && symbol.declarations?.some(ts.isEnumDeclaration) ? symbol : null;
}

const TEXT_POSITIONS = new Set(['charAt', 'charCodeAt', 'codePointAt', 'substring', 'substr', 'slice']);
const LIST_POSITIONS = new Set(['splice', 'slice']);
// Searches whose second argument is the place to start from.
const SEARCHES = new Set(['indexOf', 'lastIndexOf', 'includes', 'startsWith']);

// The symbol of what a constructor type makes.
function madeBy(type) {
  return type?.getConstructSignatures()[0]?.getReturnType().getSymbol() ?? null;
}

// What only the whole project can say: the interfaces its classes implement and the classes it passes as values.
function factsOf(program) {
  if (projectFacts.has(program)) return projectFacts.get(program);
  const checker = program.getTypeChecker();
  const facts = { implemented: new Set(), classValues: new Set(), enumValues: new Set(), keyed: new Set(), dataShapes: [], structural: new Map(),
    partial: new Set() };
  const visit = (node) => {
    // A named object type that holds only data, which an unnamed one of the same fields can go by.
    const members = ts.isInterfaceDeclaration(node) && !node.heritageClauses ? node.members
      : ts.isTypeAliasDeclaration(node) && ts.isTypeLiteralNode(node.type) ? node.type.members : null;
    // `type X = typeof value` names the shape of that value.
    const valueShape = ts.isTypeAliasDeclaration(node) && ts.isTypeQueryNode(node.type) && !node.typeParameters
      && checker.getTypeFromTypeNode(node.type).getSymbol()?.name === '__object';
    if (valueShape || (members?.length && !node.typeParameters
      && members.every((m) => ts.isPropertySignature(m) && m.type && !ts.isFunctionTypeNode(m.type)))) {
      facts.dataShapes.push({
        name: node.name.text, file: node.getSourceFile(),
        type: valueShape ? checker.getTypeFromTypeNode(node.type) : checker.getTypeAtLocation(node.name),
        exported: !!node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword),
      });
    }
    // A shape taken with fields left out, wherever that is.
    if (ts.isTypeReferenceNode(node) && node.typeArguments?.length === 1 && node.typeName.getText() === 'Partial') {
      facts.partial.add(checker.getTypeFromTypeNode(node.typeArguments[0]));
    }
    if (ts.isHeritageClause(node) && node.token === ts.SyntaxKind.ImplementsKeyword) {
      for (const type of node.types) facts.implemented.add(aliased(checker, checker.getSymbolAtLocation(type.expression)));
    }
    if (ts.isIdentifier(node)) {
      const named = enumValue(node, checker);
      if (named) facts.enumValues.add(named);
      const symbol = classValue(node, checker);
      if (symbol) facts.classValues.add(symbol);
      // A class handed to a slot for classes of an interface implements it without saying so.
      const made = symbol && ts.isExpression(node) ? madeBy(checker.getContextualType(node)) : null;
      if (made && made !== symbol && made.declarations?.some(ts.isInterfaceDeclaration) && !facts.structural.has(symbol)) {
        facts.implemented.add(made);
        facts.structural.set(symbol, made);
      }
    }
    // An object read by a key worked out at run time is a dictionary, wherever it is declared.
    if (ts.isElementAccessExpression(node) && !ts.isStringLiteralLike(node.argumentExpression)
      && !ts.isNumericLiteral(node.argumentExpression)) {
      const type = checker.getNonNullableType(checker.getTypeAtLocation(node.expression));
      const owner = type.getProperties()[0]?.declarations?.[0]?.parent;
      if (owner && ts.isObjectLiteralExpression(owner) && !checker.isArrayLikeType(type)) facts.keyed.add(owner);
    }
    ts.forEachChild(node, visit);
  };
  for (const file of program.getSourceFiles()) {
    if (!file.isDeclarationFile && !program.isSourceFileFromExternalLibrary(file)) visit(file);
  }
  projectFacts.set(program, facts);
  return facts;
}

export function createProgram(fileNames) {
  const options = {
    target: ts.ScriptTarget.ESNext,
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    allowJs: true,
    checkJs: true,
    strict: false,
    strictNullChecks: true,
    noImplicitAny: false,
    skipLibCheck: true,
    noEmit: true,
    lib: ['lib.esnext.d.ts', 'lib.dom.d.ts'],
    baseUrl: TOOLS_DIR,
    paths: { 'pixi.js': [PIXI_TYPES], 'pixi-filters': [FILTERS_TYPES], 'pixi-filters/*': [FILTERS_TYPES], '@pixi/sound': [SOUND_TYPES], '@pixi/ui': [UI_TYPES],
      'typed-signals': [SIGNALS_TYPES], gsap: [GSAP_TYPES], 'gsap/CustomEase': [path.join(TOOLS_DIR, 'types/gsap-custom-ease.d.ts')],
      'gsap/*': [GSAP_TYPES], '@esotericsoftware/spine-pixi-v8': [path.join(SPINE_TYPES, 'spine-pixi-v8.d.ts')],
      '@esotericsoftware/spine-core': [path.join(SPINE_TYPES, 'core/index.d.ts')] },
    typeRoots: [path.join(TOOLS_DIR, 'node_modules/@types')],
    types: [],
  };
  const host = ts.createCompilerHost(options);
  const read = host.readFile;
  // The port measures indentation in spaces, so a source indented with tabs is read with four for each.
  host.readFile = (fileName) => {
    const text = read(fileName);
    return text === undefined || fileName.includes('/node_modules/') || fileName.endsWith('.d.ts') ? text
      : text.replace(/^\t+/gm, (tabs) => '    '.repeat(tabs.length));
  };
  return ts.createProgram([...fileNames, GLOBAL_TYPES], options, host);
}

// `entry` says whether the file is the program; left out, the file's own shape decides.
export function portFile(fileName, { libPath = './lib/pixi', entry, program = createProgram([fileName]) } = {}) {
  const sf = program.getSourceFile(fileName);
  if (!sf) throw new Error(`cannot read ${fileName}`);
  return new Porter(program, sf, libPath, entry).run();
}

class Porter {
  constructor(program, sf, libPath, isEntry) {
    this.isEntry = isEntry;
    this.program = program;
    this.sf = sf;
    this.text = sf.text;
    this.checker = program.getTypeChecker();
    this.libPath = libPath;
    this.diagnostics = [];
    this.boxed = new Set();
    this.intSymbols = new Set();
    this.pixiImports = new Set();
    this.spineImports = new Set();
    this.extraPixi = new Set();
    this.unit = this.indentUnit();
    this.riveImports = new Map();
    this.otherImports = [];
    // Function declarations nested in a function, which become closures.
    this.nested = new Map();
    // Extra parameters a function needs so it fits where it is passed.
    this.padTo = new Map();
    // What the slot a function is passed to takes, for typing its parameters.
    this.slotParams = new Map();
    // Functions whose `this` became a leading parameter.
    this.selfFns = new Map();
    // The program's own functions, which become methods of the host class.
    this.methods = new Map();
    this.methodOf = new Map();
    // Variables those methods share, which become its fields.
    this.entryVars = new Set();
    this.fields = new Map();
    // Methods passed where their identity matters, kept as one function value.
    this.refs = new Map();
    this.entryFn = null;
    // Variables the source adds fields to, and the subclass that holds them.
    this.expando = new Map();
    this.dicts = new Map();
    this.usageSeen = new Set();
    // Lines an expression needs written after the statement it sits in.
    this.following = [];
    // Classes written for object shapes and added fields.
    this.generated = [];
    this.shapes = [];
    this.shapeClasses = new Map();
    this.takenNames = new Set(sf.text.match(/[A-Za-z_$][\w$]*/g) ?? []);
    // Values whose type is being derived, so a cycle ends.
    this.deriving = new Set();
    // Type aliases a generated class took the name of.
    this.namedShapes = new Set();
    this.projectShapes = new Map();
    this.importedNames = new Set();
    this.localImports = new Map();
    this.facts = factsOf(program);
    // Callbacks written out as loop bodies, where `return` moves on to the next item.
    this.loopBodies = new Set();
    // Whether each value typed `any` is a Json.
    this.jsonNodes = new Map();
    this.anyParameters = new Map();
    this.anyFields = new Map();
    // What to write for a jump to a label, after a statement a jump leaves, and around what a jump skips.
    this.labelJumps = new Map();
    this.labelExits = new Map();
    this.labelGuards = new Map();
    this.labelGuardEnds = new Set();
  }

  isOwnFile(file) {
    return !file.isDeclarationFile && !this.program.isSourceFileFromExternalLibrary(file);
  }

  // Spine is ported from its own source, so what it declares keeps its name whatever the library calls by it.
  isSpine(symbol) {
    return !!symbol?.declarations?.some((d) => d.getSourceFile().fileName.startsWith(SPINE_TYPES));
  }

  // Imports a name another file of the project exports, unless this file already has it.
  useLocal(name, file) {
    if (file === this.sf || this.importedNames.has(name)) return;
    let from = path.relative(path.dirname(this.sf.fileName), file.fileName).split(path.sep).join('/').replace(/\.(ts|tsx|js|mjs)$/, '');
    if (!from.startsWith('.')) from = `./${from}`;
    if (!this.localImports.has(from)) this.localImports.set(from, new Set());
    this.localImports.get(from).add(name);
  }

  // The name a type or parameter gives to a class written for it.
  typeHint(node) {
    for (let current = node.parent; current; current = current.parent) {
      if ((ts.isParameter(current) || ts.isPropertyDeclaration(current) || ts.isPropertySignature(current)
        || ts.isVariableDeclaration(current) || ts.isTypeAliasDeclaration(current)) && ts.isIdentifier(current.name)) {
        return current.name.text.replace(/^_+/, '');
      }
    }
    return 'item';
  }

  uniqueClassName(hint) {
    const words = /^[A-Z0-9_]+$/.test(hint) ? hint.toLowerCase().split('_') : [hint];
    const base = words.filter(Boolean).map((word) => word.charAt(0).toUpperCase() + word.slice(1)).join('');
    let name = base;
    for (let i = 0; this.takenNames.has(name) || libExports().has(name); i++) {
      name = i === 0 ? `${base}Item` : `${base}Item${i + 1}`;
    }
    this.takenNames.add(name);
    return name;
  }

  fieldLine(name, type, indent = '    ') {
    if (type === 'f64' || type === 'bool' || type === 'string' || type.endsWith('?') || type.startsWith('Array<')) {
      return `${indent}${name}: ${type} = ${this.defaultValue(type)};`;
    }
    return `${indent}${name}!: ${type};`;
  }

  // What a field starts as where its shape is `typeof` a constant: the constant's own value, when that is a plain one.
  shapeStart(property) {
    const decl = property.valueDeclaration ?? property.declarations?.[0];
    if (!decl || !ts.isPropertyAssignment(decl) || !ts.isObjectLiteralExpression(decl.parent)) return null;
    const holder = decl.parent.parent;
    if (!ts.isVariableDeclaration(holder) || holder.initializer !== decl.parent) return null;
    let init = decl.initializer;
    while (ts.isAsExpression(init) || ts.isTypeAssertionExpression(init) || ts.isParenthesizedExpression(init)) init = init.expression;
    const plain = ts.isNumericLiteral(init) || ts.isStringLiteralLike(init)
      || init.kind === ts.SyntaxKind.TrueKeyword || init.kind === ts.SyntaxKind.FalseKeyword
      || (ts.isPrefixUnaryExpression(init) && init.operator === ts.SyntaxKind.MinusToken && ts.isNumericLiteral(init.operand));
    return plain ? { text: init.getText(), holder } : null;
  }

  // A shape's field the checker has no type for takes its value's.
  shapeFieldType(property) {
    const value = property.valueDeclaration;
    return value && ts.isPropertyAssignment(value) ? this.expressionType(value.initializer, property.name) : null;
  }

  // A field left out of an object literal reads as NaN, false or null.
  optionalFieldLine(name, type, indent = '    ') {
    if (type === 'f64') return `${indent}${name}: f64 = NaN;`;
    if (type === 'bool') return `${indent}${name}: bool = false;`;
    return `${indent}${name}: ${this.nullable(type)} = null;`;
  }

  nullable(type) {
    const base = type.replace(/\?$/, '');
    return base.includes('=>') && !base.endsWith(')') ? `(${base})?` : `${base}?`;
  }

  // Button states that each hold { props, duration } are what a FancyButton animates between.
  stateAnimationsShape(type, at) {
    const states = type.getProperties();
    const isAnimation = (state) => /^(default|hover|pressed|disabled)$/.test(state.name)
      && !!this.checker.getTypeOfSymbolAtLocation(state, at).getProperty('props');
    return states.length > 0 && states.every(isAnimation) ? 'StateAnimations' : null;
  }

  // The project's own name for an object type with exactly these fields, if it has one this file can import.
  projectShape(type) {
    if (this.projectShapes.has(type)) return this.projectShapes.get(type);
    const fields = type.getProperties();
    const optional = (property) => !!(property.flags & ts.SymbolFlags.Optional);
    const found = this.facts.dataShapes.find((shape) => (shape.exported || shape.file === this.sf)
      && shape.type.getProperties().length === fields.length
      && fields.every((field) => { const other = shape.type.getProperty(field.name); return other && optional(other) === optional(field); })
      && this.checker.isTypeAssignableTo(type, shape.type) && this.checker.isTypeAssignableTo(shape.type, type)) ?? null;
    this.projectShapes.set(type, found);
    return found;
  }

  // The class standing in for an object literal's shape; `named` gives it a type alias's name.
  classForShape(type, hint, at, named = null) {
    const project = named ? null : this.projectShape(type);
    if (project) {
      this.useLocal(project.name, project.file);
      return project.name;
    }
    const known = LIBRARY_SHAPES.get(type.getProperties().map((property) => property.name).sort().join(','))
      ?? this.stateAnimationsShape(type, at);
    if (known) {
      this.usePixi(known);
      return known;
    }
    const fields = type.getProperties().map((property) => {
      const optional = !!(property.flags & ts.SymbolFlags.Optional);
      const declared = this.checker.getTypeOfSymbolAtLocation(property, at);
      const fieldType = this.typeName(optional ? this.checker.getNonNullableType(declared) : declared, at, true, property.name)
        ?? this.shapeFieldType(property);
      // Taken with fields left out, a number left out reads as missing.
      const start = named ? this.shapeStart(property)?.text ?? (fieldType === 'f64' && this.facts.partial.has(type) ? 'NaN' : null) : null;
      return { name: property.name, optional, type: fieldType, start };
    });
    if (fields.length === 0 || fields.some((field) => !field.type)) return null;
    if (!named && fields.map((field) => `${field.name}:${field.type}${field.optional ? '?' : ''}`).sort().join() === 'x:f64,y:f64') {
      this.usePixi('Point');
      return 'Point';
    }
    const key = fields.map((field) => `${field.name}${field.optional ? '?' : ''}:${field.type}`).join(';');
    if (!this.shapeClasses.has(key)) {
      const name = named?.name ?? this.uniqueClassName(hint);
      this.shapeClasses.set(key, name);
      this.shapes.push({ name, fields, exported: !!named?.exported });
    }
    return this.shapeClasses.get(key);
  }

  // A shape with every field of a smaller one extends it, so it goes wherever the smaller one does.
  shapeCode(shape) {
    const has = (other, field) => other.fields.some((f) => f.name === field.name && f.type === field.type && f.optional === field.optional
      && f.start === field.start);
    const base = this.shapes.filter((other) => other !== shape && other.fields.length < shape.fields.length
      && other.fields.every((field) => has(shape, field))).sort((a, b) => b.fields.length - a.fields.length)[0];
    const lines = shape.fields.filter((field) => !base || !has(base, field))
      .map((f) => (f.start ? `    ${f.name}: ${f.type} = ${f.start};` : f.optional ? this.optionalFieldLine(f.name, f.type) : this.fieldLine(f.name, f.type)));
    return `${shape.exported ? 'export ' : ''}class ${shape.name}${base ? ` extends ${base.name}` : ''} {\n${lines.join('\n')}\n}`;
  }

  // `type X = typeof value` names the class written for that value's shape.
  nameShapes() {
    for (const statement of this.sf.statements) {
      if (!ts.isTypeAliasDeclaration(statement) || statement.typeParameters || !ts.isTypeQueryNode(statement.type)) continue;
      const type = this.checker.getTypeFromTypeNode(statement.type);
      if (type.getSymbol()?.name !== '__object' || type.getCallSignatures().length || this.dictValue(type, statement, false)) continue;
      const exported = !!statement.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword);
      if (this.classForShape(type, statement.name.text, statement, { name: statement.name.text, exported })) {
        this.namedShapes.add(statement);
      }
    }
  }

  report(node, message, fatal = false) {
    const { line, character } = this.sf.getLineAndCharacterOfPosition(node.getStart(this.sf));
    this.diagnostics.push({ line: line + 1, column: character + 1, message, fatal });
  }

  useRive(module, name) {
    if (!this.riveImports.has(module)) this.riveImports.set(module, new Set());
    this.riveImports.get(module).add(name);
  }

  usePixi(name) {
    if (!libExports().has(name)) return false;
    if (!this.pixiImports.has(name)) this.extraPixi.add(name);
    return true;
  }

  enclosingFunction(node) {
    let current = node.parent;
    while (current && !ts.isFunctionLike(current) && !ts.isSourceFile(current)) current = current.parent;
    return current;
  }

  symbolOf(identifier) {
    let symbol = this.checker.getSymbolAtLocation(identifier);
    if (symbol && ts.isShorthandPropertyAssignment(identifier.parent)) {
      symbol = this.checker.getShorthandAssignmentValueSymbol(identifier.parent) ?? symbol;
    }
    return symbol;
  }

  isVariable(symbol) {
    const decl = symbol?.valueDeclaration;
    return !!decl && (ts.isVariableDeclaration(decl) || ts.isParameter(decl) || ts.isBindingElement(decl));
  }

  isWrite(identifier) {
    let node = identifier;
    while (ts.isParenthesizedExpression(node.parent)) node = node.parent;
    const parent = node.parent;
    if (ts.isBinaryExpression(parent) && parent.left === node) {
      const kind = parent.operatorToken.kind;
      return kind >= ts.SyntaxKind.FirstAssignment && kind <= ts.SyntaxKind.LastAssignment;
    }
    if (ts.isPrefixUnaryExpression(parent) || ts.isPostfixUnaryExpression(parent)) {
      return parent.operator === ts.SyntaxKind.PlusPlusToken || parent.operator === ts.SyntaxKind.MinusMinusToken;
    }
    return false;
  }

  loopOf(symbol) {
    const list = symbol.valueDeclaration?.parent;
    return list && ts.isVariableDeclarationList(list) && ts.isForStatement(list.parent) ? list.parent : null;
  }

  isIntegerLiteral(node) {
    return ts.isNumericLiteral(node) && /^(0[xX][0-9a-fA-F]+|\d+)$/.test(node.text);
  }

  analyze() {
    const captured = new Set();
    const written = new Set();
    const headerOnly = new Map();
    const nonIntegerWrite = new Set();
    const visit = (node) => {
      if (ts.isIdentifier(node) && !this.isDeclarationName(node)) {
        const symbol = this.symbolOf(node);
        if (symbol && this.isVariable(symbol)) {
          const declFn = this.enclosingFunction(symbol.valueDeclaration);
          const useFn = this.enclosingFunction(node);
          if (declFn !== useFn && (!ts.isSourceFile(declFn) || declFn === this.entryFn)) captured.add(symbol);
          if (this.isWrite(node)) {
            const loop = this.loopOf(symbol);
            const inHeader = loop && loop.incrementor && node.pos >= loop.incrementor.pos && node.end <= loop.incrementor.end;
            if (!inHeader) {
              written.add(symbol);
              headerOnly.set(symbol, false);
            } else if (!headerOnly.has(symbol)) {
              headerOnly.set(symbol, true);
            }
            if (!this.isIntegerWrite(node)) nonIntegerWrite.add(symbol);
          }
        }
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    for (const symbol of captured) {
      if (!written.has(symbol)) continue;
      if (this.entryVars.has(symbol)) this.fields.set(symbol, null);
      else this.boxed.add(symbol);
      const param = symbol.valueDeclaration;
      if (ts.isParameter(param) && !(param.parent.body && ts.isBlock(param.parent.body))) {
        this.report(param, `a nested function writes to the parameter '${symbol.name}'; copy it to a variable first`, true);
      }
    }
    // A loop counter that only ever steps by whole numbers stays an integer.
    const findCounters = (node) => {
      if (ts.isForStatement(node) && node.initializer && ts.isVariableDeclarationList(node.initializer)) {
        for (const decl of node.initializer.declarations) {
          const symbol = this.checker.getSymbolAtLocation(decl.name);
          if (symbol && decl.initializer && this.isIntExpression(decl.initializer) && !nonIntegerWrite.has(symbol)
            && !this.boxed.has(symbol)) {
            this.intSymbols.add(symbol);
          }
        }
      }
      ts.forEachChild(node, findCounters);
    };
    // Counters may start from other counters, so settle in source order.
    findCounters(this.sf);
  }

  isIntegerWrite(identifier) {
    let node = identifier;
    while (ts.isParenthesizedExpression(node.parent)) node = node.parent;
    const parent = node.parent;
    if (ts.isPrefixUnaryExpression(parent) || ts.isPostfixUnaryExpression(parent)) return true;
    if (ts.isBinaryExpression(parent)) {
      const kind = parent.operatorToken.kind;
      if (kind === ts.SyntaxKind.SlashEqualsToken) return false;
      return this.isIntExpression(parent.right);
    }
    return false;
  }

  // Whether an expression is a whole number in AnimaScript's typing.
  isIntExpression(node) {
    if (ts.isParenthesizedExpression(node)) return this.isIntExpression(node.expression);
    if (this.isIntegerLiteral(node)) return true;
    if (ts.isIdentifier(node)) {
      const symbol = this.symbolOf(node);
      return !!symbol && this.intSymbols.has(symbol);
    }
    if (ts.isPropertyAccessExpression(node) && node.name.text === 'length') return true;
    if (ts.isPrefixUnaryExpression(node) && node.operator === ts.SyntaxKind.MinusToken) {
      return this.isIntExpression(node.operand);
    }
    if (ts.isBinaryExpression(node)) {
      const kind = node.operatorToken.kind;
      if (kind === ts.SyntaxKind.PlusToken || kind === ts.SyntaxKind.MinusToken
        || kind === ts.SyntaxKind.AsteriskToken || kind === ts.SyntaxKind.PercentToken) {
        return this.isIntExpression(node.left) && this.isIntExpression(node.right);
      }
    }
    return false;
  }

  isDeclarationName(identifier) {
    const parent = identifier.parent;
    return (ts.isVariableDeclaration(parent) && parent.name === identifier)
      || (ts.isParameter(parent) && parent.name === identifier)
      || (ts.isFunctionDeclaration(parent) && parent.name === identifier)
      || (ts.isPropertyAccessExpression(parent) && parent.name === identifier)
      || (ts.isPropertyAssignment(parent) && parent.name === identifier)
      || (ts.isBindingElement(parent))
      || (ts.isImportSpecifier(parent))
      || (ts.isClassDeclaration(parent) && parent.name === identifier)
      || (ts.isMethodDeclaration(parent) && parent.name === identifier)
      || (ts.isPropertyDeclaration(parent) && parent.name === identifier);
  }

  typeName(type, at, register = true, hint = 'item') {
    const checker = this.checker;
    const flags = type.flags;
    if (flags & ts.TypeFlags.NumberLike) return this.enumName(type, register) ?? 'f64';
    if (flags & ts.TypeFlags.StringLike) return 'string';
    if (flags & ts.TypeFlags.BooleanLike) return 'bool';
    if (flags & (ts.TypeFlags.Void | ts.TypeFlags.Undefined)) return 'void';
    if (flags & (ts.TypeFlags.Any | ts.TypeFlags.Unknown | ts.TypeFlags.Null | ts.TypeFlags.Never)) return null;
    if (flags & ts.TypeFlags.TypeParameter) return this.primitiveConstraint(type) ?? type.symbol?.name ?? null;
    if (flags & ts.TypeFlags.IndexedAccess) {
      const constraint = checker.getBaseConstraintOfType(type);
      return constraint && constraint !== type ? this.typeName(constraint, at, register, hint) : null;
    }
    if (type.isUnion()) {
      const parts = type.types.filter((t) => !(t.flags & (ts.TypeFlags.Null | ts.TypeFlags.Undefined)));
      const nullable = parts.length !== type.types.length;
      let names = [...new Set(parts.map((t) => this.typeName(t, at, register, hint)))];
      // Code that takes a list of numbers or a typed array of them takes the list here.
      if (names.includes('Array<f64>') && names.every((name) => name === 'Array<f64>' || TYPED_ARRAYS.has(name))) names = ['Array<f64>'];
      if (names.length > 1 && !names.includes(null)) {
        const shared = this.sharedBase(parts);
        const name = shared ? this.typeName(shared, at, register, hint) : null;
        return name && nullable ? this.nullable(name) : name;
      }
      if (names.length !== 1 || names[0] === null) return null;
      // A missing number is NaN and a missing flag is false.
      if (!nullable || names[0] === 'f64' || names[0] === 'bool') return names[0];
      return this.nullable(names[0]);
    }
    if (checker.isArrayType(type)) {
      const element = this.typeName(checker.getTypeArguments(type)[0], at, register, hint.replace(/s$/, ''));
      return element ? `Array<${element}>` : null;
    }
    const signatures = type.getCallSignatures();
    if (signatures.length === 1 && !type.getProperties().length) {
      const signature = signatures[0];
      const params = signature.parameters.map((p) => {
        const name = this.typeName(checker.getTypeOfSymbolAtLocation(p, at), at, register);
        return `${p.name}: ${name ?? 'f64'}`;
      });
      const result = this.typeName(signature.getReturnType(), at, register) ?? 'void';
      return `(${params.join(', ')}) => ${result}`;
    }
    const constructs = type.getConstructSignatures();
    if (constructs.length > 0 && signatures.length === 0) {
      const made = this.typeName(constructs[0].getReturnType(), at, register);
      if (made && register) this.usePixi('Class');
      return made ? `Class<${made}>` : null;
    }
    const dict = this.dictValue(type, at, register);
    if (dict) return `Dict<${dict}>`;
    const symbol = type.aliasSymbol ?? type.getSymbol();
    if (this.isSpine(symbol)) {
      if (register) this.spineImports.add(symbol.name);
      return symbol.name;
    }
    if (symbol && DOM_EVENTS.has(symbol.name) && !symbol.declarations?.some((d) => this.isOwnFile(d.getSourceFile()))) {
      if (register) this.usePixi('DomEvent');
      return 'DomEvent';
    }
    if (symbol && (symbol.name === '__object' || symbol.name === '__type')) {
      return register && signatures.length === 0 ? this.classForShape(type, hint, at) : null;
    }
    if (symbol) {
      let name = symbol.name;
      if (name === 'Promise') {
        const inner = this.typeName(checker.getTypeArguments(type)[0], at, register) ?? 'void';
        return `Promise<${inner}>`;
      }
      const decl = symbol.declarations?.[0];
      const file = decl?.getSourceFile();
      // A name the project declares is its own, whatever the library calls by it.
      if (!file || !this.isOwnFile(file)) {
        if (TYPE_NAMES.has(name)) name = TYPE_NAMES.get(name);
        if (name === 'f64') return name;
        if (libExports().has(name)) {
          if (register) this.usePixi(name);
          return name;
        }
      }
      const signal = this.signalName(type, at, null, register);
      if (signal !== undefined) return signal;
      if (name === 'ArrayLike' && file?.isDeclarationFile) {
        const element = this.typeName(checker.getTypeArguments(type)[0], at, register, hint);
        return element ? `Array<${element}>` : null;
      }
      if (TYPED_ARRAYS.has(name) && file?.isDeclarationFile) return name;
      if (BOXED.has(name) && file?.isDeclarationFile) return BOXED.get(name);
      if ((name === 'Map' || name === 'Set') && file?.isDeclarationFile) {
        const args = checker.getTypeArguments(type).map((t) => this.typeName(t, at, register));
        return args.length > 0 && args.every(Boolean) ? `${name}<${args.join(', ')}>` : null;
      }
      if (file && this.isOwnFile(file)) {
        if (file !== this.sf) {
          if (!(ts.getCombinedModifierFlags(decl) & ts.ModifierFlags.Export)) return null;
          if (register) this.useLocal(name, file);
        }
        return name + this.typeArguments(type, symbol, at, register);
      }
    }
    return null;
  }

  // The project's own enum of numbers a value belongs to, which it stays here.
  enumName(type, register = true) {
    if (!(type.isUnion() ? type.types : [type]).every((t) => t.flags & ts.TypeFlags.EnumLike && t.flags & ts.TypeFlags.NumberLike)) return null;
    const owner = (t) => (t.symbol && t.symbol.flags & ts.SymbolFlags.EnumMember ? t.symbol.parent : t.symbol);
    const symbol = owner(type) ?? (type.isUnion() ? owner(type.types[0]) : null);
    const decl = symbol?.declarations?.find((d) => ts.isEnumDeclaration(d));
    if (!decl || !this.isOwnFile(decl.getSourceFile()) || (type.isUnion() && type.types.some((t) => owner(t) !== symbol && t.symbol !== symbol))) return null;
    if (decl.getSourceFile() !== this.sf) {
      if (!(ts.getCombinedModifierFlags(decl) & ts.ModifierFlags.Export)) return null;
      if (register) this.useLocal(symbol.name, decl.getSourceFile());
    }
    return symbol.name;
  }

  // typed-signals' Signal<(a: A, b: B) => void> is the library's Signal2<A, B>, one class per handler arity.
  // Answers undefined for any other type, and null for a signal whose handler has no port.
  signalName(type, at, written = null, register = true) {
    const symbol = type.getSymbol();
    if (symbol?.name !== 'Signal' || !symbol.declarations?.some((d) => d.getSourceFile().fileName === SIGNALS_TYPES)) return undefined;
    const signature = this.checker.getTypeArguments(type)[0]?.getCallSignatures()[0];
    const types = written && ts.isFunctionTypeNode(written)
      ? written.parameters.map((p) => (p.type && !p.dotDotDotToken ? this.emit(p.type) : null))
      : signature?.parameters.map((p) => this.typeName(this.checker.getTypeOfSymbolAtLocation(p, at), at, register)) ?? [null];
    const name = `Signal${types.length}`;
    if (types.includes(null) || !libExports().has(name)) return null;
    if (register) this.usePixi(name);
    return types.length ? `${name}<${types.join(', ')}>` : name;
  }

  // A signal written out, as a type or a `new`.
  emitSignal(node, type) {
    const signal = this.signalName(type, node, node.typeArguments?.[0]);
    if (signal === null) this.report(node, "this signal's handler has no port; give it up to three typed parameters", true);
    return signal;
  }

  // The nearest class or interface every member of a union extends.
  sharedBase(types) {
    const chain = (type) => {
      const out = [];
      for (let current = type; current && !out.includes(current); current = current.isClassOrInterface() ? this.checker.getBaseTypes(current)[0] : null) {
        out.push(current);
      }
      return out;
    };
    const chains = types.map(chain);
    return chains[0].slice(1).find((base) => chains.every((other) => other.includes(base))) ?? null;
  }

  // A type parameter held to text or to numbers is that type here.
  primitiveConstraint(type) {
    const constraint = this.checker.getBaseConstraintOfType(type);
    if (!constraint || constraint === type) return null;
    const name = this.typeName(constraint, this.sf, false);
    return name === 'string' || name === 'f64' ? name : null;
  }

  typeParameterList(node) {
    const kept = (node.typeParameters ?? []).filter((p) => !this.primitiveConstraint(this.checker.getTypeAtLocation(p.name)));
    return kept.length > 0 ? `<${kept.map((p) => this.emit(p)).join(', ')}>` : '';
  }

  typeArguments(type, symbol, at, register) {
    const count = type.target?.typeParameters?.length ?? 0;
    const given = symbol === type.aliasSymbol ? type.aliasTypeArguments ?? []
      : count ? this.checker.getTypeArguments(type).slice(0, count) : [];
    const params = symbol === type.aliasSymbol ? [] : type.target?.typeParameters ?? [];
    if (params.length > 0 && given.every((t, index) => this.checker.getDefaultFromTypeParameter(params[index]) === t)) return '';
    const names = given.map((t) => this.typeName(t, at, register));
    return names.length > 0 && names.every(Boolean) ? `<${names.join(', ')}>` : '';
  }

  dictValue(type, at, register = true) {
    if (type.isUnion() || this.checker.isArrayType(type)) return null;
    if (type.aliasSymbol?.name === 'Record' && type.aliasTypeArguments?.length === 2) {
      const value = this.typeName(type.aliasTypeArguments[1], at, register);
      if (value && register) this.usePixi('Dict');
      if (value) return value;
    }
    if (this.facts.keyed.has(type.getProperties()[0]?.declarations?.[0]?.parent)) {
      const kinds = new Set(type.getProperties().map((p) => this.typeName(this.checker.getTypeOfSymbolAtLocation(p, at), at, register)));
      const value = kinds.size === 1 ? [...kinds][0] : null;
      if (value && register) this.usePixi('Dict');
      return value;
    }
    if (type.getProperties().length) return null;
    const info = this.checker.getIndexInfoOfType(type, ts.IndexKind.String);
    if (!info) return null;
    let value = this.typeName(info.type, at, register);
    // Text or something only a browser takes is kept as the text.
    if (!value && info.type.isUnion() && info.type.types.some((t) => t.flags & ts.TypeFlags.String)) value = 'string';
    if (value && register) this.usePixi('Dict');
    return value;
  }

  dictType(node, register = true) {
    let inner = node;
    while (ts.isParenthesizedExpression(inner)) inner = inner.expression;
    if (ts.isIdentifier(inner) && enumValue(inner, this.checker)) return 'Dict<f64>';
    if (ts.isIdentifier(inner)) {
      const inferred = this.inferredDict(this.symbolOf(inner));
      if (inferred) return inferred;
    }
    const value = this.dictValue(this.checker.getNonNullableType(this.checker.getTypeAtLocation(inner)), inner, register);
    return value ? `Dict<${value}>` : null;
  }

  // A variable that starts as `{}` and is then stored into by key is a dictionary.
  inferredDict(symbol) {
    if (!symbol) return null;
    if (this.dicts.has(symbol)) return this.dicts.get(symbol);
    this.dicts.set(symbol, null);
    const decl = symbol.valueDeclaration;
    if (!decl || !ts.isVariableDeclaration(decl) || decl.type || !decl.initializer
      || !ts.isObjectLiteralExpression(decl.initializer) || decl.initializer.properties.length) return null;
    let found = null;
    const visit = (node) => {
      if (found) return;
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken
        && ts.isElementAccessExpression(node.left) && ts.isIdentifier(node.left.expression)
        && this.symbolOf(node.left.expression) === symbol) {
        found = this.expressionType(node.right);
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    if (found) {
      this.usePixi('Dict');
      this.dicts.set(symbol, `Dict<${found}>`);
    }
    return this.dicts.get(symbol);
  }

  // { a, ...options, b } of an options class the library can merge: each later part wins where it sets a field.
  emitMergedOptions(node) {
    const spreads = node.properties.filter((p) => ts.isSpreadAssignment(p));
    if (spreads.length === 0) return null;
    const classOf = (p) => {
      const type = this.checker.getNonNullableType(this.checker.getTypeAtLocation(p.expression));
      const symbol = type.aliasSymbol?.name === 'Partial' ? type.aliasTypeArguments[0].getSymbol() : type.getSymbol();
      return symbol && libMerges().has(symbol.name) && symbol.declarations?.some((d) => d.getSourceFile().isDeclarationFile) ? symbol.name : null;
    };
    const name = classOf(spreads[0]);
    if (!name || spreads.some((p) => classOf(p) !== name)) return null;
    this.usePixi(name);
    const parts = [];
    let run = [];
    for (const property of node.properties) {
      if (!ts.isSpreadAssignment(property)) {
        run.push(this.emit(property));
        continue;
      }
      if (run.length > 0 || parts.length === 0) parts.push(`{ ${run.join(', ')} }`.replace('{  }', '{}'));
      run = [];
      parts.push(this.emit(property.expression));
    }
    if (run.length > 0) parts.push(`{ ${run.join(', ')} }`);
    return parts.slice(1).reduce((merged, part) => `${name}.merge(${merged}, ${part})`, parts[0]);
  }

  emitObjectLiteral(node) {
    const own = this.dictValue(this.checker.getTypeAtLocation(node), node);
    if (own && node.properties.some((p) => ts.isSpreadAssignment(p))) return this.emitDictCopy(node, own);
    const merged = this.emitMergedOptions(node) ?? this.emitMergedLiteral(node);
    if (merged) return merged;
    let type = own ? `Dict<${own}>` : null;
    if (ts.isVariableDeclaration(node.parent) && node.parent.initializer === node && ts.isIdentifier(node.parent.name)) {
      type = this.inferredDict(this.checker.getSymbolAtLocation(node.parent.name)) ?? type;
    }
    const contextual = this.checker.getContextualType(node);
    if (!type && contextual) {
      const value = this.dictValue(this.checker.getNonNullableType(contextual), node);
      if (value) type = `Dict<${value}>`;
    }
    if (!type) return this.emitChildren(node);
    let code = `new ${type}()`;
    for (const property of node.properties) {
      if (!ts.isPropertyAssignment(property) || ts.isComputedPropertyName(property.name)) {
        this.report(property, 'this dictionary entry has no mechanical port; set it after the declaration', true);
        continue;
      }
      code += `.set('${property.name.text}', ${this.emit(property.initializer)})`;
    }
    return code;
  }

  // { ...dictionary, key: value } is a copy with more entries set.
  emitDictCopy(node, value) {
    const [first, ...rest] = node.properties;
    let code = ts.isSpreadAssignment(first) ? `${this.parenthesized(first.expression)}.copy()` : `new Dict<${value}>()`;
    for (const property of ts.isSpreadAssignment(first) ? rest : node.properties) {
      if (ts.isSpreadAssignment(property)) code += `.setAll(${this.emit(property.expression)})`;
      else if (ts.isPropertyAssignment(property) && !ts.isComputedPropertyName(property.name)) {
        code += `.set('${property.name.text}', ${this.emit(property.initializer)})`;
      } else {
        this.report(property, 'this dictionary entry has no mechanical port; set it after the declaration', true);
      }
    }
    return code;
  }

  emitTypeReference(node) {
    const name = node.typeName.getText(this.sf);
    if (name === 'Record' && node.typeArguments?.length === 2) {
      this.usePixi('Dict');
      return `Dict<${this.emit(node.typeArguments[1])}>`;
    }
    if (['Partial', 'Required', 'Readonly'].includes(name) && node.typeArguments?.length === 1) return this.emit(node.typeArguments[0]);
    if (name === 'ArrayLike' && node.typeArguments?.length === 1) return `Array<${this.emit(node.typeArguments[0])}>`;
    if (!node.typeArguments && BOXED.has(name) && !this.checker.getSymbolAtLocation(node.typeName)?.declarations?.some((d) => this.isOwnFile(d.getSourceFile()))) {
      return BOXED.get(name);
    }
    if (name === 'NodeJS.Timeout' || name === 'NodeJS.Timer') return 'f64';
    const symbol = aliased(this.checker, this.checker.getSymbolAtLocation(node.typeName));
    if (this.isSpine(symbol)) {
      this.spineImports.add(symbol.name);
      return this.emitChildren(node);
    }
    const own = symbol?.declarations?.some((d) => this.isOwnFile(d.getSourceFile()));
    if (DOM_EVENTS.has(name) && !own) {
      this.usePixi('DomEvent');
      return 'DomEvent';
    }
    if (symbol && symbol.flags & ts.SymbolFlags.TypeParameter) {
      return this.primitiveConstraint(this.checker.getTypeFromTypeNode(node)) ?? this.emitChildren(node);
    }
    if (own && symbol.declarations.some((d) => ts.isInterfaceDeclaration(d) && d.members.some((m) => ts.isConstructSignatureDeclaration(m)))) {
      return this.emitComputedType(node);
    }
    if (own && this.isDictInterface(symbol)) {
      this.usePixi('Dict');
      return `Dict<${node.typeArguments?.length === 1 ? this.emit(node.typeArguments[0]) : this.emit(symbol.declarations[0].members[0].type)}>`;
    }
    const signal = this.emitSignal(node, this.checker.getTypeFromTypeNode(node));
    if (signal) return signal;
    if (!own) {
      const short = name.split('.').pop();
      const mapped = TYPE_NAMES.get(short) ?? short;
      if (mapped === 'f64') return mapped;
      if (libExports().has(mapped) && !libGenerics().has(mapped)) {
        this.usePixi(mapped);
        return mapped;
      }
    }
    return this.emitChildren(node);
  }

  emitTypeLiteral(node) {
    if (node.members.length === 1 && ts.isIndexSignatureDeclaration(node.members[0])) {
      this.usePixi('Dict');
      return `Dict<${this.emit(node.members[0].type)}>`;
    }
    const type = this.checker.getTypeFromTypeNode(node);
    const shape = type.getCallSignatures().length ? null : this.classForShape(type, this.typeHint(node), node);
    return shape ?? this.emitChildren(node);
  }

  emitForIn(node) {
    if (!this.dictType(node.expression) && !this.isJson(node.expression)) return this.emitChildren(node);
    return `${this.slice(node.getStart(this.sf), node.initializer.getStart(this.sf))}${this.emit(node.initializer)} of `
      + `${this.emit(node.expression)}.keys()${this.slice(node.expression.end, node.statement.getStart(this.sf))}`
      + this.emit(node.statement);
  }

  emitDelete(node) {
    const target = node.expression;
    if (ts.isElementAccessExpression(target) && this.dictType(target.expression)) {
      return `${this.emit(target.expression)}.delete(${this.emit(target.argumentExpression)})`;
    }
    if (ts.isPropertyAccessExpression(target) && this.dictType(target.expression)) {
      return `${this.emit(target.expression)}.delete('${target.name.text}')`;
    }
    return this.emitChildren(node);
  }

  expressionType(node, hint = 'item') {
    let inner = node;
    while (ts.isParenthesizedExpression(inner) || ts.isAwaitExpression(inner) || ts.isAsExpression(inner)) inner = inner.expression;
    if (inner.kind === ts.SyntaxKind.ThisKeyword) {
      const self = this.selfFns.get(this.thisOwner(inner));
      if (self?.type) return self.type;
    }
    if (ts.isIdentifier(inner)) {
      const symbol = this.symbolOf(inner);
      if (this.expando.has(symbol)) return this.expando.get(symbol).name;
      if (this.fields.get(symbol)) return this.fields.get(symbol);
    }
    const known = this.typeName(this.checker.getTypeAtLocation(node), node, true, hint);
    if (known) return known;
    if (this.isJson(inner)) {
      this.usePixi('Json');
      return 'Json';
    }
    if (this.isSheetLoad(inner)) {
      this.usePixi('Spritesheet');
      return 'Spritesheet';
    }
    if (this.isGraphicsContextLoad(inner)) {
      this.usePixi('GraphicsContext');
      return 'GraphicsContext';
    }
    const source = this.loadSource(inner);
    if (source && this.isString(source)) {
      this.usePixi('Texture');
      return 'Texture';
    }
    if (this.deriving.has(inner)) return null;
    this.deriving.add(inner);
    const derived = this.derivedType(inner);
    this.deriving.delete(inner);
    return derived;
  }

  // The type of a value the checker reads as any, from what was inferred around it.
  derivedType(node) {
    if (ts.isIdentifier(node)) {
      const decl = this.symbolOf(node)?.valueDeclaration;
      if (decl && ts.isParameter(decl) && !decl.type) return this.inferParameterType(decl.parent, decl.parent.parameters.indexOf(decl));
      if (decl && ts.isVariableDeclaration(decl) && decl.initializer && ts.isArrayLiteralExpression(decl.initializer)) {
        return this.inferVariableType(decl) ?? this.inferArrayType(decl);
      }
      if (decl && ts.isVariableDeclaration(decl) && decl.initializer) return this.expressionType(decl.initializer);
      const loop = decl && ts.isVariableDeclaration(decl) ? decl.parent.parent : null;
      if (loop && ts.isForOfStatement(loop)) return this.expressionType(loop.expression)?.match(/^Array<(.*)>$/)?.[1] ?? null;
      // Declared bare, it is what the code goes on to assign it.
      if (loop && !decl.type && !ts.isForInStatement(loop)) return this.inferVariableType(decl);
    }
    if (ts.isElementAccessExpression(node)) return this.expressionType(node.expression)?.match(/^Array<(.*)>$/)?.[1] ?? null;
    if (ts.isArrayLiteralExpression(node) && node.elements.length > 0) {
      const first = node.elements[0];
      if (ts.isSpreadElement(first)) return this.expressionType(first.expression);
      const element = this.expressionType(first);
      return element ? `Array<${element}>` : null;
    }
    if (ts.isCallExpression(node)) {
      const callee = node.expression;
      if (ts.isPropertyAccessExpression(callee) && ['concat', 'slice', 'filter', 'reverse', 'sort'].includes(callee.name.text)) {
        const owner = this.expressionType(callee.expression);
        if (owner?.startsWith('Array<')) return owner;
      }
      const fn = this.checker.getResolvedSignature(node)?.declaration;
      return fn && fn.body && !fn.type && this.isOwnFile(fn.getSourceFile()) ? this.returnedType(fn) : null;
    }
    if (ts.isPropertyAccessExpression(node)) {
      const owner = this.expressionType(node.expression);
      return owner ? this.pixiMemberType(owner.replace(/\?$/, ''), node.name.text, node) : null;
    }
    return null;
  }

  pixiMemberType(className, member, at) {
    const specifier = this.sf.statements.find((s) => ts.isImportDeclaration(s) && s.moduleSpecifier.text === 'pixi.js')?.moduleSpecifier;
    const module = specifier && this.checker.getSymbolAtLocation(specifier);
    const exported = module && this.checker.getExportsOfModule(module).find((e) => e.name === className);
    if (!exported) return null;
    const symbol = exported.flags & ts.SymbolFlags.Alias ? this.checker.getAliasedSymbol(exported) : exported;
    const property = this.checker.getDeclaredTypeOfSymbol(symbol).getProperty(member);
    return property ? this.typeName(this.checker.getTypeOfSymbolAtLocation(property, at), at) : null;
  }

  returnedType(fn) {
    let found = null;
    const visit = (node) => {
      if (found || (ts.isFunctionLike(node) && node !== fn)) return;
      if (ts.isReturnStatement(node) && node.expression) {
        found = this.expressionType(node.expression) ?? (this.isNumber(node.expression) ? 'f64' : this.isBooleanish(node.expression) ? 'bool' : null);
      }
      ts.forEachChild(node, visit);
    };
    visit(fn);
    return found;
  }

  // The type a declaration should carry, read from its initializer or,
  // failing that, from what the code assigns to it.
  inferVariableType(decl) {
    const symbol = this.checker.getSymbolAtLocation(decl.name);
    if (this.expando.has(symbol)) return this.expando.get(symbol).name;
    const declared = this.checker.getTypeAtLocation(decl.name);
    let name = declared.flags & (ts.TypeFlags.Undefined | ts.TypeFlags.Null | ts.TypeFlags.Void) ? null
      : this.typeName(declared, decl, true, decl.name.text);
    if (name) return name;
    const init = decl.initializer;
    const startsNull = !init || isAbsent(init);
    if (!startsNull) {
      name = this.expressionType(init, decl.name.text);
      if (name) return name;
    }
    const candidates = [];
    const classes = [];
    const visit = (node) => {
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken
        && ts.isIdentifier(node.left) && this.symbolOf(node.left) === symbol) {
        const assigned = this.expressionType(node.right);
        if (assigned) candidates.push(assigned);
        classes.push(this.checker.getNonNullableType(this.checker.getTypeAtLocation(node.right)));
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    if (candidates.length > 0) {
      name = candidates[0];
      // A variable that is handed several classes holds the class they all extend.
      const shared = new Set(candidates).size > 1 && classes.every((type) => type.isClass()) ? this.sharedBase(classes) : null;
      if (shared) name = this.typeName(shared, decl) ?? name;
      if (startsNull && !name.endsWith('?') && name !== 'f64' && name !== 'bool') name += '?';
      return name;
    }
    return null;
  }

  slice(from, to) {
    return this.text.slice(from, to);
  }

  full(node) {
    return this.slice(node.getFullStart(), node.getStart(this.sf)) + this.emit(node);
  }

  emitChildren(node) {
    let out = '';
    let pos = node.getStart(this.sf);
    ts.forEachChild(node, (child) => {
      const start = child.getStart(this.sf);
      // A first child shares its parent's leading trivia, already written.
      if (start < pos || child.end < pos) return;
      out += this.slice(pos, start) + this.emit(child);
      pos = child.end;
    });
    return out + this.slice(pos, node.end);
  }

  emit(node) {
    let code = this.emitValue(node);
    // What a jump to a label needs written around the statements it leaves and skips.
    const exits = this.labelExits.get(node);
    if (exits) {
      const indent = this.indentOf(node);
      const listed = ts.isBlock(node.parent) || ts.isCaseOrDefaultClause(node.parent) || ts.isSourceFile(node.parent);
      code = listed ? [code, ...exits].join(`\n${indent}`) : `{ ${[code, ...exits].join(' ')} }`;
    }
    if (this.labelGuards.has(node)) code = `if (!${this.labelGuards.get(node)}) {\n${this.indentOf(node)}${code}`;
    if (this.labelGuardEnds.has(node)) code = `${code}\n${this.indentOf(node)}}`;
    return code;
  }

  // A whole number handed to a function's own type parameter is the f64 JavaScript means, where AnimaScript would infer an integer.
  emitNumber(node) {
    const call = node.parent;
    if (this.isIntegerLiteral(node) && ts.isCallExpression(call) && !call.typeArguments && call.arguments.includes(node)) {
      const fn = this.checker.getResolvedSignature(call)?.declaration;
      const type = fn?.parameters?.[call.arguments.indexOf(node)]?.type;
      if (type && ts.isTypeReferenceNode(type) && fn.typeParameters?.some((p) => p.name.text === type.typeName.getText())) {
        return `<f64>${node.getText(this.sf)}`;
      }
    }
    return node.getText(this.sf);
  }

  // AnimaScript has no labels. A jump to one sets a flag and leaves the nearest loop or switch; each statement it
  // leaves on the way out passes the flag on, and what it skips beside the labelled statement runs only without it.
  emitLabeled(node) {
    const label = node.label.text;
    const target = node.statement;
    const isLoop = ts.isIterationStatement(target, false);
    const flags = new Set();
    const leaves = (statement) => ts.isIterationStatement(statement, false) || ts.isSwitchStatement(statement);
    const exit = (statement, line) => this.labelExits.set(statement, [...new Set([...(this.labelExits.get(statement) ?? []), line])]);
    const visit = (jump) => {
      if (ts.isFunctionLike(jump)) return;
      ts.forEachChild(jump, visit);
      if (!(ts.isBreakStatement(jump) || ts.isContinueStatement(jump)) || jump.label?.text !== label) return;
      const continues = ts.isContinueStatement(jump);
      let between = [];
      for (let current = jump.parent; current !== target; current = current.parent) if (leaves(current)) between.push(current);
      // `continue` passes through a switch on its own.
      if (continues && between.every((statement) => ts.isSwitchStatement(statement))) between = [];
      if (between.length === 0 && isLoop) {
        this.labelJumps.set(jump, continues ? 'continue;' : 'break;');
        return;
      }
      const flag = `${label}${continues ? 'Continue' : 'Break'}_`;
      flags.add(flag);
      this.labelJumps.set(jump, between.length ? `{ ${flag} = true; break; }` : `${flag} = true;`);
      between.forEach((statement, index) => {
        if (index < between.length - 1) exit(statement, `if (${flag}) break;`);
        else if (isLoop) exit(statement, continues ? `if (${flag}) { ${flag} = false; continue; }` : `if (${flag}) break;`);
      });
      if (isLoop) return;
      for (let child = between.at(-1) ?? jump; child !== target; child = child.parent) {
        const rest = ts.isBlock(child.parent) ? child.parent.statements.slice(child.parent.statements.indexOf(child) + 1) : [];
        if (!rest.length) continue;
        if (this.labelGuards.has(rest[0]) || this.labelGuardEnds.has(rest.at(-1))) {
          this.report(jump, 'two jumps to a label skip the same statements; restructure by hand', true);
          continue;
        }
        this.labelGuards.set(rest[0], flag);
        this.labelGuardEnds.add(rest.at(-1));
      }
    };
    visit(target);
    const indent = this.indentOf(node);
    return [...flags].map((flag) => `let ${flag}: bool = false;\n${indent}`).join('') + this.emit(target);
  }

  emitValue(node) {
    const forwarded = this.emitForwarded(node);
    if (forwarded) return forwarded;
    const json = this.emitJson(node);
    if (json) return json;
    // JavaScript reads an optional number as false when it is missing, zero or NaN.
    if ((ts.isIdentifier(node) || ts.isPropertyAccessExpression(node)) && node.parent && this.isCondition(node)
      && !this.isDeclarationName(node) && this.isOptionalNumber(node)) {
      this.usePixi('orElse');
      const chained = /\?\./.test(node.getText(this.sf)) ? ' ?? NaN' : '';
      return `(orElse(${this.emitNode(node)}${chained}, 0) != 0)`;
    }
    if (ts.isPropertyAccessExpression(node) && this.isOperand(node) && /\?\./.test(node.getText(this.sf)) && this.isOptionalNumber(node)) {
      return `(${this.emitNode(node)} ?? ${node.name.text === 'length' ? '0' : 'NaN'})`;
    }
    if (this.filtersGaps(node)) {
      const element = this.typeName(this.checker.getTypeArguments(this.checker.getTypeAtLocation(node))[0], node);
      if (element) {
        this.usePixi('compact');
        return `compact<${element}>(${this.emitNode(node)})`;
      }
    }
    const narrowed = this.emitNarrowed(node);
    if (narrowed) return narrowed;
    const subclass = this.narrowedClass(node);
    if (subclass) return `(${this.emitNode(node)} as ${subclass})`;
    if (this.isNarrowedLocal(node)) return `${this.emitNode(node)}!`;
    const cast = this.numberAsEnum(node);
    if (cast) return `<${cast}><i32>(${this.emitNode(node)})`;
    if (this.isTextPosition(node)) return `<i32>(${this.emitNode(node)})`;
    if (this.isPointLookalike(node)) {
      this.usePixi('Point');
      const value = this.emitNode(node);
      return `new Point(${value}.x, ${value}.y)`;
    }
    return this.emitNode(node);
  }

  // Whether a value TypeScript types as `any` is one the code says is `any`: declared so, parsed from JSON, or read
  // from such a value. It is a Json here. A value that is `any` only for want of a type is not one.
  isJson(node) {
    if (!node || !ts.isExpression(node) || !(this.checker.getTypeAtLocation(node).flags & ts.TypeFlags.Any)) return false;
    return this.readsJson(node, new Set());
  }

  // An `any` that fills in a generic's type parameter, which no value read from JSON can be.
  standsForType(node) {
    const parent = node.parent;
    if (ts.isTypeParameterDeclaration(parent) || ts.isConstructorTypeNode(parent)) return true;
    return ts.isTypeReferenceNode(parent) && !['Array', 'ReadonlyArray', 'Record', 'Map'].includes(parent.typeName.getText(this.sf))
      && !this.isDictInterface(this.checker.getSymbolAtLocation(parent.typeName));
  }

  // Whether a declaration's written type is `any`. A function's `any` parameter that every call hands one type is that type,
  // and an `any` variable started from a typed value is that value.
  saysAny(decl) {
    if (!writesAny(decl?.type)) return false;
    if (ts.isVariableDeclaration(decl) && decl.initializer && !(this.checker.getTypeAtLocation(decl.initializer).flags & ts.TypeFlags.Any)) return false;
    if (ts.isPropertyDeclaration(decl)) return this.anyField(decl) === 'Json';
    return !ts.isParameter(decl) || this.anyParameter(decl) === 'Json';
  }

  // The type of a field the code types `any`: the one type every store in the project hands it, or a Json.
  anyField(decl) {
    if (this.anyFields.has(decl)) return this.anyFields.get(decl);
    this.anyFields.set(decl, 'Json');
    const symbol = this.checker.getSymbolAtLocation(decl.name);
    const handed = decl.initializer ? [this.expressionType(decl.initializer)] : [];
    const visit = (node) => {
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left)
        && this.checker.getSymbolAtLocation(node.left.name) === symbol && !isAbsent(node.right)) handed.push(this.expressionType(node.right));
      ts.forEachChild(node, visit);
    };
    for (const file of this.program.getSourceFiles()) if (this.isOwnFile(file)) visit(file);
    let type = handed.length > 0 && handed.every((name) => name && name === handed[0]) ? handed[0] : 'Json';
    if (type !== 'Json' && !decl.initializer && this.defaultValue(type) === 'null' && !type.endsWith('?')) type += '?';
    this.anyFields.set(decl, type);
    return type;
  }

  // The type of a parameter the code types `any`: the one type every call in this file hands it, or a Json.
  anyParameter(param) {
    const fn = param.parent;
    const index = fn.parameters.indexOf(param);
    if (!ts.isFunctionDeclaration(fn) && !ts.isArrowFunction(fn) && !ts.isFunctionExpression(fn)) return 'Json';
    if (this.anyParameters.has(param)) return this.anyParameters.get(param);
    this.anyParameters.set(param, 'Json');
    const handed = this.handedTypes(fn, index);
    const type = handed.length > 0 && handed.every((name) => name && name === handed[0]) ? handed[0] : 'Json';
    this.anyParameters.set(param, type);
    return type;
  }

  readsJson(node, seen) {
    if (this.jsonNodes.has(node)) return this.jsonNodes.get(node);
    if (seen.has(node)) return false;
    seen.add(node);
    const saysAny = (decl) => this.saysAny(decl);
    const any = (expression) => !!(this.checker.getTypeAtLocation(expression).flags & ts.TypeFlags.Any);
    const answer = () => {
      if (ts.isParenthesizedExpression(node) || ts.isNonNullExpression(node)) return this.readsJson(node.expression, seen);
      if (ts.isIdentifier(node)) {
        const decl = this.checker.getSymbolAtLocation(node)?.valueDeclaration;
        if (!decl || !(ts.isParameter(decl) || ts.isVariableDeclaration(decl) || ts.isPropertyDeclaration(decl))) return false;
        if (decl.type || !ts.isVariableDeclaration(decl)) return saysAny(decl);
        const loop = decl.parent.parent;
        if (ts.isForOfStatement(loop)) return this.readsJson(loop.expression, seen);
        return !!decl.initializer && !ts.isForInStatement(loop) && this.readsJson(decl.initializer, seen);
      }
      if (ts.isPropertyAccessExpression(node) || ts.isElementAccessExpression(node)) {
        if (any(node.expression)) return this.readsJson(node.expression, seen);
        if (ts.isPropertyAccessExpression(node)) return saysAny(this.checker.getSymbolAtLocation(node.name)?.valueDeclaration);
        // An item of a list the code declares as a list of `any`.
        const list = ts.isIdentifier(node.expression) ? this.checker.getSymbolAtLocation(node.expression)?.valueDeclaration : null;
        const element = list?.type && this.checker.isArrayType(this.checker.getTypeFromTypeNode(list.type))
          ? this.checker.getTypeArguments(this.checker.getTypeFromTypeNode(list.type))[0] : null;
        return !!element && !!(element.flags & ts.TypeFlags.Any);
      }
      if (ts.isCallExpression(node)) {
        if (node.expression.getText() === 'JSON.parse') return true;
        const fn = this.checker.getResolvedSignature(node)?.declaration;
        if (!fn || fn.type || !fn.body || !this.isOwnFile(fn.getSourceFile())) return saysAny(fn);
        let found = false;
        const visit = (child) => {
          if (found || (ts.isFunctionLike(child) && child !== fn)) return;
          if (ts.isReturnStatement(child) && child.expression && any(child.expression)) found = this.readsJson(child.expression, seen);
          ts.forEachChild(child, visit);
        };
        visit(fn);
        return found;
      }
      if (ts.isConditionalExpression(node)) return this.readsJson(node.whenTrue, seen) || this.readsJson(node.whenFalse, seen);
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.QuestionQuestionToken) return this.readsJson(node.left, seen);
      return false;
    };
    const found = answer();
    this.jsonNodes.set(node, found);
    return found;
  }

  // How a Json is read where a type is wanted: the name of the Json method that answers as that type.
  jsonReader(type) {
    if (!type || type.flags & (ts.TypeFlags.Any | ts.TypeFlags.Unknown)) return null;
    const bare = this.checker.getNonNullableType(type);
    const missing = bare !== type;
    const named = this.enumName(bare);
    if (named) return `<${named}><i32>`;
    if (bare.flags & ts.TypeFlags.NumberLike) return 'num';
    if (bare.flags & ts.TypeFlags.StringLike) return missing ? 'textOrNull' : 'text';
    if (bare.flags & ts.TypeFlags.BooleanLike) return 'flag';
    if (this.checker.isArrayType(bare) && this.checker.getTypeArguments(bare)[0].flags & ts.TypeFlags.Any) return 'list';
    const list = { 'Array<f64>': 'numbers', 'Array<string>': 'texts' }[this.typeName(bare, this.sf, false)];
    return list ? `${list}${missing ? 'OrNull' : ''}` : null;
  }

  // The reader a Json takes from where it stands, or null where it stays a Json.
  jsonWanted(node) {
    const parent = node.parent;
    const typeOf = (expression) => this.checker.getTypeAtLocation(expression);
    if (ts.isIfStatement(parent) || ts.isWhileStatement(parent) || ts.isDoStatement(parent) || ts.isForStatement(parent)) {
      return parent.expression === node || parent.condition === node ? 'truthy' : null;
    }
    if (ts.isConditionalExpression(parent)) return parent.condition === node ? 'truthy' : this.isJson(parent) ? this.jsonWanted(parent) : null;
    if (ts.isPrefixUnaryExpression(parent)) return parent.operator === ts.SyntaxKind.ExclamationToken ? 'truthy' : 'num';
    if (ts.isPostfixUnaryExpression(parent)) return 'num';
    if (ts.isTemplateSpan(parent)) return 'text';
    if (ts.isForOfStatement(parent)) return parent.expression === node ? 'list' : null;
    if (ts.isSwitchStatement(parent)) {
      const label = parent.caseBlock.clauses.find((clause) => ts.isCaseClause(clause))?.expression;
      return label ? this.jsonReader(typeOf(label)) : null;
    }
    if (ts.isAsExpression(parent) || ts.isTypeAssertionExpression(parent)) return this.jsonReader(this.checker.getTypeFromTypeNode(parent.type));
    if ((ts.isVariableDeclaration(parent) || ts.isPropertyDeclaration(parent) || ts.isParameter(parent)) && parent.initializer === node) {
      return parent.type ? this.jsonReader(this.checker.getTypeFromTypeNode(parent.type)) : null;
    }
    if (ts.isReturnStatement(parent)) {
      const fn = this.enclosingFunction(node);
      return fn && !ts.isSourceFile(fn) && fn.type ? this.jsonReader(this.checker.getTypeFromTypeNode(fn.type)) : null;
    }
    if (ts.isElementAccessExpression(parent)) {
      if (parent.argumentExpression !== node || this.isJson(parent.expression)) return null;
      return this.dictType(parent.expression) ? 'text' : 'num';
    }
    if ((ts.isCallExpression(parent) || ts.isNewExpression(parent)) && parent.arguments?.includes(node)) {
      return this.jsonReader(this.checker.getContextualType(node));
    }
    if (ts.isArrayLiteralExpression(parent) || ts.isPropertyAssignment(parent)) return this.jsonReader(this.checker.getContextualType(node));
    if (!ts.isBinaryExpression(parent)) return null;
    const kind = parent.operatorToken.kind;
    const other = parent.left === node ? parent.right : parent.left;
    if (kind === ts.SyntaxKind.AmpersandAmpersandToken || kind === ts.SyntaxKind.BarBarToken) return this.isCondition(node) ? 'truthy' : null;
    if (kind === ts.SyntaxKind.EqualsToken) return parent.right === node ? this.jsonReader(typeOf(parent.left)) : null;
    if (kind === ts.SyntaxKind.QuestionQuestionToken || kind === ts.SyntaxKind.InstanceOfKeyword || kind === ts.SyntaxKind.InKeyword
      || kind === ts.SyntaxKind.CommaToken) return null;
    if (kind >= ts.SyntaxKind.FirstAssignment && kind <= ts.SyntaxKind.LastAssignment) {
      return parent.right === node ? this.jsonReader(typeOf(parent.left)) ?? 'num' : null;
    }
    if (kind >= ts.SyntaxKind.EqualsEqualsToken && kind <= ts.SyntaxKind.ExclamationEqualsEqualsToken) {
      return isAbsent(other) || this.isJson(other) ? null : this.jsonReader(typeOf(other));
    }
    if (kind === ts.SyntaxKind.PlusToken && this.isString(other)) return 'text';
    return 'num';
  }

  // The Json a value is, before anything reads it as a type.
  emitJsonValue(node) {
    if (ts.isNonNullExpression(node)) return this.emit(node.expression);
    if (ts.isPropertyAccessExpression(node) && this.isJson(node.expression) && !(ts.isCallExpression(node.parent) && node.parent.expression === node)) {
      return `${this.emit(node.expression)}.get('${node.name.text}')`;
    }
    if (ts.isElementAccessExpression(node) && this.isJson(node.expression)) {
      const key = node.argumentExpression;
      const read = this.isJson(key) ? 'item' : this.isString(key) ? 'get' : 'at';
      return `${this.emit(node.expression)}.${read}(${this.emit(key)})`;
    }
    if (ts.isCallExpression(node) && node.expression.getText(this.sf) === 'JSON.parse') {
      this.usePixi('Json');
      return `Json.parse(${node.arguments.map((argument) => this.emit(argument)).join(', ')})`;
    }
    return null;
  }

  // A value going where the code says `any` goes, as a Json.
  jsonFor(node) {
    if (!ts.isExpression(node) || !node.parent || this.isJson(node) || this.checker.getTypeAtLocation(node).flags & ts.TypeFlags.Any) return null;
    const parent = node.parent;
    const saysAny = (decl) => this.saysAny(decl);
    let wanted = false;
    if ((ts.isCallExpression(parent) || ts.isNewExpression(parent)) && parent.arguments?.includes(node)) {
      const fn = this.checker.getResolvedSignature(parent)?.declaration;
      wanted = !!fn && this.isOwnFile(fn.getSourceFile()) && saysAny(fn.parameters?.[parent.arguments.indexOf(node)]);
    } else if (ts.isBinaryExpression(parent) && parent.right === node) {
      const kind = parent.operatorToken.kind;
      wanted = (kind === ts.SyntaxKind.EqualsToken || kind === ts.SyntaxKind.QuestionQuestionToken)
        && this.isJson(parent.left) && !ts.isElementAccessExpression(parent.left) && !ts.isPropertyAccessExpression(parent.left);
    } else if (ts.isVariableDeclaration(parent) && parent.initializer === node) {
      wanted = saysAny(parent);
    } else if (ts.isReturnStatement(parent)) {
      const fn = this.enclosingFunction(node);
      wanted = !!fn && !ts.isSourceFile(fn) && saysAny(fn);
    } else if (ts.isConditionalExpression(parent) && parent.condition !== node) {
      wanted = this.isJson(parent) && this.jsonWanted(parent) === null;
    }
    if (!wanted) return null;
    this.usePixi('Json');
    if (isAbsent(node)) return node.kind === ts.SyntaxKind.NullKeyword ? 'Json.NULL' : 'Json.UNDEFINED';
    return `Json.of(${this.emitNode(node)})`;
  }

  // A value the code types as `any` is a Json: a read of it goes through the Json, and it is read as the type
  // of the place it stands in.
  emitJson(node) {
    const made = this.jsonFor(node);
    if (made) return made;
    if (ts.isTypeOfExpression(node) && this.isJson(node.expression)) return `${this.emit(node.expression)}.typeOf()`;
    if (ts.isBinaryExpression(node) && (this.isJson(node.left) || this.isJson(node.right))) {
      const kind = node.operatorToken.kind;
      const strict = kind === ts.SyntaxKind.EqualsEqualsEqualsToken || kind === ts.SyntaxKind.ExclamationEqualsEqualsToken;
      const equals = kind === ts.SyntaxKind.EqualsEqualsToken || kind === ts.SyntaxKind.EqualsEqualsEqualsToken;
      if (strict || equals || kind === ts.SyntaxKind.ExclamationEqualsToken) {
        const [value, other] = this.isJson(node.left) ? [node.left, node.right] : [node.right, node.left];
        if (isAbsent(other)) {
          const test = !strict ? 'absent' : other.kind === ts.SyntaxKind.NullKeyword ? 'isNull' : 'defined';
          return `${equals === (test === 'defined') ? '!' : ''}${this.emit(value)}.${test}`;
        }
        if (this.isJson(other)) return `${equals ? '' : '!'}${this.emit(value)}.same(${this.emit(other)})`;
      }
      if (kind === ts.SyntaxKind.QuestionQuestionToken && this.isJson(node.left)) {
        const left = this.emit(node.left);
        const whole = isAbsent(node.right) ? left : `${left}.or(${this.emit(node.right)})`;
        const reader = this.jsonWanted(node);
        return reader ? this.readJson(whole, reader) : whole;
      }
    }
    // A Json that TypeScript narrowed to a plain type by a test is read as that type.
    if (ts.isIdentifier(node) && ts.isExpression(node) && node.parent && !this.isDeclarationName(node) && !this.isJson(node)
      && !ts.isTypeOfExpression(node.parent) && this.saysAny(this.checker.getSymbolAtLocation(node)?.valueDeclaration)) {
      const reader = this.jsonReader(this.checker.getTypeAtLocation(node));
      if (reader) return this.readJson(this.emitNode(node), reader);
    }
    if (!this.isJson(node) || ts.isParenthesizedExpression(node.parent) || ts.isNonNullExpression(node.parent)
      || ts.isConditionalExpression(node)) return null;
    const value = this.emitJsonValue(node) ?? this.emitNode(node);
    const reader = this.jsonWanted(node);
    return reader ? this.readJson(value, reader) : value;
  }

  readJson(value, reader) {
    return reader.startsWith('<') ? `${reader}${value}.num()` : `${value}.${reader}()`;
  }

  // The enum a plain number is handed to, which TypeScript lets pass and AnimaScript wants cast.
  numberAsEnum(node) {
    if (!ts.isExpression(node) || !node.parent || ts.isParenthesizedExpression(node.parent) || this.isWriteTarget(node)
      || (ts.isBinaryExpression(node.parent) && node.parent.right === node)) return null;
    const type = this.checker.getTypeAtLocation(node);
    if (!(type.flags & ts.TypeFlags.NumberLike) || type.flags & ts.TypeFlags.EnumLike || this.enumName(type, false)) return null;
    const wanted = this.checker.getContextualType(node);
    return wanted && !(wanted.flags & ts.TypeFlags.Any) ? this.enumName(this.checker.getNonNullableType(wanted), true) : null;
  }

  // A variable that may be missing and that TypeScript knows is there, by a test a loop made AnimaScript forget.
  isNarrowedLocal(node) {
    if (!ts.isIdentifier(node) || !node.parent || (ts.isPropertyAccessExpression(node.parent) && node.parent.expression === node)
      || this.isWriteTarget(node) || ts.isNonNullExpression(node.parent)) return false;
    const symbol = this.symbolOf(node);
    const decl = symbol?.valueDeclaration;
    if (!decl || !ts.isVariableDeclaration(decl) || this.fields.has(symbol) || this.boxed.has(symbol)) return false;
    const declared = this.checker.getTypeOfSymbol(symbol);
    const here = this.checker.getTypeAtLocation(node);
    const bare = this.checker.getNonNullableType(declared);
    if (declared === bare || here !== this.checker.getNonNullableType(here) || here.flags & ts.TypeFlags.Any) return false;
    return !(bare.flags & (ts.TypeFlags.NumberLike | ts.TypeFlags.BooleanLike | ts.TypeFlags.Any | ts.TypeFlags.TypeParameter))
      && !this.enumName(bare, false) && !this.provenThere(node, symbol);
  }

  // The subclass TypeScript narrowed a value to by a test AnimaScript does not follow, which takes a cast here.
  // AnimaScript follows `if (local instanceof Class)` and nothing wider.
  narrowedClass(node) {
    if (!(ts.isIdentifier(node) || ts.isPropertyAccessExpression(node)) || !node.parent || this.isDeclarationName(node)
      || this.isWriteTarget(node) || !ts.isExpression(node) || ts.isTypeNode(node.parent) || ts.isExpressionWithTypeArguments(node.parent)) return null;
    const symbol = ts.isIdentifier(node) ? this.symbolOf(node) : this.checker.getSymbolAtLocation(node.name);
    const decl = symbol?.valueDeclaration;
    if (!decl || !(ts.isVariableDeclaration(decl) || ts.isParameter(decl) || ts.isPropertyDeclaration(decl))) return null;
    const here = this.checker.getNonNullableType(this.checker.getTypeAtLocation(node));
    const declared = this.checker.getNonNullableType(this.checker.getTypeOfSymbol(symbol));
    if (here === declared || !here.isClass() || declared.flags & (ts.TypeFlags.Any | ts.TypeFlags.TypeParameter)
      || !here.symbol.declarations?.every((d) => this.isOwnFile(d.getSourceFile()))) return null;
    if (ts.isIdentifier(node) && this.isVariable(symbol)) {
      const tests = (test) => (ts.isParenthesizedExpression(test) ? tests(test.expression)
        : ts.isBinaryExpression(test) && test.operatorToken.kind === ts.SyntaxKind.InstanceOfKeyword
          && ts.isIdentifier(test.left) && this.symbolOf(test.left) === symbol);
      for (let child = node, parent = node.parent; parent && !ts.isFunctionLike(parent); child = parent, parent = parent.parent) {
        if (ts.isIfStatement(parent) && child === parent.thenStatement && tests(parent.expression)) return null;
      }
    }
    return this.typeName(here, node);
  }

  // A place in a string, a list or a DataView is an integer here.
  isTextPosition(node) {
    const call = node.parent;
    if (!call || !ts.isCallExpression(call) || !ts.isPropertyAccessExpression(call.expression)) return false;
    const method = call.expression.name.text;
    const receiver = call.expression.expression;
    const place = call.arguments.indexOf(node);
    if (place < 0) return false;
    const type = this.checker.getTypeAtLocation(receiver);
    // A list's splice and slice count places the same way; what splice inserts comes after its first two.
    const counted = method === 'fromCharCode' || (SEARCHES.has(method) && place === 1) || (TEXT_POSITIONS.has(method) && this.isString(receiver))
      || (LIST_POSITIONS.has(method) && place < 2 && this.checker.isArrayType(type)) || (place === 0 && type.getSymbol()?.name === 'DataView');
    const found = ts.isCallExpression(node) && ts.isPropertyAccessExpression(node.expression) && node.expression.name.text.endsWith('ndexOf');
    return counted && !found && this.isNumber(node) && !this.isIntExpression(node);
  }

  // Where `null` or `undefined` stands for a missing number.
  wantsNumber(node) {
    const parent = node.parent;
    const stored = (ts.isBinaryExpression(parent) && parent.right === node && parent.operatorToken.kind === ts.SyntaxKind.EqualsToken)
      || ((ts.isVariableDeclaration(parent) || ts.isPropertyDeclaration(parent) || ts.isParameter(parent)) && parent.initializer === node)
      || ts.isReturnStatement(parent) || ts.isConditionalExpression(parent)
      || ((ts.isCallExpression(parent) || ts.isNewExpression(parent)) && !!parent.arguments?.includes(node));
    if (!stored) return false;
    const wanted = this.checker.getContextualType(node);
    if (wanted && wanted.isUnion() && this.checker.getNonNullableType(wanted).flags & ts.TypeFlags.NumberLike) return true;
    if (ts.isReturnStatement(parent)) {
      const fn = this.enclosingFunction(node);
      return !!fn && !fn.type && !ts.isSourceFile(fn) && this.returnTypeOf(fn) === 'f64';
    }
    // A variable with no written type is a number if that is what the code stores in it.
    const target = ts.isBinaryExpression(parent) ? parent.left : ts.isVariableDeclaration(parent) ? parent.name : null;
    const decl = target && ts.isIdentifier(target) ? this.checker.getSymbolAtLocation(target)?.valueDeclaration : null;
    return !!decl && ts.isVariableDeclaration(decl) && !decl.type && this.inferVariableType(decl) === 'f64';
  }

  hasGaps(arrayType) {
    const element = this.checker.getTypeArguments(arrayType)[0];
    return !!element && element !== this.checker.getNonNullableType(element);
  }

  // A filter TypeScript reads as taking the gaps out of a list, which the cast here cannot say.
  filtersGaps(node) {
    if (!ts.isCallExpression(node) || !ts.isPropertyAccessExpression(node.expression) || node.expression.name.text !== 'filter') return false;
    const from = this.checker.getTypeAtLocation(node.expression.expression);
    const to = this.checker.getTypeAtLocation(node);
    return this.checker.isArrayType(from) && this.checker.isArrayType(to) && this.hasGaps(from) && !this.hasGaps(to);
  }

  derivesFrom(type, name) {
    if (type.symbol?.name === name) return true;
    return !!type.isClassOrInterface?.() && (this.checker.getBaseTypes(type) ?? []).some((base) => this.derivesFrom(base, name));
  }

  // An object of the project's own with x and y, passed where Pixi's point data goes.
  isPointLookalike(node) {
    const parent = node.parent;
    if (!parent || !(ts.isCallExpression(parent) || ts.isNewExpression(parent)) || !parent.arguments?.includes(node)) return false;
    if (!ts.isIdentifier(node) && !ts.isPropertyAccessExpression(node)) return false;
    const given = this.checker.getTypeAtLocation(node);
    const wanted = this.checker.getContextualType(node);
    if (!wanted || wanted.isUnion() || !given.isClass() || !given.getProperty('x') || !given.getProperty('y')) return false;
    if (!given.symbol.declarations?.every((d) => this.isOwnFile(d.getSourceFile()))) return false;
    return this.typeName(wanted, node, false) === 'Point' && !this.derivesFrom(given, 'Point') && !this.derivesFrom(given, 'ObservablePoint');
  }

  // A data object handed where a smaller data shape is wanted goes as a copy of the fields that shape has.
  emitNarrowed(node) {
    const parent = node.parent;
    if (!parent || !(ts.isCallExpression(parent) || ts.isNewExpression(parent)) || !parent.arguments?.includes(node)) return null;
    if (!this.isPureAccess(node)) return null;
    const given = this.checker.getTypeAtLocation(node);
    const wanted = this.checker.getContextualType(node);
    if (!wanted || wanted === given || given.isUnion() || wanted.isUnion()) return null;
    const isData = (type) => !!(type.flags & ts.TypeFlags.Object) && !type.isClass() && !this.checker.isArrayType(type)
      && type.getProperties().length > 0 && !type.getCallSignatures().length
      && type.getProperties().every((p) => p.declarations?.every((d) => this.isOwnFile(d.getSourceFile())
        && (ts.isPropertySignature(d) || ts.isPropertyAssignment(d) || ts.isShorthandPropertyAssignment(d))));
    const ownClass = given.isClass() && given.symbol.declarations?.every((d) => this.isOwnFile(d.getSourceFile()));
    if (!(isData(given) || ownClass) || !isData(wanted)) return null;
    const fields = wanted.getProperties();
    if (fields.length >= given.getProperties().length || !fields.every((field) => given.getProperty(field.name))) return null;
    const to = this.typeName(wanted, node) ?? wanted.aliasSymbol?.name ?? wanted.symbol?.name;
    if (!to || to === 'Point') return null;
    this.report(node, `'${node.getText(this.sf)}' is passed as a copy of the fields '${to}' has; writes to the copy are not seen here`);
    const source = this.emitNode(node);
    return `{ ${fields.map((field) => `${field.name}: ${source}.${field.name}`).join(', ')} }`;
  }

  // Where a number is compared or computed with, which a missing one cannot be here.
  isOperand(node) {
    const parent = node.parent;
    if (!parent || !ts.isBinaryExpression(parent)) return false;
    const kind = parent.operatorToken.kind;
    return (kind >= ts.SyntaxKind.LessThanToken && kind <= ts.SyntaxKind.GreaterThanEqualsToken)
      || (kind >= ts.SyntaxKind.PlusToken && kind <= ts.SyntaxKind.PercentToken);
  }

  emitNode(node) {
    switch (node.kind) {
      case ts.SyntaxKind.NumberKeyword: return 'f64';
      case ts.SyntaxKind.BooleanKeyword: return 'bool';
      case ts.SyntaxKind.AnyKeyword:
        if (ts.isPropertyDeclaration(node.parent) && this.anyField(node.parent) !== 'Json') return this.anyField(node.parent);
        if (!this.standsForType(node)) {
          this.report(node, "'any' is taken as a value read from JSON; name the type if it is something else");
          this.usePixi('Json');
          return 'Json';
        }
      // falls through
      case ts.SyntaxKind.UnknownKeyword:
        this.report(node, `'${node.getText(this.sf)}' has no AnimaScript equivalent; name the type`, true);
        return node.getText(this.sf);
      case ts.SyntaxKind.NumericLiteral: return this.emitNumber(node);
      case ts.SyntaxKind.LabeledStatement: return this.emitLabeled(node);
      case ts.SyntaxKind.BreakStatement:
      case ts.SyntaxKind.ContinueStatement: return this.labelJumps.get(node) ?? this.emitChildren(node);
      case ts.SyntaxKind.EqualsEqualsEqualsToken: return '==';
      case ts.SyntaxKind.ExclamationEqualsEqualsToken: return '!=';
      case ts.SyntaxKind.UnionType: return this.emitUnionType(node);
      case ts.SyntaxKind.TypeQuery:
      case ts.SyntaxKind.TypeOperator:
      case ts.SyntaxKind.IndexedAccessType:
      case ts.SyntaxKind.LiteralType: return this.emitComputedType(node);
      case ts.SyntaxKind.ThisType: return this.enclosingClassName(node) ?? 'this';
      case ts.SyntaxKind.ConstructorType:
        this.usePixi('Class');
        return `Class<${this.emit(node.type)}>`;
      case ts.SyntaxKind.HeritageClause: return this.emitHeritage(node);
      case ts.SyntaxKind.ReturnStatement: return this.emitReturn(node);
      case ts.SyntaxKind.AwaitExpression: return this.emitAwait(node);
      case ts.SyntaxKind.Parameter: return this.emitParameter(node);
      case ts.SyntaxKind.MethodDeclaration:
      case ts.SyntaxKind.GetAccessor: return this.emitMethodDeclaration(node);
      case ts.SyntaxKind.ArrayLiteralExpression: return this.emitArrayLiteral(node);
      case ts.SyntaxKind.Identifier: return this.emitIdentifier(node);
      case ts.SyntaxKind.NullKeyword: return this.wantsNumber(node) ? 'NaN' : 'null';
      case ts.SyntaxKind.StringLiteral:
      case ts.SyntaxKind.NoSubstitutionTemplateLiteral: return this.emitString(node);
      case ts.SyntaxKind.VariableStatement: return this.withFollowing(node, this.emitVariableStatement(node));
      case ts.SyntaxKind.VariableDeclarationList: return this.emitDeclarationList(node);
      case ts.SyntaxKind.VariableDeclaration: return this.emitDeclaration(node);
      case ts.SyntaxKind.BinaryExpression: return this.emitBinary(node);
      case ts.SyntaxKind.TemplateExpression: return this.emitTemplate(node);
      case ts.SyntaxKind.CallExpression: return this.emitCall(node);
      case ts.SyntaxKind.NewExpression: return this.emitNew(node);
      case ts.SyntaxKind.PropertyAccessExpression: return this.emitPropertyAccess(node);
      case ts.SyntaxKind.ElementAccessExpression: return this.emitElementAccess(node);
      case ts.SyntaxKind.ShorthandPropertyAssignment: return this.emitShorthand(node);
      case ts.SyntaxKind.ArrowFunction:
      case ts.SyntaxKind.FunctionExpression: return this.emitFunctionValue(node);
      case ts.SyntaxKind.FunctionDeclaration: return this.emitFunctionDeclaration(node);
      case ts.SyntaxKind.Block: return this.emitBlock(node);
      case ts.SyntaxKind.ExpressionStatement: return this.withFollowing(node, this.emitExpressionStatement(node));
      case ts.SyntaxKind.ThisKeyword: return this.emitThis(node);
      case ts.SyntaxKind.ConditionalExpression: return this.emitConditional(node);
      case ts.SyntaxKind.AsExpression: return this.emitAs(node);
      case ts.SyntaxKind.NonNullExpression:
        // A flag is never null here, so `!` after one says nothing.
        return this.checker.getNonNullableType(this.checker.getTypeAtLocation(node.expression)).flags & ts.TypeFlags.BooleanLike
          ? this.emit(node.expression) : this.emitChildren(node);
      case ts.SyntaxKind.ArrayType: return `Array<${this.emit(node.elementType)}>`;
      case ts.SyntaxKind.TypeReference: return this.emitTypeReference(node);
      case ts.SyntaxKind.TypeLiteral: return this.emitTypeLiteral(node);
      case ts.SyntaxKind.ObjectLiteralExpression: return this.emitObjectLiteral(node);
      case ts.SyntaxKind.ForInStatement: return this.emitForIn(node);
      case ts.SyntaxKind.DeleteExpression: return this.emitDelete(node);
      case ts.SyntaxKind.PropertyDeclaration: return this.emitPropertyDeclaration(node);
      case ts.SyntaxKind.InterfaceDeclaration: return this.emitInterface(node);
      case ts.SyntaxKind.TypeAliasDeclaration:
        if (this.namedShapes.has(node)) return '';
        return ts.isTypeLiteralNode(node.type) ? this.emitDataShape(node, node.type.members, true) : this.emitChildren(node);
      case ts.SyntaxKind.PropertyAssignment: return this.emitPropertyAssignment(node);
      case ts.SyntaxKind.SpreadElement:
      case ts.SyntaxKind.SpreadAssignment: return this.emitSpread(node);
      case ts.SyntaxKind.ObjectBindingPattern:
      case ts.SyntaxKind.ArrayBindingPattern:
        this.report(node, 'destructuring has no mechanical port; declare each name', true);
        return this.emitChildren(node);
      case ts.SyntaxKind.ExportDeclaration:
        return node.moduleSpecifier ? this.withoutTypeMarks(node).replace(/^export\s+type\b/, 'export') : this.emitChildren(node);
      case ts.SyntaxKind.TryStatement:
        this.report(node, 'try/catch is not available; handle the failure another way', true);
        return this.emitChildren(node);
      case ts.SyntaxKind.EnumDeclaration: return this.withEnumMembers(node, this.emitChildren(node));
      case ts.SyntaxKind.ClassDeclaration:
        if (this.enclosingFunction(node) && !ts.isSourceFile(this.enclosingFunction(node))) {
          this.report(node, 'a class declared inside a function must move to the top of the file', true);
        }
        return this.withClassReference(node, this.withStructural(node, this.emitChildren(node)));
      default: return this.emitChildren(node);
    }
  }

  // { ...shape } copies the fields the literal does not set itself; any other spread is left to a person.
  emitSpread(node) {
    const source = node.expression;
    if (ts.isSpreadAssignment(node) && this.isPureAccess(source)) {
      const type = this.checker.getNonNullableType(this.checker.getTypeAtLocation(source));
      const set = new Set(node.parent.properties.map((property) => property.name?.getText(this.sf)));
      const fields = this.checker.getPropertiesOfType(type).filter((field) => !set.has(field.name));
      if (fields.length > 0 && this.isOwnShape(type)) {
        return fields.map((field) => `${field.name}: ${this.emit(source)}.${field.name}`).join(', ');
      }
    }
    this.report(node, 'spread has no mechanical port; write the elements out', true);
    return this.emitChildren(node);
  }

  // An object type whose every field the project itself declares.
  isOwnShape(type) {
    const fields = this.checker.getPropertiesOfType(type);
    return fields.length > 0 && fields.every((field) => field.declarations?.every((d) => this.isOwnFile(d.getSourceFile()))
      && !(field.flags & ts.SymbolFlags.Method));
  }

  // { ...defaults, ...options } written out field by field, a later source winning where it has a value.
  emitMergedLiteral(node) {
    if (!node.properties.some((property) => ts.isSpreadAssignment(property))) return null;
    const sources = [];
    for (const property of node.properties) {
      if (ts.isSpreadAssignment(property)) {
        const full = this.checker.getTypeAtLocation(property.expression);
        const type = this.checker.getNonNullableType(full);
        if (!this.isPureAccess(property.expression) || !this.isOwnShape(type)) return null;
        sources.push({ spread: property.expression, type, nullable: full !== type });
      } else if ((ts.isPropertyAssignment(property) || ts.isShorthandPropertyAssignment(property)) && ts.isIdentifier(property.name)) {
        sources.push({ property });
      } else {
        return null;
      }
    }
    const names = new Set();
    for (const source of sources) {
      if (source.property) names.add(source.property.name.text);
      else for (const field of this.checker.getPropertiesOfType(source.type)) names.add(field.name);
    }
    const value = (name, last) => {
      for (let i = last; i >= 0; i--) {
        const source = sources[i];
        if (source.property) {
          if (source.property.name.text !== name) continue;
          return ts.isPropertyAssignment(source.property) ? this.emit(source.property.initializer) : this.emit(source.property.name);
        }
        const field = source.type.getProperty(name);
        if (!field) continue;
        const access = `${this.emit(source.spread)}${source.nullable ? '?.' : '.'}${name}`;
        if (!source.nullable && !(field.flags & ts.SymbolFlags.Optional)) return access;
        // A field left out of this source already holds what the defaults before it say.
        const start = source.nullable ? null : this.shapeStart(field);
        if (start && this.facts.dataShapes.some((shape) => shape.type === this.checker.getTypeAtLocation(start.holder.name))
          && sources.slice(0, i).some((earlier) => earlier.spread && this.symbolOf(earlier.spread)?.valueDeclaration === start.holder)) return access;
        const rest = value(name, i - 1);
        const kind = this.typeName(this.checker.getNonNullableType(this.checker.getTypeOfSymbolAtLocation(field, node)), node, false);
        if (kind === 'f64') {
          const read = source.nullable ? `${access} ?? NaN` : access;
          if (rest === null) return read;
          this.usePixi('orElse');
          return `orElse(${read}, ${rest})`;
        }
        if (kind === 'bool') {
          const read = source.nullable ? `(${access} ?? false)` : access;
          if (rest === null) return read;
          this.report(node, `'${name}' is true where either source says so; a false cannot override a true default`);
          return `(${read} || ${rest})`;
        }
        return rest === null ? access : `${access} ?? ${rest}`;
      }
      return null;
    };
    return `{ ${[...names].map((name) => `${name}: ${value(name, sources.length - 1)}`).join(', ')} }`;
  }

  // An interface a class implements, with members it may leave out, is a base class with empty methods here.
  isBaseInterface(symbol) {
    const decl = symbol?.declarations?.find((d) => ts.isInterfaceDeclaration(d));
    return !!decl && this.isOwnFile(decl.getSourceFile()) && this.facts.implemented.has(symbol)
      && decl.members.some((m) => m.questionToken) && !decl.members.some((m) => ts.isConstructSignatureDeclaration(m));
  }

  // An interface that is one index signature is a Dict wherever it is named, and is not declared here.
  isDictInterface(symbol) {
    const decl = symbol?.declarations?.[0];
    return !!decl && ts.isInterfaceDeclaration(decl) && !decl.heritageClauses && decl.members.length === 1
      && ts.isIndexSignatureDeclaration(decl.members[0]) && (decl.typeParameters?.length ?? 0) <= 1;
  }

  emitInterface(node) {
    const symbol = this.checker.getSymbolAtLocation(node.name);
    if (this.isDictInterface(symbol)) return '';
    if (node.members.some((m) => ts.isConstructSignatureDeclaration(m))) {
      if (node.members.length > 1) {
        this.report(node, `'${node.name.text}' describes classes passed as values, which are Class<T> here; read its other members from an instance`, true);
      }
      return '';
    }
    if (!this.isBaseInterface(symbol)) return this.emitDataShape(node, node.members, !node.heritageClauses);
    // Exported whatever the source says: classes in other files may extend it without naming it.
    const exported = 'export ';
    const base = node.heritageClauses?.[0]?.types[0];
    const members = node.members.map((m) => {
      const lead = this.slice(m.getFullStart(), m.getStart(this.sf));
      const name = m.name.getText(this.sf);
      const fn = ts.isMethodSignature(m) ? m : m.type && ts.isFunctionTypeNode(m.type) ? m.type : null;
      if (!fn) {
        const type = this.emit(m.type);
        if (!m.questionToken || this.defaultValue(type) === 'null') return `${lead}${name}!: ${type.replace(/\?$/, '')};`;
        return lead + this.optionalFieldLine(name, type, '');
      }
      const params = fn.parameters.map((p) => this.parameterText(p)).join(', ');
      const result = fn.type ? this.emit(fn.type) : 'void';
      const isAsync = result.startsWith('Promise<');
      const answer = result === 'void' || result === 'Promise<void>' ? '' : ` return ${this.defaultValue(isAsync ? result.slice(8, -1) : result)}; `;
      return `${lead}${isAsync ? 'async ' : ''}${name}(${params}): ${result} {${answer}}`;
    });
    const heritage = base ? ` extends ${this.emit(base)}` : '';
    return `${exported}class ${node.name.text}${this.typeParameterList(node)}${heritage} {${members.join('')}\n${this.indentOf(node)}}`;
  }

  // `implements` of an interface that became a base class is `extends` of it.
  emitHeritage(node) {
    if (!ts.isClassLike(node.parent)) return this.emitChildren(node);
    const clauses = node.parent.heritageClauses;
    const implemented = clauses.find((c) => c.token === ts.SyntaxKind.ImplementsKeyword);
    const extended = clauses.find((c) => c.token === ts.SyntaxKind.ExtendsKeyword);
    const symbolOf = (type) => aliased(this.checker, this.checker.getSymbolAtLocation(type.expression));
    for (const type of node === implemented ? node.types : []) {
      if (symbolOf(type)?.flags & ts.SymbolFlags.Class) {
        this.report(type, `'${type.getText(this.sf)}' is a class, which nothing implements here; extend it, or hand over an object of its members`, true);
      }
    }
    const bases = implemented ? implemented.types.filter((type) => this.isBaseInterface(symbolOf(type))) : [];
    if (bases.length === 0) return this.emitStructuralBase(node, extended) ?? this.emitChildren(node);
    const base = bases[0];
    const parent = symbolOf(base).declarations.find((d) => ts.isInterfaceDeclaration(d)).heritageClauses?.[0]?.types[0];
    const fits = !extended || (parent && aliased(this.checker, this.checker.getSymbolAtLocation(parent.expression)) === symbolOf(extended.types[0]));
    if (bases.length > 1 || !fits) {
      if (node === implemented) this.report(node, `'${base.getText(this.sf)}' is a base class here, and this class already has one; fold one into the other`, true);
      return this.emitChildren(node);
    }
    if (node === extended) return '';
    const others = implemented.types.filter((type) => type !== base).map((type) => this.emit(type));
    const name = this.typeName(this.checker.getTypeAtLocation(base), node) ?? this.emit(base);
    return `extends ${name}${others.length > 0 ? ` implements ${others.join(', ')}` : ''}`;
  }

  // A class used as an interface that became a base class, and that extends what the interface extends, extends it.
  emitStructuralBase(node, extended) {
    const used = this.facts.structural.get(this.checker.getSymbolAtLocation(node.parent.name));
    if (node !== extended || !this.isBaseInterface(used)) return null;
    const decl = used.declarations.find((d) => ts.isInterfaceDeclaration(d));
    const parent = decl.heritageClauses?.[0]?.types[0];
    const same = (type) => aliased(this.checker, this.checker.getSymbolAtLocation(type.expression));
    if (!parent || same(parent) !== same(extended.types[0])) return null;
    this.useLocal(used.name, decl.getSourceFile());
    return `extends ${used.name}`;
  }

  // A class handed over as an interface's class says it implements that interface.
  withStructural(node, code) {
    const used = node.name && this.facts.structural.get(this.checker.getSymbolAtLocation(node.name));
    const decl = used?.declarations.find((d) => ts.isInterfaceDeclaration(d));
    if (!decl || !this.isOwnFile(decl.getSourceFile()) || this.isBaseInterface(used)) return code;
    const open = code.indexOf('{');
    const header = code.slice(0, open).trimEnd();
    if (new RegExp(`\\b${used.name}\\b`).test(header)) return code;
    this.useLocal(used.name, decl.getSourceFile());
    return `${header}${/\bimplements\b/.test(header) ? ',' : ' implements'} ${used.name} ${code.slice(open)}`;
  }

  // An enum the code passes around or reads by name gets a dictionary of its members' numbers beside it.
  withEnumMembers(node, code) {
    const symbol = this.checker.getSymbolAtLocation(node.name);
    if (!this.facts.enumValues.has(symbol)) return code;
    if (!node.members.every((member) => ts.isIdentifier(member.name) && typeof this.checker.getConstantValue(member) === 'number')) {
      this.report(node, `'${node.name.text}' is used as a value, which only an enum of numbers can be here`, true);
      return code;
    }
    this.usePixi('Dict');
    const name = node.name.text;
    const exported = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ? 'export ' : '';
    const sets = node.members.map((member) => `.set('${member.name.text}', ${name}.${member.name.text})`).join('');
    return `${code}\n\n${this.indentOf(node)}${exported}const ${name}Members: Dict<f64> = new Dict<f64>()${sets};`;
  }

  // A class the code passes around gets a value standing for it, and says which one it is as `constructor` does.
  withClassReference(node, code) {
    const symbol = node.name && this.checker.getSymbolAtLocation(node.name);
    if (!symbol || !this.facts.classValues.has(symbol) || !this.isConstructible(node)) return code;
    for (const used of ['Class', 'ClassBase', 'Constructed']) this.usePixi(used);
    const name = node.name.text;
    const outer = this.indentOf(node);
    const inner = outer + ' '.repeat(this.unit);
    const open = code.indexOf('{');
    const header = code.slice(0, open).trimEnd();
    const body = code.slice(open, code.lastIndexOf('}')).trimEnd();
    const exported = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ? 'export ' : '';
    return `${header}${/\bimplements\b/.test(header) ? ',' : ' implements'} Constructed ${body}\n\n`
      + `${inner}classOf(): ClassBase {\n${inner}${' '.repeat(this.unit)}return ${name}Class;\n${inner}}\n${outer}}\n\n`
      + `${outer}${exported}const ${name}Class = new Class<${name}>('${name}', (): ${name} => new ${name}());`;
  }

  isConstructible(classNode) {
    if (classNode.modifiers?.some((m) => m.kind === ts.SyntaxKind.AbstractKeyword) || classNode.typeParameters) return false;
    const constructor = classNode.members.find((m) => ts.isConstructorDeclaration(m) && m.body);
    return !constructor || constructor.parameters.every((p) => p.questionToken || p.initializer);
  }

  emitReturn(node) {
    const fn = this.enclosingFunction(node);
    if (!this.loopBodies.has(fn)) {
      const value = node.expression;
      const made = value && this.emitMadePromise(value);
      if (made) return made;
      if (value && this.checker.getTypeAtLocation(value).flags & ts.TypeFlags.Void) return `{ ${this.emit(value)}; return; }`;
      return this.emitChildren(node);
    }
    for (let current = node.parent; current !== fn; current = current.parent) {
      if (ts.isIterationStatement(current, false) || ts.isSwitchStatement(current)) {
        this.report(node, 'this return left a callback that is now a loop body; restructure the inner loop', true);
        return this.emitChildren(node);
      }
    }
    return node.expression ? `{ ${this.emit(node.expression)}; continue; }` : 'continue;';
  }

  // `return new Promise((resolve) => ...)`: the promise is made first and the function's body runs against it.
  emitMadePromise(node) {
    if (!ts.isNewExpression(node) || !ts.isIdentifier(node.expression) || node.expression.text !== 'Promise') return null;
    const run = node.arguments?.[0];
    if (!run || !ts.isArrowFunction(run) || !run.parameters.length || !run.parameters.every((p) => ts.isIdentifier(p.name))) return null;
    const type = this.typeName(this.checker.getTypeAtLocation(node), node);
    const value = type?.match(/^Promise<(.+)>$/)?.[1];
    if (!value) return null;
    if (run.parameters.length > 1) this.report(node, 'a promise cannot be rejected here; the reject function does nothing');
    const resolve = run.parameters[0].name.text;
    const lines = [`const made_ = new ${type}();`,
      value === 'void' ? `const ${resolve} = (): void => made_.resolve();` : `const ${resolve} = (value: ${value}): void => made_.resolve(value);`];
    if (run.parameters.length > 1) lines.push(`const ${run.parameters[1].name.text} = (): void => {};`);
    if (ts.isBlock(run.body)) lines.push(...run.body.statements.map((statement) => this.emit(statement)));
    else lines.push(`${this.emit(run.body)};`);
    return `{ ${lines.join(' ')} return made_; }`;
  }

  // `[a, b] = [b, a]`: every value is read before any is stored.
  emitSwap(node) {
    if (!ts.isBinaryExpression(node) || node.operatorToken.kind !== ts.SyntaxKind.EqualsToken) return null;
    const { left, right } = node;
    if (!ts.isArrayLiteralExpression(left) || !ts.isArrayLiteralExpression(right) || left.elements.length !== right.elements.length) return null;
    if (![...left.elements, ...right.elements].every((element) => this.isPureAccess(element))) return null;
    const reads = right.elements.map((element, index) => `const swap${index}_ = ${this.emit(element)};`);
    const writes = left.elements.map((element, index) => `${this.emit(element)} = swap${index}_;`);
    return `{ ${[...reads, ...writes].join(' ')} }`;
  }

  // A tween is awaited through the promise of its end.
  emitAwait(node) {
    const type = this.checker.typeToString(this.checker.getTypeAtLocation(node.expression));
    if (!/(^|\.)(Tween|Timeline)$/.test(type)) return this.emitChildren(node);
    return `await ${this.parenthesized(node.expression)}.finished()`;
  }

  emitUnionType(node) {
    const parts = node.types.filter((t) => !(ts.isLiteralTypeNode(t) && t.literal.kind === ts.SyntaxKind.NullKeyword)
      && t.kind !== ts.SyntaxKind.UndefinedKeyword);
    const nullable = parts.length !== node.types.length;
    if (parts.some((t) => t.kind === ts.SyntaxKind.AnyKeyword)) return this.emit(parts.find((t) => t.kind === ts.SyntaxKind.AnyKeyword));
    const names = [...new Set(parts.map((t) => (ts.isLiteralTypeNode(t) && ts.isStringLiteral(t.literal) ? 'string' : this.emit(t))))];
    if (names.length !== 1) {
      const resolved = this.typeName(this.checker.getTypeFromTypeNode(node), node, true, this.typeHint(node));
      if (resolved) return resolved;
      this.report(node, `a union type has no AnimaScript equivalent; took '${names[0]}', pick one type or a base class`, true);
      return names[0];
    }
    if (!nullable || names[0] === 'f64' || names[0] === 'bool') return names[0];
    return this.nullable(names[0]);
  }

  // A type TypeScript works out, such as `typeof x` or `keyof T`, written as what it comes to.
  emitComputedType(node) {
    const name = this.typeName(this.checker.getTypeFromTypeNode(node), node, true, this.typeHint(node));
    if (name) return name;
    this.report(node, `'${node.getText(this.sf)}' has no AnimaScript equivalent; name the type`, true);
    return node.getText(this.sf);
  }

  enclosingClassName(node) {
    let current = node.parent;
    while (current && !ts.isClassLike(current)) current = current.parent;
    return current?.name?.text ?? null;
  }

  // An optional parameter is one with a default here, and a default says its type.
  emitParameter(node) {
    return node.parent.body ? this.parameterText(node) : this.emitChildren(node);
  }

  // The method of an own base class or interface that a method stands in for.
  overridden(method) {
    if (!ts.isClassLike(method.parent) || !method.name || !ts.isIdentifier(method.name)) return null;
    const stated = (method.parent.heritageClauses ?? []).flatMap((clause) => clause.types.map((base) => this.checker.getTypeAtLocation(base)));
    // An interface the class stands for without saying so counts as well.
    const structural = method.parent.name && this.facts.structural.get(this.checker.getSymbolAtLocation(method.parent.name));
    for (const base of structural ? [...stated, this.checker.getDeclaredTypeOfSymbol(structural)] : stated) {
      const member = base.getProperty(method.name.text);
      const decl = member?.declarations?.[0];
      if (!decl || !this.isOwnFile(decl.getSourceFile())) continue;
      const signature = this.checker.getNonNullableType(this.checker.getTypeOfSymbolAtLocation(member, method)).getCallSignatures()[0];
      if (signature) return signature;
    }
    return null;
  }

  // A parameter is as nullable as the one it overrides, which TypeScript does not hold a method to.
  overridesNullable(node) {
    if (!node.type || node.questionToken || !ts.isIdentifier(node.name)) return false;
    const base = this.overridden(node.parent)?.parameters[node.parent.parameters.indexOf(node)];
    if (!base) return false;
    const wanted = this.checker.getTypeOfSymbolAtLocation(base, node);
    const own = this.checker.getTypeAtLocation(node);
    return wanted !== this.checker.getNonNullableType(wanted) && own === this.checker.getNonNullableType(own)
      && !(own.flags & (ts.TypeFlags.NumberLike | ts.TypeFlags.BooleanLike | ts.TypeFlags.Any));
  }

  parameterText(node) {
    if (this.overridesNullable(node)) {
      return `${this.slice(node.getStart(this.sf), node.name.end)}: ${this.nullable(this.emit(node.type))}${
        node.initializer ? ` = ${this.emit(node.initializer)}` : ''}`;
    }
    const text = this.plainParameterText(node);
    // A parameter a nested function writes to arrives under another name and is boxed in the body.
    return this.isBoxedParameter(node) ? text.replace(new RegExp(`\\b${node.name.text}\\b`), `${node.name.text}_`) : text;
  }

  isBoxedParameter(node) {
    return ts.isIdentifier(node.name) && this.boxed.has(this.checker.getSymbolAtLocation(node.name));
  }

  plainParameterText(node) {
    if (ts.isIdentifier(node.name) && node.dotDotDotToken && node.type) return `${node.name.text}: ${this.emit(node.type)}`;
    if (!ts.isIdentifier(node.name) || node.dotDotDotToken || (node.type && !node.questionToken)) {
      return this.emitChildren(node);
    }
    const head = this.slice(node.getStart(this.sf), node.name.end);
    const type = node.type ? this.emit(node.type) : this.typeName(this.checker.getTypeAtLocation(node), node);
    if (!type) {
      this.report(node, `could not infer the type of parameter '${node.name.text}'; annotate it`, true);
      return this.emitChildren(node);
    }
    if (node.initializer) return `${head}: ${type} = ${this.emit(node.initializer)}`;
    if (!node.questionToken) return `${head}: ${type}`;
    return this.optionalFieldLine(head, type, '').slice(0, -1);
  }

  emitUntil(node, stop) {
    let out = '';
    let pos = node.getStart(this.sf);
    ts.forEachChild(node, (child) => {
      const start = child.getStart(this.sf);
      if (child.pos >= stop.pos || start < pos || child.end < pos) return;
      out += this.slice(pos, start) + this.emit(child);
      pos = child.end;
    });
    return out + this.slice(pos, stop.getStart(this.sf));
  }

  // A method that returns a value says its type; an overload's bare signatures go.
  emitMethodDeclaration(node, inObject = false) {
    if (!node.body) {
      const abstract = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.AbstractKeyword);
      return abstract || !ts.isClassLike(node.parent) ? this.emitChildren(node) : '';
    }
    if (!inObject && !ts.isClassLike(node.parent)) return this.emitChildren(node);
    if (ts.isSetAccessor(node) || !ts.isIdentifier(node.name)) return this.emitChildren(node);
    const head = this.slice(node.getStart(this.sf), node.name.end);
    const params = [...node.parameters.map((p) => this.emit(p)), ...this.overriddenParameters(node)].join(', ');
    let result = node.type ? this.emit(node.type) : null;
    if (!result) {
      const signature = this.checker.getSignatureFromDeclaration(node);
      result = (signature ? this.typeName(this.checker.getReturnTypeOfSignature(signature), node) : null) ?? this.returnedType(node);
      if (!result) this.report(node, 'could not infer the return type; annotate it', true);
      if (result === 'void') result = null;
    }
    return `${head}${this.typeParameterList(node)}(${params})${result ? `: ${result}` : ''} ${this.emit(node.body)}`;
  }

  // The parameters a method leaves out of the one it overrides, which AnimaScript wants written.
  overriddenParameters(node) {
    const missing = this.overridden(node)?.parameters.slice(node.parameters.length) ?? [];
    const out = missing.map((p) => {
      const type = this.typeName(this.checker.getNonNullableType(this.checker.getTypeOfSymbolAtLocation(p, node)), node);
      if (!type) return null;
      const optional = p.valueDeclaration && ts.isParameter(p.valueDeclaration) && p.valueDeclaration.questionToken;
      return optional ? this.optionalFieldLine(`_${p.name}`, type, '').slice(0, -1) : `_${p.name}: ${type}`;
    });
    return out.includes(null) ? [] : out;
  }

  // A constant holding functions that call each other through `this` is one object of a class.
  objectModule(statement) {
    const decl = statement.declarationList.declarations[0];
    const literal = decl?.initializer;
    return ts.isSourceFile(statement.parent) && statement.declarationList.declarations.length === 1 && ts.isIdentifier(decl.name)
      && literal && ts.isObjectLiteralExpression(literal)
      && literal.properties.some((p) => ts.isMethodDeclaration(p) || ts.isGetAccessor(p)) ? decl : null;
  }

  emitObjectModule(statement, decl) {
    const className = this.uniqueClassName(decl.name.text);
    const members = decl.initializer.properties.map((p) => {
      const lead = this.slice(p.getFullStart(), p.getStart(this.sf));
      if (ts.isMethodDeclaration(p) || ts.isGetAccessor(p) || ts.isSetAccessor(p)) return lead + this.emitMethodDeclaration(p, true);
      const type = ts.isPropertyAssignment(p) && ts.isIdentifier(p.name) ? this.expressionType(p.initializer, p.name.text) : null;
      if (!type) {
        this.report(p, 'this member has no mechanical port; write it as a field or a method', true);
        return lead + this.emit(p);
      }
      return `${lead}${p.name.text}: ${type} = ${this.emit(p.initializer)};`;
    });
    const exported = statement.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ? 'export ' : '';
    const indent = this.indentOf(statement);
    return `class ${className} {${members.join('')}\n${indent}}\n\n${indent}${exported}const ${decl.name.text} = new ${className}();`;
  }

  // [...a, b] is a.concat([b]) here.
  emitArrayLiteral(node) {
    if (!node.elements.some((element) => ts.isSpreadElement(element))) return this.emitChildren(node);
    const parts = [];
    let run = [];
    const flush = () => {
      if (run.length > 0) parts.push(`[${run.join(', ')}]`);
      run = [];
    };
    for (const element of node.elements) {
      if (!ts.isSpreadElement(element)) {
        run.push(this.emit(element));
        continue;
      }
      flush();
      parts.push(this.parenthesized(element.expression));
    }
    flush();
    if (parts.length === 1) return `${parts[0]}.slice()`;
    return parts[0] + parts.slice(1).map((part) => `.concat(${part})`).join('');
  }

  emitIdentifier(node) {
    const name = node.text;
    if (this.isDeclarationName(node)) return name;
    const symbol = this.symbolOf(node);
    const passed = classValue(node, this.checker);
    if (passed && this.isOwnFile(passed.valueDeclaration.getSourceFile())) {
      if (!this.isConstructible(passed.valueDeclaration)) {
        this.report(node, `'${name}' is passed as a value but cannot be made without arguments; pass a function that makes one`, true);
        return name;
      }
      this.useLocal(`${name}Class`, passed.valueDeclaration.getSourceFile());
      // A slot for a base type's classes takes this one widened to it.
      const made = madeBy(this.checker.getContextualType(node));
      const home = made && made !== passed ? made.declarations?.find((d) => this.isOwnFile(d.getSourceFile())) : null;
      if (!home) return `${name}Class`;
      this.useLocal(made.name, home.getSourceFile());
      return `${name}Class.widen<${made.name}>()`;
    }
    const named = enumValue(node, this.checker);
    const home = named?.declarations.find(ts.isEnumDeclaration).getSourceFile();
    if (home && this.isOwnFile(home)) {
      this.useLocal(`${named.name}Members`, home);
      return `${named.name}Members`;
    }
    if (symbol && this.boxed.has(symbol)) return `${name}.value`;
    if (symbol && this.methodOf.has(symbol)) return this.emitMethodUse(node, symbol);
    if (symbol && this.fields.has(symbol)) return this.memberName(name);
    if (!symbol?.declarations?.some((d) => d.getSourceFile() === this.sf) && libExports().has(name)
      && !this.pixiImports.has(name) && !ts.isPropertyAccessExpression(node.parent)) {
      this.extraPixi.add(name);
    }
    if ((name === 'window' || name === 'document') && !symbol?.declarations?.some((d) => d.getSourceFile() === this.sf)) {
      this.extraPixi.add(name);
    }
    if (name === 'undefined') return this.wantsNumber(node) ? 'NaN' : 'null';
    return name;
  }

  memberName(name) {
    return `this.${HOST_MEMBERS.has(name) ? `${name}_` : name}`;
  }

  emitMethodUse(node, symbol) {
    const fn = this.methodOf.get(symbol);
    const name = this.memberName(node.text);
    const parent = node.parent;
    if (ts.isCallExpression(parent) && parent.expression === node) return name;
    if (this.refs.has(symbol)) return `this.${this.refs.get(symbol).name}`;
    const declared = fn.parameters.filter((p) => !(ts.isIdentifier(p.name) && p.name.text === 'this')).map((p) => p.name.getText(this.sf));
    const signature = this.checker.getContextualType(node)?.getCallSignatures()[0];
    if (!signature) {
      return `(${this.emitParameters(fn, { contextual: false })}): ${this.returnTypeOf(fn)} => ${name}(${declared.join(', ')})`;
    }
    const names = this.slotNames(node, signature, declared);
    return `(${names.join(', ')}) => ${name}(${names.slice(0, declared.length).join(', ')})`;
  }

  slotNames(at, signature, wanted) {
    const names = this.expectedParameters(at, signature).map((p) => p.name);
    for (let i = names.length; i < wanted.length; i++) names.push(wanted[i]);
    return names;
  }

  isColorContext(node) {
    const contextual = this.checker.getContextualType(node);
    if (!contextual) return false;
    const described = this.checker.typeToString(contextual, node, ts.TypeFormatFlags.NoTruncation);
    return /ColorSource|FillInput|StrokeInput|FillStyle|TextStyleFill|Color\b/.test(described);
  }

  emitString(node) {
    if (this.isColorContext(node)) {
      const color = cssColor(node.text);
      if (color) {
        if (color.alpha !== 1) this.report(node, `the alpha of '${node.text}' was dropped; pass it as alpha`);
        return `0x${color.rgb.toString(16).padStart(6, '0')}`;
      }
    }
    return (this.uiWrap(node) ?? String)(node.getText(this.sf));
  }

  // Where @pixi/ui takes a view, a texture or its name ports to a sprite; where it takes text, a string ports to a Text.
  uiWrap(node) {
    const contextual = this.checker.getContextualType(node);
    const wanted = contextual ? this.checker.typeToString(contextual, node, ts.TypeFormatFlags.NoTruncation) : '';
    const type = this.checker.getTypeAtLocation(node);
    const isText = !!(type.flags & ts.TypeFlags.StringLike);
    if (/\bUiView\b/.test(wanted) && (isText || type.getSymbol()?.name === 'Texture')) {
      this.usePixi('Sprite');
      return (code) => `Sprite.from(${code})`;
    }
    if (/\bUiText\b/.test(wanted) && isText) {
      this.usePixi('Text');
      return (code) => `new Text({ text: ${code} })`;
    }
    return null;
  }

  // A class field says its type where the value alone would read as a whole number.
  emitPropertyDeclaration(node) {
    const init = node.initializer;
    if (!ts.isIdentifier(node.name)) return this.emitChildren(node);
    const head = this.slice(node.getStart(this.sf), node.name.end);
    if (node.type) {
      // A number left unset reads as NaN, which is how the code asks whether it was given; unset text reads as empty.
      const checked = this.checker.getNonNullableType(this.checker.getTypeAtLocation(node.name)).flags;
      const flags = init || checked & ts.TypeFlags.EnumLike ? 0 : checked;
      if ((node.questionToken || node.exclamationToken) && flags & ts.TypeFlags.NumberLike) return `${head}: ${this.emit(node.type)} = NaN;`;
      return node.exclamationToken && flags & ts.TypeFlags.StringLike ? `${head}: ${this.emit(node.type)} = '';` : this.emitChildren(node);
    }
    if (!init) return this.emitChildren(node);
    const type = this.isNumber(init) ? this.enumName(this.checker.getTypeAtLocation(node.name)) ?? 'f64'
      : this.typeName(this.checker.getTypeAtLocation(node.name), node, true, node.name.text) ?? this.expressionType(init, node.name.text);
    if (!type) {
      this.report(node, `could not infer the type of '${node.name.text}'; annotate it`, true);
      return this.emitChildren(node);
    }
    return `${head}: ${type} =${this.full(init)};`;
  }

  // An interface that only holds data becomes a class, so object literals can build it.
  emitDataShape(node, members, eligible) {
    const name = node.name.text;
    const implemented = new RegExp(`implements[^{]*\\b${name}\\b`).test(this.text);
    if (!eligible || implemented || members.length === 0
      || !members.every((m) => ts.isPropertySignature(m) && m.type && ts.isIdentifier(m.name) && !ts.isFunctionTypeNode(m.type))) {
      return this.emitChildren(node);
    }
    const exported = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ? 'export ' : '';
    const indent = this.indentOf(node) + ' '.repeat(this.unit);
    const partial = this.facts.partial.has(this.checker.getTypeAtLocation(node.name));
    const lines = members.map((m) => {
      const type = this.emit(m.type);
      // Taken with fields left out, a number left out reads as missing.
      const missing = m.questionToken || (partial && type === 'f64');
      return missing ? this.optionalFieldLine(m.name.text, type, indent) : this.fieldLine(m.name.text, type, indent);
    });
    return `${exported}class ${name} {\n${lines.join('\n')}\n${this.indentOf(node)}}`;
  }

  // One branch text and the other a number: both become text.
  emitConditional(node) {
    const mixed = (this.isString(node.whenTrue) && this.isNumber(node.whenFalse))
      || (this.isNumber(node.whenTrue) && this.isString(node.whenFalse));
    if (!mixed) return this.emitChildren(node);
    return `${this.emit(node.condition)} ? ${this.asText(node.whenTrue)} : ${this.asText(node.whenFalse)}`;
  }

  emitAs(node) {
    const type = node.type;
    const isConst = ts.isTypeReferenceNode(type) && type.typeName.getText(this.sf) === 'const';
    if (isConst || type.kind === ts.SyntaxKind.AnyKeyword || type.kind === ts.SyntaxKind.UnknownKeyword) {
      return this.emit(node.expression);
    }
    let inner = node.expression;
    while (ts.isParenthesizedExpression(inner)) inner = inner.expression;
    if (this.filtersGaps(inner)) return this.emit(inner);
    const given = this.checker.getTypeAtLocation(inner);
    // Text cast to a narrower kind of text is the same text, and a missing one stays missing where a cast would trap.
    const isText = (t) => !!(t.flags & ts.TypeFlags.StringLike) || (t.isUnion() && t.types.every((member) => member.flags & ts.TypeFlags.StringLike));
    if (isText(this.checker.getTypeFromTypeNode(type)) && isText(this.checker.getNonNullableType(given))) return this.emit(node.expression);
    // A class cast to an interface it does not name is the code's word for it, which AnimaScript takes only unchecked.
    const wantedType = this.checker.getTypeFromTypeNode(type);
    while (ts.isAsExpression(inner) || ts.isParenthesizedExpression(inner)) inner = inner.expression;
    const from = this.checker.getNonNullableType(this.checker.getTypeAtLocation(inner));
    if (from.isClass() && this.facts.implemented.has(wantedType.symbol) && !this.isBaseInterface(wantedType.symbol)
      && !this.checker.isTypeAssignableTo(from, wantedType)) {
      return `changetype<${this.emit(type)}>(${this.emit(inner)})`;
    }
    if (ts.isArrayTypeNode(type) && this.checker.isArrayType(given)) {
      const wanted = this.checker.getTypeFromTypeNode(type.elementType);
      if (this.hasGaps(given) && wanted === this.checker.getNonNullableType(wanted)) {
        this.usePixi('compact');
        return `compact<${this.emit(type.elementType)}>(${this.emit(inner)})`;
      }
    }
    return this.emitChildren(node);
  }

  wantsPoint(node) {
    const contextual = this.checker.getContextualType(node);
    if (!contextual || contextual.flags & ts.TypeFlags.NumberLike) return false;
    return /Point/.test(this.checker.typeToString(contextual, node, ts.TypeFormatFlags.NoTruncation));
  }

  // Whether a value is one filter where Pixi also takes a list of them.
  isOneFilter(node) {
    const type = this.checker.getTypeAtLocation(node);
    return !type.isUnion() && !this.checker.isArrayType(type) && !!type.getProperty('apply') && !!type.getProperty('padding');
  }

  // A number where Pixi takes a point sets both axes.
  pointFrom(node) {
    const value = this.emit(node);
    const simple = ts.isNumericLiteral(node) || ts.isIdentifier(node)
      || (ts.isPrefixUnaryExpression(node) && ts.isNumericLiteral(node.operand));
    if (simple) {
      this.usePixi('Point');
      return `new Point(${value}, ${value})`;
    }
    this.usePixi('pointOf');
    return `pointOf(${value})`;
  }

  isTextStyle(literal) {
    const contextual = this.checker.getContextualType(literal);
    if (!contextual) return false;
    return /TextStyle/.test(this.checker.typeToString(contextual, literal, ts.TypeFormatFlags.NoTruncation));
  }

  // A text style keeps a gradient fill beside its plain colour.
  emitTextFill(init) {
    if (ts.isObjectLiteralExpression(init)) {
      for (const property of init.properties) {
        const name = property.name?.getText(this.sf);
        if (name === 'fill') {
          return `fillGradient: ${ts.isShorthandPropertyAssignment(property) ? 'fill' : this.emit(property.initializer)}`;
        }
        if (name === 'color' && ts.isPropertyAssignment(property)) return `fill: ${this.emit(property.initializer)}`;
      }
      return null;
    }
    const type = this.checker.getTypeAtLocation(init);
    return type.getSymbol()?.name === 'FillGradient' ? `fillGradient: ${this.emit(init)}` : null;
  }

  emitPropertyAssignment(node) {
    const init = node.initializer;
    // A colour put together at run time is parsed there.
    if (ts.isIdentifier(node.name) && this.isString(init) && !ts.isStringLiteralLike(init) && this.isColorContext(init)) {
      this.usePixi('colorOf');
      return `${node.name.text}: colorOf(${this.emit(init)})`;
    }
    if (ts.isIdentifier(node.name) && node.name.text === 'tagStyles' && ts.isObjectLiteralExpression(init)) {
      this.usePixi('Dict');
      this.usePixi('TagStyle');
      const entries = init.properties.filter((p) => ts.isPropertyAssignment(p))
        .map((p) => `.set('${p.name.text ?? p.name.getText(this.sf)}', ${this.emit(p.initializer)})`);
      return `tagStyles: new Dict<TagStyle>()${entries.join('')}`;
    }
    // A size written as CSS text is a number of pixels here.
    if (ts.isIdentifier(node.name) && node.name.text === 'fontSize' && ts.isStringLiteralLike(init)) {
      const size = /^([\d.]+)(px|pt|em|rem)?$/.exec(init.text.trim());
      const scale = { pt: 4 / 3, em: 16, rem: 16 }[size?.[2]] ?? 1;
      if (size) return `fontSize: ${Number((parseFloat(size[1]) * scale).toFixed(3))}`;
    }
    if (ts.isIdentifier(node.name) && node.name.text === 'fill' && this.isTextStyle(node.parent)) {
      const fill = this.emitTextFill(init);
      if (fill) return fill;
    }
    if (ts.isIdentifier(node.name) && POINT_FIELDS.has(node.name.text) && this.isNumber(init) && this.wantsPoint(init)) {
      return `${node.name.text}: ${this.pointFrom(init)}`;
    }
    const wrap = ts.isIdentifier(node.name) && !ts.isStringLiteralLike(init) && this.uiWrap(init);
    if (wrap) return `${node.name.text}: ${wrap(this.emit(init))}`;
    return this.emitChildren(node);
  }

  emitVariableStatement(node) {
    const list = node.declarationList;
    const moduleObject = this.objectModule(node);
    if (moduleObject) return this.emitObjectModule(node, moduleObject);
    const symbolOf = (d) => this.checker.getSymbolAtLocation(d.name);
    if (list.declarations.some((d) => ts.isIdentifier(d.name) && (this.fields.has(symbolOf(d)) || this.methodOf.has(symbolOf(d))))) {
      const keyword = list.flags & ts.NodeFlags.Const ? 'const' : 'let';
      const parts = [];
      for (const decl of list.declarations) {
        const symbol = symbolOf(decl);
        if (this.methodOf.has(symbol)) continue;
        if (!this.fields.has(symbol)) parts.push(`${this.declarationKeyword(decl, keyword)} ${this.emit(decl)};`);
        else if (decl.initializer) parts.push(`${this.memberName(decl.name.text)} = ${this.emit(decl.initializer)};`);
      }
      return parts.join(`\n${this.indentOf(node)}`);
    }
    if (list.declarations.some((d) => !ts.isIdentifier(d.name))) {
      const out = this.emitDestructured(node);
      if (out !== null) return out;
    }
    return this.emitChildren(node);
  }

  hasEffects(node) {
    if (ts.isCallExpression(node) || ts.isNewExpression(node) || ts.isAwaitExpression(node)) return true;
    return ts.forEachChild(node, (child) => this.hasEffects(child)) ?? false;
  }

  // JavaScript runs the right side only when the left is missing, so one that does something waits in a function.
  fallback(helper, left, right) {
    const lazy = this.hasEffects(right);
    const name = lazy ? `${helper}From` : helper;
    this.usePixi(name);
    return `${name}(${left}, ${lazy ? `(): ${helper === 'eitherText' ? 'string' : 'f64'} => ` : ''}${this.emit(right)})`;
  }

  isPureAccess(node) {
    return ts.isIdentifier(node) || node.kind === ts.SyntaxKind.ThisKeyword
      || (ts.isPropertyAccessExpression(node) && this.isPureAccess(node.expression));
  }

  // const { a, b } = source becomes one declaration a name.
  emitDestructured(node) {
    const list = node.declarationList;
    const keyword = list.flags & ts.NodeFlags.Const ? 'const' : 'let';
    const lines = [];
    for (const decl of list.declarations) {
      if (ts.isIdentifier(decl.name)) {
        lines.push(`${this.declarationKeyword(decl, keyword)} ${this.emit(decl)};`);
        continue;
      }
      const elements = decl.name.elements;
      const init = decl.initializer;
      const simple = init && elements.every((e) => ts.isBindingElement(e) && ts.isIdentifier(e.name)
        && !e.dotDotDotToken && !e.initializer && (!e.propertyName || ts.isIdentifier(e.propertyName)));
      if (!simple) return null;
      let source = this.emit(init);
      if (!this.isPureAccess(init)) {
        if (elements.length > 1) {
          const temp = `${elements[0].name.text}Source`;
          lines.push(`const ${temp} = ${source};`);
          source = temp;
        } else if (!ts.isCallExpression(init)) {
          source = `(${source})`;
        }
      }
      elements.forEach((element, index) => {
        const name = element.name.text;
        const access = ts.isObjectBindingPattern(decl.name)
          ? `${source}.${(element.propertyName ?? element.name).text}` : `${source}[${index}]`;
        const symbol = this.checker.getSymbolAtLocation(element.name);
        // Only a boxed name writes its type out, and so needs it imported.
        const type = this.typeName(this.checker.getTypeAtLocation(element.name), element, !!symbol && this.boxed.has(symbol), name);
        if (symbol && this.fields.has(symbol)) {
          lines.push(`${this.memberName(name)} = ${access};`);
        } else if (symbol && this.boxed.has(symbol)) {
          this.useRive('rive/box', 'Box');
          lines.push(`const ${name} = new Box<${type ?? 'f64'}>(${access});`);
        } else {
          lines.push(`${keyword} ${name}${type === 'f64' ? ': f64' : ''} = ${access};`);
        }
      });
    }
    return lines.join(`\n${this.indentOf(node)}`);
  }

  emitDeclarationList(node) {
    const keyword = node.flags & ts.NodeFlags.Const ? 'const' : 'let';
    const declarations = node.declarations;
    const anyBoxed = declarations.some((d) => this.boxed.has(this.checker.getSymbolAtLocation(d.name)));
    if (declarations.length > 1 && anyBoxed && !ts.isForStatement(node.parent)) {
      return declarations.map((d) => `${this.declarationKeyword(d, keyword)} ${this.emit(d)}`).join(';\n');
    }
    const first = this.declarationKeyword(declarations[0], keyword);
    let out = first;
    let pos = declarations[0].getFullStart();
    for (const decl of declarations) {
      out += this.slice(pos, decl.getFullStart()) + this.full(decl);
      pos = decl.end;
    }
    return out + this.slice(pos, node.end);
  }

  declarationKeyword(decl, keyword) {
    return this.boxed.has(this.checker.getSymbolAtLocation(decl.name)) ? 'const' : keyword;
  }

  emitDeclaration(node) {
    if (!ts.isIdentifier(node.name)) return this.emitChildren(node);
    const symbol = this.checker.getSymbolAtLocation(node.name);
    const name = node.name.text;
    const init = node.initializer;
    if (symbol && this.boxed.has(symbol)) {
      this.useRive('rive/box', 'Box');
      let type = node.type && node.type.kind !== ts.SyntaxKind.AnyKeyword ? this.emit(node.type) : this.inferVariableType(node);
      if (!type) {
        type = 'Container?';
        this.usePixi('Container');
        this.report(node, `could not infer the type of '${name}'; guessed Container`);
      }
      const value = init ? this.emit(init) : this.defaultValue(type);
      return `${name} = new Box<${type}>(${value})`;
    }
    if (symbol && this.expando.has(symbol)) return `${name} = ${this.emit(init)}`;
    const untyped = !node.type || node.type.kind === ts.SyntaxKind.AnyKeyword;
    if (!untyped) return this.emitChildren(node);
    // A for...of or for...in variable takes its type from what it walks.
    const list = node.parent;
    if (ts.isVariableDeclarationList(list) && (ts.isForOfStatement(list.parent) || ts.isForInStatement(list.parent))) {
      return name;
    }
    if (symbol && this.intSymbols.has(symbol)) return this.emitChildren(node);
    let type = null;
    const checked = this.checker.getTypeAtLocation(node.name);
    if (checked.flags & ts.TypeFlags.NumberLike) {
      type = this.enumName(checked) ?? 'f64';
    } else if (!init || init.kind === ts.SyntaxKind.NullKeyword || ts.isArrayLiteralExpression(init)
      || (ts.isIdentifier(init) && init.text === 'undefined')) {
      type = this.inferVariableType(node);
      if (!type && init && ts.isArrayLiteralExpression(init)) type = this.inferArrayType(node);
      // An array with something in it takes its type from that.
      const filled = !!init && ts.isArrayLiteralExpression(init) && init.elements.length > 0;
      if (!type && !filled) this.report(node, `could not infer the type of '${name}'; annotate it`, true);
    } else if (ts.isObjectLiteralExpression(init)) {
      type = this.inferredDict(symbol) ?? this.usageType(symbol) ?? this.typeName(this.checker.getTypeAtLocation(node.name), node, true, name);
      if (!type) this.report(node, `'${name}' holds an object literal; declare a class for it`, true);
    } else if (ts.isIdentifier(init) && this.startsNull(this.symbolOf(init), init) && this.provenThere(init, this.symbolOf(init))) {
      // Started from a value shown to be there, it holds what TypeScript gave it and not a value that may be missing.
      type = this.typeName(checked, node, true, name);
    }
    const annotation = type ? `: ${type}` : '';
    if (!init) return `${name}${annotation}${type ? ` = ${this.defaultValue(type)}` : ''}`;
    return `${name}${annotation} =${this.full(init)}`;
  }

  // The library type of the slot a variable is first passed to.
  usageType(symbol) {
    let found = null;
    const visit = (node) => {
      if (found) return;
      if (ts.isIdentifier(node) && !this.isDeclarationName(node) && this.symbolOf(node) === symbol) {
        const contextual = this.checker.getContextualType(node);
        const options = contextual?.isUnion() ? contextual.types : contextual ? [contextual] : [];
        const name = options.map((t) => this.typeName(t, node, false)).find((n) => n && libExports().has(n));
        const shape = name ? null : options.map((t) => this.facts.dataShapes.find((known) => known.type === t)).find(Boolean);
        if (name) {
          this.usePixi(name);
          found = name;
        } else if (shape && (shape.exported || shape.file === this.sf)) {
          this.useLocal(shape.name, shape.file);
          found = shape.name;
        } else if (ts.isCallExpression(node.parent) && !this.usageSeen.has(symbol)) {
          // Passed on to a loosely typed parameter, it is what that parameter turns out to be.
          const param = this.checker.getResolvedSignature(node.parent)?.declaration?.parameters?.[node.parent.arguments.indexOf(node)];
          if (param && param.getSourceFile() === this.sf && ts.isIdentifier(param.name) && this.isLooseObject(param)) {
            this.usageSeen.add(symbol);
            found = this.usageType(this.checker.getSymbolAtLocation(param.name));
            this.usageSeen.delete(symbol);
          }
        }
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    return found;
  }

  // Whether a parameter is typed as any object at all, as `Record<string, unknown>` is.
  isLooseObject(param) {
    if (!param.type) return false;
    if (param.type.kind === ts.SyntaxKind.ObjectKeyword) return true;
    const type = this.checker.getTypeFromTypeNode(param.type);
    const info = type.getProperties().length ? null : this.checker.getIndexInfoOfType(type, ts.IndexKind.String);
    return !!info && !!(info.type.flags & (ts.TypeFlags.Unknown | ts.TypeFlags.Any));
  }

  // An array that starts empty takes its type from what is pushed to it.
  inferArrayType(decl) {
    const symbol = this.checker.getSymbolAtLocation(decl.name);
    let found = null;
    const visit = (node) => {
      if (found) return;
      if (ts.isCallExpression(node) && ts.isPropertyAccessExpression(node.expression)
        && node.expression.name.text === 'push' && ts.isIdentifier(node.expression.expression)
        && this.symbolOf(node.expression.expression) === symbol && node.arguments.length > 0) {
        const pushed = node.arguments[0];
        const added = ts.isIdentifier(pushed) ? this.expando.get(this.symbolOf(pushed)) : null;
        const element = added?.name ?? this.expressionType(pushed, decl.name.text.replace(/s$/, ''));
        if (element) found = `Array<${element}>`;
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    return found;
  }

  defaultValue(type) {
    if (type === 'f64') return '0';
    if (type === 'bool') return 'false';
    if (type === 'string') return "''";
    if (type.startsWith('Array<')) return '[]';
    return 'null';
  }

  isNumber(node) {
    const type = this.checker.getTypeAtLocation(node);
    if (type.flags & ts.TypeFlags.NumberLike || this.enumName(type, false)) return true;
    if (ts.isParenthesizedExpression(node)) return this.isNumber(node.expression);
    if (ts.isBinaryExpression(node) && [ts.SyntaxKind.PlusToken, ts.SyntaxKind.MinusToken, ts.SyntaxKind.AsteriskToken,
      ts.SyntaxKind.SlashToken, ts.SyntaxKind.PercentToken].includes(node.operatorToken.kind)) {
      // A Json in arithmetic is read as a number.
      const numeric = (operand) => this.isNumber(operand) || (this.isJson(operand) && !this.isString(operand === node.left ? node.right : node.left));
      return numeric(node.left) && numeric(node.right);
    }
    // A variable declared bare takes its type from what is assigned to it.
    const decl = ts.isIdentifier(node) ? this.symbolOf(node)?.valueDeclaration : null;
    if (decl && ts.isParameter(decl) && !decl.type) {
      return this.expressionType(node) === 'f64'
        || this.inferParameterType(decl.parent, decl.parent.parameters.indexOf(decl)) === 'f64';
    }
    return !!decl && ts.isVariableDeclaration(decl) && !decl.type && !decl.initializer && ts.isIdentifier(decl.name)
      && this.inferVariableType(decl) === 'f64';
  }

  // Whether an expression already reads as true or false.
  isBooleanish(node) {
    let inner = node;
    while (ts.isParenthesizedExpression(inner)) inner = inner.expression;
    if (ts.isPropertyAccessExpression(inner) && this.isMemberTest(inner)) return true;
    if (ts.isPrefixUnaryExpression(inner) && inner.operator === ts.SyntaxKind.ExclamationToken) return true;
    if (ts.isBinaryExpression(inner)) {
      const kind = inner.operatorToken.kind;
      if (kind === ts.SyntaxKind.AmpersandAmpersandToken || kind === ts.SyntaxKind.BarBarToken) {
        return this.isBooleanish(inner.left) || this.isBooleanish(inner.right);
      }
      if (kind >= ts.SyntaxKind.LessThanToken && kind <= ts.SyntaxKind.ExclamationEqualsEqualsToken) return true;
    }
    return !!(this.checker.getNonNullableType(this.checker.getTypeAtLocation(inner)).flags & ts.TypeFlags.BooleanLike);
  }

  // The test JavaScript makes of a value standing where a condition goes.
  truthy(node) {
    if (ts.isPrefixUnaryExpression(node) && node.operator === ts.SyntaxKind.TildeToken) return `${this.emit(node.operand)} != -1`;
    if (this.isBooleanish(node)) return this.emit(node);
    const type = this.checker.getTypeAtLocation(node);
    const bare = this.checker.getNonNullableType(type);
    if (bare.flags & ts.TypeFlags.Any) return this.emit(node);
    if (bare.flags & ts.TypeFlags.NumberLike) {
      if (type === bare) return `${this.parenthesized(node)} != 0`;
      this.usePixi('orElse');
      return `orElse(${this.emitNode(node)}${/\?\./.test(node.getText(this.sf)) ? ' ?? NaN' : ''}, 0) != 0`;
    }
    if (bare.flags & ts.TypeFlags.StringLike) {
      if (type === bare) return `${this.parenthesized(node)} != ''`;
      // Written so AnimaScript follows that a variable which passes is there.
      return ts.isIdentifier(node) ? `(${this.emit(node)} != null && ${this.emit(node)} != '')` : `(${this.emit(node)} ?? '') != ''`;
    }
    return `${this.parenthesized(node)} != null`;
  }

  // A number that may be undefined, which is NaN here.
  isOptionalNumber(node) {
    const type = this.checker.getTypeAtLocation(node);
    if (type.isUnion()) return !!(this.checker.getNonNullableType(type).flags & ts.TypeFlags.NumberLike);
    // A field declared with '!' is undefined until it is set.
    const field = ts.isPropertyAccessExpression(node) ? this.checker.getSymbolAtLocation(node.name)?.valueDeclaration : null;
    return !!field && ts.isPropertyDeclaration(field) && !!field.exclamationToken
      && !!(type.flags & ts.TypeFlags.NumberLike) && !(type.flags & ts.TypeFlags.EnumLike);
  }

  // A flag that may be undefined, which reads as false here.
  isOptionalFlag(node) {
    const type = this.checker.getTypeAtLocation(node);
    const bare = this.checker.getNonNullableType(type);
    return type !== bare && !!(bare.flags & ts.TypeFlags.BooleanLike);
  }

  // JavaScript falls back to a parameter's default when it is handed undefined.
  emitForwarded(node) {
    const call = node.parent;
    if (!call || !(ts.isCallExpression(call) || ts.isNewExpression(call)) || this.forwarding === node) return null;
    const index = call.arguments?.indexOf(node) ?? -1;
    if (index < 0 || call.arguments.slice(0, index).some(ts.isSpreadElement)) return null;
    const nothing = ts.isIdentifier(node) && node.text === 'undefined';
    const type = this.checker.getTypeAtLocation(node);
    if (!nothing && !(type.isUnion() && type.types.some((t) => t.flags & ts.TypeFlags.Undefined))) return null;
    const param = this.checker.getResolvedSignature(call)?.declaration?.parameters?.[index];
    let init = param?.initializer;
    if (!init || param.dotDotDotToken || !this.isOwnFile(param.getSourceFile())) return null;
    if (ts.isPrefixUnaryExpression(init) && init.operator === ts.SyntaxKind.MinusToken) init = init.operand;
    const bare = this.checker.getNonNullableType(type);
    const flag = !!(bare.flags & ts.TypeFlags.BooleanLike);
    const simple = ts.isNumericLiteral(init) || ts.isStringLiteralLike(init)
      || init.kind === ts.SyntaxKind.FalseKeyword || init.kind === ts.SyntaxKind.TrueKeyword;
    const fallback = param.initializer.getText();
    if (nothing && simple) return fallback;
    // A default that makes a fresh value from nothing around it is made here instead.
    const fresh = (value) => ts.isNumericLiteral(value) || ts.isStringLiteralLike(value)
      || ((ts.isNewExpression(value) || ts.isArrayLiteralExpression(value)) && (value.arguments ?? value.elements ?? []).every(fresh));
    if (nothing && param.getSourceFile() === this.sf && fresh(param.initializer)) return this.emit(param.initializer);
    if (flag && init.kind === ts.SyntaxKind.FalseKeyword) return null;
    if (!simple || flag) {
      this.report(node, `'${param.name.getText()}' does not fall back to its default when this is missing; pass the default here`);
      return null;
    }
    this.forwarding = node;
    const value = this.emit(node);
    this.forwarding = null;
    if (!(bare.flags & ts.TypeFlags.NumberLike)) return `(${value} ?? ${fallback})`;
    this.usePixi('orElse');
    return `orElse(${value}, ${fallback})`;
  }

  isString(node) {
    return !!(this.checker.getTypeAtLocation(node).flags & ts.TypeFlags.StringLike);
  }

  // A number where text is wanted, printed as JavaScript prints it.
  asText(node) {
    const given = this.checker.getTypeAtLocation(node);
    if (given.flags & (ts.TypeFlags.Null | ts.TypeFlags.Undefined)) return given.flags & ts.TypeFlags.Null ? "'null'" : "'undefined'";
    const type = this.checker.getNonNullableType(given);
    // JavaScript prints an object with no toString of its own this way.
    if (type.flags & ts.TypeFlags.Object && !this.checker.isArrayType(type) && !type.getCallSignatures().length
      && type.getProperty('toString')?.declarations?.every((d) => !this.isOwnFile(d.getSourceFile())) !== false
      && type.getSymbol()?.declarations?.every((d) => this.isOwnFile(d.getSourceFile()))) return "'[object Object]'";
    const emitted = this.emit(node);
    if (type.flags & ts.TypeFlags.BooleanLike) return `(${emitted} ? 'true' : 'false')`;
    // JavaScript prints a chain that broke as undefined.
    if (ts.isOptionalChain(node) && type.flags & ts.TypeFlags.StringLike) return `(${emitted} ?? 'undefined')`;
    if (!this.isNumber(node)) return emitted;
    this.usePixi('str');
    return `str(${emitted})`;
  }

  emitBinary(node) {
    const kind = node.operatorToken.kind;
    const between = (left, right) => left + this.slice(node.left.end, node.operatorToken.getStart(this.sf))
      + this.emit(node.operatorToken) + this.slice(node.operatorToken.end, node.right.getStart(this.sf)) + right;
    if (kind === ts.SyntaxKind.PlusToken && (this.isString(node.left) || this.isString(node.right))) {
      return between(this.asText(node.left), this.asText(node.right));
    }
    if (kind === ts.SyntaxKind.PlusEqualsToken && this.isString(node.left)) {
      return between(this.emit(node.left), this.asText(node.right));
    }
    // Two whole numbers divide as integers in AnimaScript, never in JavaScript.
    if (kind === ts.SyntaxKind.SlashToken && this.isIntExpression(node.left) && this.isIntExpression(node.right)) {
      return between(`<f64>${this.parenthesized(node.left)}`, this.emit(node.right));
    }
    if (kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left)
      && POINT_FIELDS.has(node.left.name.text) && this.isNumber(node.right) && !this.isNumber(node.left)) {
      return `${this.emit(node.left)}.set(${this.emit(node.right)})`;
    }
    // Pixi copies a point assigned to one of these; a field would share it.
    if (kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left)
      && POINT_FIELDS.has(node.left.name.text) && (ts.isPropertyAccessExpression(node.right) || ts.isIdentifier(node.right))
      && /Point/.test(this.checker.typeToString(this.checker.getTypeAtLocation(node.left)))) {
      return `${this.emit(node.left)}.copyFrom(${this.emit(node.right)})`;
    }
    if (kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left)
      && node.left.name.text === 'filters' && this.isOneFilter(node.right)) {
      return `${this.emit(node.left)} = [${this.emit(node.right)}]`;
    }
    if (kind === ts.SyntaxKind.BarBarToken && !this.isCondition(node) && this.yieldsValue(node)) {
      const helper = this.isNumber(node.right) ? 'either' : 'eitherText';
      const missing = helper === 'eitherText' && this.checker.getTypeAtLocation(node.left).isUnion() ? " ?? ''" : '';
      return this.fallback(helper, `${this.emit(node.left)}${missing}`, node.right);
    }
    if ((kind === ts.SyntaxKind.AmpersandAmpersandToken || kind === ts.SyntaxKind.BarBarToken)
      && this.isBooleanish(node.left) !== this.isBooleanish(node.right)) {
      return between(this.truthy(node.left), this.truthy(node.right));
    }
    if (kind === ts.SyntaxKind.QuestionQuestionToken && ts.isElementAccessExpression(node.left) && this.dictType(node.left.expression)) {
      const dict = this.emit(node.left.expression);
      const key = this.emit(node.left.argumentExpression);
      return `(${dict}.has(${key}) ? ${dict}[${key}] : ${this.emit(node.right)})`;
    }
    // A missing number is NaN and missing text is empty, in a list as in an optional field.
    if (kind === ts.SyntaxKind.QuestionQuestionToken && ts.isElementAccessExpression(node.left)
      && (this.isNumber(node.left) || this.isString(node.left))
      && this.checker.isArrayType(this.checker.getTypeAtLocation(node.left.expression))) {
      return this.fallback(this.isNumber(node.left) ? 'orElse' : 'eitherText', this.emit(node.left), node.right);
    }
    if (kind === ts.SyntaxKind.QuestionQuestionToken && !this.guardsIndex(node.left) && !ts.isElementAccessExpression(node.left)
      && !this.isOptionalNumber(node.left)
      && this.checker.getTypeAtLocation(node.left).flags & (ts.TypeFlags.NumberLike | ts.TypeFlags.StringLike | ts.TypeFlags.BooleanLike)) {
      return this.emit(node.left);
    }
    if (kind === ts.SyntaxKind.QuestionQuestionToken && this.isOptionalFlag(node.left)) {
      if (node.right.kind !== ts.SyntaxKind.FalseKeyword) this.report(node, MISSING_FLAG, true);
      return this.emit(node.left);
    }
    if (kind === ts.SyntaxKind.EqualsToken && this.checker.getTypeAtLocation(node.left).flags & ts.TypeFlags.EnumLike
      && !(this.checker.getTypeAtLocation(node.right).flags & ts.TypeFlags.EnumLike) && this.isNumber(node.right)) {
      const target = this.checker.getTypeAtLocation(node.left);
      const name = this.enumName(target) ?? (target.aliasSymbol ?? target.symbol)?.name;
      if (name) return between(this.emit(node.left), `<${name}>${this.parenthesized(node.right)}`);
    }
    if (kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left) && node.left.name.text === 'text'
      && this.isNumber(node.right) && !this.isNumber(node.left)) {
      return between(this.emit(node.left), this.asText(node.right));
    }
    if (kind === ts.SyntaxKind.EqualsToken && ts.isPropertyAccessExpression(node.left) && node.left.name.text === 'length'
      && this.checker.isArrayType(this.checker.getTypeAtLocation(node.left.expression)) && !this.isIntegerLiteral(node.right)) {
      // A list that grows this way gets holes in JavaScript, which only a list of nullable items can hold here.
      const element = this.checker.getTypeArguments(this.checker.getTypeAtLocation(node.left.expression))[0];
      const name = element && this.typeName(element, node, false);
      const fill = element !== this.checker.getNonNullableType(element) && name !== 'f64' ? 'null'
        : name === 'f64' ? 'NaN' : name === 'string' ? "''" : name === 'bool' ? 'false' : null;
      if (fill && ts.isExpressionStatement(node.parent)) {
        this.usePixi('resize');
        return `resize(${this.emit(node.left.expression)}, ${this.emit(node.right)}, ${fill})`;
      }
      return between(this.emit(node.left), this.isIntExpression(node.right) ? this.emit(node.right) : `<i32>${this.parenthesized(node.right)}`);
    }
    if (kind === ts.SyntaxKind.QuestionQuestionToken && this.isOptionalNumber(node.left)) {
      const chained = /\?\./.test(node.left.getText(this.sf)) ? ' ?? NaN' : '';
      return this.fallback('orElse', `${this.emit(node.left)}${chained}`, node.right);
    }
    const equality = { [ts.SyntaxKind.EqualsEqualsEqualsToken]: '', [ts.SyntaxKind.EqualsEqualsToken]: '',
      [ts.SyntaxKind.ExclamationEqualsEqualsToken]: '!', [ts.SyntaxKind.ExclamationEqualsToken]: '!' }[kind];
    // A value TypeScript types as always there is missing only as the NaN or empty text a read past the end gives.
    if (equality !== undefined && isAbsent(node.right) && (this.isOptionalNumber(node.left) || this.isNumber(node.left))) {
      return `${equality}isNaN(${this.emit(node.left)})`;
    }
    if (equality !== undefined && isAbsent(node.right) && this.isString(node.left)) {
      return `${this.emit(node.left)} ${equality ? '!=' : '=='} ''`;
    }
    if (equality !== undefined && this.isOptionalNumber(node.left) && this.isOptionalNumber(node.right)) {
      this.usePixi('sameNumber');
      return `${equality}sameNumber(${this.emit(node.left)}, ${this.emit(node.right)})`;
    }
    if (equality !== undefined && this.isOptionalFlag(node.left)
      && (isAbsent(node.right) || node.right.kind === ts.SyntaxKind.FalseKeyword)) {
      this.report(node, MISSING_FLAG, true);
    }
    if (kind === ts.SyntaxKind.InKeyword && this.dictType(node.right)) {
      return `${this.emit(node.right)}.has(${this.emit(node.left)})`;
    }
    if (kind === ts.SyntaxKind.BarToken && this.isIntegerLiteral(node.right) && node.right.text === '0') {
      return `<f64><i32>${this.parenthesized(node.left)}`;
    }
    const bits = BITWISE.get(kind);
    if (bits && [node.left, node.right].every((operand) => this.isNumber(operand) || this.isJson(operand))) {
      this.usePixi('int32');
      const side = (operand) => `${bits.unsigned ? '<u32>' : ''}int32(${this.emit(operand)})`;
      const value = `<f64>(${side(node.left)} ${bits.operator} ${side(node.right)})`;
      return bits.assigns ? `${this.emit(node.left)} = ${value}` : value;
    }
    return this.emitChildren(node);
  }

  parenthesized(node) {
    const emitted = this.emit(node);
    return ts.isIdentifier(node) || ts.isParenthesizedExpression(node) || ts.isNumericLiteral(node)
      || ts.isPropertyAccessExpression(node) || ts.isCallExpression(node) ? emitted : `(${emitted})`;
  }

  emitTemplate(node) {
    let out = this.slice(node.getStart(this.sf), node.head.end);
    for (const span of node.templateSpans) {
      out += this.asText(span.expression) + this.slice(span.expression.end, span.end);
    }
    return out;
  }

  emitShorthand(node) {
    const symbol = this.checker.getShorthandAssignmentValueSymbol(node);
    const name = node.name.text;
    if (symbol && this.boxed.has(symbol)) return `${name}: ${name}.value`;
    if (symbol && this.fields.has(symbol)) return `${name}: ${this.memberName(name)}`;
    const wrap = this.uiWrap(node.name);
    return wrap ? `${name}: ${wrap(name)}` : name;
  }

  emitThis(node) {
    const fn = this.thisOwner(node);
    if (fn && this.selfFns.has(fn)) return 'self';
    return 'this';
  }

  thisOwner(node) {
    let current = node.parent;
    while (current && (ts.isArrowFunction(current) || !ts.isFunctionLike(current))) {
      if (ts.isSourceFile(current)) return null;
      current = current.parent;
    }
    return current;
  }

  needsAssert(expression) {
    if (ts.isPropertyAccessExpression(expression) && NULLABLE_MEMBERS.has(expression.name.text)) return true;
    if (ts.isIdentifier(expression)) {
      const symbol = this.symbolOf(expression);
      if (symbol && this.fields.get(symbol)) return this.fields.get(symbol).endsWith('?');
      if (symbol && this.boxed.has(symbol)) {
        const decl = symbol.valueDeclaration;
        const type = decl.type ? this.emit(decl.type) : (this.inferVariableType(decl) ?? 'Container?');
        return type.endsWith('?');
      }
      return this.maybeNull(expression);
    }
    return false;
  }

  maybeNull(identifier) {
    const symbol = this.symbolOf(identifier);
    return this.startsNull(symbol, identifier) && !this.provenThere(identifier, symbol);
  }

  // A value that may be null here though TypeScript reads it as there: a variable started from a read
  // that answers null past a list's end, or one TypeScript narrowed by a test AnimaScript does not follow.
  startsNull(symbol, use) {
    const decl = symbol?.valueDeclaration;
    if (!decl || !(ts.isVariableDeclaration(decl) || ts.isParameter(decl))) return false;
    const init = ts.isVariableDeclaration(decl) && !decl.type ? decl.initializer : null;
    if (init && ts.isElementAccessExpression(init)) {
      return this.isNumber(init.argumentExpression) && this.tolerantRead(init, this.checker.getTypeAtLocation(init.expression)) === 'at';
    }
    if (init && ts.isCallExpression(init) && this.takenHelper(init)?.endsWith('From')) return true;
    const declared = this.checker.getTypeOfSymbol(symbol);
    const here = this.checker.getTypeAtLocation(use);
    return declared.isUnion() && declared.types.some((member) => member.flags & (ts.TypeFlags.Null | ts.TypeFlags.Undefined))
      && here === this.checker.getNonNullableType(here);
  }

  // Whether a test AnimaScript follows already shows the variable is there at this use.
  provenThere(use, symbol) {
    const names = (node) => ts.isIdentifier(node) && this.symbolOf(node) === symbol;
    const shows = (node, when) => {
      if (ts.isParenthesizedExpression(node)) return shows(node.expression, when);
      if (ts.isPrefixUnaryExpression(node) && node.operator === ts.SyntaxKind.ExclamationToken) return shows(node.operand, !when);
      if (names(node)) return when;
      if (!ts.isBinaryExpression(node)) return false;
      const kind = node.operatorToken.kind;
      if (kind === (when ? ts.SyntaxKind.AmpersandAmpersandToken : ts.SyntaxKind.BarBarToken)) return shows(node.left, when) || shows(node.right, when);
      const differs = kind === ts.SyntaxKind.ExclamationEqualsToken || kind === ts.SyntaxKind.ExclamationEqualsEqualsToken;
      const equals = kind === ts.SyntaxKind.EqualsEqualsToken || kind === ts.SyntaxKind.EqualsEqualsEqualsToken;
      return (when ? differs : equals) && ((names(node.left) && isAbsent(node.right)) || (names(node.right) && isAbsent(node.left)));
    };
    const leaves = (statement) => {
      const last = ts.isBlock(statement) ? statement.statements.at(-1) : statement;
      return !!last && (ts.isReturnStatement(last) || ts.isThrowStatement(last) || ts.isContinueStatement(last) || ts.isBreakStatement(last));
    };
    const there = (value) => !!value && this.checker.getNonNullableType(this.checker.getTypeAtLocation(value)) === this.checker.getTypeAtLocation(value);
    const assigns = (node) => (ts.isBinaryExpression(node) && names(node.left)
      && node.operatorToken.kind >= ts.SyntaxKind.FirstAssignment && node.operatorToken.kind <= ts.SyntaxKind.LastAssignment)
      || (ts.isVariableDeclaration(node) && names(node.name) && !!node.type && there(node.initializer))
      || (!ts.isFunctionLike(node) && !!ts.forEachChild(node, assigns));
    for (let child = use, parent = use.parent; parent; child = parent, parent = parent.parent) {
      if (ts.isIfStatement(parent) && child !== parent.expression && shows(parent.expression, child === parent.thenStatement)) return true;
      if (ts.isConditionalExpression(parent) && child !== parent.condition && shows(parent.condition, child === parent.whenTrue)) return true;
      if (ts.isBinaryExpression(parent) && child === parent.right) {
        const kind = parent.operatorToken.kind;
        if (kind === ts.SyntaxKind.AmpersandAmpersandToken && shows(parent.left, true)) return true;
        if (kind === ts.SyntaxKind.BarBarToken && shows(parent.left, false)) return true;
      }
      if ((ts.isWhileStatement(parent) || ts.isForStatement(parent)) && child === parent.statement
        && (parent.expression ?? parent.condition) && shows(parent.expression ?? parent.condition, true)) return true;
      // A loop that assigns the variable forgets what was shown before it.
      if (ts.isIterationStatement(parent, false) && assigns(parent)) return false;
      if (!ts.isBlock(parent)) continue;
      for (const earlier of parent.statements.slice(0, parent.statements.indexOf(child)).reverse()) {
        if (ts.isIterationStatement(earlier, false) && assigns(earlier)) return false;
        if (assigns(earlier) || (ts.isIfStatement(earlier) && !earlier.elseStatement && shows(earlier.expression, false)
          && leaves(earlier.thenStatement))) return true;
      }
    }
    return false;
  }

  // A test of whether an object has an optional member of an interface that became a base class, which always has it.
  isMemberTest(node) {
    if (!this.isCondition(node)) return false;
    const declared = this.checker.getSymbolAtLocation(node.name)?.declarations?.[0];
    return !!declared?.questionToken && ts.isInterfaceDeclaration(declared.parent)
      && this.isBaseInterface(this.checker.getSymbolAtLocation(declared.parent.name));
  }

  // A member upstream has and the Spine port leaves out, said by name where the compile would not.
  reportMissingSpine(node) {
    const owner = this.checker.getTypeAtLocation(node.expression).getSymbol();
    if (!this.isSpine(owner) || this.checker.getSymbolAtLocation(node.name)) return;
    if (ts.isIdentifier(node.expression) && this.expando.has(this.symbolOf(node.expression))) return;
    this.report(node.name, `the Spine port has no '${owner.name}.${node.name.text}'`, true);
  }

  emitPropertyAccess(node) {
    this.reportMissingSpine(node);
    const called = ts.isCallExpression(node.parent) && node.parent.expression === node;
    const reads = !called && !ts.isPropertyAccessExpression(node.parent) && !this.isWriteTarget(node);
    if (reads && this.isMemberTest(node)) return 'true';
    if (reads && ts.isIdentifier(node.expression) && node.expression.text === 'Math') {
      // A Math function is not a value here, so one handed over becomes a function that calls it.
      const signature = this.checker.getTypeAtLocation(node).getCallSignatures()[0];
      if (signature && !signature.parameters.some((p) => p.valueDeclaration?.dotDotDotToken)) {
        const names = signature.parameters.map((p) => p.name);
        return `(${names.map((name) => `${name}: f64`).join(', ')}): f64 => Math.${node.name.text}(${names.join(', ')})`;
      }
    }
    if (reads && node.expression.kind === ts.SyntaxKind.ThisKeyword && (this.isOwnMethod(node) || this.takesFewer(node))) {
      const value = this.emitMethodValue(node, [], node);
      if (value) return value;
    }
    const object = this.emit(node.expression);
    if (this.isAssetMap(node.expression) && !called) return `${object}.get('${node.name.text}')`;
    const assert = !node.questionDotToken && this.needsAssert(node.expression) ? '!' : '';
    const name = node.name.text;
    if (!called && this.dictType(node.expression)) return `${object}['${name}']`;
    if (name === 'toString' && this.isNumber(node.expression) && ts.isCallExpression(node.parent)
      && node.parent.expression === node && node.parent.arguments.length === 0) {
      // Rewritten by the call.
      return `${object}.toString`;
    }
    const renamed = called && GRAPHICS_V7.has(name)
      && this.checker.getTypeAtLocation(node.expression).getSymbol()?.name === 'Graphics' ? GRAPHICS_V7.get(name) : name;
    const receiver = this.checker.getTypeAtLocation(node.expression);
    const certain = node.questionDotToken && !(receiver.flags & ts.TypeFlags.Any) && this.checker.getNonNullableType(receiver) === receiver
      && !ts.isElementAccessExpression(node.expression)
      && !(ts.isIdentifier(node.expression) && this.maybeNull(node.expression));
    const dot = certain ? '.' : this.slice(node.expression.end, node.name.getStart(this.sf));
    return `${object}${assert}${dot}${renamed}`;
  }

  isCondition(node) {
    const parent = node.parent;
    return (ts.isIfStatement(parent) && parent.expression === node) || (ts.isConditionalExpression(parent) && parent.condition === node)
      || (ts.isPrefixUnaryExpression(parent) && parent.operator === ts.SyntaxKind.ExclamationToken)
      || (ts.isBinaryExpression(parent) && [ts.SyntaxKind.AmpersandAmpersandToken, ts.SyntaxKind.BarBarToken].includes(parent.operatorToken.kind)
        && (this.isCondition(parent) || (parent.left === node && !this.yieldsValue(parent))))
      || (ts.isParenthesizedExpression(parent) && this.isCondition(parent));
  }

  // `a || b` read for a number or text, not for whether it holds.
  yieldsValue(node) {
    const flags = this.checker.getNonNullableType(this.checker.getTypeAtLocation(node)).flags;
    return !!(flags & (ts.TypeFlags.NumberLike | ts.TypeFlags.StringLike)) && !ts.isExpressionStatement(node.parent)
      && !ts.isIfStatement(node.parent) && !ts.isWhileStatement(node.parent) && !ts.isDoStatement(node.parent);
  }

  isWriteTarget(node) {
    const parent = node.parent;
    return ts.isBinaryExpression(parent) && parent.left === node
      && parent.operatorToken.kind >= ts.SyntaxKind.FirstAssignment && parent.operatorToken.kind <= ts.SyntaxKind.LastAssignment;
  }

  emitElementAccess(node) {
    const object = this.emit(node.expression);
    const argument = node.argumentExpression;
    // A dictionary's keys are text, as a JavaScript object's are.
    let index = this.isNumber(argument) && this.dictType(node.expression) ? this.asText(argument) : this.emit(argument);
    // A spritesheet's frames and a multi asset load are Maps by name here.
    const named = ts.isPropertyAccessExpression(node.expression)
      && ['textures', 'animations', 'frames'].includes(node.expression.name.text);
    if (this.isString(argument) && (named || this.isAssetMap(node.expression))) return `${object}.get(${index})`;
    const objectType = this.checker.getTypeAtLocation(node.expression);
    // A number the code goes on to compare with undefined is NaN when its key was never set, as a missing number is everywhere.
    if (this.dictType(node.expression, false) === 'Dict<f64>' && !this.isWriteTarget(node) && this.isNullTested(node, false) && this.usePixi('dictNumber')) {
      return `dictNumber(${object}, ${index})`;
    }
    if (this.isString(node.expression) && this.isNumber(argument) && !this.isWriteTarget(node)) {
      return `${object}.charAt(${this.isIntExpression(argument) ? index : `<i32>${this.parenthesized(argument)}`})`;
    }
    // A member reached by its name in brackets, usually to step past `private`.
    if (ts.isStringLiteral(argument) && /^[A-Za-z_$][\w$]*$/.test(argument.text) && !this.dictType(node.expression)
      && !this.checker.isArrayType(objectType) && objectType.getProperty(argument.text)) return `${object}.${argument.text}`;
    const arrayLike = this.checker.isArrayType(objectType) || objectType.getSymbol()?.name === 'ArrayLike'
      || (!!(objectType.flags & ts.TypeFlags.Any) && !!this.expressionType(node.expression)?.startsWith('Array<'))
      || (objectType.isUnion() && objectType.types.some((member) => this.checker.isArrayType(member)));
    // JavaScript reads past the end of a list as undefined, which `?.` then guards.
    if (arrayLike && node.parent.questionDotToken && node.parent.expression === node) {
      this.usePixi('at');
      return `at(${object}, ${index})`;
    }
    const tolerant = arrayLike && this.isNumber(argument) ? this.tolerantRead(node, objectType) : null;
    if (tolerant) {
      this.usePixi(tolerant);
      return `${tolerant}(${object}, ${index})`;
    }
    if (arrayLike && this.isNumber(argument) && !this.isIntExpression(argument)) index = `<i32>${this.parenthesized(argument)}`;
    return `${object}[${index}]`;
  }

  // JavaScript reads past the end of a list as undefined where AnimaScript traps. A read that may land there,
  // of text, a number, a list with gaps or a value the code then tests, goes through a helper that answers as JavaScript does.
  tolerantRead(node, listType) {
    const parent = node.parent;
    const written = this.isWriteTarget(node) || ts.isDeleteExpression(parent)
      || ((ts.isPrefixUnaryExpression(parent) || ts.isPostfixUnaryExpression(parent))
        && [ts.SyntaxKind.PlusPlusToken, ts.SyntaxKind.MinusMinusToken].includes(parent.operator));
    if (written || !this.checker.isArrayType(listType) || this.indexInRange(node)) return null;
    const element = this.checker.getTypeArguments(listType)[0];
    if (element && element.flags & ts.TypeFlags.Any && this.isJson(node)) return 'jsonAt';
    if (!element || element.flags & (ts.TypeFlags.Any | ts.TypeFlags.EnumLike)) return null;
    if (element !== this.checker.getNonNullableType(element)) return this.typeName(element, node, false) === 'f64' ? 'numberAt' : 'at';
    const name = this.typeName(element, node, false);
    if (name === 'f64') return 'numberAt';
    if (name === 'string') return 'textAt';
    return name && name !== 'bool' && this.isNullTested(node) ? 'at' : null;
  }

  // `pop` and `shift` answer undefined for an empty list in JavaScript and trap here. Where the code
  // tests what it got, or the list holds numbers, a helper answers null or NaN instead.
  emitTaken(node) {
    const helper = this.takenHelper(node);
    if (!helper) return null;
    this.usePixi(helper);
    return `${helper}(${this.emit(node.expression.expression)})`;
  }

  takenHelper(node) {
    const callee = node.expression;
    if (!ts.isPropertyAccessExpression(callee) || node.arguments.length || !['pop', 'shift'].includes(callee.name.text)) return null;
    const listType = this.checker.getTypeAtLocation(callee.expression);
    if (!this.checker.isArrayType(listType) || ts.isExpressionStatement(node.parent)) return null;
    const element = this.checker.getTypeArguments(listType)[0];
    if (!element || element.flags & (ts.TypeFlags.Any | ts.TypeFlags.EnumLike)) return null;
    const name = this.typeName(element, node, false);
    if (name === 'f64') return `${callee.name.text}Number`;
    return name && name !== 'bool' && name !== 'string' && this.isNullTested(node) ? `${callee.name.text}From` : null;
  }

  // An index a loop over the same list keeps inside it.
  indexInRange(node) {
    const index = node.argumentExpression;
    if (!ts.isIdentifier(index)) return false;
    const symbol = this.symbolOf(index);
    const list = node.expression.getText(this.sf);
    for (let current = node.parent; current; current = current.parent) {
      if (ts.isForStatement(current) && current.condition && ts.isBinaryExpression(current.condition)
        && current.condition.operatorToken.kind === ts.SyntaxKind.LessThanToken && ts.isIdentifier(current.condition.left)
        && this.symbolOf(current.condition.left) === symbol && current.condition.right.getText(this.sf) === `${list}.length`) return true;
      if ((ts.isArrowFunction(current) || ts.isFunctionExpression(current)) && current.parameters[1]
        && this.checker.getSymbolAtLocation(current.parameters[1].name) === symbol && ts.isCallExpression(current.parent)
        && ts.isPropertyAccessExpression(current.parent.expression) && current.parent.expression.expression.getText(this.sf) === list) return true;
    }
    return false;
  }

  isNullTest(node, conditions = true) {
    const parent = node.parent;
    if ((conditions && this.isCondition(node)) || (parent.questionDotToken && parent.expression === node)) return true;
    if (!ts.isBinaryExpression(parent)) return false;
    const other = parent.left === node ? parent.right : parent.left;
    const kind = parent.operatorToken.kind;
    if (kind === ts.SyntaxKind.QuestionQuestionToken) return parent.left === node;
    return kind >= ts.SyntaxKind.EqualsEqualsToken && kind <= ts.SyntaxKind.ExclamationEqualsEqualsToken
      && isAbsent(other);
  }

  // Whether a read's value is checked for being there, at once or through the variable it starts.
  isNullTested(node, conditions = true) {
    if (this.isNullTest(node, conditions)) return true;
    const decl = node.parent;
    if (!ts.isVariableDeclaration(decl) || decl.initializer !== node || decl.type || !ts.isIdentifier(decl.name)) return false;
    const symbol = this.checker.getSymbolAtLocation(decl.name);
    let scope = decl.parent;
    while (scope && !ts.isBlock(scope) && !ts.isSourceFile(scope) && !ts.isForStatement(scope)) scope = scope.parent;
    let found = false;
    const visit = (child) => {
      if (found) return;
      if (ts.isIdentifier(child) && child !== decl.name && this.checker.getSymbolAtLocation(child) === symbol && this.isNullTest(child, conditions)) found = true;
      else ts.forEachChild(child, visit);
    };
    if (scope) visit(scope);
    return found;
  }

  // Whether a chain's `?.` stands on a list index, which TypeScript types as always there.
  guardsIndex(node) {
    let current = node;
    while (current && (ts.isPropertyAccessExpression(current) || ts.isCallExpression(current) || ts.isElementAccessExpression(current)
      || ts.isParenthesizedExpression(current) || ts.isNonNullExpression(current))) {
      if (current.questionDotToken && ts.isElementAccessExpression(current.expression)) return true;
      current = current.expression;
    }
    return false;
  }

  withFollowing(statement, code) {
    if (!this.following.length) return code;
    const lines = this.following.splice(0);
    const indent = this.indentOf(statement);
    return [...(code.trim() ? [code] : []), ...lines].join(`\n${indent}`);
  }

  // Object.assign(target, source) as the target, its fields set one by one after the statement.
  emitObjectAssign(node) {
    const [target, source] = node.arguments;
    const parent = node.parent;
    let receiver = null;
    let result = this.emit(target);
    if (ts.isVariableDeclaration(parent) && ts.isIdentifier(parent.name)) {
      const symbol = this.checker.getSymbolAtLocation(parent.name);
      receiver = this.fields.has(symbol) ? this.memberName(parent.name.text) : parent.name.text;
    } else if (ts.isExpressionStatement(parent) && this.isPureAccess(target)) {
      receiver = result;
      result = '';
    }
    if (!receiver) return null;
    if (ts.isObjectLiteralExpression(source)) {
      for (const property of source.properties) {
        if (ts.isShorthandPropertyAssignment(property)) {
          this.following.push(`${receiver}.${property.name.text} = ${this.emit(property.name)};`);
        } else if (ts.isPropertyAssignment(property) && ts.isIdentifier(property.name)) {
          this.following.push(`${receiver}.${property.name.text} = ${this.emit(property.initializer)};`);
        } else {
          return null;
        }
      }
      return result;
    }
    if (!this.isPureAccess(source)) return null;
    const from = this.emit(source);
    for (const property of this.checker.getTypeAtLocation(source).getProperties()) {
      this.following.push(`${receiver}.${property.name} = ${from}.${property.name};`);
    }
    return result;
  }

  isGsapCall(node) {
    const declaration = this.checker.getResolvedSignature(node)?.declaration;
    return !!declaration && declaration.getSourceFile().fileName === GSAP_TYPES;
  }

  // A call into the tween library: its vars and timeline positions change shape.
  emitGsapCall(node) {
    const callee = node.expression;
    const method = ts.isPropertyAccessExpression(callee) ? callee.name.text : '';
    const args = [...node.arguments];
    if (method === 'random' && args.length === 1) {
      return `${this.emit(callee.expression)}.pick(${this.emit(args[0])})`;
    }
    const onTimeline = this.checker.typeToString(this.checker.getTypeAtLocation(callee.expression)) === 'Timeline';
    let position = -1;
    if (onTimeline) {
      if (method === 'call' && args.length > 1) {
        const params = args.splice(1, 1)[0];
        if (params.kind !== ts.SyntaxKind.NullKeyword && !(ts.isArrayLiteralExpression(params) && !params.elements.length)) {
          this.report(params, 'a timeline call passes no parameters here; capture them in the callback', true);
        }
      }
      position = method === 'fromTo' ? 3 : ['to', 'from', 'set'].includes(method) ? 2 : 1;
    }
    const target = ['to', 'from', 'fromTo', 'set'].includes(method) ? args[0] : null;
    const emitted = args.map((arg, index) => {
      if (index === position && this.isNumber(arg)) {
        return ts.isNumericLiteral(arg) ? `'${arg.text}'` : `${this.parenthesized(arg)}.toString()`;
      }
      const vars = ts.isObjectLiteralExpression(arg) && this.checker.getContextualType(arg);
      if (vars && this.checker.typeToString(vars) === 'TweenVars') return this.emitGsapVars(arg, target);
      if (arg === target && !this.isTweenable(arg)) {
        // The vars reach the object themselves; the stand in lets killTweensOf find the tween.
        this.usePixi('standIn');
        return `standIn(${this.emit(arg)})`;
      }
      return this.emit(arg);
    });
    return `${this.emit(callee)}(${emitted.join(', ')})`;
  }

  isTweenable(node) {
    let type = this.checker.getNonNullableType(this.checker.getTypeAtLocation(node));
    if (this.checker.isArrayType(type)) type = this.checker.getTypeArguments(type)[0];
    // 'this' is typed as a parameter bounded by its class.
    if (type.flags & ts.TypeFlags.TypeParameter) type = this.checker.getBaseConstraintOfType(type) ?? type;
    const seen = new Set();
    const visit = (t) => {
      if (!t || seen.has(t)) return false;
      seen.add(t);
      // A value the checker cannot type is taken to be a display object.
      if (t.flags & (ts.TypeFlags.Any | ts.TypeFlags.Unknown | ts.TypeFlags.Never)) return true;
      const name = t.getSymbol()?.name;
      if (name === 'Container' || name === 'Point' || name === 'ObservablePoint') return true;
      const declared = t.target ?? t;
      if (!(declared.objectFlags & ts.ObjectFlags.ClassOrInterface)) return false;
      return this.checker.getBaseTypes(declared).some(visit);
    };
    return visit(type);
  }

  // A function value or 'random(a, b)' is worked out per target.
  gsapEach(name, init) {
    if (ts.isStringLiteralLike(init)) {
      const random = init.text.match(/^random\(([^)]*)\)$/);
      return random ? `(index: f64): f64 => gsap.utils.random(${random[1]})` : null;
    }
    if (!ts.isArrowFunction(init) && !ts.isFunctionExpression(init)) return null;
    if (init.parameters.length > 1 || ts.isBlock(init.body)) {
      this.report(init, `write the value of '${name}' as an expression of the target's index`, true);
      return null;
    }
    const index = init.parameters.length ? init.parameters[0].name.getText(this.sf) : 'index';
    return `(${index}: f64): f64 => ${this.emit(init.body)}`;
  }

  emitGsapVars(literal, target) {
    const plain = [];
    const by = [];
    const each = [];
    const props = [];
    const tweenable = !target || this.isTweenable(target);
    const add = (property, plugin) => {
      if (!ts.isPropertyAssignment(property) && !ts.isShorthandPropertyAssignment(property)) {
        this.report(property, 'this tween value has no mechanical port', true);
        return;
      }
      let name = property.name.getText(this.sf);
      const init = ts.isShorthandPropertyAssignment(property) ? property.name : property.initializer;
      if (name === 'pixi' && ts.isObjectLiteralExpression(init)) {
        for (const inner of init.properties) add(inner, true);
        return;
      }
      if (plugin && PIXI_PLUGIN_NAMES.has(name)) name = PIXI_PLUGIN_NAMES.get(name);
      const config = /^(on[A-Z]|duration$|delay$|ease$|repeat|yoyo$|stagger|paused$|defaults$|keyframes$|physics2D$)/.test(name);
      if (!config && (!tweenable || !tweenFields().has(name))) {
        // Reached through code: any number on any object.
        const owner = target && this.isPureAccess(target) && this.isNumber(init)
          ? this.typeName(this.checker.getNonNullableType(this.checker.getTypeAtLocation(target)), target) : null;
        if (!owner) {
          this.report(property, `tweens do not know '${name}' here; tween it from onUpdate instead`, true);
          plain.push(this.emit(property));
          return;
        }
        this.registerType(owner);
        props.push(`tweenProp<${owner}>(${this.emit(target)}, (o: ${owner}): f64 => o.${name}, `
          + `(o: ${owner}, value: f64): void => { o.${name} = value; }, ${this.emit(init)})`);
        return;
      }
      if (name === 'stagger' && ts.isObjectLiteralExpression(init)) {
        // GSAP nests the wave's own settings; here they sit beside it.
        const names = new Map([['each', 'stagger'], ['amount', 'staggerAmount'], ['from', 'staggerFrom'], ['repeat', 'staggerRepeat'],
          ['repeatDelay', 'staggerRepeatDelay'], ['yoyo', 'staggerYoyo']]);
        for (const inner of init.properties) {
          const key = inner.name?.getText(this.sf);
          if (!ts.isPropertyAssignment(inner) || !names.has(key) || (key === 'from' && !this.isString(inner.initializer))) {
            this.report(inner, 'this stagger setting has no port', true);
            continue;
          }
          plain.push(`${names.get(key)}: ${this.emit(inner.initializer)}`);
        }
        return;
      }
      if (name === 'physics2D' && ts.isObjectLiteralExpression(init)) {
        const fields = [];
        const launches = [];
        for (const inner of init.properties) {
          const key = inner.name?.getText(this.sf);
          const perTarget = ts.isPropertyAssignment(inner) && this.gsapEach(key, inner.initializer);
          if (perTarget) launches.push(`.set('${key}', ${perTarget})`);
          else fields.push(this.emit(inner));
        }
        if (launches.length) {
          this.usePixi('Dict');
          fields.push(`each: new Dict<(index: f64) => f64>()${launches.join('')}`);
        }
        plain.push(`physics2D: { ${fields.join(', ')} }`);
        return;
      }
      if (name.startsWith('on') || ['keyframes', 'physics2D', 'defaults', 'ease'].includes(name)) {
        plain.push(this.emit(property));
        return;
      }
      const relative = ts.isStringLiteralLike(init) && init.text.match(/^([+-])=(.+)$/);
      if (relative) {
        by.push(`.set('${name}', ${relative[1] === '-' ? '-' : ''}${relative[2]})`);
        return;
      }
      const perTarget = this.gsapEach(name, init);
      if (perTarget) {
        each.push(`.set('${name}', ${perTarget})`);
        return;
      }
      let value = this.emit(init);
      if (name === 'tint' && this.isString(init)) {
        const color = ts.isStringLiteralLike(init) && cssColor(init.text);
        if (color) {
          value = `0x${color.rgb.toString(16).padStart(6, '0')}`;
        } else {
          this.usePixi('colorOf');
          value = `colorOf(${value})`;
        }
      }
      if (plugin && PIXI_PLUGIN_DEGREES.has(name)) {
        this.usePixi('DEG_TO_RAD');
        value = `${this.parenthesized(init)} * DEG_TO_RAD`;
      }
      plain.push(`${name}: ${value}`);
    };
    for (const property of literal.properties) add(property, false);
    if (by.length) {
      this.usePixi('Dict');
      plain.push(`by: new Dict<f64>()${by.join('')}`);
    }
    if (each.length) {
      this.usePixi('Dict');
      plain.push(`each: new Dict<(index: f64) => f64>()${each.join('')}`);
    }
    if (props.length) {
      this.usePixi('tweenProp');
      plain.push(`props: [${props.join(', ')}]`);
    }
    if (!literal.getText(this.sf).includes('\n')) return `{ ${plain.join(', ')} }`;
    const indent = this.indentOf(literal.properties[0] ?? literal);
    const close = this.indentOf(literal);
    return `{\n${plain.map((p) => `${indent}${p},`).join('\n')}\n${close}}`;
  }

  calleeSymbol(call) {
    const symbol = this.checker.getSymbolAtLocation(call.expression);
    return symbol;
  }

  emitCall(node) {
    const callee = node.expression;
    if (callee.kind === ts.SyntaxKind.SuperKeyword && node.arguments.length === 1
      && !ts.isObjectLiteralExpression(node.arguments[0]) && this.baseClassOf(node) === 'Sprite') {
      return `super({ texture: ${this.emit(node.arguments[0])} })`;
    }
    if (ts.isIdentifier(callee) && callee.text === 'Number' && node.arguments.length === 1) {
      const value = node.arguments[0];
      if (this.isNumber(value)) return this.emit(value);
      if (this.isString(value)) return `parseFloat(${this.emit(value)})`;
    }
    if (ts.isIdentifier(callee) && callee.text === 'String' && node.arguments.length === 1
      && (this.isNumber(node.arguments[0]) || this.isString(node.arguments[0]))) return this.asText(node.arguments[0]);
    if (ts.isIdentifier(callee) && callee.text === 'Boolean' && node.arguments.length === 1) return `(${this.truthy(node.arguments[0])})`;
    if (callee.getText(this.sf) === 'Object.assign' && node.arguments.length === 2) {
      const assigned = this.emitObjectAssign(node);
      if (assigned !== null) return assigned;
      this.following.length = 0;
    }
    if (this.isGsapCall(node)) return this.emitGsapCall(node);
    // Array<T>(n) makes a list with or without `new`.
    if (ts.isIdentifier(callee) && callee.text === 'Array' && node.typeArguments?.length === 1) {
      return `new ${this.emitChildren(node)}`;
    }
    const taken = this.emitTaken(node);
    if (taken) return taken;
    if (ts.isPropertyAccessExpression(callee) && callee.expression.getText(this.sf) === 'console' && node.arguments.length > 1) {
      // One line of text, the parts a space apart as the console prints them.
      const parts = node.arguments.map((a) => (ts.isStringLiteralLike(a) ? a.text.replace(/[`\\$]/g, '\\$&') : `\${${this.asText(a)}}`));
      return `console.${callee.name.text}(\`${parts.join(' ')}\`)`;
    }
    if (callee.getText(this.sf) === 'Array.from' && node.arguments.length === 1) {
      const source = node.arguments[0];
      const kind = this.checker.getTypeAtLocation(source).getSymbol()?.name;
      if (kind === 'Map' || kind === 'Set') return `${this.emit(source)}.values()`;
      if (kind === 'MapIterator' || kind === 'SetIterator' || kind === 'IterableIterator') return this.emit(source);
      if (this.checker.isArrayType(this.checker.getTypeAtLocation(source))) return `${this.parenthesized(source)}.slice()`;
    }
    if (ts.isPropertyAccessExpression(callee) && callee.name.text === 'bind' && node.arguments.length >= 1
      && this.isOwnMethod(callee.expression) && node.arguments[0].getText(this.sf) === callee.expression.expression.getText(this.sf)) {
      const value = this.emitMethodValue(callee.expression, node.arguments.slice(1), node);
      if (value) return value;
    }
    if (ts.isPropertyAccessExpression(callee)) {
      const method = callee.name.text;
      const declared = node.questionDotToken ? this.checker.getSymbolAtLocation(callee.name)?.declarations?.[0] : null;
      if (declared && ts.isInterfaceDeclaration(declared.parent) && this.isBaseInterface(this.checker.getSymbolAtLocation(declared.parent.name))) {
        return `${this.emit(callee)}(${node.arguments.map((a) => this.emit(a)).join(', ')})`;
      }
      if ((method === 'keys' || method === 'values') && callee.expression.getText(this.sf) === 'Object'
        && node.arguments.length === 1 && this.dictType(node.arguments[0])) {
        return `${this.emit(node.arguments[0])}.${method}()`;
      }
      if (method === 'toString' && this.isNumber(callee.expression) && node.arguments.length === 0) {
        this.usePixi('str');
        return `str(${this.emit(callee.expression)})`;
      }
      // A split on a regular expression that only lists plain separators.
      if (method === 'split' && node.arguments.length === 1 && ts.isRegularExpressionLiteral(node.arguments[0]) && this.isString(callee.expression)) {
        const source = node.arguments[0].text;
        const parts = source.endsWith('/') ? source.slice(1, -1).split('|') : [];
        if (parts.length > 0 && parts.every((part) => /^(?:[^\\^$.*+?()[\]{}|'\n]|\\[rnt])+$/.test(part)) && this.usePixi('splitAny')) {
          return `splitAny(${this.emit(callee.expression)}, [${parts.map((part) => `'${part}'`).join(', ')}])`;
        }
      }
      // A list's find answers undefined when nothing passes, which the library's find answers as null.
      const test = node.arguments[0];
      if (method === 'find' && node.arguments.length === 1 && this.checker.isArrayType(this.checker.getTypeAtLocation(callee.expression))
        && ts.isArrowFunction(test) && test.parameters.length === 1 && ts.isIdentifier(test.parameters[0].name) && this.usePixi('find')) {
        return `find(${this.emit(callee.expression)}, (${test.parameters[0].name.text}) => ${this.emit(test.body)})`;
      }
      // A Map answers undefined for a key it lacks in JavaScript and traps here, so only `get(key)!` reads it bare.
      if (method === 'get' && node.arguments.length === 1 && !ts.isNonNullExpression(node.parent) && !ts.isExpressionStatement(node.parent)) {
        const map = this.checker.getTypeAtLocation(callee.expression);
        const value = map.symbol?.name === 'Map' && map.symbol.declarations?.[0]?.getSourceFile().isDeclarationFile
          ? this.checker.getTypeArguments(map)[1] : null;
        const helper = !value || value.flags & (ts.TypeFlags.Any | ts.TypeFlags.BooleanLike) ? null
          : value.flags & ts.TypeFlags.NumberLike ? 'mapNumber' : 'mapGet';
        if (helper) {
          this.usePixi(helper);
          return `${helper}(${this.emit(callee.expression)}, ${this.emit(node.arguments[0])})`;
        }
      }
      if (method === 'toLocaleString' && this.isNumber(callee.expression) && node.arguments.length === 0) {
        this.usePixi('toLocaleString');
        return `toLocaleString(${this.emit(callee.expression)})`;
      }
      const ticked = ['add', 'addOnce', 'remove'].includes(method) && node.arguments.length > 1
        && this.checker.getTypeAtLocation(callee.expression).getSymbol()?.name === 'Ticker' && this.emitTickerMethod(node);
      if (ticked) return ticked;
      if (method === 'imul' && callee.expression.getText(this.sf) === 'Math' && node.arguments.length === 2) {
        this.usePixi('imul');
        return `imul(${this.emit(node.arguments[0])}, ${this.emit(node.arguments[1])})`;
      }
      if (method === 'toFixed' && this.isNumber(callee.expression)) {
        this.useRive('rive/format', 'formatFixed');
        const digits = node.arguments.length ? this.emit(node.arguments[0]) : '0';
        return `formatFixed(${this.emit(callee.expression)}, <i32>${digits})`;
      }
      if (LISTEN_METHODS.has(method) && (node.arguments.length === 3 || this.isSelfHandler(node.arguments[1]))) {
        return this.emitListenerWithContext(node);
      }
      if (method === 'then' && node.arguments.length === 1
        && this.checker.getTypeAtLocation(callee.expression).getSymbol()?.name === 'Promise') {
        if (!ts.isExpressionStatement(node.parent)) this.report(node, "the value of 'then' is not carried over; await the promise instead", true);
        this.usePixi('then');
        return `then(${this.emit(callee.expression)}, ${this.emit(node.arguments[0])})`;
      }
      const first = node.arguments[0];
      if (method === 'generateTexture' && node.arguments.length === 1 && !ts.isObjectLiteralExpression(first)) {
        return `${this.emit(callee.expression)}.generateTexture({ target: ${this.emit(first)} })`;
      }
      // Pixi 7 passed the container first and the target in an options object.
      if (method === 'render' && node.arguments.length === 2 && ts.isObjectLiteralExpression(node.arguments[1])) {
        const target = node.arguments[1].properties.find((p) => ts.isPropertyAssignment(p) && p.name.getText(this.sf) === 'renderTexture');
        if (target) {
          const rest = node.arguments[1].properties.filter((p) => p !== target).map((p) => `, ${this.emit(p)}`).join('');
          return `${this.emit(callee.expression)}.render({ container: ${this.emit(first)}, target: ${this.emit(target.initializer)}${rest} })`;
        }
      }
      if (this.isSheetLoad(node)) return `Assets.loadSpritesheet(${this.emit(first)})`;
      if (first && ts.isObjectLiteralExpression(first) && this.loadSource(node)) {
        // An asset's data says how an SVG loads, and whether as a texture or as what it draws.
        if (this.loadData(node)) return `Assets.${this.isGraphicsContextLoad(node) ? 'loadGraphicsContext' : 'loadAsset'}(${this.emit(first)})`;
        if (first.properties.length > 1) this.report(first, "only the 'src' of this load was kept");
        return `Assets.load(${this.emit(this.loadSource(node))})`;
      }
      if (method === 'load' && callee.expression.getText(this.sf) === 'Assets' && node.arguments.length === 1
        && this.checker.isArrayType(this.checker.getTypeAtLocation(node.arguments[0]))) {
        return `Assets.loadAll(${this.emit(node.arguments[0])})`;
      }
      if (method === 'from' && callee.expression.getText(this.sf) === 'Sprite' && this.expandoTarget(node)) {
        const source = node.arguments[0];
        if (this.isString(source)) this.usePixi('Texture');
        const texture = this.isString(source) ? `Texture.from(${this.emit(source)})` : this.emit(source);
        return `new ${this.expandoTarget(node)}({ texture: ${texture} })`;
      }
      // Container owns these names, so a context's transform calls take Graphics' own.
      if (CONTEXT_TRANSFORMS.has(method) && this.checker.getTypeAtLocation(callee.expression).getSymbol()?.name === 'GraphicsContext') {
        return `${this.emit(callee.expression)}.${method}Transform(${node.arguments.map((a) => this.emit(a)).join(', ')})`;
      }
      if ((method === 'addListener' || method === 'removeListener') && !this.isSpine(this.checker.getSymbolAtLocation(callee.name))) {
        const renamed = method === 'addListener' ? 'on' : 'off';
        const args = node.arguments.map((a) => this.emit(a)).join(', ');
        return `${this.emit(callee.expression)}.${renamed}(${args})`;
      }
    }
    return this.emitRestCall(node) ?? this.emitChildren(node);
  }

  // The project's own function this call hands its rest arguments to, which takes them as one array here.
  restParameter(call) {
    const decl = this.checker.getResolvedSignature(call)?.declaration;
    const last = decl?.parameters?.at(-1);
    return last?.dotDotDotToken && decl.body && this.isOwnFile(decl.getSourceFile()) ? decl.parameters.length - 1 : -1;
  }

  emitRestCall(node) {
    const fixed = this.restParameter(node);
    if (fixed < 0) return null;
    const rest = node.arguments.slice(fixed);
    const list = rest.length === 1 && ts.isSpreadElement(rest[0]) ? this.emit(rest[0].expression) : `[${rest.map((a) => this.emit(a)).join(', ')}]`;
    const args = [...node.arguments.slice(0, fixed).map((a) => this.emit(a)), list];
    return `${this.emit(node.expression)}(${args.join(', ')})`;
  }

  // A method handed over as a value, with bind or bare, is a function that calls it.
  emitMethodValue(access, bound, at) {
    const signature = this.checker.getTypeAtLocation(access).getCallSignatures()[0];
    if (!signature) return null;
    const own = signature.parameters.slice(bound.length).map((p) => ({
      name: p.name, type: this.typeName(this.checker.getTypeOfSymbolAtLocation(p, at), at),
    }));
    const slot = this.checker.getContextualType(at)?.getCallSignatures()[0];
    const wanted = slot ? this.expectedParameters(at, slot) : own;
    if (wanted.some((p) => !p.type)) return null;
    const passed = wanted.slice(0, own.length).map((p) => p.name);
    const names = wanted.map((p, index) => (index < own.length ? p.name : `_${p.name}`));
    // A bare method would come back here if emitted whole.
    const callee = at === access ? `${this.emit(access.expression)}.${access.name.text}` : this.emit(access);
    const call = `${callee}(${[...bound.map((a) => this.emit(a)), ...passed].join(', ')})`;
    // The slot types its extra parameters itself, a list's index as an integer.
    if (wanted.length > own.length) return `(${names.join(', ')}) => ${call}`;
    const params = wanted.map((p, index) => `${names[index]}: ${p.type}`);
    const result = this.typeName(signature.getReturnType(), at) ?? 'void';
    for (const type of [result, ...wanted.map((p) => p.type)]) this.registerType(type);
    return `(${params.join(', ')}): ${result} => ${call}`;
  }

  // A ticker finds a method again by the object it was added with, which a fresh function cannot stand for.
  emitTickerMethod(node) {
    const [fn, context] = node.arguments;
    const ticker = this.emit(node.expression.expression);
    const method = node.expression.name.text;
    if (node.arguments.length > 2) this.report(node, 'a ticker priority is not carried; callbacks run in the order they were added');
    if (isAbsent(context)) {
      return `${ticker}.${method}(${this.emit(fn)})`;
    }
    if (!ts.isPropertyAccessExpression(fn) || !this.isPureAccess(context)) return null;
    const key = `${this.emit(context)}, '${fn.name.text}'`;
    if (method === 'remove') return `${ticker}.removeMethod(${key})`;
    const value = this.emitMethodValue(fn, [], fn);
    return value && `${ticker}.addMethod(${key}, ${value}${method === 'addOnce' ? ', true' : ''})`;
  }

  // A function held in a field and passed where the slot hands over more than it takes.
  takesFewer(access) {
    const call = access.parent;
    if (!ts.isCallExpression(call) || !call.arguments.includes(access)) return false;
    const own = this.checker.getTypeAtLocation(access).getCallSignatures()[0];
    const slot = this.checker.getContextualType(access)?.getCallSignatures()[0];
    if (!own || !slot || slot.parameters.length <= own.parameters.length) return false;
    if (ts.isPropertyAccessExpression(call.expression) && /^(off|remove\w*)$/.test(call.expression.name.text)) {
      this.report(access, `'${access.name.text}' is wrapped in a new function here, so this does not find the one that was added`, true);
    }
    return true;
  }

  isOwnMethod(access) {
    const symbol = ts.isPropertyAccessExpression(access) ? this.checker.getSymbolAtLocation(access.name) : null;
    return !!symbol && !!(symbol.flags & ts.SymbolFlags.Method) && !!symbol.declarations?.every((d) => this.isOwnFile(d.getSourceFile()));
  }

  baseClassOf(node) {
    let current = node.parent;
    while (current && !ts.isClassLike(current)) current = current.parent;
    const base = current?.heritageClauses?.find((h) => h.token === ts.SyntaxKind.ExtendsKeyword)?.types[0]?.expression;
    return base && ts.isIdentifier(base) && libExports().has(base.text) ? base.text : null;
  }

  loadSource(call) {
    if (!ts.isCallExpression(call) || call.expression.getText(this.sf) !== 'Assets.load' || call.arguments.length !== 1) return null;
    const source = call.arguments[0];
    if (!ts.isObjectLiteralExpression(source)) return source;
    return source.properties.find((p) => ts.isPropertyAssignment(p) && p.name.getText(this.sf) === 'src')?.initializer ?? null;
  }

  loadData(call) {
    const asset = this.loadSource(call) && call.arguments[0];
    if (!asset || !ts.isObjectLiteralExpression(asset)) return null;
    const data = asset.properties.find((p) => ts.isPropertyAssignment(p) && p.name.getText(this.sf) === 'data')?.initializer;
    return data && ts.isObjectLiteralExpression(data) ? data : null;
  }

  // Whether a value is a GraphicsContext, which a load leaves untyped, rather than options.
  isGraphicsContext(node) {
    if (ts.isObjectLiteralExpression(node)) return false;
    const type = this.checker.getTypeAtLocation(node);
    return !!(type.flags & ts.TypeFlags.Any) || type.getSymbol()?.name === 'GraphicsContext';
  }

  // Assets.load of an SVG as what it draws, which answers with a GraphicsContext.
  isGraphicsContextLoad(call) {
    return !!this.loadData(call)?.properties.some((p) => ts.isPropertyAssignment(p)
      && p.name.getText(this.sf) === 'parseAsGraphicsContext' && p.initializer.kind === ts.SyntaxKind.TrueKeyword);
  }

  // Assets.load of a spritesheet's JSON, which answers with the sheet here.
  isSheetLoad(call) {
    if (!ts.isCallExpression(call) || call.expression.getText(this.sf) !== 'Assets.load' || call.arguments.length !== 1) return false;
    const source = call.arguments[0];
    const typed = call.typeArguments?.[0]?.getText(this.sf) === 'Spritesheet';
    return typed || (ts.isStringLiteralLike(source) && /\.json(\?.*)?$/.test(source.text));
  }

  // Whether a call loads several assets, which come back as a Map by name.
  isMapLoad(node) {
    let call = node;
    while (call && (ts.isAwaitExpression(call) || ts.isParenthesizedExpression(call))) call = call.expression;
    if (call && ts.isIdentifier(call)) {
      const decl = this.symbolOf(call)?.valueDeclaration;
      return !!decl && ts.isVariableDeclaration(decl) && !!decl.initializer && this.isMapLoad(decl.initializer);
    }
    if (!call || !ts.isCallExpression(call)) return false;
    const name = call.expression.getText(this.sf);
    if (name === 'Assets.loadBundle') return true;
    return name === 'Assets.load' && call.arguments.length === 1
      && this.checker.isArrayType(this.checker.getTypeAtLocation(call.arguments[0]));
  }

  isAssetMap(node) {
    if (!ts.isIdentifier(node)) return false;
    const decl = this.symbolOf(node)?.valueDeclaration;
    if (!decl) return false;
    if (ts.isVariableDeclaration(decl)) return !!decl.initializer && this.isMapLoad(decl.initializer);
    if (!ts.isParameter(decl)) return false;
    const call = decl.parent.parent;
    return ts.isCallExpression(call) && ts.isPropertyAccessExpression(call.expression)
      && call.expression.name.text === 'then' && this.isMapLoad(call.expression.expression);
  }

  isSelfHandler(handler) {
    if (!handler || !ts.isIdentifier(handler)) return false;
    const decl = this.symbolOf(handler)?.valueDeclaration;
    return !!decl && this.selfFns.has(decl);
  }

  chainRoot(call) {
    let target = call.expression.expression;
    while (ts.isCallExpression(target) && ts.isPropertyAccessExpression(target.expression)
      && LISTEN_METHODS.has(target.expression.name.text)) {
      target = target.expression.expression;
    }
    return target;
  }

  // The subclass a variable's initializer builds, when the source adds fields to it.
  expandoTarget(init) {
    const decl = init.parent;
    if (!ts.isVariableDeclaration(decl) || decl.initializer !== init) return null;
    return this.expando.get(this.checker.getSymbolAtLocation(decl.name))?.name ?? null;
  }

  // x.on(event, fn, context): the context becomes what the handler closes over.
  emitListenerWithContext(node) {
    const callee = node.expression;
    const [event, handler] = node.arguments;
    const context = node.arguments[2] ?? this.chainRoot(node);
    const renamed = callee.name.text === 'addListener' ? 'on' : callee.name.text;
    const target = `${this.emit(callee.expression)}${this.slice(callee.expression.end, callee.name.getStart(this.sf))}${renamed}`;
    const symbol = ts.isIdentifier(handler) ? this.symbolOf(handler) : null;
    const decl = symbol?.valueDeclaration;
    if (decl && this.selfFns.has(decl)) {
      const takesEvent = this.selfFns.get(decl).takesEvent;
      if (!this.isPureAccess(context)) this.report(node, "the handler's 'this' is not a plain variable; name it first", true);
      return `${target}(${this.emit(event)}, (event) => ${this.memberName(handler.text)}(${this.emit(context)}${takesEvent ? ', event' : ''}))`;
    }
    this.report(node, 'a listener context has no equivalent; close over it in the handler');
    return `${target}(${this.emit(event)}, ${this.emit(handler)})`;
  }

  emitNew(node) {
    const made = aliased(this.checker, this.checker.getSymbolAtLocation(node.expression))?.valueDeclaration;
    const own = !!made && this.isOwnFile(made.getSourceFile());
    // A class the project declares is made as written, whatever the library makes by that name.
    if (own && ts.isClassLike(made) && !this.expandoTarget(node)) return this.emitChildren(node);
    const className = ts.isIdentifier(node.expression) ? node.expression.text : '';
    const args = node.arguments ?? [];
    const target = this.expandoTarget(node);
    const signal = className === 'Signal' && this.emitSignal(node, this.checker.getTypeAtLocation(node));
    if (signal) return `new ${signal}()`;
    if (own && args.length === 0) return `${this.emit(node.expression)}.create()`;
    if (className === 'Array' && node.typeArguments?.length === 1 && args.length <= 1 && args.every((a) => this.isNumber(a))) {
      // A list made for a slot whose items may be missing holds items that may be missing.
      const wanted = this.checker.getContextualType(node);
      const slot = wanted && this.typeName(this.checker.getNonNullableType(wanted), node, false);
      const written = `Array<${this.emit(node.typeArguments[0])}>`;
      const type = slot === `Array<${this.nullable(this.emit(node.typeArguments[0]))}>` ? slot : written;
      const size = !args.length ? '' : this.isIntExpression(args[0]) ? this.emit(args[0]) : `<i32>${this.parenthesized(args[0])}`;
      return `new ${type}(${size})`;
    }
    if (className === 'Map' && args.length === 1 && this.checker.getTypeAtLocation(args[0]).symbol?.name === 'Map') {
      this.usePixi('mapOf');
      return `mapOf(${this.emit(args[0])})`;
    }
    if (className === 'Array' && args.length === 1 && !node.typeArguments && this.isNumber(args[0])) {
      const wanted = this.checker.getContextualType(node);
      const type = wanted && this.typeName(this.checker.getNonNullableType(wanted), node);
      const size = this.isIntExpression(args[0]) ? this.emit(args[0]) : `<i32>${this.parenthesized(args[0])}`;
      if (type) return `new ${type}(${size})`;
    }
    if ((className === 'Map' || className === 'Set') && !node.typeArguments) {
      const wanted = this.checker.getContextualType(node);
      const type = (wanted && this.typeName(this.checker.getNonNullableType(wanted), node)) ?? this.typeName(this.checker.getTypeAtLocation(node), node);
      if (type) return `new ${type}(${args.map((a) => this.emit(a)).join(', ')})`;
    }
    // Spine takes its skeleton data alone or in its options, and here always in them.
    if (className === 'Spine' && args.length === 1 && this.checker.getTypeAtLocation(args[0]).getSymbol()?.name === 'SkeletonData') {
      return `new Spine({ skeletonData: ${this.emit(args[0])} })`;
    }
    if (className === 'Sprite' && args.length === 1 && !ts.isObjectLiteralExpression(args[0])) {
      return target ? `new ${target}({ texture: ${this.emit(args[0])} })` : `Sprite.from(${this.emit(args[0])})`;
    }
    if (target) return `new ${target}(${args.map((a) => this.emit(a)).join(', ')})`;
    if (className === 'Graphics' && args.length === 1 && this.isGraphicsContext(args[0])) {
      return `Graphics.from(${this.emit(args[0])})`;
    }
    if (className === 'Texture' && args.length === 1 && ts.isObjectLiteralExpression(args[0])) {
      const positional = this.positionalArgs(args[0], ['source', 'frame', 'orig', 'trim', 'rotate'], ['null', 'null', 'null', 'null', '0']);
      if (positional) return `new Texture(${positional})`;
    }
    if (className === 'TilingSprite' && args.length >= 1 && !ts.isObjectLiteralExpression(args[0])) {
      const names = ['texture', 'width', 'height'];
      return `new TilingSprite({ ${args.slice(0, 3).map((a, i) => `${names[i]}: ${this.emit(a)}`).join(', ')} })`;
    }
    if (className === 'AnimatedSprite' && args.length >= 1 && !ts.isObjectLiteralExpression(args[0])) {
      return `AnimatedSprite.of(${args.map((a) => this.emit(a)).join(', ')})`;
    }
    if (className === 'FillGradient' && args.length >= 4) {
      const [x0, y0, x1, y1] = args.map((a) => this.emit(a));
      const space = args[4] ? `, textureSpace: ${this.emit(args[4])}` : '';
      return `new FillGradient({ start: { x: ${x0}, y: ${y0} }, end: { x: ${x1}, y: ${y1} }${space} })`;
    }
    const filterArgs = { BlurFilter: ['strength', 'quality', 'resolution', 'kernelSize'], DisplacementFilter: ['sprite', 'scale'] }[className];
    if (filterArgs && args.length >= 1 && args.length <= filterArgs.length && !ts.isObjectLiteralExpression(args[0])) {
      const value = (a, name) => (name === 'scale' && this.isNumber(a) ? this.pointFrom(a) : this.emit(a));
      return `new ${className}({ ${args.map((a, i) => `${filterArgs[i]}: ${value(a, filterArgs[i])}`).join(', ')} })`;
    }
    if (className === 'TextStyle' && args.length === 1 && ts.isObjectLiteralExpression(args[0])) {
      return `(${this.emit(args[0])} as TextStyle)`;
    }
    if ((className === 'Text' || className === 'BitmapText') && args.length >= 1 && !ts.isObjectLiteralExpression(args[0])) {
      const style = args[1] ? `, style: ${this.emit(args[1])}` : '';
      return `new ${className}({ text: ${this.emit(args[0])}${style} })`;
    }
    return this.emitChildren(node);
  }

  // An options object as the positional arguments a library constructor takes, or null.
  positionalArgs(literal, names, defaults) {
    const values = defaults.slice();
    let last = -1;
    for (const p of literal.properties) {
      const index = ts.isPropertyAssignment(p) || ts.isShorthandPropertyAssignment(p) ? names.indexOf(p.name.getText(this.sf)) : -1;
      if (index < 0) return null;
      values[index] = ts.isPropertyAssignment(p) ? this.emit(p.initializer) : this.emit(p.name);
      last = Math.max(last, index);
    }
    return values.slice(0, last + 1).join(', ');
  }

  isListCallback(fn) {
    const call = fn.parent;
    return ts.isCallExpression(call) && call.arguments[0] === fn && ts.isPropertyAccessExpression(call.expression)
      && this.checker.isArrayType(this.checker.getTypeAtLocation(call.expression.expression));
  }

  // Parameters with the types AnimaScript needs written out.
  emitParameters(fn, { contextual }) {
    const signature = this.checker.getSignatureFromDeclaration(fn);
    const self = this.selfFns.get(fn);
    const parts = [];
    if (self) parts.push(`self: ${self.type}`);
    fn.parameters.forEach((param, index) => {
      if (ts.isIdentifier(param.name) && param.name.text === 'this') return;
      if (!ts.isIdentifier(param.name) && (!this.unpack(param.name, '', []) || !ts.isBlock(fn.body))) {
        this.report(param, 'a destructured parameter has no mechanical port; take the object and read its fields', true);
        parts.push(param.getText(this.sf));
        return;
      }
      const name = !ts.isIdentifier(param.name) ? this.unpackedName(fn, param) : this.isBoxedParameter(param) ? `${param.name.text}_` : param.name.text;
      const init = param.initializer ? ` = ${this.emit(param.initializer)}` : '';
      const used = ts.isIdentifier(param.name) && this.isLooseObject(param) ? this.usageType(this.checker.getSymbolAtLocation(param.name)) : null;
      if (used) {
        parts.push(`${name}: ${used}${init}`);
        return;
      }
      // A list hands its callback the index as an integer, whatever the callback wrote.
      if (contextual && index === 1 && !init && param.type?.kind === ts.SyntaxKind.NumberKeyword && this.isListCallback(fn)) {
        parts.push(name);
        return;
      }
      if (param.type && !writesAny(param.type)) {
        const written = this.emit(param.type);
        // An optional parameter is one with a default here.
        parts.push(param.questionToken && !init ? this.optionalFieldLine(name, written, '').slice(0, -1) : `${name}: ${written}${init}`);
        return;
      }
      if (contextual) {
        parts.push(name + init);
        return;
      }
      let type = this.typeName(this.checker.getTypeAtLocation(param), param);
      if (!type && param.type) type = this.anyParameter(param);
      if (!type) type = this.inferParameterType(fn, index);
      if (!type) type = this.slotParams.get(fn)?.[index]?.type ?? null;
      if (type) this.registerType(type);
      if (!type) {
        this.report(param, `could not infer the type of parameter '${name}'; annotate it`, true);
        parts.push(name + init);
      } else {
        parts.push(`${name}: ${type}${init}`);
      }
    });
    const pad = this.padTo.get(fn);
    if (pad) {
      const declared = fn.parameters.filter((p) => !(ts.isIdentifier(p.name) && p.name.text === 'this')).length;
      for (let i = declared; i < pad.length; i++) {
        if (!contextual) this.registerType(pad[i].type);
        parts.push(contextual ? `_${pad[i].name}` : `_${pad[i].name}: ${pad[i].type}`);
      }
    }
    return parts.join(', ');
  }

  registerType(type) {
    for (const name of type.match(/[A-Za-z_$][\w$]*/g) ?? []) {
      if (libExports().has(name)) this.usePixi(name);
    }
  }

  inferParameterType(fn, index) {
    return this.handedTypes(fn, index, true)[0] ?? null;
  }

  // The types this file's calls of a function hand one of its parameters; `first` stops at the first one known.
  handedTypes(fn, index, first = false) {
    const symbol = fn.name ? this.checker.getSymbolAtLocation(fn.name)
      : ts.isVariableDeclaration(fn.parent) ? this.checker.getSymbolAtLocation(fn.parent.name) : null;
    const found = [];
    const visit = (node) => {
      if (first && found[0]) return;
      if (ts.isCallExpression(node) && ts.isIdentifier(node.expression) && this.symbolOf(node.expression) === symbol
        && node.arguments[index]) {
        const type = this.expressionType(node.arguments[index]);
        if (type || !first) found.push(type);
      }
      ts.forEachChild(node, visit);
    };
    if (symbol) visit(this.sf);
    return found;
  }

  returnTypeOf(fn) {
    if (fn.type) return this.emit(fn.type);
    const signature = this.checker.getSignatureFromDeclaration(fn);
    const type = signature ? this.checker.getReturnTypeOfSignature(signature) : null;
    const name = type ? this.typeName(type, fn) : null;
    if (name) return name;
    const returned = type && !(type.flags & (ts.TypeFlags.Void | ts.TypeFlags.Undefined)) ? this.returnedType(fn) : null;
    if (returned) return returned;
    if (type && !(type.flags & (ts.TypeFlags.Void | ts.TypeFlags.Undefined))) {
      this.report(fn, 'could not infer the return type; annotate it', true);
    }
    return 'void';
  }

  isContextual(fn) {
    const parent = fn.parent;
    if (ts.isCallExpression(parent) || ts.isNewExpression(parent)) {
      return parent.arguments?.includes(fn) && !!this.checker.getContextualType(fn);
    }
    return false;
  }

  emitFunctionValue(node) {
    if (ts.isFunctionExpression(node) && this.usesThis(node)) {
      this.report(node, "a function that uses 'this' as a value has no mechanical port; close over the object", true);
    }
    const contextual = this.isContextual(node);
    if (contextual) this.padContextual(node);
    const params = this.emitParameters(node, { contextual });
    const asyncPrefix = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword) ? 'async ' : '';
    const parent = node.parent;
    const mapsArray = ts.isCallExpression(parent) && ts.isPropertyAccessExpression(parent.expression)
      && parent.expression.name.text === 'map';
    const result = contextual && !mapsArray ? '' : `: ${this.returnTypeOf(node)}`;
    let body = this.emit(node.body);
    if (ts.isCallExpression(parent) && ts.isPropertyAccessExpression(parent.expression) && parent.expression.name.text === 'sort') {
      // A comparator answers with a whole number here.
      if (ts.isBlock(node.body)) this.report(node, 'a sort comparator must return a whole number');
      else body = `<i32>Math.sign(${body})`;
    }
    return `${asyncPrefix}(${params})${result} => ${body}`;
  }

  // A callback with fewer parameters than its slot gets the rest added.
  padContextual(fn) {
    const contextual = this.checker.getContextualType(fn);
    const signature = contextual?.getCallSignatures()[0];
    if (!signature) return;
    const expected = this.expectedParameters(fn, signature);
    if (expected.length > fn.parameters.length) this.padTo.set(fn, expected);
  }

  expectedParameters(at, signature) {
    const out = [];
    for (const p of signature.parameters) {
      const decl = p.valueDeclaration;
      const paramType = this.checker.getTypeOfSymbolAtLocation(p, at);
      if (decl && ts.isParameter(decl) && decl.dotDotDotToken) {
        // Event emitters type their listeners as one rest tuple.
        if (!this.checker.isTupleType(paramType)) break;
        const labels = paramType.target.labeledElementDeclarations ?? [];
        this.checker.getTypeArguments(paramType).forEach((element, index) => {
          const type = this.typeName(element, at, false);
          if (type) out.push({ name: labels[index]?.name?.getText() ?? `arg${index}`, type });
        });
        break;
      }
      if (decl && ts.isParameter(decl) && decl.questionToken) break;
      const type = this.typeName(paramType, at, false);
      if (!type) break;
      out.push({ name: p.name, type });
    }
    return out;
  }

  usesThis(fn) {
    let found = false;
    const visit = (node) => {
      if (found) return;
      if (node.kind === ts.SyntaxKind.ThisKeyword && this.thisOwner(node) === fn) found = true;
      if (ts.isFunctionLike(node) && node !== fn && !ts.isArrowFunction(node)) return;
      ts.forEachChild(node, visit);
    };
    if (fn.body) visit(fn.body);
    return found;
  }

  emitFunctionDeclaration(node) {
    if (this.methods.has(node)) return '';
    if (!this.nested.has(node)) {
      // A module level function keeps its form.
      const params = this.emitParameters(node, { contextual: false });
      const asyncPrefix = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword) ? 'async ' : '';
      const exported = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ? 'export ' : '';
      return `${exported}${asyncPrefix}function ${node.name.text}${this.typeParameterList(node)}(${params}): ${this.returnTypeOf(node)} ${this.emit(node.body)}`;
    }
    const params = this.emitParameters(node, { contextual: false });
    const asyncPrefix = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword) ? 'async ' : '';
    return `const ${node.name.text} = ${asyncPrefix}(${params}): ${this.returnTypeOf(node)} => ${this.emit(node.body)};`;
  }

  emitExpressionStatement(node) {
    const expression = node.expression;
    const swap = this.emitSwap(expression);
    if (swap) return swap;
    if (ts.isBinaryExpression(expression) && [ts.SyntaxKind.AmpersandAmpersandToken, ts.SyntaxKind.BarBarToken].includes(expression.operatorToken.kind)) {
      const test = this.truthy(expression.left);
      const negated = expression.operatorToken.kind === ts.SyntaxKind.BarBarToken ? `!(${test})` : test;
      return `if (${negated}) ${this.emit(expression.right)};`;
    }
    // addChild(a, b) and push(a, b) take one at a time here.
    if (ts.isCallExpression(expression) && ts.isPropertyAccessExpression(expression.expression)
      && (expression.expression.name.text === 'addChild' || expression.expression.name.text === 'push')
      && expression.arguments.length > 1 && !expression.arguments.some((a) => ts.isSpreadElement(a))) {
      const method = expression.expression.name.text;
      const target = this.emit(expression.expression.expression);
      const indent = this.indentOf(node);
      return expression.arguments.map((a) => `${target}.${method}(${this.emit(a)});`).join(`\n${indent}`);
    }
    if (ts.isCallExpression(expression) && ts.isPropertyAccessExpression(expression.expression)
      && expression.arguments.length === 1 && ts.isSpreadElement(expression.arguments[0]) && this.restParameter(expression) < 0) {
      const item = this.takenNames.has('item') ? 'spreadItem' : 'item';
      return `for (const ${item} of ${this.emit(expression.arguments[0].expression)}) ${this.emit(expression.expression)}(${item});`;
    }
    const each = this.mapLoop(expression);
    if (each) return each;
    if (ts.isCallExpression(expression) && expression.expression.getText(this.sf) === 'gsap.registerPlugin') {
        return '';
    }
    // The page's globals have nowhere to go.
    if (ts.isBinaryExpression(expression) && /^\(?\s*(window|globalThis)\b/.test(expression.left.getText(this.sf))) {
      return `// ${node.getText(this.sf)}`;
    }
    return this.emitChildren(node);
  }

  // map.forEach((value, key) => ...) as a loop over its keys or values.
  mapLoop(call) {
    if (!ts.isCallExpression(call) || !ts.isPropertyAccessExpression(call.expression) || call.expression.name.text !== 'forEach') return null;
    const fn = call.arguments[0];
    const owner = this.checker.getNonNullableType(this.checker.getTypeAtLocation(call.expression.expression)).getSymbol()?.name;
    if ((owner !== 'Map' && owner !== 'Set') || call.arguments.length !== 1 || !(ts.isArrowFunction(fn) || ts.isFunctionExpression(fn))
      || fn.parameters.length > 2 || fn.parameters.some((p) => !ts.isIdentifier(p.name))) return null;
    this.loopBodies.add(fn);
    const map = this.emit(call.expression.expression);
    const [value, key] = fn.parameters.map((p) => p.name.text);
    const body = ts.isBlock(fn.body) ? this.emit(fn.body) : `{ ${this.emit(fn.body)}; }`;
    if (!value) return `for (const _ of ${map}.values()) ${body}`;
    if (!key || owner === 'Set') return `for (const ${value} of ${map}.values()) ${body}`;
    return `for (const ${key} of ${map}.keys()) { const ${value} = ${map}.get(${key});${body.slice(1)}`;
  }

  indentOf(node) {
    const start = node.getStart(this.sf);
    const lineStart = this.text.lastIndexOf('\n', start - 1) + 1;
    return this.text.slice(lineStart, start).match(/^\s*/)[0];
  }

  findNested() {
    const visit = (node) => {
      if (ts.isFunctionDeclaration(node) && node.name && node.body) {
        const owner = this.enclosingFunction(node);
        if (owner && !ts.isSourceFile(owner) && !this.methods.has(node)) this.nested.set(node, { block: node.parent });
        if (this.usesThis(node)) {
          const thisParam = node.parameters.find((p) => ts.isIdentifier(p.name) && p.name.text === 'this');
          const declared = node.parameters.filter((p) => p !== thisParam).length;
          this.selfFns.set(node, { type: null, receiver: this.selfReceiver(node), takesEvent: declared > 0 });
        }
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    // Where a function is passed by name, it needs every parameter its slot takes.
    const visitUses = (node) => {
      if (ts.isIdentifier(node) && !this.isDeclarationName(node)) {
        const parent = node.parent;
        const isArgument = (ts.isCallExpression(parent) || ts.isNewExpression(parent)) && parent.arguments?.includes(node);
        if (isArgument) {
          const decl = this.functionOf(this.symbolOf(node));
          if (decl && !this.selfFns.has(decl)) {
            const signature = this.checker.getContextualType(node)?.getCallSignatures()[0];
            if (signature) {
              const expected = this.expectedParameters(node, signature);
              const current = this.padTo.get(decl) ?? [];
              if (!this.slotParams.has(decl)) this.slotParams.set(decl, expected);
              if (!this.methods.has(decl) && expected.length > Math.max(decl.parameters.length, current.length)) {
                this.padTo.set(decl, expected);
              }
            }
          }
        }
      }
      ts.forEachChild(node, visitUses);
    };
    visitUses(this.sf);
  }

  functionOf(symbol) {
    const decl = symbol?.valueDeclaration;
    if (!decl) return null;
    if (ts.isFunctionDeclaration(decl)) return decl;
    if (ts.isVariableDeclaration(decl) && decl.initializer
      && (ts.isArrowFunction(decl.initializer) || ts.isFunctionExpression(decl.initializer))) {
      return decl.initializer;
    }
    return null;
  }

  // Splits the program's top level into methods and the variables they share.
  findEntryMembers(statements) {
    const functionValue = (decl) => decl.initializer && (ts.isArrowFunction(decl.initializer) || ts.isFunctionExpression(decl.initializer))
      ? decl.initializer : null;
    for (const statement of statements) {
      if (ts.isFunctionDeclaration(statement) && statement.name && statement.body) {
        this.methods.set(statement, statement.name.text);
        this.methodOf.set(this.checker.getSymbolAtLocation(statement.name), statement);
      } else if (ts.isVariableStatement(statement)) {
        const isConst = !!(statement.declarationList.flags & ts.NodeFlags.Const);
        for (const decl of statement.declarationList.declarations) {
          const names = ts.isIdentifier(decl.name) ? [decl.name] : decl.name.elements.filter((e) => ts.isBindingElement(e)).map((e) => e.name);
          const fn = ts.isIdentifier(decl.name) && isConst ? functionValue(decl) : null;
          for (const name of names) {
            const symbol = this.checker.getSymbolAtLocation(name);
            if (!symbol) continue;
            if (fn) {
              this.methods.set(fn, name.text);
              this.methodOf.set(symbol, fn);
            } else {
              this.entryVars.add(symbol);
            }
          }
        }
      }
    }
    // What a method reads lives on the class with it.
    const visit = (node) => {
      if (ts.isIdentifier(node) && !this.isDeclarationName(node)) {
        const symbol = this.symbolOf(node);
        if (symbol && this.entryVars.has(symbol)) this.fields.set(symbol, null);
      }
      ts.forEachChild(node, visit);
    };
    for (const fn of this.methods.keys()) visit(fn.body);
  }

  // A listener taken off again must be the same value that was put on.
  findRefs() {
    const findRefs = (node) => {
      if (ts.isCallExpression(node) && ts.isPropertyAccessExpression(node.expression)
        && UNLISTEN_METHODS.has(node.expression.name.text)) {
        for (const argument of node.arguments) {
          const symbol = ts.isIdentifier(argument) ? this.symbolOf(argument) : null;
          if (symbol && this.methodOf.has(symbol) && !this.selfFns.has(this.methodOf.get(symbol))) {
            this.refs.set(symbol, { name: `${argument.text}Ref`, type: null, init: null });
          }
        }
      }
      ts.forEachChild(node, findRefs);
    };
    findRefs(this.sf);
  }

  // Gives every field its type and every kept function value its shape.
  resolveMembers() {
    for (const symbol of this.fields.keys()) {
      const decl = symbol.valueDeclaration;
      const name = symbol.name;
      let type = null;
      if (ts.isVariableDeclaration(decl)) {
        const init = decl.initializer;
        if (decl.type && decl.type.kind !== ts.SyntaxKind.AnyKeyword) type = this.emit(decl.type);
        else if (this.checker.getTypeAtLocation(decl.name).flags & ts.TypeFlags.NumberLike) type = 'f64';
        else type = this.inferVariableType(decl) ?? (init && ts.isArrayLiteralExpression(init) ? this.inferArrayType(decl) : null);
      } else {
        type = this.typeName(this.checker.getTypeAtLocation(decl.name), decl, true, name);
      }
      if (!type) {
        this.report(decl, `could not infer the type of '${name}'; guessed Container`, true);
        type = 'Container?';
      }
      this.registerType(type);
      this.fields.set(symbol, type);
    }
    for (const [symbol, ref] of this.refs) {
      const fn = this.methodOf.get(symbol);
      const name = this.memberName(symbol.name);
      const declared = fn.parameters.map((p) => p.name.getText(this.sf));
      let slot = null;
      const visit = (node) => {
        if (slot) return;
        if (ts.isIdentifier(node) && !this.isDeclarationName(node) && this.symbolOf(node) === symbol
          && !(ts.isCallExpression(node.parent) && node.parent.expression === node)) {
          const signature = this.checker.getContextualType(node)?.getCallSignatures()[0];
          if (signature) slot = this.expectedParameters(node, signature);
        }
        ts.forEachChild(node, visit);
      };
      visit(this.sf);
      const params = slot ?? this.slotParams.get(fn) ?? [];
      for (let i = params.length; i < declared.length; i++) params.push({ name: declared[i], type: 'f64' });
      ref.type = `(${params.map((p) => `${p.name}: ${p.type}`).join(', ')}) => void`;
      this.registerType(ref.type);
      const names = params.map((p) => p.name);
      ref.init = `this.${ref.name} = (${names.join(', ')}) => ${name}(${names.slice(0, declared.length).join(', ')});`;
    }
  }

  emitMethod(fn, unit) {
    const name = this.memberName(this.methods.get(fn)).slice('this.'.length);
    const asyncPrefix = fn.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword) ? 'async ' : '';
    const params = this.emitParameters(fn, { contextual: false });
    const indent = this.indentOf(ts.isFunctionDeclaration(fn) ? fn : fn.parent.parent.parent);
    const body = ts.isBlock(fn.body) ? this.emit(fn.body) : `{\n${indent}${' '.repeat(unit)}return ${this.emit(fn.body)};\n${indent}}`;
    const owner = ts.isFunctionDeclaration(fn) ? fn : fn.parent.parent.parent;
    const comments = this.slice(owner.getFullStart(), owner.getStart(this.sf)).trim();
    const head = comments ? `${comments.replace(/^\s*/gm, indent)}\n` : '';
    return `${head}${indent}private ${asyncPrefix}${name}(${params}): ${this.returnTypeOf(fn)} ${body}`;
  }

  selfReceiver(fn) {
    const symbol = this.checker.getSymbolAtLocation(fn.name);
    let found = null;
    const visit = (node) => {
      if (found) return;
      if (ts.isCallExpression(node) && ts.isPropertyAccessExpression(node.expression) && node.arguments.length >= 2
        && ts.isIdentifier(node.arguments[1]) && this.symbolOf(node.arguments[1]) === symbol) {
        found = node.arguments[2] ?? this.chainRoot(node);
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    return found;
  }

  resolveSelfTypes() {
    for (const self of this.selfFns.values()) {
      const receiver = self.receiver;
      const added = receiver && ts.isIdentifier(receiver) ? this.expando.get(this.symbolOf(receiver)) : null;
      self.type = added?.name ?? (receiver ? this.typeName(this.checker.getTypeAtLocation(receiver), receiver) : null);
      if (!self.type) {
        this.usePixi('Container');
        self.type = 'Container';
      }
    }
  }

  libClassOf(init) {
    if (ts.isNewExpression(init) && ts.isIdentifier(init.expression) && libExports().has(init.expression.text)) {
      return init.expression.text;
    }
    if (ts.isCallExpression(init) && init.expression.getText(this.sf) === 'Sprite.from') return 'Sprite';
    return null;
  }

  // Fields the source adds to library objects move to a subclass.
  analyzeExpandos() {
    const candidates = new Map();
    const findCandidates = (node) => {
      if (ts.isVariableDeclaration(node) && ts.isIdentifier(node.name) && node.initializer) {
        const base = this.libClassOf(node.initializer);
        const symbol = this.checker.getSymbolAtLocation(node.name);
        if (base && symbol) {
          candidates.set(symbol, { decl: node, base, baseType: this.checker.getTypeAtLocation(node.initializer), fields: new Map() });
        }
      }
      ts.forEachChild(node, findCandidates);
    };
    findCandidates(this.sf);
    const ownerOf = (object) => {
      if (ts.isIdentifier(object)) return this.symbolOf(object);
      if (object.kind === ts.SyntaxKind.ThisKeyword) {
        const receiver = this.selfFns.get(this.thisOwner(object))?.receiver;
        return receiver && ts.isIdentifier(receiver) ? this.symbolOf(receiver) : null;
      }
      return null;
    };
    const findFields = (node) => {
      if (ts.isPropertyAccessExpression(node)) {
        const candidate = candidates.get(ownerOf(node.expression));
        const name = node.name.text;
        if (candidate && !candidate.baseType.getProperty(name)) {
          const parent = node.parent;
          let type = candidate.fields.get(name) ?? null;
          if (!type && ts.isBinaryExpression(parent) && parent.left === node
            && parent.operatorToken.kind === ts.SyntaxKind.EqualsToken) {
            type = this.typeName(this.checker.getTypeAtLocation(parent.right), node, true, name);
          }
          candidate.fields.set(name, type);
        }
      }
      ts.forEachChild(node, findFields);
    };
    findFields(this.sf);
    for (const [symbol, candidate] of candidates) {
      if (candidate.fields.size === 0) continue;
      const name = this.uniqueClassName(candidate.decl.name.text);
      this.usePixi(candidate.base);
      const lines = [...candidate.fields].map(([field, type]) => this.fieldLine(field, type ?? 'f64'));
      this.generated.push(`class ${name} extends ${candidate.base} {\n${lines.join('\n')}\n}`);
      this.expando.set(symbol, { name });
    }
  }

  references(node) {
    const out = new Set();
    const visit = (n) => {
      if (ts.isIdentifier(n) && !this.isDeclarationName(n)) {
        const symbol = this.symbolOf(n);
        if (symbol) out.add(symbol);
      }
      ts.forEachChild(n, visit);
    };
    visit(node);
    return out;
  }

  // Whether a declaration can move up without changing what it computes.
  isHoistable(statement) {
    if (!ts.isVariableStatement(statement)) return false;
    return statement.declarationList.declarations.every((d) => {
      const init = d.initializer;
      if (!init) return true;
      if (init.kind === ts.SyntaxKind.NullKeyword || init.kind === ts.SyntaxKind.TrueKeyword
        || init.kind === ts.SyntaxKind.FalseKeyword) return true;
      if (ts.isNumericLiteral(init) || ts.isStringLiteral(init)) return true;
      if (ts.isPrefixUnaryExpression(init) && ts.isNumericLiteral(init.operand)) return true;
      if (ts.isArrayLiteralExpression(init) && init.elements.length === 0) return true;
      return ts.isIdentifier(init) && init.text === 'undefined';
    });
  }

  planBlock(statements, attempt = 0) {
    const fns = statements.filter((s) => this.nested.has(s));
    if (fns.length === 0) return statements;
    const rest = statements.filter((s) => !this.nested.has(s));
    const fnSymbol = new Map(fns.map((f) => [f, this.checker.getSymbolAtLocation(f.name)]));
    const bySymbol = new Map(fns.map((f) => [fnSymbol.get(f), f]));
    const refs = new Map(fns.map((f) => [f, this.references(f.body)]));
    const declaredAt = new Map();
    rest.forEach((statement, index) => {
      if (ts.isVariableStatement(statement)) {
        for (const decl of statement.declarationList.declarations) {
          const symbol = this.checker.getSymbolAtLocation(decl.name);
          if (symbol) declaredAt.set(symbol, index);
        }
      }
    });
    const restRefs = rest.map((s) => this.references(s));
    // slot[f] = the closure goes before rest[slot].
    const slot = new Map();
    const visiting = new Set();
    const conflicts = [];
    const place = (fn) => {
      if (slot.has(fn)) return slot.get(fn);
      if (visiting.has(fn)) {
        this.report(fn, `'${fn.name.text}' calls itself or a function that calls it back; a closure cannot`, true);
        return 0;
      }
      visiting.add(fn);
      let lower = 0;
      for (const symbol of refs.get(fn)) {
        if (declaredAt.has(symbol)) lower = Math.max(lower, declaredAt.get(symbol) + 1);
        const other = bySymbol.get(symbol);
        if (other && other !== fn) lower = Math.max(lower, place(other));
        if (other === fn) this.report(fn, `'${fn.name.text}' calls itself; a closure cannot`, true);
      }
      let upper = rest.length;
      const dependents = new Set([fnSymbol.get(fn)]);
      // A closure that uses this one must come after it, so its uses count too.
      let grew = true;
      while (grew) {
        grew = false;
        for (const other of fns) {
          if (dependents.has(fnSymbol.get(other))) continue;
          for (const symbol of refs.get(other)) {
            if (dependents.has(symbol)) {
              dependents.add(fnSymbol.get(other));
              grew = true;
              break;
            }
          }
        }
      }
      for (let i = 0; i < rest.length; i++) {
        if ([...dependents].some((symbol) => restRefs[i].has(symbol))) {
          upper = i;
          break;
        }
      }
      const original = rest.findIndex((s) => s.pos > fn.pos);
      let chosen = original < 0 ? rest.length : original;
      if (chosen > upper) chosen = upper;
      if (chosen < lower) chosen = lower;
      if (lower > upper) conflicts.push({ fn, upper });
      visiting.delete(fn);
      slot.set(fn, chosen);
      return chosen;
    };
    for (const fn of fns) place(fn);
    if (conflicts.length > 0) {
      // A plain declaration the closure reads can move up above its first use.
      const { fn, upper } = conflicts[0];
      const blocker = rest.find((statement, index) => index >= upper && this.isHoistable(statement)
        && statement.declarationList.declarations.some((d) => {
          const symbol = this.checker.getSymbolAtLocation(d.name);
          return symbol && this.reaches(fn, symbol, refs, bySymbol);
        }));
      if (blocker && attempt < 32) {
        const moved = statements.filter((s) => s !== blocker);
        moved.splice(moved.indexOf(rest[upper]), 0, blocker);
        return this.planBlock(moved, attempt + 1);
      }
      for (const conflict of conflicts) {
        this.report(conflict.fn, `'${conflict.fn.name.text}' is used before a variable it reads is declared; reorder by hand`, true);
      }
    }
    const ordered = [];
    // Closures at one slot go in dependency order.
    const emitted = new Set();
    const pushFn = (fn) => {
      if (emitted.has(fn)) return;
      emitted.add(fn);
      for (const symbol of refs.get(fn)) {
        const other = bySymbol.get(symbol);
        if (other && other !== fn && slot.get(other) === slot.get(fn)) pushFn(other);
      }
      ordered.push(fn);
    };
    for (let i = 0; i <= rest.length; i++) {
      for (const fn of fns) {
        if (slot.get(fn) === i) pushFn(fn);
      }
      if (i < rest.length) ordered.push(rest[i]);
    }
    return ordered;
  }

  reaches(fn, symbol, refs, bySymbol, seen = new Set()) {
    if (seen.has(fn)) return false;
    seen.add(fn);
    for (const used of refs.get(fn)) {
      if (used === symbol) return true;
      const other = bySymbol.get(used);
      if (other && this.reaches(other, symbol, refs, bySymbol, seen)) return true;
    }
    return false;
  }

  emitStatements(statements, indent) {
    const ordered = this.planBlock([...statements]);
    const moved = ordered.some((s, i) => s !== statements[i]);
    if (!moved) return null;
    let out = '';
    for (const statement of ordered) {
      const leading = this.slice(statement.getFullStart(), statement.getStart(this.sf));
      const comments = leading.replace(/^[ \t]*\n/, '').trimEnd();
      const gap = /\n\s*\n/.test(leading) ? '\n\n' : '\n';
      out += gap + (comments.trim() ? `${comments.replace(/^\s*/gm, indent)}\n` : '') + indent + this.emit(statement);
    }
    return out;
  }

  emitBlock(node) {
    const statements = node.statements;
    const unpacked = ts.isFunctionLike(node.parent) ? this.unpackedParameters(node.parent) : [];
    if (statements.length === 0 && !unpacked.length) return this.emitChildren(node);
    const closeIndent = this.indentOf(node.getLastToken(this.sf));
    const indent = statements.length ? this.indentOf(statements[0]) : `${closeIndent}${' '.repeat(this.unit)}`;
    const head = unpacked.map((line) => `\n${indent}${line}`).join('');
    const body = statements.length ? this.emitStatements(statements, indent) : '';
    if (body === null) {
      if (!head) return this.emitChildren(node);
      return `{${head}${this.slice(node.getStart(this.sf) + 1, statements[0].getFullStart())}${
        statements.map((statement) => this.full(statement)).join('')}${this.slice(statements[statements.length - 1].end, node.end)}`;
    }
    return `{${head}${body.replace(/^\n+/, '\n')}\n${closeIndent}}`;
  }

  unpackedName(fn, param) {
    const patterns = fn.parameters.filter((p) => !ts.isIdentifier(p.name));
    return patterns.length === 1 ? 'input' : `input${patterns.indexOf(param) + 1}`;
  }

  // One declaration for each name a destructured parameter binds, or null when a pattern is not plain names.
  unpack(pattern, source, lines) {
    if (!ts.isObjectBindingPattern(pattern)) return null;
    for (const element of pattern.elements) {
      if (element.dotDotDotToken || element.initializer || (element.propertyName && !ts.isIdentifier(element.propertyName))) return null;
      const access = `${source}.${(element.propertyName ?? element.name).text}`;
      if (ts.isIdentifier(element.name)) lines.push(`const ${element.name.text} = ${access};`);
      else if (!this.unpack(element.name, access, lines)) return null;
    }
    return lines;
  }

  unpackedParameters(fn) {
    const lines = [];
    for (const param of fn.parameters) {
      if (!ts.isIdentifier(param.name)) this.unpack(param.name, this.unpackedName(fn, param), lines);
      else if (this.isBoxedParameter(param)) {
        const type = this.typeName(this.checker.getTypeAtLocation(param), param);
        this.useRive('rive/box', 'Box');
        lines.push(`const ${param.name.text} = new Box<${type}>(${param.name.text}_);`);
      }
    }
    return lines;
  }

  findEntry() {
    for (const statement of this.sf.statements) {
      if (!ts.isExpressionStatement(statement)) continue;
      let call = statement.expression;
      if (!ts.isCallExpression(call) || call.arguments.length !== 0) continue;
      let callee = call.expression;
      while (ts.isParenthesizedExpression(callee)) callee = callee.expression;
      if ((ts.isArrowFunction(callee) || ts.isFunctionExpression(callee)) && ts.isBlock(callee.body)) {
        return { statement, fn: callee };
      }
    }
    return null;
  }

  collectImports() {
    for (const statement of this.sf.statements) {
      if (!ts.isImportDeclaration(statement)) continue;
      const module = statement.moduleSpecifier.text;
      const bindings = statement.importClause?.namedBindings;
      if (module.startsWith('@esotericsoftware/spine-')) {
        // Spine is a library of its own, under its own licence, beside lib.
        if (bindings && ts.isNamedImports(bindings)) {
          for (const element of bindings.elements) {
            const name = (element.propertyName ?? element.name).text;
            if (!aliased(this.checker, this.checker.getSymbolAtLocation(element.name))?.declarations) {
              this.report(element, `the Spine port has no '${name}'`, true);
            }
            if (!statement.importClause.isTypeOnly && !element.isTypeOnly) this.spineImports.add(name);
          }
        } else if (statement.importClause) {
          this.report(statement, 'only named imports from Spine port mechanically', true);
        }
      } else if (module === 'pixi.js' || module.startsWith('pixi-filters') || module.startsWith('@pixi/')) {
        if (bindings && ts.isNamedImports(bindings)) {
          for (const element of bindings.elements) {
            const name = (element.propertyName ?? element.name).text;
            if (statement.importClause.isTypeOnly || element.isTypeOnly) {
              // Type names are imported again where a type is written.
              continue;
            }
            if (TYPE_NAMES.has(name)) {
              if (TYPE_NAMES.get(name) !== 'f64') this.pixiImports.add(TYPE_NAMES.get(name));
            } else if (libExports().has(name)) {
              this.pixiImports.add(name);
            } else {
              this.report(element, `pixi-as has no '${name}' yet`, true);
              this.pixiImports.add(name);
            }
          }
        } else {
          this.report(statement, 'only named imports from pixi.js port mechanically', true);
        }
      } else if (module.startsWith('pixi.js/') && !statement.importClause) {
        // An import that only switches a Pixi feature on has nothing to switch here.
      } else if (module === 'gsap' || module.startsWith('gsap/')) {
        // Plugins are built in, so only gsap itself is imported.
        if (module === 'gsap') this.pixiImports.add('gsap');
        if (module === 'gsap/CustomEase') this.pixiImports.add('CustomEase');
      } else if (module === 'typed-signals') {
        // Signal itself is imported as the arity class each use of it becomes.
        for (const element of bindings?.elements ?? []) {
          if (libExports().has(element.name.text)) this.pixiImports.add(element.name.text);
        }
      } else if (module.startsWith('.') && !(bindings && ts.isNamedImports(bindings))) {
        this.report(statement, module.endsWith('.json') ? 'a JSON file has no port; write its data as code'
          : 'only named imports port mechanically', true);
        this.otherImports.push(`// ${statement.getText(this.sf)}`);
      } else if (module.startsWith('.')) {
        const kept = bindings.elements.filter((element) => !this.isDictInterface(aliased(this.checker, this.checker.getSymbolAtLocation(element.name))));
        for (const element of kept) this.importedNames.add(element.name.text);
        if (kept.length === bindings.elements.length) {
          this.otherImports.push(this.withoutTypeMarks(statement).replace(/^import\s+type\b/, 'import'));
        } else if (kept.length > 0) {
          this.otherImports.push(`import { ${kept.map((element) => element.getText(this.sf).replace(/^type\s+/, '')).join(', ')} } from ${
            this.withoutTypeMarks(statement.moduleSpecifier)};`);
        }
      } else {
        this.report(statement, `'${module}' has no AnimaScript port; replace what it does`, true);
        this.otherImports.push(`// ${statement.getText(this.sf)}`);
      }
    }
  }

  // An import or export of another file, without the file extension and the `type` marks AnimaScript does not have.
  withoutTypeMarks(statement) {
    return statement.getText(this.sf).replace(/\.(ts|js)(['"])/, '$2').replace(/([{,]\s*)type\s+(?=\w)/g, '$1');
  }

  reindent(code, sourceUnit, baseDepth) {
    return code.split('\n').map((line) => {
      if (!line.trim()) return '';
      const spaces = line.match(/^ */)[0].length;
      const depth = Math.round(spaces / sourceUnit);
      return ' '.repeat(Math.max(0, depth + baseDepth) * 4) + line.trimStart();
    }).join('\n');
  }

  indentUnit() {
    const counts = new Map();
    for (const line of this.text.split('\n')) {
      const spaces = line.match(/^ */)[0].length;
      // A block comment's lines sit one space in from its code.
      if (spaces > 0 && line.trim() && !line.trimStart().startsWith('*')) counts.set(spaces, (counts.get(spaces) ?? 0) + 1);
    }
    const smallest = [...counts.keys()].sort((a, b) => a - b)[0];
    return smallest ?? 4;
  }

  // A file of declarations and exports stays a module; anything else is the program.
  isModule() {
    const declares = (s) => ts.isImportDeclaration(s) || ts.isFunctionDeclaration(s) || ts.isClassDeclaration(s)
      || ts.isInterfaceDeclaration(s) || ts.isTypeAliasDeclaration(s) || ts.isVariableStatement(s)
      || ts.isExportDeclaration(s) || ts.isEnumDeclaration(s);
    const exported = (s) => ts.isExportDeclaration(s) || s.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword);
    return this.sf.statements.every(declares) && this.sf.statements.some(exported);
  }

  run() {
    this.collectImports();
    this.nameShapes();
    const entry = this.isEntry === false ? null : this.findEntry();
    const module = this.isEntry === false || (!entry && this.isEntry !== true && this.isModule());
    const exported = (s) => ts.isVariableStatement(s) && s.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword);
    // What other files import from the program stays at the top of its file.
    const isType = (s) => ts.isClassDeclaration(s) || ts.isInterfaceDeclaration(s) || ts.isTypeAliasDeclaration(s)
      || ts.isEnumDeclaration(s) || exported(s);
    const outer = this.sf.statements.filter((s) => !ts.isImportDeclaration(s) && s !== entry?.statement);
    const program = module ? [] : entry ? [...entry.fn.body.statements] : outer.filter((s) => !isType(s));
    this.entryFn = module ? null : entry ? entry.fn : this.sf;
    this.findEntryMembers(program);
    this.findNested();
    this.findRefs();
    this.analyzeExpandos();
    this.resolveSelfTypes();
    this.analyze();
    this.resolveMembers();
    const unit = this.unit;
    if (!module) this.extraPixi.add('PixiMain');
    // What opens the file stays at the top; a comment right above the first statement is that statement's.
    const first = this.sf.statements[0];
    const start = first?.getStart(this.sf) ?? 0;
    let cut = start;
    const comments = first && !ts.isImportDeclaration(first) ? ts.getLeadingCommentRanges(this.text, 0) ?? [] : [];
    for (let i = comments.length - 1; i >= 0 && !/\n\s*\n/.test(this.slice(comments[i].end, cut)); i--) cut = comments[i].pos;
    const leadingComment = this.slice(0, cut).trimEnd();
    const full = (s) => (s === first ? this.slice(cut, start) + this.emit(s) : this.full(s));
    const top = outer.filter((s) => module || entry || isType(s))
      .map((s) => this.reindent(full(s).replace(/^\n+/, ''), unit, 0));
    const isMethod = (s) => this.methods.has(s) || (ts.isVariableStatement(s)
      && s.declarationList.declarations.every((d) => this.methodOf.has(this.checker.getSymbolAtLocation(d.name))));
    const body = this.reindent(program.filter((s) => !isMethod(s)).map(full).join('').replace(/^\n+/, '').trimEnd(),
      unit, entry ? 1 : 2);
    const methods = [...this.methods.keys()].map((fn) => this.reindent(this.emitMethod(fn, unit), unit, entry ? 0 : 1));
    const declared = new Set(this.sf.statements.map((s) => s.name?.text).filter(Boolean));
    const pixiNames = [...new Set([...this.pixiImports, ...this.extraPixi])]
      .filter((name) => !declared.has(name) && !this.spineImports.has(name)).sort((a, b) => a.localeCompare(b));
    const lines = [];
    if (leadingComment) lines.push(leadingComment);
    if (pixiNames.length > 0) lines.push(`import { ${pixiNames.join(', ')} } from '${this.libPath}';`);
    if (this.spineImports.size > 0) {
      lines.push(`import { ${[...this.spineImports].sort().join(', ')} } from '${this.libPath.replace(/lib\/pixi$/, 'spine/index')}';`);
    }
    for (const [module, names] of [...this.riveImports].sort()) {
      lines.push(`import { ${[...names].sort().join(', ')} } from '${module}';`);
    }
    lines.push(...this.otherImports);
    for (const [from, names] of [...this.localImports].sort()) {
      lines.push(`import { ${[...names].sort().join(', ')} } from '${from}';`);
    }
    lines.push('');
    for (const code of [...this.shapes.map((shape) => this.shapeCode(shape)), ...this.generated, ...top]) {
      lines.push(code, '');
    }
    if (!module) {
      lines.push('export class Main extends PixiMain {');
      for (const [symbol, type] of this.fields) {
        lines.push(`    private ${this.fieldLine(this.memberName(symbol.name).slice('this.'.length), type).trim()}`);
      }
      for (const ref of this.refs.values()) lines.push(`    private ${ref.name}!: ${ref.type};`);
      if (this.fields.size + this.refs.size > 0) lines.push('');
      lines.push('    override async main(): Promise<void> {');
      for (const ref of this.refs.values()) lines.push(`        ${ref.init}`);
      lines.push(body);
      lines.push('    }');
      for (const method of methods) lines.push('', method);
      lines.push('}');
    }
    const code = `${lines.join('\n')}\n`;
    this.diagnostics.sort((a, b) => a.line - b.line || a.column - b.column);
    // A dropped `extends` clause leaves its space behind.
    const tidy = code.replace(/^\n+/, '').replace(/\n{3,}/g, '\n\n').replace(/^((?:export )?class \w+) {2,}/gm, '$1 ')
      .replace(/^(export \* from .*;)\n\n(?=export \* from )/gm, '$1\n');
    return { code: tidy, diagnostics: this.diagnostics, entry: !module, spine: this.spineImports.size > 0 };
  }
}

function printDiagnostics(name, diagnostics) {
  for (const d of diagnostics) {
    console.error(`${name}:${d.line}:${d.column}  ${d.fatal ? 'needs work' : 'check'}  ${d.message}`);
  }
  return diagnostics.filter((d) => d.fatal).length;
}

function sourceFiles(dir, root = dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name.startsWith('.')) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...sourceFiles(full, root));
    else if (/\.(ts|tsx|js|mjs)$/.test(entry.name) && !entry.name.endsWith('.d.ts')) out.push(path.relative(root, full));
  }
  return out.sort();
}

// Copies an assets folder, dropping the {tags} AssetPack reads from file and folder names.
function copyAssets(from, to) {
  fs.mkdirSync(to, { recursive: true });
  for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
    if (entry.name.startsWith('.')) continue;
    // A blob is named without its last extension, which is all that tells a Spine atlas or binary from the skeleton's JSON.
    const name = entry.name.replace(/\{[^}]*\}/g, '').replace(/\.atlas$/, '.atlas.txt').replace(/\.skel$/, '.skel.bin');
    // CSS matches a font family whatever its case; the library looks one up lowercased.
    const target = path.join(to, /\.(ttf|otf|woff2?)$/i.test(name) ? name.toLowerCase() : name);
    if (entry.isDirectory()) copyAssets(path.join(from, entry.name), target);
    else fs.copyFileSync(path.join(from, entry.name), target);
  }
  for (const name of fs.readdirSync(to)) {
    if (name.endsWith('.atlas.txt')) straightenAtlas(path.join(to, name));
  }
}

// An image is drawn here as one with straight alpha, so a Spine atlas page saved premultiplied is rewritten as one.
function straightenAtlas(file) {
  let page = null;
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/).map((line, i, all) => {
    if (line.trim() && (i === 0 || !all[i - 1].trim())) page = path.join(path.dirname(file), line.trim());
    return /^\s*pma\s*:\s*true\s*$/.test(line) && page && fs.existsSync(page) && straightenPng(page) ? 'pma:false' : line;
  });
  fs.writeFileSync(file, lines.join('\n'));
}

// Divides the alpha out of an 8 bit RGBA PNG's colours; false for a PNG of another kind, which is left alone.
function straightenPng(file) {
  const png = fs.readFileSync(file);
  const chunks = [];
  for (let at = 8; at < png.length; at += chunks.at(-1).data.length + 12) {
    chunks.push({ type: png.toString('latin1', at + 4, at + 8), data: png.subarray(at + 8, at + 8 + png.readUInt32BE(at)) });
  }
  const header = chunks[0].data;
  if (header[8] !== 8 || header[9] !== 6 || header[12] !== 0) return false;
  const stride = header.readUInt32BE(0) * 4;
  const raw = zlib.inflateSync(Buffer.concat(chunks.filter((chunk) => chunk.type === 'IDAT').map((chunk) => chunk.data)));
  const straight = Buffer.alloc(raw.length);
  let above = Buffer.alloc(stride);
  for (let start = 0; start < raw.length; start += stride + 1) {
    const line = raw.subarray(start + 1, start + 1 + stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= 4 ? line[x - 4] : 0;
      const b = above[x];
      const c = x >= 4 ? above[x - 4] : 0;
      const near = (v) => Math.abs(a + b - c - v);
      const paeth = near(a) <= near(b) && near(a) <= near(c) ? a : near(b) <= near(c) ? b : c;
      line[x] = (line[x] + [0, a, b, (a + b) >> 1, paeth][raw[start]]) & 255;
    }
    for (let x = 0; x < stride; x++) {
      const alpha = line[x | 3];
      straight[start + 1 + x] = x % 4 === 3 || alpha === 0 ? line[x] : Math.min(255, Math.round(line[x] * 255 / alpha));
    }
    above = line;
  }
  const first = chunks.findIndex((chunk) => chunk.type === 'IDAT');
  const kept = chunks.filter((chunk) => chunk.type !== 'IDAT');
  kept.splice(first, 0, { type: 'IDAT', data: zlib.deflateSync(straight) });
  fs.writeFileSync(file, Buffer.concat([png.subarray(0, 8), ...kept.flatMap(({ type, data }) => {
    const sized = Buffer.alloc(8 + data.length + 4);
    sized.writeUInt32BE(data.length, 0);
    sized.write(type, 4, 'latin1');
    data.copy(sized, 8);
    sized.writeUInt32BE(zlib.crc32(sized.subarray(4, 8 + data.length)), 8 + data.length);
    return [sized];
  })]));
  return true;
}

const IMAGE_FILE = /\.(png|jpe?g|webp|svg)$/i;

// AssetPack folders tagged {m} are the bundles its manifest.json names; loose images are the default one.
function assetBundles(from, bundle = 'default', bundles = new Map()) {
  for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
    if (entry.name.startsWith('.')) continue;
    const tags = entry.name.match(/\{[^}]*\}/g) ?? [];
    const name = entry.name.replace(/\{[^}]*\}/g, '');
    if (entry.isDirectory()) assetBundles(path.join(from, entry.name), tags.includes('{m}') ? name : bundle, bundles);
    else if (IMAGE_FILE.test(name)) bundles.set(bundle, [...(bundles.get(bundle) ?? []), name.replace(IMAGE_FILE, '')]);
  }
  return bundles;
}

function writeManifest(from, outDir) {
  const bundles = assetBundles(from);
  if (bundles.size < 2) return;
  const lines = [...bundles].map(([name, aliases]) => [
    `        { name: '${name}', assets: [`,
    ...aliases.sort().map((alias) => `            { alias: '${alias}', src: '${alias}' },`),
    '        ] },',
  ].join('\n'));
  fs.writeFileSync(path.join(outDir, 'manifest.as'), [
    "import { AssetsManifest } from './lib/pixi';",
    '',
    "// What AssetPack's manifest.json lists: one bundle for each {m} folder of the assets.",
    'export const manifest: AssetsManifest = {',
    '    bundles: [',
    ...lines,
    '    ],',
    '};',
    '',
  ].join('\n'));
}

// The one file a project runs: main or index nearest the top, else a file nothing imports.
function findProgram(sourceDir, files) {
  const depth = (f) => f.split(path.sep).length;
  const named = files.filter((f) => /^(main|index|app)\.\w+$/i.test(path.basename(f))).sort((a, b) => depth(a) - depth(b));
  if (named.length) return named[0];
  const imported = new Set();
  for (const file of files) {
    const text = fs.readFileSync(path.join(sourceDir, file), 'utf8');
    for (const m of text.matchAll(/from\s+['"](\.[^'"]+)['"]/g)) {
      imported.add(path.normalize(path.join(path.dirname(file), m[1])).replace(/\.(ts|tsx|js|mjs)$/, ''));
    }
  }
  const runs = (file) => ts.createSourceFile(file, fs.readFileSync(path.join(sourceDir, file), 'utf8'), ts.ScriptTarget.ESNext)
    .statements.some((s) => ts.isExpressionStatement(s));
  return files.find((f) => !imported.has(f.replace(/\.(ts|tsx|js|mjs)$/, '')) && runs(f)) ?? null;
}

function portProject(sourceDir, outDir, flags) {
  fs.mkdirSync(outDir, { recursive: true });
  fs.cpSync(LIB_DIR, path.join(outDir, 'lib'), { recursive: true });
  fs.cpSync(path.join(TOOLS_DIR, '../fonts'), path.join(outDir, 'fonts'), { recursive: true });
  if (flags.assets) {
    copyAssets(path.resolve(flags.assets), path.join(outDir, 'assets'));
    writeManifest(path.resolve(flags.assets), outDir);
  }
  let fatal = 0;
  let checks = 0;
  let spine = false;
  const files = sourceFiles(sourceDir);
  const entryFile = flags.entry ?? findProgram(sourceDir, files);
  const entry = entryFile?.replace(/\.(ts|tsx|js|mjs)$/, '');
  const program = createProgram(files.map((file) => path.join(sourceDir, file)));
  for (const file of files) {
    const target = file.replace(/\.(ts|tsx|js|mjs)$/, '.as');
    const up = path.relative(path.dirname(path.join(outDir, target)), path.join(outDir, 'lib/pixi')).split(path.sep).join('/');
    const result = portFile(path.join(sourceDir, file), { libPath: up.startsWith('.') ? up : `./${up}`, entry: file === entryFile, program });
    fs.mkdirSync(path.dirname(path.join(outDir, target)), { recursive: true });
    fs.writeFileSync(path.join(outDir, target), result.code);
    spine ||= result.spine;
    const failed = printDiagnostics(file, result.diagnostics);
    fatal += failed;
    checks += result.diagnostics.length - failed;
  }
  // Spine has a licence of its own, so only a project that uses it gets it.
  if (spine) fs.cpSync(SPINE_DIR, path.join(outDir, 'spine'), { recursive: true, filter: (from) => from !== path.join(SPINE_DIR, 'port') });
  const config = path.join(outDir, 'rive.yaml');
  if (!fs.existsSync(config)) {
    fs.writeFileSync(config, [
      `name: ${path.basename(outDir).replace(/[^A-Za-z0-9_]/g, '_')}`,
      'scripting: wasm',
      ...(entry ? [`main: ${entry}`] : []),
      'artboard:',
      '  width: 800',
      '  height: 600',
      'logs:',
      '  file: build/rive.log',
      '  problems: build/problems.log',
      '',
    ].join('\n'));
  }
  console.error(`${files.length} files ported to ${outDir}: ${fatal} places to finish by hand, ${checks} to check`);
}

function main() {
  const args = process.argv.slice(2);
  const flags = Object.fromEntries(args.filter((a) => a.startsWith('--')).map((a) => {
    const [key, value] = a.slice(2).split('=');
    return [key, value ?? true];
  }));
  const [input, output] = args.filter((a) => !a.startsWith('--'));
  if (!input) {
    console.error('usage: node port.mjs <input.ts> [output.as] [--lib=<path to lib/pixi from the output>]');
    console.error('       node port.mjs <source folder> <project folder> [--assets=<folder of images and fonts>] [--entry=<file>]');
    process.exit(2);
  }
  if (fs.statSync(input).isDirectory()) {
    if (!output) {
      console.error('a source folder needs a project folder to port into');
      process.exit(2);
    }
    portProject(path.resolve(input), path.resolve(output), flags);
    return;
  }
  const { code, diagnostics } = portFile(path.resolve(input), { libPath: flags.lib || './lib/pixi' });
  if (output) {
    fs.mkdirSync(path.dirname(path.resolve(output)), { recursive: true });
    fs.writeFileSync(output, code);
  } else {
    process.stdout.write(code);
  }
  const fatal = printDiagnostics(path.basename(input), diagnostics);
  console.error(`${path.basename(input)}: ${fatal} to finish by hand, ${diagnostics.length - fatal} to check`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
