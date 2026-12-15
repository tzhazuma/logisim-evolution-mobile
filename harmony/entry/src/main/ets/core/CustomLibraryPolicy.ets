/**
 * Deterministic validation policy for custom library descriptors.
 *
 * Custom libraries are declared and preserved as data only. Loading JARs or
 * executable/class files is disallowed by default. A manifest is a JSON object
 * with required fields id/name/version/entries; every entry is a safe relative
 * path with an allowlisted data extension.
 */

export const JAR_LOADING_ALLOWED_BY_DEFAULT: boolean = false;
export const POLICY_MAX_ENTRIES: number = 256;
export const POLICY_MAX_PATH_LENGTH: number = 200;
export const POLICY_MAX_NAME_LENGTH: number = 100;
export const POLICY_MAX_ID_LENGTH: number = 64;
export const POLICY_MAX_VERSION_LENGTH: number = 32;
export const POLICY_MAX_DESCRIPTOR_BYTES: number = 1024 * 1024;

export const ALLOWED_LIBRARY_EXTENSIONS: string[] = [
  '.circ', '.json', '.xml', '.txt', '.md', '.csv',
  '.png', '.svg', '.vhd', '.vhdl', '.v', '.sv', '.hex'
];

export const REJECTED_LIBRARY_EXTENSIONS: string[] = [
  '.jar', '.class', '.dex', '.apk', '.so', '.dll', '.dylib',
  '.jnilib', '.exe', '.bat', '.cmd', '.com', '.msi', '.ps1', '.sh',
  '.app', '.war', '.ear', '.zip', '.py', '.rb'
];

export class LibraryManifest {
  readonly id: string;
  readonly name: string;
  readonly version: string;
  readonly entries: string[];

  constructor(id: string, name: string, version: string, entries: string[]) {
    this.id = id;
    this.name = name;
    this.version = version;
    this.entries = entries;
  }
}

export class PolicyValidationResult {
  readonly valid: boolean;
  readonly errors: string[];
  readonly warnings: string[];

  constructor(valid: boolean, errors: string[], warnings: string[]) {
    this.valid = valid;
    this.errors = errors;
    this.warnings = warnings;
  }

  isValid(): boolean {
    return this.valid;
  }

  summary(): string {
    if (this.errors.length === 0) {
      return this.warnings.length === 0 ? 'OK' : 'OK; ' + this.warnings.join(' | ');
    }
    return this.errors.join(' | ');
  }
}

export class CustomLibraryPolicy {
  static validate(manifest: LibraryManifest | null): PolicyValidationResult {
    const errors: string[] = [];
    const warnings: string[] = [];
    if (manifest === null) {
      errors.push('manifest is required');
      return new PolicyValidationResult(false, errors, warnings);
    }
    CustomLibraryPolicy.validateId(manifest.id, errors);
    CustomLibraryPolicy.validateName(manifest.name, errors);
    CustomLibraryPolicy.validateVersion(manifest.version, errors);
    if (manifest.entries === null || manifest.entries === undefined ||
      manifest.entries.length === 0) {
      errors.push('entries must be a non-empty array of relative data file paths');
    } else {
      if (manifest.entries.length > POLICY_MAX_ENTRIES) {
        errors.push('entries exceeds limit of ' + String(POLICY_MAX_ENTRIES));
      }
      const seen: string[] = [];
      for (let i: number = 0; i < manifest.entries.length; i++) {
        const entry: string = manifest.entries[i];
        const pathError: string | null = CustomLibraryPolicy.entryPathError(entry);
        if (pathError !== null) {
          errors.push('entries[' + String(i) + ']: ' + pathError);
        } else if (seen.indexOf(entry) >= 0) {
          errors.push('entries[' + String(i) + ']: duplicate entry \'' + entry + '\'');
        } else {
          seen.push(entry);
        }
      }
    }
    return new PolicyValidationResult(errors.length === 0, errors, warnings);
  }

