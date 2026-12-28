import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FavoriteRecord, HistoryRecord, PostItem } from '../model/Models';
import { SiteConfig } from '../common/SiteConfig';

/**
 * 本地持久化：域名线路、偏好开关、收藏、历史、搜索词。
 * 采用 preferences + 内存缓存，读写都走静态方法，页面无需关心存储细节。
 */
export class Store {
  static readonly DEFAULT_BASE: string = SiteConfig.DEFAULT_BASE;
  static readonly OFFICIAL_LINES: string[] = SiteConfig.OFFICIAL_LINES;

  private static pref: preferences.Preferences | null = null;
  private static favs: FavoriteRecord[] = [];
  private static hist: HistoryRecord[] = [];
  private static later: FavoriteRecord[] = [];
  private static searches: string[] = [];
  private static customBase: string = '';
  /** 所有 Preferences 写入都经此队列串行执行，避免快照乱序和并发 flush 互相覆盖。 */
  private static writeQueue: Promise<void> = Promise.resolve();
  /** 续播点内存真源：退出播放页后详情页可立即读取到最新毫秒值，不等待磁盘落盘。 */
  private static resumes: Map<string, number> = new Map<string, number>();

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_store' };
      Store.pref = await preferences.getPreferences(context, opts);
      let base: string = Store.pref.getSync('baseUrl', Store.DEFAULT_BASE) as string;
      // 旧版本保存的是轮换域名（actual.* / adviser.*），升级后迁移到官方入口
      if (base.indexOf('actual.') >= 0 || base.indexOf('adviser.') >= 0 || base.indexOf('iehbwxbzq') >= 0) {
        base = Store.DEFAULT_BASE;
        await Store.pref.put('baseUrl', base);
        await Store.pref.flush();
      }
      const blur: boolean = Store.pref.getSync('blurCover', false) as boolean;
      const autoPlay: boolean = Store.pref.getSync('autoPlay', false) as boolean;
      const accepted: boolean = Store.pref.getSync('ageAccepted', false) as boolean;
      const proxyOn: boolean = Store.pref.getSync('proxyEnabled', false) as boolean;
      const proxyHost: string = Store.pref.getSync('proxyHost', '127.0.0.1') as string;
      const proxyPort: number = Store.pref.getSync('proxyPort', 7890) as number;
      const privacyProtect: boolean = Store.pref.getSync('privacyProtectEnabled', true) as boolean;
      const playerGuideSeen: boolean = Store.pref.getSync('playerGuideSeen', false) as boolean;
      AppStorage.setOrCreate<string>('baseUrl', base.length > 0 ? base : Store.DEFAULT_BASE);
      AppStorage.setOrCreate<boolean>('blurCover', blur);
      AppStorage.setOrCreate<boolean>('autoPlay', autoPlay);
      AppStorage.setOrCreate<boolean>('ageAccepted', accepted);
      AppStorage.setOrCreate<boolean>('proxyEnabled', proxyOn);
      AppStorage.setOrCreate<string>('proxyHost', proxyHost);
      AppStorage.setOrCreate<number>('proxyPort', proxyPort);
      AppStorage.setOrCreate<boolean>('privacyProtectEnabled', privacyProtect);
      AppStorage.setOrCreate<boolean>('playerGuideSeen', playerGuideSeen);
      Store.favs = Store.decodeFavs(Store.pref.getSync('favorites', '[]') as string);
      Store.hist = Store.decodeHist(Store.pref.getSync('history', '[]') as string);
      Store.later = Store.decodeFavs(Store.pref.getSync('later', '[]') as string);
      Store.searches = Store.decodeStrings(Store.pref.getSync('searches', '[]') as string);
      Store.customBase = Store.pref.getSync('customBase', '') as string;
      Store.resumes.clear();
    } catch (e) {
      const err = e as BusinessError;
      console.error('Store.init failed: ' + err.message);
      AppStorage.setOrCreate<string>('baseUrl', Store.DEFAULT_BASE);
      AppStorage.setOrCreate<boolean>('blurCover', false);
      AppStorage.setOrCreate<boolean>('autoPlay', false);
      AppStorage.setOrCreate<boolean>('ageAccepted', false);
      AppStorage.setOrCreate<boolean>('proxyEnabled', false);
      AppStorage.setOrCreate<string>('proxyHost', '127.0.0.1');
      AppStorage.setOrCreate<number>('proxyPort', 7890);
      AppStorage.setOrCreate<boolean>('privacyProtectEnabled', true);
      AppStorage.setOrCreate<boolean>('playerGuideSeen', false);
      Store.favs = [];
      Store.hist = [];
      Store.later = [];
      Store.searches = [];
      Store.customBase = '';
      Store.resumes.clear();
    } finally {
      Store.rev++;
      AppStorage.setOrCreate<number>('storeRev', Store.rev);
      AppStorage.setOrCreate<boolean>('storeReady', true);
    }
  }

  /** 串行写：失败不阻断后续写入，但错误会返回给本次调用者。 */
  private static enqueueWrite(task: () => Promise<void>): Promise<void> {
    const run: Promise<void> = Store.writeQueue.then(task, task);
    Store.writeQueue = run.catch((): void => {
    });
    return run;
  }

  private static persistValue(key: string, value: string | number | boolean): Promise<void> {
    return Store.enqueueWrite(async (): Promise<void> => {
      if (Store.pref === null) {
        return;
      }
      await Store.pref.put(key, value);
      await Store.pref.flush();
    });
  }

  static baseUrl(): string {
    const v: string | undefined = AppStorage.get<string>('baseUrl');
    return v !== undefined && v.length > 0 ? v : Store.DEFAULT_BASE;
  }

  static isBlur(): boolean {
    return AppStorage.get<boolean>('blurCover') ?? false;
  }

  static autoPlay(): boolean {
    return AppStorage.get<boolean>('autoPlay') ?? false;
  }

  /** 隐私保护总开关：进入多任务/切后台时是否启用遮罩，默认开启。 */
  static privacyProtectEnabled(): boolean {
    return AppStorage.get<boolean>('privacyProtectEnabled') ?? true;
  }

  static async setPrivacyProtect(on: boolean): Promise<void> {
    AppStorage.setOrCreate<boolean>('privacyProtectEnabled', on);
    await Store.persistValue('privacyProtectEnabled', on);
  }

  /** 播放器手势引导是否已看过：只在首次进入播放器时展示，可在设置面板重看。 */
  static playerGuideSeen(): boolean {
    return AppStorage.get<boolean>('playerGuideSeen') ?? false;
  }

  static async setPlayerGuideSeen(): Promise<void> {
    AppStorage.setOrCreate<boolean>('playerGuideSeen', true);
    await Store.persistValue('playerGuideSeen', true);
  }

  static async setBase(url: string): Promise<void> {
    AppStorage.setOrCreate<string>('baseUrl', url);
    await Store.persistValue('baseUrl', url);
  }

  static async setBlur(on: boolean): Promise<void> {
    AppStorage.setOrCreate<boolean>('blurCover', on);
    await Store.persistValue('blurCover', on);
  }

  static async setAutoPlay(on: boolean): Promise<void> {
    AppStorage.setOrCreate<boolean>('autoPlay', on);
    await Store.persistValue('autoPlay', on);
  }

  static async setAgeAccepted(): Promise<void> {
    AppStorage.setOrCreate<boolean>('ageAccepted', true);
    await Store.persistValue('ageAccepted', true);
  }

  // ---------- 收藏 ----------
  /** 数据版本号：收藏/历史/搜索词变更时自增，页面通过 AppStorage 订阅 */
  private static rev: number = 0;

  private static bump(): void {
    Store.rev++;
    AppStorage.setOrCreate('storeRev', Store.rev);
  }

  static favorites(): FavoriteRecord[] {
    return Store.favs;
  }

  static isFavorite(id: string): boolean {
    for (let i = 0; i < Store.favs.length; i++) {
      if (Store.favs[i].item.id === id) {
        return true;
      }
    }
    return false;
  }

  static async toggleFavorite(item: PostItem): Promise<boolean> {
    let existed: boolean = false;
    const next: FavoriteRecord[] = [];
    for (let i = 0; i < Store.favs.length; i++) {
      if (Store.favs[i].item.id === item.id) {
        existed = true;
      } else {
        next.push(Store.favs[i]);
      }
    }
    if (!existed) {
      const rec: FavoriteRecord = { item: item, savedAt: Date.now() };
      next.unshift(rec);
    }
    Store.favs = next;
    const snapshot: string = JSON.stringify(next);
    await Store.persistValue('favorites', snapshot);
    Store.bump();
    return !existed;
  }

  static async removeFavorite(id: string): Promise<void> {
    const next: FavoriteRecord[] = [];
    for (let i = 0; i < Store.favs.length; i++) {
      if (Store.favs[i].item.id !== id) {
        next.push(Store.favs[i]);
      }
    }
    Store.favs = next;
    await Store.persistValue('favorites', JSON.stringify(next));
    Store.bump();
  }

  // ---------- 历史 ----------
  static laterList(): FavoriteRecord[] {
    return Store.later;
  }

  static isLater(id: string): boolean {
    for (let i = 0; i < Store.later.length; i++) {
      if (Store.later[i].item.id === id) {
        return true;
      }
    }
    return false;
  }

  static async toggleLater(item: PostItem): Promise<boolean> {
    let existed: boolean = false;
    const next: FavoriteRecord[] = [];
    for (let i = 0; i < Store.later.length; i++) {
      if (Store.later[i].item.id === item.id) {
        existed = true;
      } else {
        next.push(Store.later[i]);
      }
    }
    if (!existed) {
      next.unshift({ item: item, savedAt: Date.now() });
    }
    Store.later = next;
    const snapshot: string = JSON.stringify(next);
    await Store.persistValue('later', snapshot);
    Store.bump();
    return !existed;
  }

  static async removeLater(id: string): Promise<void> {
    const next: FavoriteRecord[] = [];
    for (let i = 0; i < Store.later.length; i++) {
      if (Store.later[i].item.id !== id) {
        next.push(Store.later[i]);
      }
    }
    Store.later = next;
    await Store.persistValue('later', JSON.stringify(next));
    Store.bump();
  }

  static async clearLater(): Promise<void> {
    Store.later = [];
    await Store.persistValue('later', '[]');
    Store.bump();
  }

  static history(): HistoryRecord[] {
    return Store.hist;
  }

  static async addHistory(item: PostItem): Promise<void> {
    const next: HistoryRecord[] = [];
    for (let i = 0; i < Store.hist.length; i++) {
      if (Store.hist[i].item.id !== item.id) {
        next.push(Store.hist[i]);
      }
    }
    const rec: HistoryRecord = { item: item, viewedAt: Date.now() };
    next.unshift(rec);
    Store.hist = next.length > 200 ? next.slice(0, 200) : next;
    const snapshot: string = JSON.stringify(Store.hist);
    await Store.persistValue('history', snapshot);
    Store.bump();
  }

  static async removeHistory(id: string): Promise<void> {
    const next: HistoryRecord[] = [];
    for (let i = 0; i < Store.hist.length; i++) {
      if (Store.hist[i].item.id !== id) {
        next.push(Store.hist[i]);
      }
    }
    Store.hist = next;
    await Store.persistValue('history', JSON.stringify(next));
    Store.bump();
  }

  static async clearHistory(): Promise<void> {
    Store.hist = [];
    await Store.persistValue('history', '[]');
    Store.bump();
  }

  // ---------- 搜索词 ----------
  static searchHistory(): string[] {
    return Store.searches;
  }

  static async addSearch(word: string): Promise<void> {
    const w: string = word.trim();
    if (w.length === 0) {
      return;
    }
    const next: string[] = [w];
    for (let i = 0; i < Store.searches.length; i++) {
      if (Store.searches[i] !== w && next.length < 12) {
        next.push(Store.searches[i]);
      }
    }
    Store.searches = next;
    const snapshot: string = JSON.stringify(next);
    await Store.persistValue('searches', snapshot);
    Store.bump();
  }

  static async clearSearch(): Promise<void> {
    Store.searches = [];
    await Store.persistValue('searches', '[]');
    Store.bump();
  }

  // ---------- 网络代理 ----------
  /** 用户从浏览器确认可用的自定义线路（优先于内置域名） */
  static customLine(): string {
    return Store.customBase;
  }

  static async setCustomLine(url: string): Promise<void> {
    Store.customBase = url;
    await Store.persistValue('customBase', url);
  }

  static proxyEnabled(): boolean {
    return AppStorage.get<boolean>('proxyEnabled') ?? false;
  }

  static proxyHost(): string {
    return AppStorage.get<string>('proxyHost') ?? '127.0.0.1';
  }

  static proxyPort(): number {
    return AppStorage.get<number>('proxyPort') ?? 7890;
  }

  static async setProxy(enabled: boolean, host: string, port: number): Promise<void> {
    AppStorage.setOrCreate<boolean>('proxyEnabled', enabled);
    AppStorage.setOrCreate<string>('proxyHost', host);
    AppStorage.setOrCreate<number>('proxyPort', port);
    await Store.enqueueWrite(async (): Promise<void> => {
      if (Store.pref === null) {
        return;
      }
      await Store.pref.put('proxyEnabled', enabled);
      await Store.pref.put('proxyHost', host);
      await Store.pref.put('proxyPort', port);
      await Store.pref.flush();
    });
  }

  // ---------- 播放进度 ----------
  static resumeOf(id: string): number {
    if (id.length === 0) {
      return 0;
    }
    if (Store.resumes.has(id)) {
      return Store.resumes.get(id) ?? 0;
    }
    if (Store.pref === null) {
      return 0;
    }
    let value: number = 0;
    try {
      value = Store.pref.getSync('resume_' + id, 0) as number;
    } catch (e) {
      value = 0;
    }
    Store.resumes.set(id, value);
    return value;
  }

  static async saveResume(id: string, ms: number): Promise<void> {
    if (id.length === 0) {
      return;
    }
    const value: number = Math.max(0, Math.round(ms));
    Store.resumes.set(id, value);
    await Store.persistValue('resume_' + id, value);
  }

  // ---------- 反序列化 ----------
  private static decodeFavs(raw: string): FavoriteRecord[] {
    try {
      const arr = JSON.parse(raw) as FavoriteRecord[];
      return arr ?? [];
    } catch (e) {
      return [];
    }
  }

  private static decodeHist(raw: string): HistoryRecord[] {
    try {
      const arr = JSON.parse(raw) as HistoryRecord[];
      return arr ?? [];
    } catch (e) {
      return [];
    }
  }

  private static decodeStrings(raw: string): string[] {
    try {
      const arr = JSON.parse(raw) as string[];
      return arr ?? [];
    } catch (e) {
      return [];
    }
  }
}
