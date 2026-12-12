import { Renderer } from "rive/renderer";
import { BlendMode } from "rive/paint";
import { Container, EventListener, FederatedPointerEvent } from "./container";
import { gsap, TweenVars } from "./gsap";
import { Graphics } from "./graphics";
import { Point, Rectangle } from "./math";
import { NineSliceSprite } from "./nine_slice_sprite";
import { Runtime } from "./runtime";
import { Signal1, Signal2 } from "./signal";
import { Sprite } from "./sprite";
import { str } from "./str";
import { Text, TextStyle } from "./text";

const POINTER_EVENTS: Array<string> = ["pointerdown", "pointerup", "pointerupoutside", "pointerout", "pointertap", "pointerover"];
const BUTTON_EVENTS: Array<string> = ["onDown", "onUp", "onUpOut", "onOut", "onPress", "onHover"];

export type ButtonSignal = Signal2<Button, FederatedPointerEvent>;

function buttonSignal(): ButtonSignal {
    return new Signal2<Button, FederatedPointerEvent>();
}

export class Button {
    onDown: ButtonSignal = buttonSignal();
    onUp: ButtonSignal = buttonSignal();
    onUpOut: ButtonSignal = buttonSignal();
    onOut: ButtonSignal = buttonSignal();
    onPress: ButtonSignal = buttonSignal();
    onHover: ButtonSignal = buttonSignal();

    private target: Container? = null;
    private handlers: Array<EventListener>;
    private pressed: bool = false;
    private pointerIn: bool = false;

    constructor(view: Container? = null) {
        this.handlers = [
            (e) => this.processDown(e),
            (e) => this.processUp(e),
            (e) => this.processUpOut(e),
            (e) => this.processOut(e),
            (e) => this.processPress(e),
            (e) => this.processOver(e),
        ];
        if (view != null) {
            this.view = view;
            this.enabled = true;
        }
    }

    get view(): Container? { return this.target; }
    set view(value: Container?) {
        let old = this.target;
        this.target = value;
        for (let i = 0; i < POINTER_EVENTS.length; i++) {
            if (old != null) old.off(POINTER_EVENTS[i], this.handlers[i]);
            if (value != null) value.on(POINTER_EVENTS[i], this.handlers[i]);
        }
    }

    get enabled(): bool {
        let view = this.target;
        return view != null && view.eventMode == "static";
    }
    set enabled(value: bool) {
        let view = this.target;
        if (view == null) return;
        view.eventMode = value ? "static" : "auto";
        view.cursor = value ? "pointer" : "default";
        if (!value && this.pressed) this.processUp(new FederatedPointerEvent());
    }

    get isDown(): bool { return this.pressed; }

    protected processDown(e: FederatedPointerEvent): void {
        this.pressed = true;
        this.onDown.emit(this, e);
        this.down(e);
    }

    protected processUp(e: FederatedPointerEvent): void {
        if (this.pressed) {
            this.onUp.emit(this, e);
            this.up(e);
        }
        this.pressed = false;
    }

    protected processUpOut(e: FederatedPointerEvent): void {
        if (this.pressed) {
            this.onUp.emit(this, e);
            this.onUpOut.emit(this, e);
            this.up(e);
            this.upOut(e);
        }
        this.pressed = false;
    }

    protected processOut(e: FederatedPointerEvent): void {
        if (!this.pointerIn) return;
        this.pointerIn = false;
        this.onOut.emit(this, e);
        this.out(e);
    }

    protected processPress(e: FederatedPointerEvent): void {
        this.pressed = false;
        this.onPress.emit(this, e);
        this.press(e);
    }

    protected processOver(e: FederatedPointerEvent): void {
        this.pointerIn = true;
        this.onHover.emit(this, e);
        this.hover(e);
    }

    down(e: FederatedPointerEvent): void {}
    up(e: FederatedPointerEvent): void {}
    upOut(e: FederatedPointerEvent): void {}
    out(e: FederatedPointerEvent): void {}
    press(e: FederatedPointerEvent): void {}
    hover(e: FederatedPointerEvent): void {}
}

export class ButtonContainer extends Container {
    button: Button;
    onDown: ButtonSignal;
    onUp: ButtonSignal;
    onUpOut: ButtonSignal;
    onOut: ButtonSignal;
    onPress: ButtonSignal;
    onHover: ButtonSignal;

    constructor(view: Container? = null) {
        super();
        let button = new Button(this);
        this.button = button;
        this.onDown = button.onDown;
        this.onUp = button.onUp;
        this.onUpOut = button.onUpOut;
        this.onOut = button.onOut;
        this.onPress = button.onPress;
        this.onHover = button.onHover;
        if (view != null) this.addChild(view);
    }