  static validateManifestJson(json: string): PolicyValidationResult {
    const errors: string[] = [];
    const warnings: string[] = [];
    if (typeof json !== 'string' || json.length === 0) {
      errors.push('manifest JSON is required');
      return new PolicyValidationResult(false, errors, warnings);
    }
    if (json.length > POLICY_MAX_DESCRIPTOR_BYTES) {
      errors.push('manifest JSON exceeds ' + String(POLICY_MAX_DESCRIPTOR_BYTES) + ' characters');
      return new PolicyValidationResult(false, errors, warnings);
    }
    let parsed: Object;
    try {
      parsed = JSON.parse(json) as Object;
    } catch (err) {
      const message: string = err instanceof Error ? err.message : String(err);
      errors.push('invalid JSON: ' + message);
      return new PolicyValidationResult(false, errors, warnings);
    }
    if (parsed === null || parsed === undefined || typeof parsed !== 'object' ||
      Array.isArray(parsed)) {
      errors.push('manifest root must be a JSON object');
      return new PolicyValidationResult(false, errors, warnings);
    }
    const root: Record<string, Object> = parsed as Record<string, Object>;
    const schemaValue: Object | undefined = root['schemaVersion'];
    if (schemaValue !== undefined) {
      if (typeof schemaValue !== 'number') {
        errors.push('schemaVersion must be the number 1');
      } else if (schemaValue !== 1) {
        errors.push('schemaVersion must be 1');
      }
    }
    const id: string = CustomLibraryPolicy.requireString(root, 'id', errors);
    const name: string = CustomLibraryPolicy.requireString(root, 'name', errors);
    const version: string = CustomLibraryPolicy.requireString(root, 'version', errors);
    const entries: string[] = [];
    const entriesValue: Object | undefined = root['entries'];
    if (entriesValue === undefined || entriesValue === null) {
      errors.push('entries is required');
    } else if (!Array.isArray(entriesValue)) {
      errors.push('entries must be an array of strings');
    } else {
      const list: Object[] = entriesValue as Object[];
      if (list.length > POLICY_MAX_ENTRIES) {
        errors.push('entries exceeds limit of ' + String(POLICY_MAX_ENTRIES));
      }
      const limit: number = Math.min(list.length, POLICY_MAX_ENTRIES + 1);
      for (let i: number = 0; i < limit; i++) {
        const item: Object = list[i];
        if (typeof item !== 'string') {
          errors.push('entries[' + String(i) + ']: must be a string');
        } else {
          entries.push(item as string);
        }
      }
    }
    const manifest: LibraryManifest = new LibraryManifest(id, name, version, entries);
    const structural: PolicyValidationResult = CustomLibraryPolicy.validate(manifest);
    const combinedErrors: string[] = errors.slice();
    for (let i: number = 0; i < structural.errors.length; i++) {
      combinedErrors.push(structural.errors[i]);
    }
    const combinedWarnings: string[] = warnings.slice();
    for (let i: number = 0; i < structural.warnings.length; i++) {
      combinedWarnings.push(structural.warnings[i]);
    }
    return new PolicyValidationResult(combinedErrors.length === 0, combinedErrors,
      combinedWarnings);
  }

  private static requireString(record: Record<string, Object>, key: string,
    errors: string[]): string {
    const value: Object | undefined = record[key];
    if (value === undefined || value === null) {
      errors.push(key + ' is required');
      return '';
    }
    if (typeof value !== 'string') {
      errors.push(key + ' must be a string');
      return '';
    }
    return value as string;
  }

  private static validateId(id: string, errors: string[]): void {
    if (typeof id !== 'string' || id.length === 0) {
      errors.push('id is required');
      return;
    }
    if (id.length > POLICY_MAX_ID_LENGTH || !/^[a-z][a-z0-9._-]{1,63}$/.test(id) ||
      id.indexOf('..') >= 0) {
      errors.push('id must match [a-z][a-z0-9._-]{1,63} without path traversal');
    }
  }

  private static validateName(name: string, errors: string[]): void {
    if (typeof name !== 'string' || name.trim().length === 0) {
      errors.push('name is required');
      return;
    }
    if (name.length > POLICY_MAX_NAME_LENGTH) {
      errors.push('name exceeds ' + String(POLICY_MAX_NAME_LENGTH) + ' characters');
    }
    for (let i: number = 0; i < name.length; i++) {
      const code: number = name.charCodeAt(i);
      if (code < 0x20 || code === 0x7F || name.charAt(i) === '/' || name.charAt(i) === '\\') {
        errors.push('name contains control characters or path separators');
        break;
      }
    }
  }

  private static validateVersion(version: string, errors: string[]): void {
    if (typeof version !== 'string' || version.length === 0) {
      errors.push('version is required');
      return;
    }
    if (version.length > POLICY_MAX_VERSION_LENGTH ||
      !/^[0-9]+(\.[0-9]+){0,3}$/.test(version)) {
      errors.push('version must match numeric dotted form such as 1.0.0');
    }
  }

