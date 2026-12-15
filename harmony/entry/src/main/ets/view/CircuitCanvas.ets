import {
  CircuitEngine,
  Component,
  Connection,
  CompType,
  Sig,
  COMP_W,
  COMP_H,
  inputCount,
  inputPortPos,
  outputPortPos,
  Point,
  sigText,
  typeTitle
} from '../model/CircuitEngine';

export const MODE_SELECT: number = 0;
export const MODE_CONNECT: number = 1;
export const MODE_DELETE: number = 2;

const MIN_ZOOM: number = 0.3;
const MAX_ZOOM: number = 3.0;
const GRID: number = 40;
const HALF_W: number = COMP_W / 2;
const HALF_H: number = COMP_H / 2;


function wireColor(value: Sig): string {
  if (value === Sig.ONE) {
    return '#22c55e';
  }
  if (value === Sig.ZERO) {
    return '#475569';
  }
  if (value === Sig.UNKNOWN) {
    return '#3b82f6';
  }
  return '#ef4444';
}

function signalColor(value: Sig): string {
  if (value === Sig.ONE) {
    return '#4ade80';
  }
  if (value === Sig.ZERO) {
    return '#94a3b8';
  }
  if (value === Sig.UNKNOWN) {
    return '#60a5fa';
  }
  return '#f87171';
}

/**
 * Canvas layer: owns pan/zoom, drawing and touch interaction. All circuit
 * mutations go through CircuitEngine, then call onChanged so the page can
 * refresh its status labels.
 */
export class CircuitCanvas {
  readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  engine: CircuitEngine = new CircuitEngine();

  mode: number = MODE_SELECT;
  zoom: number = 1;
  panX: number = 0;
  panY: number = 0;

  selectedId: string = '';
  pendingSource: string = '';
  private lightMode: boolean = false;
  private showPinValues: boolean = true;
  private showWireValues: boolean = true;
  private showGrid: boolean = true;

  onStatus: (text: string) => void = (text: string) => {
  };
  onChanged: () => void = () => {
  };
  onSelection: () => void = () => {
  };
  onZoom: (value: number) => void = (value: number) => {
  };

  /** Applies preference-driven theme and value-text visibility, then redraws. */
  setRenderPreferences(light: boolean, showPinValues: boolean, showWireValues: boolean): void {
    this.lightMode = light;
    this.showPinValues = showPinValues;
    this.showWireValues = showWireValues;
    this.redraw();
  }

  /**
   * Applies grid visibility preference. The legacy canvas keeps its fixed 40-unit
   * visual grid and has no drag snapping, so snap/size values are accepted for
   * parity with the .circ canvas.
   */
  setCanvasPreferences(showGrid: boolean, snapToGrid: boolean, gridSize: number): void {
    this.showGrid = showGrid;
    this.redraw();
  }

  private bgColor(): string {
    return this.lightMode ? '#f1f5f9' : '#070d17';
  }

  private surfaceColor(): string {
    return this.lightMode ? '#ffffff' : '#111c2e';
  }

  private gateFillColor(): string {
    return this.lightMode ? '#ffffff' : '#16233a';
  }

  private gateOnFillColor(): string {
    return this.lightMode ? '#dcfce7' : '#122a20';
  }

  private inputOnFillColor(): string {
    return this.lightMode ? '#dcfce7' : '#123a25';
  }

  private labelColor(): string {
    return this.lightMode ? '#0f172a' : '#cbd5e1';
  }

  private mutedColor(): string {
    return this.lightMode ? '#475569' : '#7c8ba1';
  }

  private ready: boolean = false;

  private downX: number = 0;
  private downY: number = 0;
  private lastX: number = 0;
  private lastY: number = 0;
  private moved: boolean = false;

  private dragComp: Component | null = null;
  private dragOriginX: number = 0;
  private dragOriginY: number = 0;
  private dragging: boolean = false;

  private pinching: boolean = false;
  private pinchStartDist: number = 1;
  private pinchStartZoom: number = 1;
  private pinchAnchorX: number = 0;
  private pinchAnchorY: number = 0;

  markReady(): void {
    this.ready = true;
  }

  setMode(mode: number): void {
    this.mode = mode;
    this.pendingSource = '';
    this.redraw();
  }

  toWorld(sx: number, sy: number): Point {
    return { x: (sx - this.panX) / this.zoom, y: (sy - this.panY) / this.zoom };
  }