    get enabled(): bool { return this.button.enabled; }
    set enabled(value: bool) { this.button.enabled = value; }
}

class PerState<T> {
    default: T? = null;
    hover: T? = null;
    pressed: T? = null;
    disabled: T? = null;

    of(state: string): T? {
        if (state == "hover") return this.hover;
        if (state == "pressed") return this.pressed;
        if (state == "disabled") return this.disabled;
        return this.default;
    }
}

export class Offset extends PerState<Point> {
    x: f64 = 0;
    y: f64 = 0;
}

export class ButtonAnimationProps {
    x: f64 = NaN;
    y: f64 = NaN;
    width: f64 = NaN;
    height: f64 = NaN;
    scale: Point? = null;
}

export class ButtonAnimation {
    props: ButtonAnimationProps = new ButtonAnimationProps();
    // Milliseconds.
    duration: f64 = 100;
}

export class StateAnimations extends PerState<ButtonAnimation> {}

export class ButtonOptions {
    defaultView: Container? = null;
    hoverView: Container? = null;
    pressedView: Container? = null;
    disabledView: Container? = null;
    text: Text? = null;
    icon: Container? = null;
    padding: f64 = 0;
    scale: f64 = 1;
    anchor: f64 = NaN;
    anchorX: f64 = NaN;
    anchorY: f64 = NaN;
    offset: Offset? = null;
    textOffset: Offset? = null;
    iconOffset: Offset? = null;
    defaultTextScale: Point? = null;
    defaultIconScale: Point? = null;
    defaultTextAnchor: Point? = null;
    defaultIconAnchor: Point? = null;
    animations: StateAnimations? = null;
    // Left, top, right and bottom borders for views given as plain sprites.
    nineSliceSprite: Array<f64>? = null;
    ignoreRefitting: bool = false;
    contentFittingMode: string = "default";

    // { ...base, ...over }: what `over` sets wins.
    static merge(base: ButtonOptions, over: ButtonOptions?): ButtonOptions {
        if (over == null) return base;
        if (over.defaultView != null) base.defaultView = over.defaultView;
        if (over.hoverView != null) base.hoverView = over.hoverView;
        if (over.pressedView != null) base.pressedView = over.pressedView;
        if (over.disabledView != null) base.disabledView = over.disabledView;
        if (over.text != null) base.text = over.text;
        if (over.icon != null) base.icon = over.icon;
        if (over.padding != 0) base.padding = over.padding;
        if (over.scale != 1) base.scale = over.scale;
        if (!isNaN(over.anchor)) base.anchor = over.anchor;
        if (!isNaN(over.anchorX)) base.anchorX = over.anchorX;
        if (!isNaN(over.anchorY)) base.anchorY = over.anchorY;
        if (over.offset != null) base.offset = over.offset;
        if (over.textOffset != null) base.textOffset = over.textOffset;
        if (over.iconOffset != null) base.iconOffset = over.iconOffset;
        if (over.defaultTextScale != null) base.defaultTextScale = over.defaultTextScale;
        if (over.defaultIconScale != null) base.defaultIconScale = over.defaultIconScale;
        if (over.defaultTextAnchor != null) base.defaultTextAnchor = over.defaultTextAnchor;
        if (over.defaultIconAnchor != null) base.defaultIconAnchor = over.defaultIconAnchor;
        if (over.animations != null) base.animations = over.animations;
        if (over.nineSliceSprite != null) base.nineSliceSprite = over.nineSliceSprite;
        if (over.ignoreRefitting) base.ignoreRefitting = true;
        if (over.contentFittingMode != "default") base.contentFittingMode = over.contentFittingMode;
        return base;
    }
}

function addOffset(view: Container, state: string, offset: Offset?): void {
    if (offset == null) return;
    let point = offset.of(state);
    if (point == null) point = offset.default;
    view.x += point != null ? point.x : offset.x;
    view.y += point != null ? point.y : offset.y;
}

function anchorOf(view: Container): Point? {
    if (view instanceof Sprite) return (view as Sprite).anchor;
    if (view instanceof Text) return (view as Text).anchor;
    return null;
}

