// What the porting tool knows of @pixi/ui: the part lib/ui.as implements.
import { Container, FederatedPointerEvent, ObservablePoint, PointData, Text, TextStyle, Texture } from 'pixi.js';
import { Signal } from 'typed-signals';

// The tool ports a texture or its name given as a UiView to a sprite, and a string given as a UiText to a Text.
export type UiView = string | Texture | Container;
export type UiText = string | Text;

// Handler parameters are required here so the tool pads a shorter handler to them.
export type ButtonSignal = Signal<(button: Button, event: FederatedPointerEvent) => void>;
export type ButtonEvent = 'onPress' | 'onDown' | 'onUp' | 'onHover' | 'onOut' | 'onUpOut';

export class Button {
  constructor(view?: Container);
  onDown: ButtonSignal;
  onUp: ButtonSignal;
  onUpOut: ButtonSignal;
  onOut: ButtonSignal;
  onPress: ButtonSignal;
  onHover: ButtonSignal;
  view: Container | undefined;
  enabled: boolean;
  readonly isDown: boolean;
  down(event: FederatedPointerEvent): void;
  up(event: FederatedPointerEvent): void;
  upOut(event: FederatedPointerEvent): void;
  out(event: FederatedPointerEvent): void;
  press(event: FederatedPointerEvent): void;
  hover(event: FederatedPointerEvent): void;
}

export class ButtonContainer extends Container {
  constructor(view?: Container);
  button: Button;
  onDown: ButtonSignal;
  onUp: ButtonSignal;
  onUpOut: ButtonSignal;
  onOut: ButtonSignal;
  onPress: ButtonSignal;
  onHover: ButtonSignal;
  enabled: boolean;
}

type Pos = { x?: number; y?: number };

export interface Offset extends Pos {
  default?: Pos;
  hover?: Pos;
  pressed?: Pos;
  disabled?: Pos;
}

export interface ButtonAnimation {
  props: { x?: number; y?: number; width?: number; height?: number; scale?: Pos };
  duration?: number;
}

export interface StateAnimations {
  default?: ButtonAnimation;
  hover?: ButtonAnimation;
  pressed?: ButtonAnimation;
  disabled?: ButtonAnimation;
}

export interface ButtonOptions {
  defaultView?: UiView;
  hoverView?: UiView;
  pressedView?: UiView;
  disabledView?: UiView;
  text?: UiText;
  icon?: UiView;
  padding?: number;
  scale?: number;
  anchor?: number;
  anchorX?: number;
  anchorY?: number;
  offset?: Offset;
  textOffset?: Offset;
  iconOffset?: Offset;
  defaultTextScale?: PointData;
  defaultIconScale?: PointData;
  defaultTextAnchor?: PointData;
  defaultIconAnchor?: PointData;
  animations?: StateAnimations;
  nineSliceSprite?: [number, number, number, number];
  ignoreRefitting?: boolean;
  contentFittingMode?: 'default' | 'fill' | 'none';
}

export class FancyButton extends ButtonContainer {
  constructor(options?: ButtonOptions);
  innerView: Container;
  anchor: ObservablePoint;
  state: string;
  animations: StateAnimations | undefined;
  padding: number;
  offset: Offset | undefined;
  textOffset: Offset | undefined;
  iconOffset: Offset | undefined;
  get defaultView(): Container | undefined;
  set defaultView(view: UiView | null | undefined);
  get hoverView(): Container | undefined;
  set hoverView(view: UiView | null | undefined);
  get pressedView(): Container | undefined;
  set pressedView(view: UiView | null | undefined);
  get disabledView(): Container | undefined;
  set disabledView(view: UiView | null | undefined);
  get iconView(): Container | undefined;
  set iconView(view: UiView | null | undefined);
  textView: Text | undefined;
  text: string;
  setState(newState: string, force?: boolean): void;
}

export class Switcher extends Container {
  constructor(views?: UiView[], triggerEvents?: ButtonEvent[], activeViewID?: number);
  innerView: Container;
  onChange: Signal<(state: number) => void>;
  get views(): Container[];
  set views(views: UiView[]);
  triggerEvents: ButtonEvent[];
  readonly activeView: Container | undefined;
  active: number;
  add(view: UiView): void;
  remove(id: number): void;
  switch(id?: number): void;
  forceSwitch(id?: number): void;
}

export interface CheckBoxStyle {
  checked: UiView;
  unchecked: UiView;
  text?: Partial<TextStyle>;
  textOffset?: Pos;
}

export interface CheckBoxOptions {
  style: CheckBoxStyle;
  text?: string;
  checked?: boolean;
}

export class CheckBox extends Switcher {
  constructor(options: CheckBoxOptions);
  labelText: Text | undefined;
  onCheck: Signal<(state: boolean) => void>;
  text: string;
  style: CheckBoxStyle;
  checked: boolean;
  forceCheck(checked: boolean): void;
}

export type ListType = 'horizontal' | 'vertical' | 'bidirectional';

export interface ListOptions {
  type?: ListType;
  elementsMargin?: number;
  children?: Container[];
  items?: Container[];
  padding?: number;
  vertPadding?: number;
  horPadding?: number;
  topPadding?: number;
  bottomPadding?: number;
  leftPadding?: number;
  rightPadding?: number;
  maxWidth?: number;
}

export class List extends Container {
  constructor(options?: ListOptions);
  type: ListType;
  elementsMargin: number;
  padding: number;
  readonly leftPadding: number;
  readonly rightPadding: number;
  readonly topPadding: number;
  readonly bottomPadding: number;
  arrangeChildren(): void;
  removeItem(id: number): void;
}

export interface RadioBoxOptions {
  items: CheckBox[];
  type: ListType;
  elementsMargin: number;
  selectedItem?: number;
}

export class RadioGroup extends Container {
  constructor(options?: RadioBoxOptions);
  innerView: List;
  value: string;
  selected: number;
  onChange: Signal<(selectedItemID: number, selectedVal: string) => void>;
  protected items: CheckBox[];
  protected options: RadioBoxOptions;
  init(options: RadioBoxOptions): void;
  addItems(items: CheckBox[]): void;
  removeItems(ids: number[]): void;
  selectItem(id: number): void;
}

export interface ProgressBarOptions {
  bg: UiView;
  fill: UiView;
  fillPaddings?: { top?: number; right?: number; bottom?: number; left?: number };
  progress?: number;
}

export class ProgressBar extends Container {
  constructor(options?: ProgressBarOptions);
  bg: Container | undefined;
  fill: Container | undefined;
  innerView: Container;
  progress: number;
  init(options: ProgressBarOptions): void;
  setBackground(bg: UiView): void;
  setFill(fill: UiView, fillPaddings?: { top?: number; right?: number; bottom?: number; left?: number }): void;
}

export interface SliderOptions extends ProgressBarOptions {
  slider: UiView;
  min?: number;
  max?: number;
  step?: number;
  value?: number;
}

export class Slider extends ProgressBar {
  constructor(options: SliderOptions);
  onUpdate: Signal<(value: number) => void>;
  onChange: Signal<(value: number) => void>;
  get slider(): Container;
  set slider(view: UiView);
  value: number;
  min: number;
  max: number;
  step: number;
}
