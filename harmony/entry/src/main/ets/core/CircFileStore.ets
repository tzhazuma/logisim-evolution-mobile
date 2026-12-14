/**
 * Logisim Mobile - file access for .circ documents.
 *
 * The system DocumentViewPicker hands the app a content URI that is only
 * valid for the lifetime of the temporary grant, and fileIo.readText only
 * accepts application sandbox paths. Text therefore goes through
 * fileIo.open()/read() and a UTF-8 TextDecoder, while saving writes the
 * serialized document as a UTF-8 string into the URI returned by the picker.
 *
 * Every public method returns a Promise. User cancellation is reported as
 * null from the pick methods and as CircFileErrorKind.Cancelled from the
 * combined pick-and-load helpers; all other failures are thrown as
 * CircFileError with a human readable message that keeps the original one.
 */

import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { CircProject } from './CircProject';
import { CircXmlReader } from './CircXmlReader';
import { CircXmlWriter } from './CircXmlWriter';

/** What went wrong while picking, reading, writing or parsing a .circ file. */
export enum CircFileErrorKind {
  /** The user closed the picker without choosing a location. */
  Cancelled = 'cancelled',
  /** The document picker itself failed to start or returned an error. */
  Picker = 'picker',
  /** The selected document could not be read or decoded. */
  Read = 'read',
  /** The target location could not be created, opened or written. */
  Write = 'write',
  /** The text was read, but it is not a valid .circ document. */
  Parse = 'parse'
}

/** Error thrown by CircFileStore; always carries a kind and the file URI. */
export class CircFileError extends Error {
  readonly kind: CircFileErrorKind;
  readonly uri: string;

  constructor(kind: CircFileErrorKind, message: string, uri: string) {
    super(message);
    this.name = 'CircFileError';
    this.kind = kind;
    this.uri = uri;
  }
}

const UTF8: string = 'utf-8';
const DEFAULT_FILE_NAME: string = 'circuit.circ';
const CIRC_SUFFIX_FILTERS: string[] = ['Logisim circuit (.circ)|.circ', 'XML document (.xml)|.xml'];
const CIRC_SUFFIX_CHOICES: string[] = ['Logisim circuit (.circ)|.circ'];
/** Picker reports a cancelled dialog as an unknown-error BusinessError. */
const PICKER_CANCELLED_CODE: number = 13900042;

/**
 * App-side bridge between the system document picker and the .circ reader and
 * writer in this package. Construct it with the ability context of the page
 * that starts the picker.
 */
export class CircFileStore {
  private context: common.Context;

  constructor(context: common.Context) {
    this.context = context;
  }

  /**
   * Asks the user to choose one .circ or .xml document.
   * Resolves to its URI, or null when the dialog was cancelled.
   */
  async pickReadUri(): Promise<string | null> {
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = CIRC_SUFFIX_FILTERS;
    try {
      const uris: string[] = await new picker.DocumentViewPicker(this.context).select(options);
      if (uris.length === 0) {
        return null;
      }
      return uris[0];
    } catch (err) {
      throw CircFileStore.pickerError(err, 'select a file to open');
    }
  }

  /**
   * Asks the user where to save a .circ document, suggesting the given name.
   * Resolves to the target URI, or null when the dialog was cancelled.
   */
  async pickSaveUri(suggestedName: string = DEFAULT_FILE_NAME): Promise<string | null> {
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.newFileNames = [CircFileStore.circFileName(suggestedName)];
    options.fileSuffixChoices = CIRC_SUFFIX_CHOICES;
    try {
      const uris: string[] = await new picker.DocumentViewPicker(this.context).save(options);
      if (uris.length === 0) {
        return null;
      }
      return uris[0];
    } catch (err) {
      throw CircFileStore.pickerError(err, 'choose a file to save');
    }
  }