function fitToView(parent: Container, child: Container, padding: f64, uniform: bool): void {
    let scaleX = child.scale.x;
    let scaleY = child.scale.y;
    let maxWidth = parent.width - padding * 2;
    let maxHeight = parent.height - padding * 2;
    let widthOverflow = maxWidth - Math.round(child.width);
    let heightOverflow = maxHeight - Math.round(child.height);
    if (widthOverflow < 0) scaleX = maxWidth / (child.width / scaleX);
    if (heightOverflow < 0) scaleY = maxHeight / (child.height / scaleY);
    if (scaleX <= 0 || scaleY <= 0) {
        child.scale.set(0);
    } else if (uniform || child.scale.x == child.scale.y) {
        child.scale.set(Math.min(scaleX, scaleY));
    } else {
        let ratio = child.scale.x / child.scale.y;
        if (widthOverflow < heightOverflow) child.scale.set(scaleX, scaleX / ratio);
        else child.scale.set(scaleY * ratio, scaleY);
    }
}

function fillView(parent: Container, child: Container, padding: f64): void {
    child.scale.set(1);
    child.scale.set(Math.min((parent.width - padding * 2) / child.width, (parent.height - padding * 2) / child.height));
}

const VIEW_DEFAULT = 0;
const VIEW_HOVER = 1;
const VIEW_PRESSED = 2;
const VIEW_DISABLED = 3;

export class FancyButton extends ButtonContainer {
    innerView: Container = new Container();
    anchor: Point = new Point();
    state: string = "";
    animations: StateAnimations? = null;
    iconOffset: Offset? = null;

    protected options: ButtonOptions;

    private stateViews: Array<Container?> = [null, null, null, null];
    private textPart: Text? = null;
    private iconPart: Container? = null;
    private paddingValue: f64 = 0;
    private offsetValue: Offset? = null;
    private textOffsetValue: Offset? = null;
    private textScale: Point = new Point(1, 1);
    private iconScale: Point = new Point(1, 1);
    private textAnchor: Point = new Point(0.5, 0.5);
    private iconAnchor: Point = new Point(0.5, 0.5);
    // The inner view as it was before the first animation.
    private rest: ButtonAnimationProps? = null;
    private restDuration: f64 = 100;
    private placedAnchor: Point = new Point(NaN, NaN);
    private placedSize: Point = new Point();

    constructor(options: ButtonOptions? = null) {
        super();
        let o: ButtonOptions = options != null ? options : {};
        this.options = o;
        this.addChild(this.innerView);
        this.paddingValue = o.padding;
        this.offsetValue = o.offset;
        this.textOffsetValue = o.textOffset;
        this.iconOffset = o.iconOffset;
        if (o.defaultTextScale != null) this.textScale = o.defaultTextScale!;
        if (o.defaultIconScale != null) this.iconScale = o.defaultIconScale!;
        if (o.defaultTextAnchor != null) this.textAnchor = o.defaultTextAnchor!;
        if (o.defaultIconAnchor != null) this.iconAnchor = o.defaultIconAnchor!;
        let anchorX = !isNaN(o.anchorX) ? o.anchorX : !isNaN(o.anchor) ? o.anchor : 0;
        let anchorY = !isNaN(o.anchorY) ? o.anchorY : !isNaN(o.anchor) ? o.anchor : 0;
        this.anchor.set(anchorX, anchorY);
        this.scale.set(o.scale);

        this.defaultView = o.defaultView;
        this.hoverView = o.hoverView;
        this.pressedView = o.pressedView;
        this.disabledView = o.disabledView;
        this.textView = o.text;
        this.iconView = o.icon;
        // Set only now, so placing the views above animates nothing.
        this.animations = o.animations;
        this.setState("default");

        this.onDown.connect((button, e) => this.setState("pressed"));
        this.onUp.connect((button, e) => this.setState("hover"));
        this.onUpOut.connect((button, e) => this.setState("default"));
        this.onOut.connect((button, e) => {
            if (!this.button.isDown) this.setState("default");
        });
        this.onPress.connect((button, e) => this.setState("hover"));
        this.onHover.connect((button, e) => {
            if (!this.button.isDown) this.setState("hover");
        });
    }

    get defaultView(): Container? { return this.stateViews[VIEW_DEFAULT]; }
    set defaultView(view: Container?) { this.updateView(VIEW_DEFAULT, view); }
    get hoverView(): Container? { return this.stateViews[VIEW_HOVER]; }
    set hoverView(view: Container?) { this.updateView(VIEW_HOVER, view); }
    get pressedView(): Container? { return this.stateViews[VIEW_PRESSED]; }
    set pressedView(view: Container?) { this.updateView(VIEW_PRESSED, view); }
    get disabledView(): Container? { return this.stateViews[VIEW_DISABLED]; }
    set disabledView(view: Container?) { this.updateView(VIEW_DISABLED, view); }