  /* ---------------- view ---------------- */

  fitView(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const comps: Component[] = this.engine.circuit.components;
    if (comps.length === 0) {
      this.zoom = 1;
      this.panX = w / 2;
      this.panY = h / 2;
      this.notifyZoom();
      this.redraw();
      return;
    }
    let minX: number = comps[0].x;
    let maxX: number = comps[0].x;
    let minY: number = comps[0].y;
    let maxY: number = comps[0].y;
    for (let i = 1; i < comps.length; i++) {
      minX = Math.min(minX, comps[i].x);
      maxX = Math.max(maxX, comps[i].x);
      minY = Math.min(minY, comps[i].y);
      maxY = Math.max(maxY, comps[i].y);
    }
    const bw: number = (maxX - minX) + COMP_W + 80;
    const bh: number = (maxY - minY) + COMP_H + 100;
    let z: number = Math.min((w - 32) / bw, (h - 32) / bh);
    z = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    this.zoom = z;
    const left: number = minX - HALF_W - 40;
    const top: number = minY - HALF_H - 50;
    this.panX = (w - bw * z) / 2 - left * z;
    this.panY = (h - bh * z) / 2 - top * z;
    this.notifyZoom();
    this.redraw();
  }

  zoomBy(factor: number): void {
    const cx: number = this.ctx.width / 2;
    const cy: number = this.ctx.height / 2;
    this.zoomAt(this.zoom * factor, cx, cy);
  }

