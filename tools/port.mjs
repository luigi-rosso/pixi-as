// Ports a PixiJS TypeScript or JavaScript source file to AnimaScript over
// the pixi-as library. It rewrites what can be rewritten mechanically and
// reports every place that needs a person or an agent.
//
// usage: node port.mjs <input.ts> <output.as> [--lib=<path to lib/pixi from the output>]

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import ts from 'typescript';
import { cssColor } from './colors.mjs';

const TOOLS_DIR = path.dirname(fileURLToPath(import.meta.url));
const PIXI_TYPES = path.join(TOOLS_DIR, 'node_modules/pixi.js/lib/index.d.ts');
const LIB_DIR = path.join(TOOLS_DIR, '../lib');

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
]);

// Members the library types as nullable where Pixi's declarations do not.
const NULLABLE_MEMBERS = new Set(['parent', 'mask', 'hitArea']);
// Members Pixi lets a number stand in for a point.
const POINT_FIELDS = new Set(['scale', 'anchor', 'pivot', 'position', 'skew', 'origin']);
// Object shapes the library already has a class for, by their field names.
const LIBRARY_SHAPES = new Map([['texture,time', 'FrameObject']]);
const LISTEN_METHODS = new Set(['on', 'once', 'addListener', 'addEventListener']);
// Calls that find a listener again by its identity.
const UNLISTEN_METHODS = new Set(['off', 'removeListener', 'removeEventListener', 'remove']);
// Names the host class already uses.
const HOST_MEMBERS = new Set(['main', 'init', 'resize', 'advance', 'draw', 'begin', 'begun', 'pointerDown', 'pointerMove',
  'pointerUp', 'pointerExit', 'pointerScroll', 'keyboardEvent', 'textEvent', 'gamepadConnected', 'gamepadEvent',
  'gamepadDisconnected']);

let libExportsCache = null;
function libExports() {
  if (libExportsCache) return libExportsCache;
  const names = new Set();
  for (const file of fs.readdirSync(LIB_DIR)) {
    if (!file.endsWith('.as')) continue;
    const text = fs.readFileSync(path.join(LIB_DIR, file), 'utf8');
    for (const m of text.matchAll(/^export (?:abstract )?(?:class|function|const|type|interface|enum)\s+([A-Za-z_$][\w$]*)/gm)) {
      names.add(m[1]);
    }
  }
  libExportsCache = names;
  return names;
}

function createProgram(fileName) {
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
    paths: { 'pixi.js': [PIXI_TYPES] },
    typeRoots: [path.join(TOOLS_DIR, 'node_modules/@types')],
    types: [],
  };
  return ts.createProgram([fileName], options);
}

export function portFile(fileName, { libPath = './lib/pixi' } = {}) {
  const program = createProgram(fileName);
  const sf = program.getSourceFile(fileName);
  if (!sf) throw new Error(`cannot read ${fileName}`);
  return new Porter(program, sf, libPath).run();
}

class Porter {
  constructor(program, sf, libPath) {
    this.sf = sf;
    this.text = sf.text;
    this.checker = program.getTypeChecker();
    this.libPath = libPath;
    this.diagnostics = [];
    this.boxed = new Set();
    this.intSymbols = new Set();
    this.pixiImports = new Set();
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
    // Classes written for object shapes and added fields.
    this.generated = [];
    this.shapeClasses = new Map();
    this.takenNames = new Set(sf.text.match(/[A-Za-z_$][\w$]*/g) ?? []);
  }