    get textView(): Text? { return this.textPart; }
    set textView(view: Text?) {
        let old = this.textPart;
        if (old != null) this.innerView.removeChild(old);
        this.textPart = view;
        if (view == null) return;
        if (this.options.defaultTextScale == null) this.textScale = view.scale.clone();
        this.innerView.addChild(view);
        this.adjustTextView();
    }

    get iconView(): Container? { return this.iconPart; }
    set iconView(view: Container?) {
        let old = this.iconPart;
        if (old != null) this.innerView.removeChild(old);
        this.iconPart = view;
        if (view == null) return;
        if (this.options.defaultIconScale == null) this.iconScale = view.scale.clone();
        if (view.parent == null) this.innerView.addChild(view);
        this.setState(this.state, true);
    }

    get text(): string {
        let view = this.textPart;
        return view != null ? view.text : "";
    }
    set text(value: string) {
        let view = this.textPart;
        if (value == "") {
            this.textView = null;
        } else if (view == null) {
            this.textView = new Text({ text: value });
        } else {
            view.text = value;
        }
    }

    override get enabled(): bool { return this.button.enabled; }
    override set enabled(value: bool) {
        this.button.enabled = value;
        this.setState(value ? "default" : "disabled");
    }

    get padding(): f64 { return this.paddingValue; }
    set padding(value: f64) {
        this.paddingValue = value;
        this.updateAnchor();
    }

    get offset(): Offset? { return this.offsetValue; }
    set offset(value: Offset?) {
        this.offsetValue = value;
        this.updateAnchor();
    }

    get textOffset(): Offset? { return this.textOffsetValue; }
    set textOffset(value: Offset?) {
        this.textOffsetValue = value;
        this.updateAnchor();
    }

    // With nine slice views the size is theirs, as in @pixi/ui.
    override get width(): f64 { return super.width; }
    override set width(value: f64) {
        if (this.options.nineSliceSprite == null) super.width = value;
        else this.resizeViews(value, NaN);
    }

    override get height(): f64 { return super.height; }
    override set height(value: f64) {
        if (this.options.nineSliceSprite == null) super.height = value;
        else this.resizeViews(NaN, value);
    }

    private resizeViews(width: f64, height: f64): void {
        for (let i = 0; i < this.stateViews.length; i++) {
            let view = this.stateViews[i];
            if (view == null) continue;
            if (!isNaN(width)) view.width = width;
            if (!isNaN(height)) view.height = height;
        }
        this.updateAnchor();
    }

    setState(newState: string, force: bool = false): void {
        if (!force && this.state == newState) return;
        this.state = newState;
        let active = this.getStateView(newState);
        for (let i = 0; i < this.stateViews.length; i++) {
            let view = this.stateViews[i];
            if (view != null) view.visible = view == active;
        }
        this.updateAnchor();
        this.playAnimations(newState);
    }

    protected getStateView(state: string): Container? {
        let views = this.stateViews;
        let view: Container? = null;
        if (state == "pressed") view = views[VIEW_PRESSED];
        if (view == null && (state == "pressed" || state == "hover")) view = views[VIEW_HOVER];
        if (view == null && state == "disabled") view = views[VIEW_DISABLED];
        return view != null ? view : views[VIEW_DEFAULT];
    }

    private updateView(index: i32, view: Container?): void {
        let old = this.stateViews[index];
        if (old != null) this.innerView.removeChild(old);
        let slices = this.options.nineSliceSprite;
        // A texture or its name arrives as a plain sprite, so that is what the slices apply to.
        if (slices != null && slices.length == 4 && view != null && view instanceof Sprite && !(view instanceof NineSliceSprite)) {
            view = new NineSliceSprite({
                texture: (view as Sprite).texture,
                leftWidth: slices[0],
                topHeight: slices[1],
                rightWidth: slices[2],
                bottomHeight: slices[3],
            });
        }
        this.stateViews[index] = view;
        if (view == null) return;
        if (view.parent == null) this.innerView.addChild(view);
        let icon = this.iconPart;
        if (icon != null) this.innerView.addChild(icon);
        let text = this.textPart;
        if (text != null) this.innerView.addChild(text);
        this.setState(this.state, true);
    }

    protected updateAnchor(): void {
        let anchor = this.anchor;
        for (let i = 0; i < this.stateViews.length; i++) {
            let view = this.stateViews[i];
            if (view == null) continue;
            let own = anchorOf(view);
            if (own != null) own.set(0);
            view.x = -view.width * anchor.x;
            view.y = -view.height * anchor.y;
        }
        let base = this.stateViews[VIEW_DEFAULT];
        if (base != null) {
            this.hitArea = new Rectangle(base.x, base.y, base.width, base.height);
            this.placedSize.set(base.width, base.height);
        }
        this.placedAnchor.copyFrom(anchor);
        let active = this.getStateView(this.state);
        if (active != null) addOffset(active, this.state, this.offsetValue);
        this.adjustIconView();
        this.adjustTextView();
    }

