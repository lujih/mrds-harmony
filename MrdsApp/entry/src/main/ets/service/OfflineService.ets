import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { ContentBlock, PostDetail, PostItem } from '../model/Models';
import { ImageLoader } from './ImageLoader';

export class OfflineEntry {
  id: string = '';
  title: string = '';
  cover: string = '';
  size: number = 0;
  savedAt: number = 0;
}

interface OfflineImage {
  src: string;
  file: string;
}

interface OfflineRecord {
  detail: PostDetail;
  savedAt: number;
  images: OfflineImage[];
}

interface OfflineJob {
  item: PostItem;
  detail: PostDetail;
  status: string;
  done: number;
  total: number;
  /** 已失败次数，用于退避重试 */
  attempts: number;
  /** 本次入队/运行代次；取消只作用于该代次，旧任务不会误伤重入队的新任务 */
  token: number;
}

/**
 * 离线收藏队列：
 * - enqueue 入队并持久化到 offline/queue.json，应用重启后自动续跑；
 * - 单 worker 串行处理，逐张图片落盘并更新进度（AppStorage: offlineQueued/Running/Done/Total）；
 * - 完成后写 detail.json + 图片映射，删除队列项。
 */
export class OfflineService {
  private static dir: string = '';
  private static queue: OfflineJob[] = [];
  private static running: boolean = false;
  private static tokenSeq: number = 0;
  private static cancelledTokens: number[] = [];
  private static readonly MAX_ATTEMPTS: number = 3;
  /** 由业务运行时注入：每次开始新图片或重试前检查当前窗口授权。 */
  private static authorizationGuard: () => boolean = (): boolean => true;

  static setAuthorizationGuard(guard: () => boolean): void {
    OfflineService.authorizationGuard = guard;
  }