  uniqueClassName(hint) {
    const base = hint.charAt(0).toUpperCase() + hint.slice(1);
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

  // The class standing in for an object literal's shape.
  classForShape(type, hint, at) {
    const known = LIBRARY_SHAPES.get(type.getProperties().map((property) => property.name).sort().join(','));
    if (known) {
      this.usePixi(known);
      return known;
    }
    const fields = type.getProperties().map((property) => ({
      name: property.name,
      type: this.typeName(this.checker.getTypeOfSymbolAtLocation(property, at), at, true, property.name),
    }));
    if (fields.length === 0 || fields.some((field) => !field.type)) return null;
    const key = fields.map((field) => `${field.name}:${field.type}`).join(';');
    if (!this.shapeClasses.has(key)) {
      const name = this.uniqueClassName(hint);
      this.shapeClasses.set(key, name);
      this.generated.push(`class ${name} {\n${fields.map((f) => this.fieldLine(f.name, f.type)).join('\n')}\n}`);
    }
    return this.shapeClasses.get(key);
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

  // Analysis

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

  // Whether this reference writes the variable.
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

  // The for statement whose header declares this variable, if any.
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

  // Types

  typeName(type, at, register = true, hint = 'item') {
    const checker = this.checker;
    const flags = type.flags;
    if (flags & ts.TypeFlags.NumberLike) return 'f64';
    if (flags & ts.TypeFlags.StringLike) return 'string';
    if (flags & ts.TypeFlags.BooleanLike) return 'bool';
    if (flags & (ts.TypeFlags.Void | ts.TypeFlags.Undefined)) return 'void';
    if (flags & (ts.TypeFlags.Any | ts.TypeFlags.Unknown | ts.TypeFlags.Null | ts.TypeFlags.Never)) return null;
    if (type.isUnion()) {
      const parts = type.types.filter((t) => !(t.flags & (ts.TypeFlags.Null | ts.TypeFlags.Undefined)));
      const nullable = parts.length !== type.types.length;
      const names = [...new Set(parts.map((t) => this.typeName(t, at, register, hint)))];
      if (names.length !== 1 || names[0] === null) return null;
      if (!nullable) return names[0];
      if (names[0] === 'f64' || names[0] === 'bool') {
        if (register) this.useRive('rive/box', 'Box');
        return `Box<${names[0]}>?`;
      }
      return `${names[0]}?`;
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
    const symbol = type.aliasSymbol ?? type.getSymbol();
    if (symbol && (symbol.name === '__object' || symbol.name === '__type')) {
      return register && signatures.length === 0 ? this.classForShape(type, hint, at) : null;
    }
    if (symbol) {
      let name = symbol.name;
      if (name === 'Promise') {
        const inner = this.typeName(checker.getTypeArguments(type)[0], at, register) ?? 'void';
        return `Promise<${inner}>`;
      }
      if (TYPE_NAMES.has(name)) name = TYPE_NAMES.get(name);
      if (name === 'f64') return name;
      if (libExports().has(name)) {
        if (register) this.usePixi(name);
        return name;
      }
      // A class or interface the source itself declares.
      const decl = symbol.declarations?.[0];
      if (decl && decl.getSourceFile() === this.sf) return name;
    }
    return null;
  }

  // The type of a value, where the checker alone does not know it.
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
    if (this.isSheetLoad(inner)) {
      this.usePixi('Spritesheet');
      return 'Spritesheet';
    }
    if (ts.isCallExpression(inner) && inner.expression.getText(this.sf) === 'Assets.load' && inner.arguments.length === 1
      && this.isString(inner.arguments[0])) {
      this.usePixi('Texture');
      return 'Texture';
    }
    return null;
  }

  // The type a declaration should carry, read from its initializer or,
  // failing that, from what the code assigns to it.
  inferVariableType(decl) {
    const symbol = this.checker.getSymbolAtLocation(decl.name);
    if (this.expando.has(symbol)) return this.expando.get(symbol).name;
    const declared = this.checker.getTypeAtLocation(decl.name);
    let name = this.typeName(declared, decl, true, decl.name.text);
    if (name) return name;
    const init = decl.initializer;
    if (init && init.kind !== ts.SyntaxKind.NullKeyword) {
      name = this.expressionType(init, decl.name.text);
      if (name) return name;
    }
    const candidates = [];
    const visit = (node) => {
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.EqualsToken
        && ts.isIdentifier(node.left) && this.symbolOf(node.left) === symbol) {
        const assigned = this.expressionType(node.right);
        if (assigned) candidates.push(assigned);
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    if (candidates.length > 0) {
      name = candidates[0];
      const startsNull = !decl.initializer || decl.initializer.kind === ts.SyntaxKind.NullKeyword;
      if (startsNull && !name.endsWith('?') && name !== 'f64' && name !== 'bool') name += '?';
      return name;
    }
    return null;
  }

  // Emission

  slice(from, to) {
    return this.text.slice(from, to);
  }

  // A node with its leading comments and whitespace.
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
    switch (node.kind) {
      case ts.SyntaxKind.NumberKeyword: return 'f64';
      case ts.SyntaxKind.BooleanKeyword: return 'bool';
      case ts.SyntaxKind.AnyKeyword:
      case ts.SyntaxKind.UnknownKeyword:
        this.report(node, `'${node.getText(this.sf)}' has no AnimaScript equivalent; name the type`, true);
        return node.getText(this.sf);
      case ts.SyntaxKind.EqualsEqualsEqualsToken: return '==';
      case ts.SyntaxKind.ExclamationEqualsEqualsToken: return '!=';
      case ts.SyntaxKind.UnionType: return this.emitUnionType(node);
      case ts.SyntaxKind.Identifier: return this.emitIdentifier(node);
      case ts.SyntaxKind.StringLiteral:
      case ts.SyntaxKind.NoSubstitutionTemplateLiteral: return this.emitString(node);
      case ts.SyntaxKind.VariableStatement: return this.emitVariableStatement(node);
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
      case ts.SyntaxKind.ExpressionStatement: return this.emitExpressionStatement(node);
      case ts.SyntaxKind.ThisKeyword: return this.emitThis(node);
      case ts.SyntaxKind.ConditionalExpression: return this.emitConditional(node);
      case ts.SyntaxKind.AsExpression: return this.emitAs(node);
      case ts.SyntaxKind.ArrayType: return `Array<${this.emit(node.elementType)}>`;
      case ts.SyntaxKind.PropertyDeclaration: return this.emitPropertyDeclaration(node);
      case ts.SyntaxKind.InterfaceDeclaration: return this.emitDataShape(node, node.members, !node.heritageClauses);
      case ts.SyntaxKind.TypeAliasDeclaration:
        return ts.isTypeLiteralNode(node.type) ? this.emitDataShape(node, node.type.members, true) : this.emitChildren(node);
      case ts.SyntaxKind.PropertyAssignment: return this.emitPropertyAssignment(node);
      case ts.SyntaxKind.SpreadElement:
      case ts.SyntaxKind.SpreadAssignment:
        this.report(node, 'spread has no mechanical port; write the elements out', true);
        return this.emitChildren(node);
      case ts.SyntaxKind.ObjectBindingPattern:
      case ts.SyntaxKind.ArrayBindingPattern:
        this.report(node, 'destructuring has no mechanical port; declare each name', true);
        return this.emitChildren(node);
      case ts.SyntaxKind.TryStatement:
        this.report(node, 'try/catch is not available; handle the failure another way', true);
        return this.emitChildren(node);
      case ts.SyntaxKind.ClassDeclaration:
        if (this.enclosingFunction(node) && !ts.isSourceFile(this.enclosingFunction(node))) {
          this.report(node, 'a class declared inside a function must move to the top of the file', true);
        }
        return this.emitChildren(node);
      default: return this.emitChildren(node);
    }
  }

  emitUnionType(node) {
    const parts = node.types.filter((t) => !(ts.isLiteralTypeNode(t) && t.literal.kind === ts.SyntaxKind.NullKeyword)
      && t.kind !== ts.SyntaxKind.UndefinedKeyword);
    const nullable = parts.length !== node.types.length;
    const names = [...new Set(parts.map((t) => (ts.isLiteralTypeNode(t) && ts.isStringLiteral(t.literal) ? 'string' : this.emit(t))))];
    if (names.length !== 1) {
      this.report(node, 'a union type has no AnimaScript equivalent; pick one type or a base class', true);
      return node.getText(this.sf);
    }
    if (!nullable) return names[0];
    if (names[0] === 'f64' || names[0] === 'bool') {
      this.useRive('rive/box', 'Box');
      return `Box<${names[0]}>?`;
    }
    return `${names[0]}?`;
  }

  emitIdentifier(node) {
    const name = node.text;
    if (this.isDeclarationName(node)) return name;
    const symbol = this.symbolOf(node);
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
    if (name === 'undefined') return 'null';
    return name;
  }

  // How the class's own code reaches a field or method.
  memberName(name) {
    return `this.${HOST_MEMBERS.has(name) ? `${name}_` : name}`;
  }

  // A method named where a function value is wanted.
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

  // The parameter names a callback slot hands over, at least as many as wanted.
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
    return node.getText(this.sf);
  }

  // A class field says its type where the value alone would read as a whole number.
  emitPropertyDeclaration(node) {
    const init = node.initializer;
    if (node.type || !init || !ts.isIdentifier(node.name)) return this.emitChildren(node);
    let type = null;
    if (this.isNumber(init)) type = 'f64';
    else if (ts.isArrayLiteralExpression(init) || init.kind === ts.SyntaxKind.NullKeyword) {
      type = this.typeName(this.checker.getTypeAtLocation(node.name), node, true, node.name.text);
      if (!type) this.report(node, `could not infer the type of '${node.name.text}'; annotate it`, true);
    }
    if (!type) return this.emitChildren(node);
    return `${this.slice(node.getStart(this.sf), node.name.end)}: ${type} =${this.full(init)};`;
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
    const lines = members.map((m) => {
      let type = this.emit(m.type);
      if (m.questionToken && this.defaultValue(type) === 'null' && !type.endsWith('?')) type += '?';
      return this.fieldLine(m.name.text, type, indent);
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
    return this.emitChildren(node);
  }

  wantsPoint(node) {
    const contextual = this.checker.getContextualType(node);
    if (!contextual || contextual.flags & ts.TypeFlags.NumberLike) return false;
    return /Point/.test(this.checker.typeToString(contextual, node, ts.TypeFormatFlags.NoTruncation));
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

  emitPropertyAssignment(node) {
    const init = node.initializer;
    if (ts.isIdentifier(node.name) && POINT_FIELDS.has(node.name.text) && this.isNumber(init) && this.wantsPoint(init)) {
      return `${node.name.text}: ${this.pointFrom(init)}`;
    }
    return this.emitChildren(node);
  }

  emitVariableStatement(node) {
    const list = node.declarationList;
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
        const type = this.typeName(this.checker.getTypeAtLocation(element.name), element, true, name);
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
      type = 'f64';
    } else if (!init || init.kind === ts.SyntaxKind.NullKeyword || ts.isArrayLiteralExpression(init)
      || (ts.isIdentifier(init) && init.text === 'undefined')) {
      type = this.inferVariableType(node);
      if (!type && init && ts.isArrayLiteralExpression(init)) type = this.inferArrayType(node);
      if (!type) this.report(node, `could not infer the type of '${name}'; annotate it`, true);
    } else if (ts.isObjectLiteralExpression(init)) {
      type = this.usageType(symbol) ?? this.typeName(this.checker.getTypeAtLocation(node.name), node, true, name);
      if (!type) this.report(node, `'${name}' holds an object literal; declare a class for it`, true);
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
        if (name) {
          this.usePixi(name);
          found = name;
        }
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    return found;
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
        const element = added?.name
          ?? this.typeName(this.checker.getTypeAtLocation(pushed), node, true, decl.name.text.replace(/s$/, ''));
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
    if (this.checker.getTypeAtLocation(node).flags & ts.TypeFlags.NumberLike) return true;
    if (ts.isParenthesizedExpression(node)) return this.isNumber(node.expression);
    if (ts.isBinaryExpression(node) && [ts.SyntaxKind.PlusToken, ts.SyntaxKind.MinusToken, ts.SyntaxKind.AsteriskToken,
      ts.SyntaxKind.SlashToken, ts.SyntaxKind.PercentToken].includes(node.operatorToken.kind)) {
      return this.isNumber(node.left) && this.isNumber(node.right);
    }
    // A variable declared bare takes its type from what is assigned to it.
    const decl = ts.isIdentifier(node) ? this.symbolOf(node)?.valueDeclaration : null;
    return !!decl && ts.isVariableDeclaration(decl) && !decl.type && !decl.initializer && ts.isIdentifier(decl.name)
      && this.inferVariableType(decl) === 'f64';
  }

  isString(node) {
    return !!(this.checker.getTypeAtLocation(node).flags & ts.TypeFlags.StringLike);
  }

  // A number where text is wanted, printed as JavaScript prints it.
  asText(node) {
    const emitted = this.emit(node);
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
    if (kind === ts.SyntaxKind.BarToken && this.isIntegerLiteral(node.right) && node.right.text === '0') {
      return `<f64><i32>${this.parenthesized(node.left)}`;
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
    return name;
  }

  emitThis(node) {
    const fn = this.thisOwner(node);
    if (fn && this.selfFns.has(fn)) return 'self';
    return 'this';
  }

  // The non arrow function a `this` belongs to.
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
    }
    return false;
  }

  emitPropertyAccess(node) {
    const object = this.emit(node.expression);
    const called = ts.isCallExpression(node.parent) && node.parent.expression === node;
    if (this.isAssetMap(node.expression) && !called) return `${object}.get('${node.name.text}')`;
    const assert = !node.questionDotToken && this.needsAssert(node.expression) ? '!' : '';
    const name = node.name.text;
    if (name === 'toString' && this.isNumber(node.expression) && ts.isCallExpression(node.parent)
      && node.parent.expression === node && node.parent.arguments.length === 0) {
      // Rewritten by the call.
      return `${object}.toString`;
    }
    return `${object}${assert}${this.slice(node.expression.end, node.name.getStart(this.sf))}${name}`;
  }

  emitElementAccess(node) {
    const object = this.emit(node.expression);
    const argument = node.argumentExpression;
    let index = this.emit(argument);
    // A spritesheet's frames and a multi asset load are Maps by name here.
    const named = ts.isPropertyAccessExpression(node.expression)
      && ['textures', 'animations', 'frames'].includes(node.expression.name.text);
    if (this.isString(argument) && (named || this.isAssetMap(node.expression))) return `${object}.get(${index})`;
    const arrayLike = this.checker.isArrayType(this.checker.getTypeAtLocation(node.expression));
    if (arrayLike && this.isNumber(argument) && !this.isIntExpression(argument)) index = `<i32>${this.parenthesized(argument)}`;
    return `${object}[${index}]`;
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
    if (ts.isPropertyAccessExpression(callee)) {
      const method = callee.name.text;
      if (method === 'toString' && this.isNumber(callee.expression) && node.arguments.length === 0) {
        this.usePixi('str');
        return `str(${this.emit(callee.expression)})`;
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
      if (method === 'addListener' || method === 'removeListener') {
        const renamed = method === 'addListener' ? 'on' : 'off';
        const args = node.arguments.map((a) => this.emit(a)).join(', ');
        return `${this.emit(callee.expression)}.${renamed}(${args})`;
      }
    }
    // A function whose `this` became a parameter is called with it first.
    return this.emitChildren(node);
  }

  // The library class the class around a node extends.
  baseClassOf(node) {
    let current = node.parent;
    while (current && !ts.isClassLike(current)) current = current.parent;
    const base = current?.heritageClauses?.find((h) => h.token === ts.SyntaxKind.ExtendsKeyword)?.types[0]?.expression;
    return base && ts.isIdentifier(base) && libExports().has(base.text) ? base.text : null;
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

  // Whether a name holds the Map a load of several assets answers with.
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

  // The object a chain of listener calls starts from.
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
    const className = ts.isIdentifier(node.expression) ? node.expression.text : '';
    const args = node.arguments ?? [];
    const target = this.expandoTarget(node);
    if (className === 'Sprite' && args.length === 1 && !ts.isObjectLiteralExpression(args[0])) {
      return target ? `new ${target}({ texture: ${this.emit(args[0])} })` : `Sprite.from(${this.emit(args[0])})`;
    }
    if (target) return `new ${target}(${args.map((a) => this.emit(a)).join(', ')})`;
    if (className === 'AnimatedSprite' && args.length >= 1 && !ts.isObjectLiteralExpression(args[0])) {
      return `AnimatedSprite.of(${args.map((a) => this.emit(a)).join(', ')})`;
    }
    if (className === 'FillGradient' && args.length >= 4) {
      const [x0, y0, x1, y1] = args.map((a) => this.emit(a));
      const space = args[4] ? `, textureSpace: ${this.emit(args[4])}` : '';
      return `new FillGradient({ start: { x: ${x0}, y: ${y0} }, end: { x: ${x1}, y: ${y1} }${space} })`;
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

  // Parameters with the types AnimaScript needs written out.
  emitParameters(fn, { contextual }) {
    const signature = this.checker.getSignatureFromDeclaration(fn);
    const self = this.selfFns.get(fn);
    const parts = [];
    if (self) parts.push(`self: ${self.type}`);
    fn.parameters.forEach((param, index) => {
      if (ts.isIdentifier(param.name) && param.name.text === 'this') return;
      if (!ts.isIdentifier(param.name)) {
        this.report(param, 'a destructured parameter has no mechanical port; take the object and read its fields', true);
        parts.push(param.getText(this.sf));
        return;
      }
      const name = param.name.text;
      const init = param.initializer ? ` = ${this.emit(param.initializer)}` : '';
      if (param.type && param.type.kind !== ts.SyntaxKind.AnyKeyword) {
        const written = this.emit(param.type);
        // An optional parameter is one with a default here.
        const missing = param.questionToken && !init ? ` = ${written === 'f64' ? 'NaN' : this.defaultValue(written)}` : init;
        const nullable = param.questionToken && !init && this.defaultValue(written) === 'null' && !written.endsWith('?') ? '?' : '';
        parts.push(`${name}: ${written}${nullable}${missing}`);
        return;
      }
      if (contextual) {
        parts.push(name + init);
        return;
      }
      let type = this.typeName(this.checker.getTypeAtLocation(param), param);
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

  // Imports the library names a written type mentions.
  registerType(type) {
    for (const name of type.match(/[A-Za-z_$][\w$]*/g) ?? []) {
      if (libExports().has(name)) this.usePixi(name);
    }
  }

  // Reads a parameter's type from the arguments the function is called with.
  inferParameterType(fn, index) {
    const symbol = fn.name ? this.checker.getSymbolAtLocation(fn.name)
      : ts.isVariableDeclaration(fn.parent) ? this.checker.getSymbolAtLocation(fn.parent.name) : null;
    if (!symbol) return null;
    let found = null;
    const visit = (node) => {
      if (found) return;
      if (ts.isCallExpression(node) && ts.isIdentifier(node.expression) && this.symbolOf(node.expression) === symbol
        && node.arguments[index]) {
        found = this.expressionType(node.arguments[index]);
      }
      ts.forEachChild(node, visit);
    };
    visit(this.sf);
    return found;
  }

  returnTypeOf(fn) {
    if (fn.type) return this.emit(fn.type);
    const signature = this.checker.getSignatureFromDeclaration(fn);
    const type = signature ? this.checker.getReturnTypeOfSignature(signature) : null;
    const name = type ? this.typeName(type, fn) : null;
    if (name) return name;
    if (type && !(type.flags & (ts.TypeFlags.Void | ts.TypeFlags.Undefined))) {
      this.report(fn, 'could not infer the return type; annotate it', true);
    }
    return 'void';
  }

  // Whether a function value sits where its type is already known.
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

  // What the library's slot for this callback takes.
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
      return `${exported}${asyncPrefix}function ${node.name.text}(${params}): ${this.returnTypeOf(node)} ${this.emit(node.body)}`;
    }
    const params = this.emitParameters(node, { contextual: false });
    const asyncPrefix = node.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword) ? 'async ' : '';
    return `const ${node.name.text} = ${asyncPrefix}(${params}): ${this.returnTypeOf(node)} => ${this.emit(node.body)};`;
  }

  emitExpressionStatement(node) {
    const expression = node.expression;
    // addChild(a, b) and push(a, b) take one at a time here.
    if (ts.isCallExpression(expression) && ts.isPropertyAccessExpression(expression.expression)
      && (expression.expression.name.text === 'addChild' || expression.expression.name.text === 'push')
      && expression.arguments.length > 1 && !expression.arguments.some((a) => ts.isSpreadElement(a))) {
      const method = expression.expression.name.text;
      const target = this.emit(expression.expression.expression);
      const indent = this.indentOf(node);
      return expression.arguments.map((a) => `${target}.${method}(${this.emit(a)});`).join(`\n${indent}`);
    }
    // The page's globals have nowhere to go.
    if (ts.isBinaryExpression(expression) && /^\(?\s*(window|globalThis)\b/.test(expression.left.getText(this.sf))) {
      return `// ${node.getText(this.sf)}`;
    }
    return this.emitChildren(node);
  }

  indentOf(node) {
    const start = node.getStart(this.sf);
    const lineStart = this.text.lastIndexOf('\n', start - 1) + 1;
    return this.text.slice(lineStart, start).match(/^\s*/)[0];
  }

  // Nested function declarations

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

  // The object a `this` using function is registered on or with.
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

  // The library class an initializer builds.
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

  // Symbols a node mentions that live in the given block's function.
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

  // Orders a block's statements so each closure is built after what it
  // captures and before its first use.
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

  // Whether a closure reads a symbol itself or through closures it uses.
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
    if (statements.length === 0) return this.emitChildren(node);
    const indent = this.indentOf(statements[0]);
    const body = this.emitStatements(statements, indent);
    if (body === null) return this.emitChildren(node);
    const closeIndent = this.indentOf(node.getLastToken(this.sf));
    return `{${body.replace(/^\n+/, '\n')}\n${closeIndent}}`;
  }

  // File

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
      if (module === 'pixi.js' || module.startsWith('@pixi/')) {
        if (bindings && ts.isNamedImports(bindings)) {
          for (const element of bindings.elements) {
            const name = (element.propertyName ?? element.name).text;
            if (statement.importClause.isTypeOnly || element.isTypeOnly) {
              // Type names are imported again where a type is written.
              continue;
            }
            if (libExports().has(name)) {
              this.pixiImports.add(name);
            } else {
              this.report(element, `pixi-as has no '${name}' yet`, true);
              this.pixiImports.add(name);
            }
          }
        } else {
          this.report(statement, 'only named imports from pixi.js port mechanically', true);
        }
      } else if (module.startsWith('.')) {
        this.otherImports.push(statement.getText(this.sf).replace(/\.(ts|js)(['"])/, '$2'));
      } else {
        this.report(statement, `'${module}' has no AnimaScript port; replace what it does`, true);
        this.otherImports.push(`// ${statement.getText(this.sf)}`);
      }
    }
  }

  // Shifts code from the source's indentation to four spaces a level.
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
      if (spaces > 0 && line.trim()) counts.set(spaces, (counts.get(spaces) ?? 0) + 1);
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
    const entry = this.findEntry();
    const module = !entry && this.isModule();
    const isType = (s) => ts.isClassDeclaration(s) || ts.isInterfaceDeclaration(s) || ts.isTypeAliasDeclaration(s)
      || ts.isEnumDeclaration(s);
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
    const leadingComment = this.slice(0, this.sf.statements[0]?.getStart(this.sf) ?? 0).trimEnd();
    const top = outer.filter((s) => module || entry || isType(s))
      .map((s) => this.reindent(this.full(s).replace(/^\n+/, ''), unit, 0));
    const isMethod = (s) => this.methods.has(s) || (ts.isVariableStatement(s)
      && s.declarationList.declarations.every((d) => this.methodOf.has(this.checker.getSymbolAtLocation(d.name))));
    const body = this.reindent(program.filter((s) => !isMethod(s)).map((s) => this.full(s)).join('').replace(/^\n+/, '').trimEnd(),
      unit, entry ? 1 : 2);
    const methods = [...this.methods.keys()].map((fn) => this.reindent(this.emitMethod(fn, unit), unit, entry ? 0 : 1));
    const pixiNames = [...new Set([...this.pixiImports, ...this.extraPixi])].sort((a, b) => a.localeCompare(b));
    const lines = [];
    if (leadingComment) lines.push(leadingComment);
    if (pixiNames.length > 0) lines.push(`import { ${pixiNames.join(', ')} } from '${this.libPath}';`);
    for (const [module, names] of [...this.riveImports].sort()) {
      lines.push(`import { ${[...names].sort().join(', ')} } from '${module}';`);
    }
    lines.push(...this.otherImports);
    lines.push('');
    for (const code of [...this.generated, ...top]) {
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
    return { code: code.replace(/^\n+/, ''), diagnostics: this.diagnostics, entry: !module };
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

// Ports a source folder into a Rive CLI project with the library beside it.
function portProject(sourceDir, outDir, flags) {
  fs.mkdirSync(outDir, { recursive: true });
  fs.cpSync(LIB_DIR, path.join(outDir, 'lib'), { recursive: true });
  fs.cpSync(path.join(TOOLS_DIR, '../fonts'), path.join(outDir, 'fonts'), { recursive: true });
  if (flags.assets) fs.cpSync(path.resolve(flags.assets), path.join(outDir, 'assets'), { recursive: true });
  let fatal = 0;
  let checks = 0;
  let entry = null;
  const files = sourceFiles(sourceDir);
  for (const file of files) {
    const target = file.replace(/\.(ts|tsx|js|mjs)$/, '.as');
    const up = path.relative(path.dirname(path.join(outDir, target)), path.join(outDir, 'lib/pixi')).split(path.sep).join('/');
    const result = portFile(path.join(sourceDir, file), { libPath: up.startsWith('.') ? up : `./${up}` });
    fs.mkdirSync(path.dirname(path.join(outDir, target)), { recursive: true });
    fs.writeFileSync(path.join(outDir, target), result.code);
    if (result.entry && !entry) entry = target.replace(/\.as$/, '');
    const failed = printDiagnostics(file, result.diagnostics);
    fatal += failed;
    checks += result.diagnostics.length - failed;
  }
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
  console.error(`${files.length} files ported to ${outDir}: ${fatal} to finish by hand, ${checks} to check`);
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
    console.error('       node port.mjs <source folder> <project folder> [--assets=<folder of images and fonts>]');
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