    private fit(active: Container, child: Container, scale: Point, uniform: bool): void {
        if (!this.options.ignoreRefitting) child.scale.copyFrom(scale);
        let mode = this.options.contentFittingMode;
        if (mode == "default") fitToView(active, child, this.paddingValue, uniform);
        else if (mode == "fill") fillView(active, child, this.paddingValue);
        child.position.set(active.x + active.width / 2, active.y + active.height / 2);
    }

    protected adjustTextView(): void {
        let text = this.textPart;
        if (text == null || text.text == "") return;
        let active = this.getStateView(this.state);
        if (active != null) this.fit(active, text, this.textScale, false);
        else text.position.set(0, 0);
        text.anchor.copyFrom(this.textAnchor);
        addOffset(text, this.state, this.textOffsetValue);
    }

    protected adjustIconView(): void {
        let icon = this.iconPart;
        let active = this.getStateView(this.state);
        if (icon == null || active == null) return;
        this.fit(active, icon, this.iconScale, true);
        let own = anchorOf(icon);
        if (own != null) {
            own.copyFrom(this.iconAnchor);
        } else {
            icon.pivot.set(
                this.iconAnchor.x * icon.width / icon.scale.x,
                this.iconAnchor.y * icon.height / icon.scale.y);
        }
        addOffset(icon, this.state, this.iconOffset);
    }

    protected playAnimations(state: string): void {
        let animations = this.animations;
        if (animations == null) return;
        let inner = this.innerView;
        let first = this.rest == null;
        if (first) this.rest = { x: inner.x, y: inner.y, scale: inner.scale.clone() };
        let animation = animations.of(state);
        if (animation == null) animation = animations.default;
        if (animation != null) this.restDuration = animation.duration;
        let props = animation != null ? animation.props : this.rest!;
        let scale = props.scale;
        let vars: TweenVars = {
            x: props.x,
            y: props.y,
            width: props.width,
            height: props.height,
            scaleX: scale != null ? scale.x : NaN,
            scaleY: scale != null ? scale.y : NaN,
            duration: this.restDuration / 1000,
            ease: "none",
        };
        gsap.killTweensOf(inner);
        // The first state is set, not animated to.
        if (first && state == "default") gsap.set(inner, vars); else gsap.to(inner, vars);
    }

    // The anchor is a plain point, so a change to it is picked up when drawing.
    override render(renderer: Renderer, inherited: BlendMode): void {
        let base = this.stateViews[VIEW_DEFAULT];
        let moved = !this.anchor.equals(this.placedAnchor);
        let resized = base != null && (base.width != this.placedSize.x || base.height != this.placedSize.y);
        if (moved || resized) this.updateAnchor();
        super.render(renderer, inherited);
    }
}

export class Switcher extends Container {
    innerView: Container = new Container();
    // Emits the index of the view now showing.
    onChange: Signal1<f64> = new Signal1<f64>();

    private activeIndex: f64 = -1;
    private triggers: Array<string> = ["onPress"];

    constructor(views: Array<Container>? = null, triggerEvents: Array<string>? = null, activeViewID: f64 = 0) {
        super();
        this.addChild(this.innerView);
        if (views != null) this.views = views;
        if (triggerEvents != null) this.triggers = triggerEvents;
        if (activeViewID > 0 && this.views.length > 0) this.active = activeViewID;
        this.innerView.eventMode = "static";
        for (let i = 0; i < POINTER_EVENTS.length; i++) {
            let name = BUTTON_EVENTS[i];
            this.innerView.on(POINTER_EVENTS[i], (e) => {
                if (this.triggers.includes(name)) this.switch();
            });
        }
    }

    get views(): Array<Container> { return this.innerView.children; }
    set views(views: Array<Container>) {
        this.innerView.removeChildren();
        this.activeIndex = -1;
        for (let i = 0; i < views.length; i++) this.add(views[i]);
    }

    get triggerEvents(): Array<string> { return this.triggers; }
    set triggerEvents(value: Array<string>) { this.triggers = value; }

    get activeView(): Container? {
        let views = this.views;
        return this.activeIndex >= 0 && this.activeIndex < views.length ? views[<i32>this.activeIndex] : null;
    }