  /**
   * Reads a whole file as UTF-8 text. The URI may come from the picker or be
   * a sandbox path; both are opened read-only and read through a file handle.
   */
  async readText(uri: string): Promise<string> {
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(file.fd);
      if (stat.size === 0) {
        return '';
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLength: number = await fileIo.read(file.fd, buffer);
      const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
      return decoder.decodeToString(new Uint8Array(buffer, 0, readLength));
    } catch (err) {
      throw CircFileStore.fileError(CircFileErrorKind.Read, 'read "' + uri + '"', uri, err);
    } finally {
      if (file !== null) {
        await CircFileStore.closeQuietly(file);
      }
    }
  }

  /**
   * Writes text as UTF-8 to the given URI, replacing any existing content.
   * The URI is usually the one returned by pickSaveUri().
   */
  async writeText(uri: string, text: string): Promise<void> {
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, text);
    } catch (err) {
      throw CircFileStore.fileError(CircFileErrorKind.Write, 'write "' + uri + '"', uri, err);
    } finally {
      if (file !== null) {
        await CircFileStore.closeQuietly(file);
      }
    }
  }

  /** Reads and parses a .circ document; throws CircFileError on bad XML. */
  async readProject(uri: string): Promise<CircProject> {
    const text: string = await this.readText(uri);
    try {
      return CircXmlReader.read(text);
    } catch (err) {
      throw CircFileStore.fileError(CircFileErrorKind.Parse, 'parse "' + uri + '" as .circ XML', uri, err);
    }
  }

  /** Serializes the project and writes it as UTF-8 to the given URI. */
  async writeProject(uri: string, project: CircProject): Promise<void> {
    let text: string = '';
    try {
      text = CircXmlWriter.write(project);
    } catch (err) {
      throw CircFileStore.fileError(CircFileErrorKind.Write, 'serialize the project for "' + uri + '"', uri, err);
    }
    await this.writeText(uri, text);
  }

  /** Picks a document and loads it in one step; null when cancelled. */
  async pickAndReadProject(): Promise<CircProject | null> {
    const uri: string | null = await this.pickReadUri();
    if (uri === null) {
      return null;
    }
    return this.readProject(uri);
  }

  /**
   * Picks a save location and writes the project there in one step.
   * Resolves to the written URI, or null when cancelled.
   */
  async pickAndWriteProject(project: CircProject,
    suggestedName: string = DEFAULT_FILE_NAME): Promise<string | null> {
    const uri: string | null = await this.pickSaveUri(suggestedName);
    if (uri === null) {
      return null;
    }
    await this.writeProject(uri, project);
    return uri;
  }

  private static circFileName(name: string): string {
    const trimmed: string = name.trim();
    if (trimmed.length === 0) {
      return DEFAULT_FILE_NAME;
    }
    return trimmed.endsWith('.circ') ? trimmed : trimmed + '.circ';
  }

  private static pickerError(err: Error, action: string): CircFileError {
    const error: BusinessError = err as BusinessError;
    if (error.code === PICKER_CANCELLED_CODE) {
      return new CircFileError(CircFileErrorKind.Cancelled, 'the file picker was cancelled while trying to ' +
        action, '');
    }
    return new CircFileError(CircFileErrorKind.Picker, 'failed to ' + action + ': ' +
      CircFileStore.describe(error), '');
  }

  private static fileError(kind: CircFileErrorKind, action: string, uri: string, err: Error): CircFileError {
    return new CircFileError(kind, 'failed to ' + action + ': ' + CircFileStore.describe(err as BusinessError), uri);
  }

  private static describe(err: BusinessError): string {
    const message: string = err.message;
    const code: number = err.code;
    if (message === undefined || message.length === 0) {
      return code === undefined || code === 0 ? 'unknown error' : 'error code ' + code;
    }
    return code === undefined || code === 0 ? message : message + ' (error code ' + code + ')';
  }

  private static async closeQuietly(file: fileIo.File): Promise<void> {
    try {
      await fileIo.close(file);
    } catch (err) {
      // The content was already transferred; a close failure cannot be acted on here.
    }
  }
}
