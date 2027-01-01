import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 运行时 API 能力判断。
 *
 * deviceInfo.apiAvailable 自 API 26.0.0 才提供；在 API 20~25 上必须先按
 * sdkApiVersion 隔离，避免访问不存在的符号。版本字段本身自 API 6 起可用。
 */
export class ApiCapabilities {
  static isApi26Available(): boolean {
    if (deviceInfo.sdkApiVersion < 26) {
      return false;
    }
    try {
      return deviceInfo.apiAvailable('26.0.0');
    } catch (e) {
      return false;
    }
  }

  static isApi24Available(): boolean {
    return deviceInfo.sdkApiVersion >= 24;
  }
}