    get active(): f64 { return this.activeIndex; }
    set active(id: f64) { this.switch(id); }

    add(view: Container): void {
        this.innerView.addChild(view);
        view.visible = false;
        if (this.views.length == 1) this.active = 0;
    }

    remove(id: f64): void {
        let views = this.views;
        if (id >= 0 && id < views.length) this.innerView.removeChild(views[<i32>id]);
    }

    switch(id: f64 = NaN): void {
        let before = this.activeIndex;
        this.forceSwitch(id);
        if (before != this.activeIndex) this.onChange.emit(this.activeIndex);
    }

    forceSwitch(id: f64 = NaN): void {
        let views = this.views;
        if (id == this.activeIndex || views.length == 0) return;
        if (id < 0 || id >= views.length) {
            Runtime.log("pixi: Switcher has no view " + str(id));
            return;
        }
        let current = this.activeView;
        if (current != null) current.visible = false;
        this.activeIndex = !isNaN(id) ? id : this.activeIndex < views.length - 1 ? this.activeIndex + 1 : 0;
        views[<i32>this.activeIndex].visible = true;
    }
}

export class CheckBoxStyle {
    checked: Container? = null;
    unchecked: Container? = null;
    text: TextStyle? = null;
    textOffset: Point? = null;
}

export class CheckBoxOptions {
    style: CheckBoxStyle = new CheckBoxStyle();
    text: string = "";
    checked: bool = false;
}

export class CheckBox extends Switcher {
    labelText: Text? = null;
    onCheck: Signal1<bool> = new Signal1<bool>();

    private styleValue: CheckBoxStyle;

    constructor(options: CheckBoxOptions) {
        super();
        this.styleValue = options.style;
        this.text = options.text;
        this.style = options.style;
        this.checked = options.checked;
        this.innerView.cursor = "pointer";
        this.onChange.connect((index) => this.onCheck.emit(this.checked));
    }

    get text(): string {
        let label = this.labelText;
        return label != null ? label.text : "";
    }
    set text(value: string) {
        let label = this.labelText;
        if (label != null) {
            label.text = value;
            return;
        }
        if (value == "") return;
        label = new Text({ text: value, cursor: "pointer", eventMode: "static" });
        label.on("pointertap", (e) => {
            this.checked = !this.checked;
        });
        this.labelText = this.addChild(label);
    }

    get style(): CheckBoxStyle { return this.styleValue; }
    set style(style: CheckBoxStyle) {
        let wasChecked = this.checked;
        this.styleValue = style;
        let unchecked: Container = style.unchecked != null ? style.unchecked! : new Container();
        let checked: Container = style.checked != null ? style.checked! : new Container();
        this.views = [unchecked, checked];
        this.forceSwitch(wasChecked ? 1 : 0);
        let label = this.labelText;
        if (label == null) return;
        if (style.text != null) label.style = style.text!;
        let offset = style.textOffset;
        label.x = unchecked.width + 10 + (offset != null ? offset.x : 0);
        label.y = (unchecked.height - label.height) / 2 + (offset != null ? offset.y : 0);
    }

    get checked(): bool { return this.active == 1; }
    set checked(value: bool) { this.switch(value ? 1 : 0); }

    forceCheck(value: bool): void {
        this.forceSwitch(value ? 1 : 0);
    }
}

export class ListOptions {
    // 'vertical', 'horizontal' or 'bidirectional', which wraps at maxWidth.
    type: string = "bidirectional";
    elementsMargin: f64 = 0;
    children: Array<Container>? = null;
    items: Array<Container>? = null;
    padding: f64 = 0;
    vertPadding: f64 = NaN;
    horPadding: f64 = NaN;
    topPadding: f64 = NaN;
    bottomPadding: f64 = NaN;
    leftPadding: f64 = NaN;
    rightPadding: f64 = NaN;
    maxWidth: f64 = NaN;
}

function firstSet(a: f64, b: f64, c: f64): f64 {
    return !isNaN(a) ? a : !isNaN(b) ? b : c;
}

export class List extends Container {
    protected options: ListOptions;

    constructor(options: ListOptions? = null) {
        super();
        let o: ListOptions = options != null ? options : {};
        this.options = o;
        let children = o.children;
        for (let i = 0; children != null && i < children.length; i++) this.addChild(children[i]);
        let items = o.items;
        for (let i = 0; items != null && i < items.length; i++) this.addChild(items[i]);
    }

    get type(): string { return this.options.type; }
    set type(value: string) {
        this.options.type = value;
        this.arrangeChildren();
    }