  private static isAuthorized(): boolean {
    return OfflineService.authorizationGuard();
  }

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    try {
      OfflineService.dir = ctx.filesDir + '/offline';
      if (!fs.accessSync(OfflineService.dir)) {
        fs.mkdirSync(OfflineService.dir);
      }
      OfflineService.loadQueue();
      // 上次被杀时 running 的任务回到 queued
      for (let i = 0; i < OfflineService.queue.length; i++) {
        if (OfflineService.queue[i].status === 'running') {
          OfflineService.queue[i].status = 'queued';
          OfflineService.queue[i].done = 0;
        }
      }
      OfflineService.publish();
    } catch (e) {
      console.warn('OfflineService init failed: ' + JSON.stringify(e));
    }
  }

  /** 首帧后恢复上次未完成的离线队列；网络任务不进入启动关键路径。 */
  static resumePending(): void {
    if (OfflineService.dir.length === 0 || OfflineService.queue.length === 0 ||
      !OfflineService.isAuthorized()) {
      return;
    }
    for (let i = 0; i < OfflineService.queue.length; i++) {
      if (OfflineService.queue[i].status === 'queued') {
        OfflineService.run();
        return;
      }
    }
  }

  static isCaching(id: string): boolean {
    for (let i = 0; i < OfflineService.queue.length; i++) {
      if (OfflineService.queue[i].item.id === id) {
        return true;
      }
    }
    return false;
  }

  static enqueue(item: PostItem, detail: PostDetail): boolean {
    if (OfflineService.dir.length === 0 || item.id.length === 0) {
      return false;
    }
    if (OfflineService.isCaching(item.id)) {
      return false;
    }
    const job: OfflineJob = {
      item: item,
      detail: detail,
      status: 'queued',
      done: 0,
      attempts: 0,
      total: OfflineService.collectImages(detail).length,
      token: OfflineService.nextToken()
    };
    OfflineService.queue.push(job);
    OfflineService.persist();
    OfflineService.publish();
    OfflineService.run();
    return true;
  }

  /** 兼容旧调用：入队即视为已缓存（异步返回是否入队成功） */
  static async cache(item: PostItem, detail: PostDetail): Promise<boolean> {
    return OfflineService.enqueue(item, detail);
  }

  static cancel(id: string): void {
    OfflineService.cancelTokensForId(id);
    for (let i = OfflineService.queue.length - 1; i >= 0; i--) {
      if (OfflineService.queue[i].item.id === id) {
        OfflineService.queue.splice(i, 1);
      }
    }
    OfflineService.persist();
    OfflineService.publish();
  }

  static clearQueue(): number {
    const n: number = OfflineService.queue.length;
    for (let i = 0; i < OfflineService.queue.length; i++) {
      OfflineService.markCancelled(OfflineService.queue[i]);
    }
    OfflineService.queue = [];
    OfflineService.persist();
    OfflineService.publish();
    return n;
  }

  static queuedCount(): number {
    return OfflineService.queue.length;
  }

  private static async run(): Promise<void> {
    if (OfflineService.running) {
      return;
    }
    OfflineService.running = true;
    try {
      while (true) {
        if (!OfflineService.isAuthorized()) {
          break;
        }
        let index: number = -1;
        for (let i = 0; i < OfflineService.queue.length; i++) {
          if (OfflineService.queue[i].status === 'queued') {
            index = i;
            break;
          }
        }
        if (index < 0) {
          break;
        }
        const job: OfflineJob = OfflineService.queue[index];
        if (!OfflineService.isActive(job)) {
          job.status = 'cancelled';
          OfflineService.cleanupJobDir(job);
          OfflineService.removeJobByToken(job);
          OfflineService.forgetToken(job);
          OfflineService.publish();
          OfflineService.persist();
          continue;
        }
        job.status = 'running';
        job.done = 0;
        job.total = OfflineService.collectImages(job.detail).length;
        OfflineService.publish();
        OfflineService.persist();
        const ok: boolean = await OfflineService.cacheJob(job);
        if (!OfflineService.isAuthorized()) {
          OfflineService.pauseForAuthorization(job);
          break;
        }
        if (OfflineService.isCancelled(job) || !OfflineService.containsJob(job)) {
          // 已取消/被 clear/remove：只清理该代次，不碰同 id 新入队的任务。
          job.status = 'cancelled';
          job.done = 0;
          OfflineService.cleanupJobDir(job);
          OfflineService.removeJobByToken(job);
          OfflineService.forgetToken(job);
          OfflineService.publish();
          OfflineService.persist();
          continue;
        }
        if (!ok && job.status === 'queued') {
          // 可重试失败：保留任务，指数退避后重来（2s / 4s）
          OfflineService.publish();
          OfflineService.persist();
          await OfflineService.sleep(2000 * Math.max(1, job.attempts));
          if (!OfflineService.isAuthorized()) {
            break;
          }
          if (OfflineService.isCancelled(job) || !OfflineService.containsJob(job)) {
            job.status = 'cancelled';
            job.done = 0;
            OfflineService.cleanupJobDir(job);
            OfflineService.removeJobByToken(job);
            OfflineService.forgetToken(job);
            OfflineService.publish();
            OfflineService.persist();
          }
          continue;
        }
        if (!ok) {
          job.done = 0;
          OfflineService.cleanupJobDir(job);
        }
        // 全部成功或超过重试上限：仅移除当前 token，避免误删同 id 新任务。
        OfflineService.removeJobByToken(job);
        OfflineService.forgetToken(job);
        OfflineService.publish();
        OfflineService.persist();
      }
    } finally {
      OfflineService.running = false;
      OfflineService.publish();
    }
  }

  private static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static async cacheJob(job: OfflineJob): Promise<boolean> {
    const dir: string = OfflineService.dir + '/' + job.item.id;
    const imgDir: string = dir + '/img';
    if (!OfflineService.isAuthorized()) {
      return OfflineService.pauseForAuthorization(job);
    }
    if (!OfflineService.isActive(job)) {
      job.status = 'cancelled';
      job.done = 0;
      OfflineService.cleanupJobDir(job);
      return false;
    }
    try {
      // 每次尝试从干净目录开始，避免上次的半成品被误认为完成。
      OfflineService.cleanupJobDir(job);
      if (!OfflineService.isAuthorized()) {
        return OfflineService.pauseForAuthorization(job);
      }
      if (!OfflineService.isActive(job)) {
        job.status = 'cancelled';
        job.done = 0;
        return false;
      }
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      if (!fs.accessSync(imgDir)) {
        fs.mkdirSync(imgDir);
      }
      const images: string[] = OfflineService.collectImages(job.detail);
      job.total = images.length;
      job.done = 0;
      const map: OfflineImage[] = [];
      let failedCount: number = 0;
      for (let i = 0; i < images.length; i++) {
        if (!OfflineService.isAuthorized()) {
          return OfflineService.pauseForAuthorization(job);
        }
        if (!OfflineService.isActive(job)) {
          job.status = 'cancelled';
          job.done = 0;
          OfflineService.cleanupJobDir(job);
          return false;
        }
        const file: string = imgDir + '/' + i.toString() + '.img';
        let saved: boolean = false;
        try {
          saved = await ImageLoader.saveTo(images[i], file, (): boolean => OfflineService.isAuthorized());
        } catch (e) {
          saved = false;
        }
        if (!OfflineService.isAuthorized()) {
          return OfflineService.pauseForAuthorization(job);
        }
        // 解压/下载 await 返回后再次检查取消，及时清理本张刚落盘的半成品。
        if (!OfflineService.isActive(job)) {
          job.status = 'cancelled';
          job.done = 0;
          OfflineService.cleanupJobDir(job);
          return false;
        }
        if (saved) {
          map.push({ src: images[i], file: file });
        } else {
          failedCount++;
        }
        job.done = i + 1;
        OfflineService.publish();
        if (i % 3 === 0) {
          OfflineService.persist();
        }
      }
      if (!OfflineService.isAuthorized()) {
        return OfflineService.pauseForAuthorization(job);
      }
      if (!OfflineService.isActive(job)) {
        job.status = 'cancelled';
        job.done = 0;
        OfflineService.cleanupJobDir(job);
        return false;
      }
      if (failedCount > 0 || map.length !== images.length) {
        return OfflineService.failAttempt(job, '部分图片缺失 ' + map.length.toString() +
          '/' + images.length.toString());
      }
      const rec: OfflineRecord = { detail: job.detail, savedAt: Date.now(), images: map };
      OfflineService.writeText(dir + '/detail.json', JSON.stringify(rec));
      OfflineService.writeText(dir + '/meta.json', JSON.stringify(job.item));
      console.info('offline cached ' + job.item.id + ' images=' + map.length.toString() +
        '/' + images.length.toString());
      job.status = 'done';
      return true;
    } catch (e) {
      if (!OfflineService.isActive(job)) {
        job.status = 'cancelled';
        job.done = 0;
        OfflineService.cleanupJobDir(job);
        return false;
      }
      return OfflineService.failAttempt(job, '缓存异常 ' + JSON.stringify(e));
    }
  }

  private static nextToken(): number {
    OfflineService.tokenSeq++;
    return OfflineService.tokenSeq;
  }

  private static markCancelled(job: OfflineJob): void {
    if (OfflineService.cancelledTokens.indexOf(job.token) < 0) {
      OfflineService.cancelledTokens.push(job.token);
    }
  }

  private static cancelTokensForId(id: string): void {
    for (let i = 0; i < OfflineService.queue.length; i++) {
      if (OfflineService.queue[i].item.id === id) {
        OfflineService.markCancelled(OfflineService.queue[i]);
      }
    }
  }

  private static isCancelled(job: OfflineJob): boolean {
    return OfflineService.cancelledTokens.indexOf(job.token) >= 0;
  }

  private static containsJob(job: OfflineJob): boolean {
    for (let i = 0; i < OfflineService.queue.length; i++) {
      if (OfflineService.queue[i].token === job.token) {
        return true;
      }
    }
    return false;
  }

  private static isActive(job: OfflineJob): boolean {
    return !OfflineService.isCancelled(job) && OfflineService.containsJob(job);
  }

  /** 授权失效只暂停并保留队列，下一次有效授权后由 resumePending() 继续。 */
  private static pauseForAuthorization(job: OfflineJob): boolean {
    if (OfflineService.isActive(job)) {
      job.status = 'queued';
      job.done = 0;
      OfflineService.publish();
      OfflineService.persist();
    }
    return false;
  }

  private static removeJobByToken(job: OfflineJob): void {
    for (let i = OfflineService.queue.length - 1; i >= 0; i--) {
      if (OfflineService.queue[i].token === job.token) {
        OfflineService.queue.splice(i, 1);
      }
    }
  }

  private static forgetToken(job: OfflineJob): void {
    const idx: number = OfflineService.cancelledTokens.indexOf(job.token);
    if (idx >= 0) {
      OfflineService.cancelledTokens.splice(idx, 1);
    }
  }

  private static cleanupJobDir(job: OfflineJob): void {
    OfflineService.removeDir(OfflineService.dir + '/' + job.item.id);
  }

  private static failAttempt(job: OfflineJob, message: string): boolean {
    // 不留 detail.json，避免半成功内容被 entries/count/load 当作完整离线包。
    OfflineService.cleanupJobDir(job);
    job.done = 0;
    if (!OfflineService.isActive(job)) {
      job.status = 'cancelled';
      return false;
    }
    job.attempts = job.attempts + 1;
    if (job.attempts < OfflineService.MAX_ATTEMPTS) {
      job.status = 'queued';
      console.info('offline retry ' + job.item.id + ' attempt=' + job.attempts.toString());
    } else {
      job.status = 'failed';
      console.warn('offline cache failed after ' + job.attempts.toString() + ' attempts: ' + message);
    }
    return false;
  }

  private static collectImages(detail: PostDetail): string[] {
    const images: string[] = [];
    if (detail.cover.length > 0) {
      images.push(detail.cover);
    }
    for (let i = 0; i < detail.blocks.length; i++) {
      const block: ContentBlock = detail.blocks[i];
      if (block.kind === 'image' && block.src.startsWith('http') && images.indexOf(block.src) < 0) {
        images.push(block.src);
      }
    }
    return images;
  }

  private static publish(): void {
    let running: OfflineJob | undefined = undefined;
    for (let i = 0; i < OfflineService.queue.length; i++) {
      if (OfflineService.queue[i].status === 'running') {
        running = OfflineService.queue[i];
        break;
      }
    }
    AppStorage.setOrCreate<number>('offlineQueued', OfflineService.queue.length);
    AppStorage.setOrCreate<boolean>('offlineRunning', running !== undefined);
    AppStorage.setOrCreate<number>('offlineDone', running !== undefined ? running.done : 0);
    AppStorage.setOrCreate<number>('offlineTotal', running !== undefined ? running.total : 0);
  }

  private static queuePath(): string {
    return OfflineService.dir + '/queue.json';
  }

  private static persist(): void {
    if (OfflineService.dir.length === 0) {
      return;
    }
    try {
      const tmp: string = OfflineService.queuePath() + '.tmp';
      OfflineService.writeText(tmp, JSON.stringify(OfflineService.queue));
      if (fs.accessSync(OfflineService.queuePath())) {
        fs.unlinkSync(OfflineService.queuePath());
      }
      fs.renameSync(tmp, OfflineService.queuePath());
    } catch (e) {
      console.warn('offline queue persist failed');
    }
  }

  private static loadQueue(): void {
    try {
      if (!fs.accessSync(OfflineService.queuePath())) {
        return;
      }
      const parsed: Object | null =
        JSON.parse(fs.readTextSync(OfflineService.queuePath())) as Object | null;
      if (parsed === null || !(parsed instanceof Array)) {
        OfflineService.queue = [];
        return;
      }
      const jobs: Object[] = parsed as Object[];
      const valid: OfflineJob[] = [];
      for (let i = 0; i < jobs.length; i++) {
        const raw: Object = jobs[i];
        if (raw === null || raw === undefined || typeof raw !== 'object' || raw instanceof Array) {
          continue;
        }
        const rec: Record<string, Object> = raw as Record<string, Object>;
        const rawItem: Object | undefined = rec['item'];
        const rawDetail: Object | undefined = rec['detail'];
        if (rawItem === undefined || rawItem === null || typeof rawItem !== 'object' ||
          rawItem instanceof Array || rawDetail === undefined || rawDetail === null ||
          typeof rawDetail !== 'object' || rawDetail instanceof Array) {
          continue;
        }
        const item: PostItem = rawItem as PostItem;
        const detail: PostDetail = rawDetail as PostDetail;
        if (typeof item.id !== 'string' || item.id.length === 0 ||
          !(detail.blocks instanceof Array)) {
          continue;
        }
        const job: OfflineJob = raw as OfflineJob;
        job.token = OfflineService.nextToken();
        job.status = 'queued';
        job.done = 0;
        job.attempts = typeof job.attempts === 'number' && isFinite(job.attempts) &&
          job.attempts >= 0 ? job.attempts : 0;
        job.total = typeof job.total === 'number' ? job.total : OfflineService.collectImages(detail).length;
        valid.push(job);
      }
      OfflineService.queue = valid;
    } catch (e) {
      OfflineService.queue = [];
    }
  }

  private static readRecord(path: string): OfflineRecord | null {
    try {
      const rec: OfflineRecord | null = JSON.parse(fs.readTextSync(path)) as OfflineRecord | null;
      if (rec === null || rec === undefined || typeof rec !== 'object' ||
        rec.detail === undefined || rec.detail === null || typeof rec.detail !== 'object' ||
        !(rec.detail.blocks instanceof Array)) {
        return null;
      }
      if (rec.images !== undefined && !(rec.images instanceof Array)) {
        return null;
      }
      return rec;
    } catch (e) {
      return null;
    }
  }

  private static readMeta(path: string): PostItem | null {
    try {
      const item: PostItem | null = JSON.parse(fs.readTextSync(path)) as PostItem | null;
      if (item === null || item === undefined || typeof item !== 'object') {
        return null;
      }
      return item;
    } catch (e) {
      return null;
    }
  }

  /** 读取离线详情；图片 src 已改写为 file:// 本地路径 */
  static load(id: string): PostDetail | null {
    try {
      const path: string = OfflineService.dir + '/' + id + '/detail.json';
      if (!fs.accessSync(path)) {
        return null;
      }
      const rec: OfflineRecord | null = OfflineService.readRecord(path);
      if (rec === null) {
        return null;
      }
      const detail: PostDetail = rec.detail;
      const images: OfflineImage[] = rec.images !== undefined && rec.images instanceof Array ?
        rec.images : [];
      for (let i = 0; i < images.length; i++) {
        if (typeof images[i].src !== 'string' || typeof images[i].file !== 'string') {
          continue;
        }
        const local: string = 'file://' + images[i].file;
        if (detail.cover === images[i].src) {
          detail.cover = local;
        }
        for (let j = 0; j < detail.blocks.length; j++) {
          const block: ContentBlock | undefined = detail.blocks[j];
          if (block !== undefined && block !== null && block.src === images[i].src) {
            block.src = local;
          }
        }
      }
      return detail;
    } catch (e) {
      return null;
    }
  }

  static has(id: string): boolean {
    try {
      const path: string = OfflineService.dir + '/' + id + '/detail.json';
      return fs.accessSync(path) && OfflineService.readRecord(path) !== null;
    } catch (e) {
      return false;
    }
  }

  /** 已缓存条目列表（按保存时间倒序） */
  static entries(): OfflineEntry[] {
    const out: OfflineEntry[] = [];
    try {
      const ids: string[] = fs.listFileSync(OfflineService.dir);
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] === 'queue.json') {
          continue;
        }
        const dir: string = OfflineService.dir + '/' + ids[i];
        try {
          if (!fs.statSync(dir).isDirectory()) {
            continue;
          }
          const metaPath: string = dir + '/meta.json';
          const detailPath: string = dir + '/detail.json';
          if (!fs.accessSync(detailPath)) {
            continue;
          }
          const rec: OfflineRecord | null = OfflineService.readRecord(detailPath);
          if (rec === null) {
            continue;
          }
          const e: OfflineEntry = new OfflineEntry();
          e.id = ids[i];
          e.size = OfflineService.dirSize(dir);
          let title: string = typeof rec.detail.title === 'string' ? rec.detail.title : '';
          let cover: string = typeof rec.detail.cover === 'string' ? rec.detail.cover : '';
          if (fs.accessSync(metaPath)) {
            const item: PostItem | null = OfflineService.readMeta(metaPath);
            if (item !== null) {
              if (typeof item.title === 'string' && item.title.length > 0) {
                title = item.title;
              }
              if (typeof item.cover === 'string') {
                cover = item.cover;
              }
            }
          }
          e.title = title.length > 0 ? title : '未命名内容';
          e.cover = cover;
          e.savedAt = typeof rec.savedAt === 'number' && isFinite(rec.savedAt) ? rec.savedAt : 0;
          out.push(e);
        } catch (err) {
          continue;
        }
      }
    } catch (e) {
      return out;
    }
    out.sort((a: OfflineEntry, b: OfflineEntry) => b.savedAt - a.savedAt);
    return out;
  }

  static count(): number {
    return OfflineService.entries().length;
  }

  static size(): number {
    return OfflineService.dirSize(OfflineService.dir);
  }

  static remove(id: string): void {
    OfflineService.cancelTokensForId(id);
    for (let i = OfflineService.queue.length - 1; i >= 0; i--) {
      if (OfflineService.queue[i].item.id === id) {
        OfflineService.queue.splice(i, 1);
      }
    }
    OfflineService.persist();
    OfflineService.publish();
    OfflineService.removeDir(OfflineService.dir + '/' + id);
  }

  static clear(): number {
    for (let i = 0; i < OfflineService.queue.length; i++) {
      OfflineService.markCancelled(OfflineService.queue[i]);
    }
    OfflineService.queue = [];
    OfflineService.persist();
    OfflineService.publish();
    let n: number = 0;
    try {
      const ids: string[] = fs.listFileSync(OfflineService.dir);
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] === 'queue.json' || ids[i].endsWith('.tmp')) {
          continue;
        }
        const path: string = OfflineService.dir + '/' + ids[i];
        try {
          if (!fs.statSync(path).isDirectory()) {
            continue;
          }
          OfflineService.removeDir(path);
          n++;
        } catch (err) {
          continue;
        }
      }
    } catch (e) {
      return n;
    }
    return n;
  }

  private static dirSize(dir: string): number {
    let total: number = 0;
    try {
      const files: string[] = fs.listFileSync(dir);
      for (let i = 0; i < files.length; i++) {
        const path: string = dir + '/' + files[i];
        const stat = fs.statSync(path);
        if (stat.isDirectory()) {
          total += OfflineService.dirSize(path);
        } else {
          total += stat.size;
        }
      }
    } catch (e) {
      return total;
    }
    return total;
  }

  private static removeDir(dir: string): void {
    try {
      if (!fs.accessSync(dir)) {
        return;
      }
      const files: string[] = fs.listFileSync(dir);
      for (let i = 0; i < files.length; i++) {
        const path: string = dir + '/' + files[i];
        const stat = fs.statSync(path);
        if (stat.isDirectory()) {
          OfflineService.removeDir(path);
        } else {
          fs.unlinkSync(path);
        }
      }
      fs.rmdirSync(dir);
    } catch (e) {
      console.warn('offline remove failed ' + dir);
    }
  }

  private static writeText(path: string, text: string): void {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
    } catch (e) {
      console.warn('offline write failed ' + path);
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (e) {
          console.warn('offline close failed ' + path);
        }
      }
    }
  }
}