  static entryPathError(entry: string): string | null {
    if (typeof entry !== 'string' || entry.length === 0) {
      return 'entry path is empty';
    }
    if (entry.length > POLICY_MAX_PATH_LENGTH) {
      return 'entry path exceeds ' + String(POLICY_MAX_PATH_LENGTH) + ' characters';
    }
    if (entry.startsWith('/') || entry.startsWith('\\')) {
      return 'entry path must be relative';
    }
    if (entry.indexOf('\\') >= 0) {
      return 'entry path must use forward slashes';
    }
    if (entry.indexOf(':') >= 0) {
      return 'entry path must not contain a drive or scheme prefix';
    }
    for (let i: number = 0; i < entry.length; i++) {
      const code: number = entry.charCodeAt(i);
      if (code < 0x20 || code === 0x7F) {
        return 'entry path contains control characters';
      }
    }
    const segments: string[] = entry.split('/');
    for (let i: number = 0; i < segments.length; i++) {
      const segment: string = segments[i];
      if (segment.length === 0) {
        return 'entry path contains an empty segment';
      }
      if (segment === '.' || segment === '..') {
        return 'entry path contains path traversal';
      }
      if (!/^[A-Za-z0-9._-]+$/.test(segment)) {
        return 'entry path contains unsafe characters';
      }
    }
    const lower: string = entry.toLowerCase();
    for (let i: number = 0; i < REJECTED_LIBRARY_EXTENSIONS.length; i++) {
      const rejected: string = REJECTED_LIBRARY_EXTENSIONS[i];
      if (lower.endsWith(rejected)) {
        return 'executable/JAR/binary entries are rejected (' + rejected + ')';
      }
    }
    const slash: number = lower.lastIndexOf('/');
    const fileName: string = slash >= 0 ? lower.substring(slash + 1) : lower;
    const dot: number = fileName.lastIndexOf('.');
    if (dot <= 0) {
      return 'entry has no file extension';
    }
    const extension: string = fileName.substring(dot);
    if (!/^\.[a-z0-9]+$/.test(extension) ||
      ALLOWED_LIBRARY_EXTENSIONS.indexOf(extension) < 0) {
      return 'entry extension is not in the data allowlist';
    }
    return null;
  }

  static isAllowedEntryPath(entry: string): boolean {
    return CustomLibraryPolicy.entryPathError(entry) === null;
  }

  static isRejectedBinaryName(path: string): boolean {
    if (typeof path !== 'string') {
      return false;
    }
    const lower: string = path.toLowerCase();
    for (let i: number = 0; i < REJECTED_LIBRARY_EXTENSIONS.length; i++) {
      if (lower.endsWith(REJECTED_LIBRARY_EXTENSIONS[i])) {
        return true;
      }
    }
    return false;
  }

  static validateEntryBytes(entryPath: string, prefix: Uint8Array): PolicyValidationResult {
    const errors: string[] = [];
    const warnings: string[] = [];
    const pathError: string | null = CustomLibraryPolicy.entryPathError(entryPath);
    if (pathError !== null) {
      errors.push(pathError);
    }
    if (CustomLibraryPolicy.hasRejectedBinarySignature(prefix)) {
      errors.push('entry content looks like an executable/JAR/class binary');
    }
    return new PolicyValidationResult(errors.length === 0, errors, warnings);
  }

  static hasRejectedBinarySignature(prefix: Uint8Array): boolean {
    if (prefix.length < 2) {
      return false;
    }
    const b0: number = prefix[0];
    const b1: number = prefix[1];
    if (b0 === 0x50 && b1 === 0x4B && prefix.length >= 4 &&
      ((prefix[2] === 0x03 && prefix[3] === 0x04) ||
        (prefix[2] === 0x05 && prefix[3] === 0x06))) {
      return true;
    }
    if (b0 === 0xCA && b1 === 0xFE && prefix.length >= 4 &&
      prefix[2] === 0xBA && prefix[3] === 0xBE) {
      return true;
    }
    if (b0 === 0x7F && b1 === 0x45 && prefix.length >= 4 &&
      prefix[2] === 0x4C && prefix[3] === 0x46) {
      return true;
    }
    if (b0 === 0x4D && b1 === 0x5A) {
      return true;
    }
    if (prefix.length >= 4) {
      const b2: number = prefix[2];
      const b3: number = prefix[3];
      if (b0 === 0xFE && b1 === 0xED && b2 === 0xFA && (b3 === 0xCE || b3 === 0xCF)) {
        return true;
      }
      if (b0 === 0xCF && b1 === 0xFA && b2 === 0xED && b3 === 0xFE) {
        return true;
      }
    }
    return false;
  }

  static isJarLoadingAllowed(): boolean {
    return JAR_LOADING_ALLOWED_BY_DEFAULT;
  }

  static describePolicy(): string {
    return '自定义库沙箱策略：\n' +
      '1. 默认禁止加载外部 JAR/字节码，库仅作为数据声明、保存与校验。\n' +
      '2. 清单必须是 JSON 对象，包含 id/name/version/entries 字段。\n' +
      '3. 条目必须为安全相对路径，拒绝路径穿越、绝对路径与危险字符。\n' +
      '4. 仅允许数据扩展名白名单：' + ALLOWED_LIBRARY_EXTENSIONS.join(', ') + '。\n' +
      '5. 拒绝 JAR/可执行/二进制扩展名与二进制魔数（PK/CAFEBABE/ELF/MZ/Mach-O）。\n';
  }
}