    get elementsMargin(): f64 { return this.options.elementsMargin; }
    set elementsMargin(value: f64) {
        this.options.elementsMargin = value;
        this.arrangeChildren();
    }

    get padding(): f64 { return this.options.padding; }
    set padding(value: f64) {
        let o = this.options;
        o.padding = value;
        o.vertPadding = NaN;
        o.horPadding = NaN;
        o.topPadding = NaN;
        o.bottomPadding = NaN;
        o.leftPadding = NaN;
        o.rightPadding = NaN;
        this.arrangeChildren();
    }

    get leftPadding(): f64 { return firstSet(this.options.leftPadding, this.options.horPadding, this.options.padding); }
    get rightPadding(): f64 { return firstSet(this.options.rightPadding, this.options.horPadding, this.options.padding); }
    get topPadding(): f64 { return firstSet(this.options.topPadding, this.options.vertPadding, this.options.padding); }
    get bottomPadding(): f64 { return firstSet(this.options.bottomPadding, this.options.vertPadding, this.options.padding); }

    protected override childAdded(child: Container): void {
        this.arrangeChildren();
    }

    removeItem(id: f64): void {
        if (id < 0 || id >= this.children.length) return;
        this.removeChildAt(id);
        this.arrangeChildren();
    }

    arrangeChildren(): void {
        let type = this.options.type;
        let margin = this.options.elementsMargin;
        let left = this.leftPadding;
        let x = left;
        let y = this.topPadding;
        let rowHeight: f64 = 0;
        let parent = this.parent;
        let maxWidth = firstSet(this.options.maxWidth, parent != null ? parent.width : NaN, Infinity) - this.rightPadding;
        for (let i = 0; i < this.children.length; i++) {
            let child = this.children[i];
            if (type == "bidirectional" && i > 0 && x + child.width > maxWidth) {
                y += margin + rowHeight;
                x = left;
                rowHeight = 0;
            }
            child.position.set(x, y);
            if (type == "vertical") {
                y += margin + child.height;
            } else {
                x += margin + child.width;
                rowHeight = Math.max(rowHeight, child.height);
            }
        }
    }
}

export class RadioBoxOptions {
    items: Array<CheckBox> = [];
    type: string = "bidirectional";
    elementsMargin: f64 = 0;
    selectedItem: f64 = 0;
}

export class RadioGroup extends Container {
    innerView: List = new List();
    value: string = "";
    selected: f64 = 0;
    onChange: Signal2<f64, string> = new Signal2<f64, string>();

    protected items: Array<CheckBox> = [];
    protected options: RadioBoxOptions = new RadioBoxOptions();

    constructor(options: RadioBoxOptions? = null) {
        super();
        if (options != null) this.init(options);
    }

    init(options: RadioBoxOptions): void {
        this.options = options;
        this.selected = options.selectedItem;
        this.innerView.type = options.type;
        this.innerView.elementsMargin = options.elementsMargin;
        this.addItems(options.items);
        this.addChild(this.innerView);
        this.selectItem(this.selected);
    }

    addItems(items: Array<CheckBox>): void {
        for (let i = 0; i < items.length; i++) {
            let id: f64 = this.items.length;
            items[i].onChange.connect((index) => this.selectItem(id));
            this.items.push(items[i]);
            this.innerView.addChild(items[i]);
        }
    }

    removeItems(ids: Array<f64>): void {
        for (let i = 0; i < ids.length; i++) {
            let id = <i32>ids[i];
            if (id < 0 || id >= this.items.length) continue;
            this.innerView.removeChild(this.items[id]);
            this.items.splice(id, 1);
        }
    }

    // As in @pixi/ui, onChange fires before `selected` and `value` change.
    selectItem(id: f64): void {
        if (id < 0 || id >= this.items.length) return;
        for (let i = 0; i < this.items.length; i++) this.items[i].forceCheck(<f64>i == id);
        let text = this.items[<i32>id].text;
        if (this.selected != id) this.onChange.emit(id, text);
        this.value = text;
        this.selected = id;
    }
}

export class FillPaddings {
    top: f64 = 0;
    right: f64 = 0;
    bottom: f64 = 0;
    left: f64 = 0;
}

export class ProgressBarOptions {
    bg: Container? = null;
    fill: Container? = null;
    fillPaddings: FillPaddings? = null;
    progress: f64 = 0;
}

export class ProgressBar extends Container {
    bg: Container? = null;
    fill: Container? = null;
    innerView: Container = new Container();

    private fillMask: Graphics = new Graphics();
    private progressValue: f64 = 0;