  private zoomAt(target: number, cx: number, cy: number): void {
    const z: number = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, target));
    const anchor: Point = this.toWorld(cx, cy);
    this.zoom = z;
    this.panX = cx - anchor.x * z;
    this.panY = cy - anchor.y * z;
    this.notifyZoom();
    this.redraw();
  }

  private notifyZoom(): void {
    this.onZoom(this.zoom);
  }

  /* ---------------- editing ---------------- */

  /** Updates the selection id and notifies the page only when it changes. */
  private select(id: string): void {
    if (this.selectedId === id) {
      return;
    }
    this.selectedId = id;
    this.onSelection();
  }

  clearSelection(): void {
    this.select('');
  }

  selectedComponent(): Component | undefined {
    if (this.selectedId.length === 0) {
      return undefined;
    }
    return this.engine.findById(this.selectedId);
  }

  hasClipboard(): boolean {
    return this.engine.hasClipboard();
  }

  /** Renames the selected component; one history entry, rejected if empty. */
  renameSelected(label: string): boolean {
    const comp: Component | undefined = this.selectedComponent();
    if (comp === undefined) {
      this.onStatus('请先在画布上选择元件');
      return false;
    }
    const cleaned: string = label.trim();
    if (cleaned.length === 0) {
      this.onStatus('标签不能为空');
      return false;
    }
    if (!this.engine.renameComponent(comp.id, cleaned)) {
      this.onStatus('标签未修改');
      return false;
    }
    this.onStatus('已将标签改为 ' + cleaned);
    this.onChanged();
    this.redraw();
    return true;
  }

  copySelected(): boolean {
    const comp: Component | undefined = this.selectedComponent();
    if (comp === undefined) {
      this.onStatus('请先选择要复制的元件');
      return false;
    }
    this.engine.copyComponent(comp.id);
    this.onStatus('已复制 ' + comp.label + '，可点按粘贴或创建副本');
    this.onChanged();
    return true;
  }

  pasteClipboard(): boolean {
    if (!this.engine.hasClipboard()) {
      this.onStatus('剪贴板为空，请先复制元件');
      return false;
    }
    const comp: Component | null = this.engine.pasteClipboard();
    if (comp === null) {
      return false;
    }
    this.selectedId = comp.id;
    this.onStatus('已粘贴 ' + comp.label + '（' + comp.id + '）');
    this.onSelection();
    this.onChanged();
    this.redraw();
    this.ensureVisible(comp);
    return true;
  }

  duplicateSelected(): boolean {
    const source: Component | undefined = this.selectedComponent();
    if (source === undefined) {
      this.onStatus('请先选择要创建副本的元件');
      return false;
    }
    const comp: Component | null = this.engine.duplicateComponent(source.id);
    if (comp === null) {
      return false;
    }
    this.selectedId = comp.id;
    this.onStatus('已创建副本 ' + comp.label + '（' + comp.id + '）');
    this.onSelection();
    this.onChanged();
    this.redraw();
    this.ensureVisible(comp);
    return true;
  }

  /** Pans just enough to keep a freshly created component inside the viewport. */
  private ensureVisible(comp: Component): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const margin: number = 24;
    const sx: number = comp.x * this.zoom + this.panX;
    const sy: number = comp.y * this.zoom + this.panY;
    if (sx > w - margin) {
      this.panX -= sx - (w - margin);
    } else if (sx < margin) {
      this.panX += margin - sx;
    }
    if (sy > h - margin) {
      this.panY -= sy - (h - margin);
    } else if (sy < margin) {
      this.panY += margin - sy;
    }
    this.redraw();
  }

  addAtCenter(type: CompType): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    const center: Point = this.toWorld(w / 2, h / 2);
    const n: number = this.engine.circuit.components.length;
    const comp: Component = this.engine.addComponent(
      type,
      center.x + (n % 4) * 26 - 39,
      center.y + (n % 3) * 26 - 26
    );
    this.selectedId = comp.id;
    this.onSelection();
    this.onStatus('已添加' + typeTitle(type) + '：' + comp.label);
    this.onChanged();
    this.redraw();
  }

  /** Refreshes canvas state after engine undo/redo without stale selection refs. */
  afterHistoryChange(message: string): void {
    this.dragComp = null;
    this.dragging = false;
    this.moved = false;
    this.pendingSource = '';
    if (this.selectedId.length > 0 && this.engine.findById(this.selectedId) === undefined) {
      this.selectedId = '';
    }
    this.onSelection();
    this.onStatus(message);
    this.onChanged();
    this.onZoom(this.zoom);
    this.redraw();
  }

  /* ---------------- touch ---------------- */

  handleTouch(event: TouchEvent): void {
    const touches: TouchObject[] = event.touches;
    if (event.type === TouchType.Down) {
      if (touches.length >= 2) {
        this.beginPinch(touches);
        return;
      }
      if (touches.length === 1) {
        this.beginSingle(touches[0]);
      }
      return;
    }
    if (event.type === TouchType.Move) {
      if (this.pinching) {
        if (touches.length >= 2) {
          this.updatePinch(touches);
        }
        return;
      }
      if (touches.length === 1) {
        this.moveSingle(touches[0]);
      }
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pinching) {
        if (event.type === TouchType.Cancel) {
          this.pinching = false;
          return;
        }
        if (touches.length <= 1) {
          this.pinching = false;
          this.moved = true;
          if (touches.length === 1) {
            this.lastX = touches[0].x;
            this.lastY = touches[0].y;
          }
        }
        return;
      }
      if (event.type === TouchType.Cancel) {
        this.cancelSingle();
      } else {
        this.endSingle();
      }
    }
  }

  private beginSingle(touch: TouchObject): void {
    this.downX = touch.x;
    this.downY = touch.y;
    this.lastX = touch.x;
    this.lastY = touch.y;
    this.moved = false;
    this.dragging = false;
    this.dragComp = null;
    if (this.mode === MODE_SELECT) {
      const p: Point = this.toWorld(touch.x, touch.y);
      const comp: Component | null = this.hitComponent(p.x, p.y);
      if (comp !== null) {
        this.dragComp = comp;
        this.dragOriginX = comp.x;
        this.dragOriginY = comp.y;
      }
    }
  }

  private moveSingle(touch: TouchObject): void {
    if (!this.moved) {
      const dx0: number = touch.x - this.downX;
      const dy0: number = touch.y - this.downY;
      if (dx0 * dx0 + dy0 * dy0 > 64) {
        this.moved = true;
      }
    }
    if (this.moved) {
      if (this.dragComp !== null) {
        if (!this.dragging) {
          if (!this.engine.beginDrag(this.dragComp.id)) {
            return;
          }
          this.dragging = true;
        }
        this.dragComp.x = Math.round(this.dragOriginX + (touch.x - this.downX) / this.zoom);
        this.dragComp.y = Math.round(this.dragOriginY + (touch.y - this.downY) / this.zoom);
      } else {
        this.panX += touch.x - this.lastX;
        this.panY += touch.y - this.lastY;
      }
      this.redraw();
    }
    this.lastX = touch.x;
    this.lastY = touch.y;
  }

  private endSingle(): void {
    const wasMoved: boolean = this.moved;
    const wasDragging: boolean = this.dragging;
    this.dragComp = null;
    this.dragging = false;
    if (!wasMoved) {
      this.handleTap(this.downX, this.downY);
    } else if (wasDragging) {
      this.engine.endDrag();
      this.onChanged();
      this.onStatus('元件位置已更新');
      this.redraw();
    }
  }

  private cancelSingle(): void {
    const wasDragging: boolean = this.dragging;
    this.moved = false;
    this.dragging = false;
    this.dragComp = null;
    if (wasDragging) {
      this.engine.cancelDrag();
      this.onChanged();
      this.onStatus('已取消拖动');
      this.redraw();
    }
  }

  private beginPinch(touches: TouchObject[]): void {
    if (this.dragging) {
      this.engine.cancelDrag();
      this.onChanged();
      this.redraw();
    }
    this.pinching = true;
    this.dragComp = null;
    this.dragging = false;
    this.moved = true;
    const dx: number = touches[0].x - touches[1].x;
    const dy: number = touches[0].y - touches[1].y;
    const dist: number = Math.sqrt(dx * dx + dy * dy);
    this.pinchStartDist = dist > 1 ? dist : 1;
    this.pinchStartZoom = this.zoom;
    const cx: number = (touches[0].x + touches[1].x) / 2;
    const cy: number = (touches[0].y + touches[1].y) / 2;
    this.pinchAnchorX = (cx - this.panX) / this.zoom;
    this.pinchAnchorY = (cy - this.panY) / this.zoom;
  }

  private updatePinch(touches: TouchObject[]): void {
    const dx: number = touches[0].x - touches[1].x;
    const dy: number = touches[0].y - touches[1].y;
    const dist: number = Math.sqrt(dx * dx + dy * dy);
    let z: number = this.pinchStartZoom * (dist / this.pinchStartDist);
    z = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    const cx: number = (touches[0].x + touches[1].x) / 2;
    const cy: number = (touches[0].y + touches[1].y) / 2;
    this.zoom = z;
    this.panX = cx - this.pinchAnchorX * z;
    this.panY = cy - this.pinchAnchorY * z;
    this.notifyZoom();
    this.redraw();
  }

  private handleTap(sx: number, sy: number): void {
    const p: Point = this.toWorld(sx, sy);
    if (this.mode === MODE_SELECT) {
      this.tapSelect(p);
      return;
    }
    if (this.mode === MODE_CONNECT) {
      this.tapConnect(p);
      return;
    }
    this.tapDelete(p);
  }

  private tapSelect(p: Point): void {
    const comp: Component | null = this.hitComponent(p.x, p.y);
    if (comp === null) {
      this.select('');
      this.redraw();
      return;
    }
    this.select(comp.id);
    if (comp.type === 'input') {
      this.engine.toggleInput(comp.id);
      this.onStatus(comp.label + ' = ' + sigText(this.engine.sim.signalOf(comp.id)));
      this.onChanged();
      this.redraw();
      return;
    }
    this.onStatus('已选择 ' + comp.label + '（' + typeTitle(comp.type) + '）');
    this.redraw();
  }

  private tapConnect(p: Point): void {
    const comp: Component | null = this.hitComponent(p.x, p.y);
    if (comp === null) {
      this.pendingSource = '';
      this.onStatus('已取消连线选择');
      this.redraw();
      return;
    }
    if (this.pendingSource.length === 0) {
      if (comp.type === 'output') {
        this.onStatus('输出元件没有输出端，不能作为连线源');
        return;
      }
      this.pendingSource = comp.id;
      this.select(comp.id);
      this.onStatus('连线源：' + comp.label + '，请点按目标元件的输入端口');
      this.redraw();
      return;
    }
    if (comp.id === this.pendingSource) {
      this.pendingSource = '';
      this.onStatus('已取消连线');
      this.redraw();
      return;
    }
    const index: number = this.pickInput(comp, p.x, p.y);
    if (index < 0) {
      this.onStatus(typeTitle(comp.type) + '没有输入端，请选择其他元件');
      return;
    }
    const source: Component | undefined = this.engine.findById(this.pendingSource);
    const ok: boolean = this.engine.connect(this.pendingSource, comp.id, index);
    const sourceName: string = source === undefined ? '源' : source.label;
    this.pendingSource = '';
    if (ok) {
      const portName: string = inputCount(comp.type) === 1 ? '' : '输入' + (index + 1) + ' ';
      this.onStatus('已连接 ' + sourceName + ' → ' + comp.label + ' ' + portName);
      this.onChanged();
    } else {
      this.onStatus('无法连接：重复连线或无效端口');
    }
    this.redraw();
  }

  private tapDelete(p: Point): void {
    const comp: Component | null = this.hitComponent(p.x, p.y);
    if (comp !== null) {
      const name: string = comp.label;
      this.engine.removeComponent(comp.id);
      if (this.selectedId === comp.id) {
        this.select('');
      }
      if (this.pendingSource === comp.id) {
        this.pendingSource = '';
      }
      this.onStatus('已删除元件 ' + name + ' 及其连线');
      this.onChanged();
      this.redraw();
      return;
    }
    const wire: number = this.hitConnection(p.x, p.y);
    if (wire >= 0) {
      this.engine.removeConnectionAt(wire);
      this.onStatus('已删除一条连线');
      this.onChanged();
      this.redraw();
      return;
    }
    this.onStatus('未选中任何元件或连线');
  }

  /* ---------------- hit testing ---------------- */

  private hitComponent(wx: number, wy: number): Component | null {
    const comps: Component[] = this.engine.circuit.components;
    for (let i = comps.length - 1; i >= 0; i--) {
      const comp: Component = comps[i];
      if (Math.abs(wx - comp.x) <= HALF_W + 6 && Math.abs(wy - comp.y) <= HALF_H + 6) {
        return comp;
      }
    }
    return null;
  }

  private pickInput(comp: Component, wx: number, wy: number): number {
    const count: number = inputCount(comp.type);
    if (count <= 0) {
      return -1;
    }
    if (count === 1) {
      return 0;
    }
    const p0: Point = inputPortPos(comp, 0);
    const p1: Point = inputPortPos(comp, 1);
    const d0: number = (wx - p0.x) * (wx - p0.x) + (wy - p0.y) * (wy - p0.y);
    const d1: number = (wx - p1.x) * (wx - p1.x) + (wy - p1.y) * (wy - p1.y);
    return d1 < d0 ? 1 : 0;
  }

  private hitConnection(wx: number, wy: number): number {
    const conns: Connection[] = this.engine.circuit.connections;
    for (let i = 0; i < conns.length; i++) {
      const conn: Connection = conns[i];
      const from: Component | undefined = this.engine.findById(conn.from);
      const to: Component | undefined = this.engine.findById(conn.to);
      if (from === undefined || to === undefined) {
        continue;
      }
      const start: Point = outputPortPos(from);
      const end: Point = inputPortPos(to, conn.input);
      const midX: number = (start.x + end.x) / 2;
      const d1: number = this.distToSegment(wx, wy, start.x, start.y, midX, start.y);
      const d2: number = this.distToSegment(wx, wy, midX, start.y, midX, end.y);
      const d3: number = this.distToSegment(wx, wy, midX, end.y, end.x, end.y);
      if (Math.min(d1, Math.min(d2, d3)) <= 12) {
        return i;
      }
    }
    return -1;
  }

  private distToSegment(px: number, py: number, ax: number, ay: number, bx: number, by: number): number {
    const dx: number = bx - ax;
    const dy: number = by - ay;
    const len2: number = dx * dx + dy * dy;
    let t: number = 0;
    if (len2 > 0) {
      t = ((px - ax) * dx + (py - ay) * dy) / len2;
      t = Math.max(0, Math.min(1, t));
    }
    const cx: number = ax + dx * t;
    const cy: number = ay + dy * t;
    return Math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
  }

  /* ---------------- drawing ---------------- */

  redraw(): void {
    if (!this.ready) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = this.bgColor();
    ctx.fillRect(0, 0, w, h);

    ctx.save();
    ctx.translate(this.panX, this.panY);
    ctx.scale(this.zoom, this.zoom);
    this.drawGrid(w, h);
    this.drawWires();
    this.drawComponents();
    ctx.restore();
  }

  private drawGrid(w: number, h: number): void {
    if (!this.showGrid) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    const left: number = Math.floor((-this.panX) / this.zoom / GRID) * GRID;
    const top: number = Math.floor((-this.panY) / this.zoom / GRID) * GRID;
    const right: number = (-this.panX + w) / this.zoom;
    const bottom: number = (-this.panY + h) / this.zoom;
    ctx.strokeStyle = this.lightMode ? '#cbd5e1' : '#101a2b';
    ctx.lineWidth = 1 / this.zoom;
    ctx.beginPath();
    for (let x = left; x <= right; x += GRID) {
      ctx.moveTo(x, top);
      ctx.lineTo(x, bottom);
    }
    for (let y = top; y <= bottom; y += GRID) {
      ctx.moveTo(left, y);
      ctx.lineTo(right, y);
    }
    ctx.stroke();
  }

  private drawWires(): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const conns: Connection[] = this.engine.circuit.connections;
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';
    for (let i = 0; i < conns.length; i++) {
      const conn: Connection = conns[i];
      const from: Component | undefined = this.engine.findById(conn.from);
      const to: Component | undefined = this.engine.findById(conn.to);
      if (from === undefined || to === undefined) {
        continue;
      }
      const start: Point = outputPortPos(from);
      const end: Point = inputPortPos(to, conn.input);
      ctx.strokeStyle = wireColor(this.engine.sim.portOf(conn.to, conn.input));
      ctx.lineWidth = 4;
      ctx.beginPath();
      ctx.moveTo(start.x, start.y);
      if (Math.abs(end.x - start.x) < 4) {
        ctx.lineTo(end.x, end.y);
      } else {
        const midX: number = (start.x + end.x) / 2;
        ctx.lineTo(midX, start.y);
        ctx.lineTo(midX, end.y);
        ctx.lineTo(end.x, end.y);
      }
      ctx.stroke();
    }
  }

  private drawComponents(): void {
    const comps: Component[] = this.engine.circuit.components;
    for (let i = 0; i < comps.length; i++) {
      const comp: Component = comps[i];
      const value: Sig = this.engine.sim.signalOf(comp.id);
      if (comp.type === 'input') {
        this.drawInput(comp, value);
      } else if (comp.type === 'output') {
        this.drawOutput(comp, value);
      } else {
        this.drawGate(comp, value);
      }
      this.drawLabel(comp);
      if (comp.id === this.selectedId) {
        this.drawRing(comp, '#38bdf8');
      }
      if (comp.id === this.pendingSource) {
        this.drawRing(comp, '#f59e0b');
      }
    }
  }

  private drawInput(comp: Component, value: Sig): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const x0: number = comp.x - HALF_W;
    const y0: number = comp.y - HALF_H;
    this.roundRect(x0, y0, COMP_W, COMP_H, 12);
    ctx.fillStyle = value === Sig.ONE ? this.inputOnFillColor() : this.surfaceColor();
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = value === Sig.ONE ? '#22c55e' : '#475569';
    ctx.stroke();

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    if (this.showPinValues) {
      ctx.font = 'bold 26px sans-serif';
      ctx.fillStyle = signalColor(value);
      ctx.fillText(sigText(value), comp.x - 8, comp.y - 6);
    }
    ctx.font = '11px sans-serif';
    ctx.fillStyle = this.mutedColor();
    ctx.fillText('输入', comp.x + 22, comp.y + 12);

    this.drawPort(outputPortPos(comp), value);
  }

  private drawOutput(comp: Component, value: Sig): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const x0: number = comp.x - HALF_W;
    const y0: number = comp.y - HALF_H;
    this.roundRect(x0, y0, COMP_W, COMP_H, 12);
    ctx.fillStyle = this.surfaceColor();
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = value === Sig.ONE ? '#22c55e' : (value === Sig.ERROR ? '#ef4444' : '#475569');
    ctx.stroke();

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    if (this.showPinValues) {
      ctx.font = 'bold 26px sans-serif';
      ctx.fillStyle = signalColor(value);
      ctx.fillText(sigText(value), comp.x + 8, comp.y - 6);
    }
    ctx.font = '11px sans-serif';
    ctx.fillStyle = this.mutedColor();
    ctx.fillText('输出', comp.x - 20, comp.y + 12);

    this.drawPort(inputPortPos(comp, 0), this.engine.sim.portOf(comp.id, 0));
  }

  private drawGate(comp: Component, value: Sig): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const x0: number = comp.x - HALF_W;
    const y0: number = comp.y - HALF_H;
    const x1: number = comp.x + HALF_W;
    const y1: number = comp.y + HALF_H;
    const negated: boolean = comp.type === 'nand' || comp.type === 'nor' || comp.type === 'not';
    const xb: number = x1 - 10;
    const stroke: string = value === Sig.ONE ? '#22c55e' :
      (value === Sig.ERROR ? '#ef4444' : (value === Sig.UNKNOWN ? '#3b82f6' : '#64748b'));

    ctx.beginPath();
    if (comp.type === 'and' || comp.type === 'nand') {
      const shoulder: number = x0 + COMP_W * 0.45;
      ctx.moveTo(x0, y0);
      ctx.lineTo(shoulder, y0);
      ctx.bezierCurveTo(x0 + COMP_W * 0.82, y0, xb, comp.y - HALF_H * 0.55, xb, comp.y);
      ctx.bezierCurveTo(xb, comp.y + HALF_H * 0.55, x0 + COMP_W * 0.82, y1, shoulder, y1);
      ctx.lineTo(x0, y1);
      ctx.closePath();
    } else if (comp.type === 'not') {
      ctx.moveTo(x0, y0);
      ctx.lineTo(x0, y1);
      ctx.lineTo(xb, comp.y);
      ctx.closePath();
    } else {
      const inset: number = COMP_W * 0.26;
      ctx.moveTo(x0, y0);
      ctx.quadraticCurveTo(x0 + inset, y0, x0 + COMP_W * 0.6, y0 + HALF_H * 0.16);
      ctx.quadraticCurveTo(xb, comp.y - HALF_H * 0.34, xb, comp.y);
      ctx.quadraticCurveTo(xb, comp.y + HALF_H * 0.34, x0 + COMP_W * 0.6, y1 - HALF_H * 0.16);
      ctx.quadraticCurveTo(x0 + inset, y1, x0, y1);
      ctx.quadraticCurveTo(x0 + inset * 0.9, comp.y, x0, y0);
      ctx.closePath();
    }
    ctx.fillStyle = value === Sig.ONE ? this.gateOnFillColor() : this.gateFillColor();
    ctx.fill();
    ctx.lineWidth = 3;
    ctx.strokeStyle = stroke;
    ctx.stroke();

    if (comp.type === 'xor') {
      ctx.beginPath();
      ctx.moveTo(x0 - 9, y0);
      ctx.quadraticCurveTo(x0 + 11, comp.y, x0 - 9, y1);
      ctx.stroke();
    }

    if (negated) {
      ctx.beginPath();
      ctx.arc(xb + 5, comp.y, 5, 0, Math.PI * 2);
      ctx.fillStyle = this.bgColor();
      ctx.fill();
      ctx.lineWidth = 2;
      ctx.strokeStyle = stroke;
      ctx.stroke();
    }

    if (comp.type !== 'not') {
      ctx.textAlign = 'left';
      ctx.textBaseline = 'middle';
      ctx.font = '10px sans-serif';
      ctx.fillStyle = this.mutedColor();
      ctx.fillText(comp.type.toUpperCase(), x0 + 9, y0 + 13);
    }

    for (let i = 0; i < inputCount(comp.type); i++) {
      this.drawPort(inputPortPos(comp, i), this.engine.sim.portOf(comp.id, i));
    }
    this.drawPort(outputPortPos(comp), value);
  }

  private drawPort(pos: Point, value: Sig): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.beginPath();
    ctx.arc(pos.x, pos.y, 5, 0, Math.PI * 2);
    ctx.fillStyle = wireColor(value);
    ctx.fill();
  }

  private drawLabel(comp: Component): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = '14px sans-serif';
    ctx.fillStyle = this.labelColor();
    ctx.fillText(comp.label, comp.x, comp.y + HALF_H + 16);
    if (this.engine.sim.oscillating.has(comp.id)) {
      ctx.fillStyle = '#f87171';
      ctx.font = '11px sans-serif';
      ctx.fillText('振荡', comp.x, comp.y + HALF_H + 30);
    }
  }

  private drawRing(comp: Component, color: string): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.setLineDash([6, 5]);
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = color;
    this.roundRect(comp.x - HALF_W - 7, comp.y - HALF_H - 7, COMP_W + 14, COMP_H + 14, 14);
    ctx.stroke();
    ctx.setLineDash([]);
  }

  private roundRect(x: number, y: number, w: number, h: number, r: number): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.arcTo(x + w, y, x + w, y + r, r);
    ctx.lineTo(x + w, y + h - r);
    ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
    ctx.lineTo(x + r, y + h);
    ctx.arcTo(x, y + h, x, y + h - r, r);
    ctx.lineTo(x, y + r);
    ctx.arcTo(x, y, x + r, y, r);
    ctx.closePath();
  }
}
