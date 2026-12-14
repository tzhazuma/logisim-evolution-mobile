import { Value } from './Value';

export const MIN_ADDRESS_WIDTH: number = 1;
export const MAX_ADDRESS_WIDTH: number = 20;
export const MIN_DATA_WIDTH: number = 1;
export const MAX_DATA_WIDTH: number = 64;

export enum RegisterInit {
  UNKNOWN = 0,
  ZERO = 1
}

export class RegisterFile {
  private readonly addressWidth: number;
  private readonly dataWidth: number;
  private readonly depth: number;
  private readonly initialValue: Value;
  private readonly contents: Value[];
  private readonly pendingWrites: Map<number, Value> = new Map();

  constructor(addressWidth: number, dataWidth: number, init: RegisterInit = RegisterInit.UNKNOWN) {
    if (!Number.isInteger(addressWidth) || addressWidth < MIN_ADDRESS_WIDTH ||
      addressWidth > MAX_ADDRESS_WIDTH) {
      throw new Error('Register file address width must be an integer in ' +
        MIN_ADDRESS_WIDTH + '..' + MAX_ADDRESS_WIDTH);
    }
    if (!Number.isInteger(dataWidth) || dataWidth < MIN_DATA_WIDTH ||
      dataWidth > MAX_DATA_WIDTH) {
      throw new Error('Register file data width must be an integer in ' +
        MIN_DATA_WIDTH + '..' + MAX_DATA_WIDTH);
    }
    if (init !== RegisterInit.UNKNOWN && init !== RegisterInit.ZERO) {
      throw new Error('Register file init must be RegisterInit.UNKNOWN or RegisterInit.ZERO');
    }
    this.addressWidth = addressWidth;
    this.dataWidth = dataWidth;
    this.depth = 1 << addressWidth;
    this.initialValue = init === RegisterInit.ZERO ?
      Value.known(dataWidth, RegisterFile.zeroBits(dataWidth)) :
      Value.unknown(dataWidth);
    this.contents = new Array<Value>(this.depth);
    this.fill(this.initialValue);
  }

  getAddressWidth(): number {
    return this.addressWidth;
  }

  getDataWidth(): number {
    return this.dataWidth;
  }

  getDepth(): number {
    return this.depth;
  }

  read(address: number): Value {
    if (!Number.isInteger(address) || address < 0 || address >= this.depth) {
      return Value.error(this.dataWidth);
    }
    return this.contents[address];
  }

  write(address: number, value: Value): void {
    if (!Number.isInteger(address) || address < 0 || address >= this.depth) {
      return;
    }
    const stored: Value = value === null || value === undefined ||
      value.width() !== this.dataWidth ? Value.error(this.dataWidth) : value;
    this.pendingWrites.set(address, stored);
  }

  hasPendingWrite(): boolean {
    return this.pendingWrites.size > 0;
  }

  pendingCount(): number {
    return this.pendingWrites.size;
  }

  risingEdge(): boolean {
    if (this.pendingWrites.size === 0) {
      return false;
    }
    this.pendingWrites.forEach((value: Value, address: number) => {
      this.contents[address] = value;
    });
    this.pendingWrites.clear();
    return true;
  }

  clear(): void {
    this.pendingWrites.clear();
    this.fill(this.initialValue);
  }

  private fill(value: Value): void {
    for (let i: number = 0; i < this.contents.length; i++) {
      this.contents[i] = value;
    }
  }

  private static zeroBits(width: number): boolean[] {
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = false;
    }
    return bits;
  }
}