    constructor(options: ProgressBarOptions? = null) {
        super();
        this.addChild(this.innerView);
        this.addChild(this.fillMask);
        if (options != null && options.bg != null && options.fill != null) this.init(options);
    }

    init(options: ProgressBarOptions): void {
        if (options.bg != null) this.setBackground(options.bg!);
        if (options.fill != null) this.setFill(options.fill!, options.fillPaddings);
        this.progress = options.progress;
    }

    setBackground(bg: Container): void {
        let old = this.bg;
        if (old != null) old.destroy();
        this.bg = bg;
        this.innerView.addChildAt(bg, 0);
    }

    setFill(fill: Container, paddings: FillPaddings? = null): void {
        let old = this.fill;
        if (old != null) old.destroy();
        this.fill = fill;
        this.innerView.addChild(fill);
        if (paddings != null) fill.position.set(paddings.left, paddings.top);
        fill.mask = this.fillMask;
        this.progress = this.progressValue;
    }

    // A whole number of percent, 0 to 100.
    get progress(): f64 { return this.progressValue; }
    set progress(value: f64) {
        this.progressValue = Math.min(100, Math.max(0, Math.round(value)));
        let fill = this.fill;
        if (fill == null) return;
        this.fillMask.clear().rect(fill.x, fill.y, fill.width * this.progressValue / 100, fill.height).fill(0xffffff);
    }
}

export class SliderOptions extends ProgressBarOptions {
    slider: Container? = null;
    min: f64 = 0;
    max: f64 = 100;
    step: f64 = 1;
    value: f64 = NaN;
}

export class Slider extends ProgressBar {
    // Fires on every change of the value.
    onUpdate: Signal1<f64> = new Signal1<f64>();
    // Fires when a drag that changed the value ends.
    onChange: Signal1<f64> = new Signal1<f64>();

    private handle: Container = new Container();
    private minValue: f64 = 0;
    private maxValue: f64 = 100;
    private stepValue: f64 = 1;
    private current: f64 = NaN;
    private dragging: bool = false;
    private dragStart: f64 = 0;

    constructor(options: SliderOptions) {
        super(options);
        let fill = this.fill;
        if (fill != null) fill.eventMode = "none";
        this.addChild(this.handle);
        if (options.slider != null) this.slider = options.slider!;
        this.minValue = options.min;
        this.maxValue = options.max;
        this.stepValue = options.step != 0 ? options.step : 1;
        this.value = isNaN(options.value) ? options.min : options.value;

        this.eventMode = "static";
        this.on("pointerdown", (e) => {
            this.dragging = true;
            this.dragStart = this.current;
            this.drag(e);
        });
        this.on("globalpointermove", (e) => this.drag(e));
        let end: EventListener = (e) => {
            if (this.dragging && this.dragStart != this.current) this.onChange.emit(this.current);
            this.dragging = false;
        };
        this.on("pointerup", end);
        this.on("pointerupoutside", end);
    }

    get slider(): Container { return this.handle; }
    // The view is drawn around its own origin, as a sprite anchored at its centre is.
    set slider(view: Container) {
        this.handle.removeChildren();
        view.eventMode = "none";
        let own = anchorOf(view);
        if (own != null) own.set(0.5);
        this.handle.addChild(view);
        this.updateSlider();
    }

    get value(): f64 { return this.current; }
    set value(value: f64) {
        value = Math.min(this.maxValue, Math.max(this.minValue, value));
        if (value == this.current) return;
        this.current = value;
        this.updateSlider();
        this.onUpdate.emit(value);
    }

    get min(): f64 { return this.minValue; }
    set min(value: f64) {
        this.minValue = value;
        this.updateSlider();
    }

    get max(): f64 { return this.maxValue; }
    set max(value: f64) {
        this.maxValue = value;
        this.updateSlider();
    }

    get step(): f64 { return this.stepValue; }
    set step(value: f64) { this.stepValue = value; }

    private drag(e: FederatedPointerEvent): void {
        let bg = this.bg;
        if (!this.dragging || bg == null) return;
        let ratio = this.toLocal(e.global).x / bg.width;
        let value = this.minValue + ratio * (this.maxValue - this.minValue);
        this.value = Math.round(value / this.stepValue) * this.stepValue;
    }

    protected updateSlider(): void {
        let bg = this.bg;
        if (bg == null || isNaN(this.current)) return;
        this.progress = (this.current - this.minValue) / (this.maxValue - this.minValue) * 100;
        let handle = this.handle;
        handle.x = (bg.width - handle.width) / 100 * this.progress + handle.width / 2;
        handle.y = bg.height / 2;
    }
}
