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
      const privacyVersion: number = Store.pref.getSync('privacyAcceptedVersion', 0) as number;
      const proxyOn: boolean = Store.pref.getSync('proxyEnabled', false) as boolean;
      const proxyHost: string = Store.pref.getSync('proxyHost', '127.0.0.1') as string;
      const proxyPort: number = Store.pref.getSync('proxyPort', 7890) as number;
      const privacyProtect: boolean = Store.pref.getSync('privacyProtectEnabled', true) as boolean;
      const playerGuideSeen: boolean = Store.pref.getSync('playerGuideSeen', false) as boolean;
      AppStorage.setOrCreate<string>('baseUrl', base.length > 0 ? base : Store.DEFAULT_BASE);
      AppStorage.setOrCreate<boolean>('blurCover', blur);
      AppStorage.setOrCreate<boolean>('autoPlay', autoPlay);
      AppStorage.setOrCreate<boolean>('ageAccepted', accepted);
      AppStorage.setOrCreate<number>('privacyAcceptedVersion', privacyVersion);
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
      AppStorage.setOrCreate<number>('privacyAcceptedVersion', 0);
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
        throw new Error('本地存储不可用');
      }
      await Store.pref.put(key, value);
      await Store.pref.flush();
    });
  }

  /** 在串行队列内部提交一份快照；失败时尽力回滚首选项缓存并拒绝 Promise。 */
  private static async writeSnapshot(key: string, nextRaw: string, previousRaw: string): Promise<void> {
    const pref: preferences.Preferences | null = Store.pref;
    if (pref === null) {
      throw new Error('本地存储不可用');
    }
    try {
      await pref.put(key, nextRaw);
      await pref.flush();
    } catch (e) {
      try {
        await pref.put(key, previousRaw);
        await pref.flush();
      } catch (ignore) {
      }
      throw e as Error;
    }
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
    await Store.persistValue('privacyProtectEnabled', on);
    AppStorage.setOrCreate<boolean>('privacyProtectEnabled', on);
  }

  /** 播放器手势引导是否已看过：只在首次进入播放器时展示，可在设置面板重看。 */
  static playerGuideSeen(): boolean {
    return AppStorage.get<boolean>('playerGuideSeen') ?? false;
  }

  static async setPlayerGuideSeen(): Promise<void> {
    await Store.persistValue('playerGuideSeen', true);
    AppStorage.setOrCreate<boolean>('playerGuideSeen', true);
  }

  static async setBase(url: string): Promise<void> {
    await Store.persistValue('baseUrl', url);
    AppStorage.setOrCreate<string>('baseUrl', url);
  }

  static async setBlur(on: boolean): Promise<void> {
    await Store.persistValue('blurCover', on);
    AppStorage.setOrCreate<boolean>('blurCover', on);
  }

  static async setAutoPlay(on: boolean): Promise<void> {
    await Store.persistValue('autoPlay', on);
    AppStorage.setOrCreate<boolean>('autoPlay', on);
  }

  static async setAgeAccepted(): Promise<void> {
    await Store.persistValue('ageAccepted', true);
    AppStorage.setOrCreate<boolean>('ageAccepted', true);
  }

  static privacyAcceptedVersion(): number {
    return AppStorage.get<number>('privacyAcceptedVersion') ?? 0;
  }

  static async acceptPrivacy(version: number): Promise<void> {
    await Store.persistValue('privacyAcceptedVersion', version);
    AppStorage.setOrCreate<number>('privacyAcceptedVersion', version);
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
    let added: boolean = false;
    await Store.enqueueWrite(async (): Promise<void> => {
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
        next.unshift({ item: item, savedAt: Date.now() });
      }
      await Store.writeSnapshot('favorites', JSON.stringify(next), JSON.stringify(Store.favs));
      Store.favs = next;
      Store.bump();
      added = !existed;
    });
    return added;
  }

  static async removeFavorite(id: string): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: FavoriteRecord[] = [];
      for (let i = 0; i < Store.favs.length; i++) {
        if (Store.favs[i].item.id !== id) {
          next.push(Store.favs[i]);
        }
      }
      await Store.writeSnapshot('favorites', JSON.stringify(next), JSON.stringify(Store.favs));
      Store.favs = next;
      Store.bump();
    });
  }

  static async removeFavorites(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: FavoriteRecord[] = [];
      for (let i = 0; i < Store.favs.length; i++) {
        if (ids.indexOf(Store.favs[i].item.id) < 0) {
          next.push(Store.favs[i]);
        }
      }
      await Store.writeSnapshot('favorites', JSON.stringify(next), JSON.stringify(Store.favs));
      Store.favs = next;
      Store.bump();
    });
  }

  static async clearFavorites(): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      await Store.writeSnapshot('favorites', '[]', JSON.stringify(Store.favs));
      Store.favs = [];
      Store.bump();
    });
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
    let added: boolean = false;
    await Store.enqueueWrite(async (): Promise<void> => {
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
      await Store.writeSnapshot('later', JSON.stringify(next), JSON.stringify(Store.later));
      Store.later = next;
      Store.bump();
      added = !existed;
    });
    return added;
  }

  static async removeLater(id: string): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: FavoriteRecord[] = [];
      for (let i = 0; i < Store.later.length; i++) {
        if (Store.later[i].item.id !== id) {
          next.push(Store.later[i]);
        }
      }
      await Store.writeSnapshot('later', JSON.stringify(next), JSON.stringify(Store.later));
      Store.later = next;
      Store.bump();
    });
  }

  static async clearLater(): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      await Store.writeSnapshot('later', '[]', JSON.stringify(Store.later));
      Store.later = [];
      Store.bump();
    });
  }

  static history(): HistoryRecord[] {
    return Store.hist;
  }

  static async addHistory(item: PostItem): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: HistoryRecord[] = [];
      for (let i = 0; i < Store.hist.length; i++) {
        if (Store.hist[i].item.id !== item.id) {
          next.push(Store.hist[i]);
        }
      }
      next.unshift({ item: item, viewedAt: Date.now() });
      const committed: HistoryRecord[] = next.length > 200 ? next.slice(0, 200) : next;
      await Store.writeSnapshot('history', JSON.stringify(committed), JSON.stringify(Store.hist));
      Store.hist = committed;
      Store.bump();
    });
  }

  static async removeHistory(id: string): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: HistoryRecord[] = [];
      for (let i = 0; i < Store.hist.length; i++) {
        if (Store.hist[i].item.id !== id) {
          next.push(Store.hist[i]);
        }
      }
      await Store.writeSnapshot('history', JSON.stringify(next), JSON.stringify(Store.hist));
      Store.hist = next;
      Store.bump();
    });
  }

  static async clearHistory(): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      await Store.writeSnapshot('history', '[]', JSON.stringify(Store.hist));
      Store.hist = [];
      Store.bump();
    });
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
    await Store.enqueueWrite(async (): Promise<void> => {
      const next: string[] = [w];
      for (let i = 0; i < Store.searches.length; i++) {
        if (Store.searches[i] !== w && next.length < 12) {
          next.push(Store.searches[i]);
        }
      }
      await Store.writeSnapshot('searches', JSON.stringify(next), JSON.stringify(Store.searches));
      Store.searches = next;
      Store.bump();
    });
  }

  static async clearSearch(): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      await Store.writeSnapshot('searches', '[]', JSON.stringify(Store.searches));
      Store.searches = [];
      Store.bump();
    });
  }

  // ---------- 网络代理 ----------
  /** 用户从浏览器确认可用的自定义线路（优先于内置域名） */
  static customLine(): string {
    return Store.customBase;
  }

  static async setCustomLine(url: string): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      await Store.writeSnapshot('customBase', url, Store.customBase);
      Store.customBase = url;
      Store.bump();
    });
  }

  /** 线路切换原子提交：baseUrl 与可选的自定义线路清除一次写盘、一次发布。 */
  static async applyResolvedRoute(baseUrl: string, clearCustom: boolean): Promise<void> {
    await Store.enqueueWrite(async (): Promise<void> => {
      const pref: preferences.Preferences | null = Store.pref;
      if (pref === null) {
        throw new Error('本地存储不可用');
      }
      const oldBase: string = Store.baseUrl();
      const oldCustom: string = Store.customBase;
      try {
        await pref.put('baseUrl', baseUrl);
        if (clearCustom) {
          await pref.put('customBase', '');
        }
        await pref.flush();
      } catch (e) {
        try {
          await pref.put('baseUrl', oldBase);
          if (clearCustom) {
            await pref.put('customBase', oldCustom);
          }
          await pref.flush();
        } catch (ignore) {
        }
        throw e as Error;
      }
      AppStorage.setOrCreate<string>('baseUrl', baseUrl);
      if (clearCustom) {
        Store.customBase = '';
      }
      Store.bump();
    });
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
    await Store.enqueueWrite(async (): Promise<void> => {
      if (Store.pref === null) {
        throw new Error('本地存储不可用');
      }
      const oldEnabled: boolean = Store.proxyEnabled();
      const oldHost: string = Store.proxyHost();
      const oldPort: number = Store.proxyPort();
      try {
        await Store.pref.put('proxyEnabled', enabled);
        await Store.pref.put('proxyHost', host);
        await Store.pref.put('proxyPort', port);
        await Store.pref.flush();
      } catch (e) {
        try {
          await Store.pref.put('proxyEnabled', oldEnabled);
          await Store.pref.put('proxyHost', oldHost);
          await Store.pref.put('proxyPort', oldPort);
          await Store.pref.flush();
        } catch (ignore) {
        }
        throw e as Error;
      }
      AppStorage.setOrCreate<boolean>('proxyEnabled', enabled);
      AppStorage.setOrCreate<string>('proxyHost', host);
      AppStorage.setOrCreate<number>('proxyPort', port);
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
  private static normalizeItem(raw: PostItem): PostItem | null {
    if (raw === null || raw === undefined || typeof raw !== 'object') {
      return null;
    }
    if (typeof raw.id !== 'string' || raw.id.length === 0) {
      return null;
    }
    return {
      id: raw.id,
      url: typeof raw.url === 'string' ? raw.url : '',
      title: typeof raw.title === 'string' ? raw.title : '',
      cover: typeof raw.cover === 'string' ? raw.cover : '',
      author: typeof raw.author === 'string' ? raw.author : '',
      dateText: typeof raw.dateText === 'string' ? raw.dateText : '',
      dateIso: typeof raw.dateIso === 'string' ? raw.dateIso : '',
      categories: typeof raw.categories === 'string' ? raw.categories : '',
      badge: typeof raw.badge === 'string' ? raw.badge : ''
    };
  }

  private static decodeFavs(raw: string): FavoriteRecord[] {
    try {
      const arr: Object = JSON.parse(raw) as Object;
      if (!(arr instanceof Array)) {
        return [];
      }
      const rows: FavoriteRecord[] = arr as FavoriteRecord[];
      const out: FavoriteRecord[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row: FavoriteRecord = rows[i];
        if (row === null || row === undefined || typeof row !== 'object') {
          continue;
        }
        const item: PostItem | null = Store.normalizeItem(row.item);
        if (item === null) {
          continue;
        }
        const savedAt: number = typeof row.savedAt === 'number' && Number.isFinite(row.savedAt) ? row.savedAt : 0;
        out.push({ item: item, savedAt: savedAt });
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  private static decodeHist(raw: string): HistoryRecord[] {
    try {
      const arr: Object = JSON.parse(raw) as Object;
      if (!(arr instanceof Array)) {
        return [];
      }
      const rows: HistoryRecord[] = arr as HistoryRecord[];
      const out: HistoryRecord[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row: HistoryRecord = rows[i];
        if (row === null || row === undefined || typeof row !== 'object') {
          continue;
        }
        const item: PostItem | null = Store.normalizeItem(row.item);
        if (item === null) {
          continue;
        }
        const viewedAt: number = typeof row.viewedAt === 'number' && Number.isFinite(row.viewedAt) ? row.viewedAt : 0;
        out.push({ item: item, viewedAt: viewedAt });
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  private static decodeStrings(raw: string): string[] {
    try {
      const arr: Object = JSON.parse(raw) as Object;
      if (!(arr instanceof Array)) {
        return [];
      }
      const rows: Object[] = arr as Object[];
      const out: string[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row: Object = rows[i];
        if (typeof row === 'string') {
          const value: string = row as string;
          if (value.length > 0 && out.indexOf(value) < 0) {
            out.push(value);
          }
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }
}
