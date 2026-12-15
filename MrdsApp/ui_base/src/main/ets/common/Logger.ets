import hilog from '@ohos.hilog';

export class Logger {
  static readonly domain: number = 0x0000;
  static readonly tag: string = '[UIComponent]';
  static readonly format: string = '%{public}s';

  static debug(...args: string[]) {
    hilog.debug(Logger.domain, Logger.tag, Logger.format, args);
  }

  static info(...args: string[]) {
    hilog.info(Logger.domain, Logger.tag, Logger.format, args);
  }

  static warn(...args: string[]) {
    hilog.warn(Logger.domain, Logger.tag, Logger.format, args);
  }

  static error(...args: string[]) {
    hilog.error(Logger.domain, Logger.tag, Logger.format, args);
  }

  static fatal(...args: string[]) {
    hilog.fatal(Logger.domain, Logger.tag, Logger.format, args);
  }
}