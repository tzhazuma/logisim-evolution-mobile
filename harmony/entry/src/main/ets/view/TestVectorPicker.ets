/**
 * System document-picker helper for test vector text files.
 *
 * The DocumentViewPicker returns a temporary content URI; the file is read
 * through fileIo.open/read and decoded as UTF-8. Cancellation resolves to null.
 */

import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';

const PICKER_CANCELLED_CODE: number = 13900042;
const UTF8: string = 'utf-8';

export class TestVectorPickResult {
  readonly uri: string;
  readonly text: string;

  constructor(uri: string, text: string) {
    this.uri = uri;
    this.text = text;
  }
}

function pickerError(err: Error, action: string): Error {
  const error: BusinessError = err as BusinessError;
  if (error.code === PICKER_CANCELLED_CODE) {
    return new Error('已取消选择测试向量文件');
  }
  const message: string = error.message;
  const detail: string = message === undefined || message.length === 0 ?
    '错误码 ' + error.code : message;
  return new Error(action + '失败：' + detail);
}

/** Picks one .txt/.vec file and returns its URI and UTF-8 text; null on cancel. */
export async function pickTestVectorFile(
  context: common.Context): Promise<TestVectorPickResult | null> {
  const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 1;
  options.fileSuffixFilters = [
    'Logisim 测试向量 (.txt)|.txt',
    '测试向量 (.vec)|.vec'
  ];
  let uri: string = '';
  try {
    const uris: string[] = await new picker.DocumentViewPicker(context).select(options);
    if (uris.length === 0) {
      return null;
    }
    uri = uris[0];
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code === PICKER_CANCELLED_CODE) {
      return null;
    }
    throw pickerError(err as Error, '打开文件选择器');
  }

  let file: fileIo.File | null = null;
  try {
    file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
    const stat: fileIo.Stat = await fileIo.stat(file.fd);
    if (stat.size === 0) {
      return new TestVectorPickResult(uri, '');
    }
    const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
    const readLength: number = await fileIo.read(file.fd, buffer);
    const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
    const text: string = decoder.decodeToString(new Uint8Array(buffer, 0, readLength));
    return new TestVectorPickResult(uri, text);
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    const message: string = error.message;
    const detail: string = message === undefined || message.length === 0 ?
      '错误码 ' + error.code : message;
    throw new Error('读取测试向量文件失败：' + detail);
  } finally {
    if (file !== null) {
      try {
        await fileIo.close(file);
      } catch (err) {
        // Content was already read; close failure cannot be acted on here.
      }
    }
  }
}
