import { connection, http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SiteConfig } from '../common/SiteConfig';
import { Store } from './Store';
import { Diag } from './Diag';

const MRDS_IMAGE_MAX_DOWNLOAD_BYTES: number = 16 * 1024 * 1024;
const MRDS_IMAGE_MAX_DISK_BYTES: number = 128 * 1024 * 1024;
const MRDS_IMAGE_LOW_DISK_BYTES: number = 112 * 1024 * 1024;
const MRDS_IMAGE_MAINTENANCE_DELAY_MS: number = 1000;

interface MrdsImageDiskEntry {
  path: string;
  size: number;
  mtime: number;
}

/**
 * 图片加载器：
 * 站点图床（pic.utukdp.cn）返回的是 AES-128-CBC 加密后的图片字节（站点前端用 CryptoJS 解密），
 * 因此这里做 下载 -> AES 解密 -> ImageKit 解码 -> LRU 内存 + 磁盘缓存。
 * 密钥/IV 与站点 /usr/plugins/tbxw/js/zzz.js 中 decryptImage 保持一致。
 */
export class ImageLoader {
  private static readonly MAX_MEM: number = 36;
  private static readonly MAX_BYTES: number = 64 * 1024 * 1024;
  private static bytes: number = 0;
  private static mem: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  /** 已解码图片的宽高比（h/w），用于占位阶段就按真实比例排版，避免加载后跳动 */
  private static ratios: Map<string, number> = new Map<string, number>();
  private static lru: string[] = [];
  private static diskDir: string = '';
  private static tmpSeq: number = 0;
  private static diskBytes: number = 0;
  private static diskKnown: boolean = false;
  private static diskMaintenanceRunning: boolean = false;
  private static diskMaintenanceTimer: number = -1;
  private static diskMaintenanceRequested: boolean = false;
  /** 单飞清理 Promise：同一时刻只允许一个全目录扫描/淘汰流程。 */
  private static diskSweep: Promise<void> | null = null;
  /** 清理进行期间又有写入需要复查时记录的最新写入路径；空串表示无待复查。 */
  private static diskSweepPending: string = '';
  private static diskMutationSeq: number = 0;
  private static diskPathMutationSeq: Map<string, number> = new Map<string, number>();
  private static diskPathMutationBytes: Map<string, number> = new Map<string, number>();
  private static diskMutationPaths: string[] = [];
  private static diskProtectedPaths: Map<string, number> = new Map<string, number>();
  private static diskPathTails: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private static inflight: Map<string, Promise<image.PixelMap | undefined>> =
    new Map<string, Promise<image.PixelMap | undefined>>();
  /** M0 观测用：按 URL 统计正在进行的原始下载，不参与请求合并。 */
  private static activeDownloads: Map<string, number> = new Map<string, number>();
  /** 当前窗口的授权 guard；入口发起时捕获其函数引用，旧窗口请求不会被新窗口授权“复活”。 */
  private static sessionGuard: () => boolean = (): boolean => true;
  /** 窗口会话代次：用于隔离 in-flight 复用，旧窗口任务不得被新窗口加入或结束。 */
  private static sessionEpoch: number = 0;

  private static readonly KEY: Uint8Array = SiteConfig.IMAGE_KEY;
  private static readonly IV: Uint8Array = SiteConfig.IMAGE_IV;

  static init(ctx: common.UIAbilityContext): void {
    try {
      const dir: string = ctx.cacheDir + '/img';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      ImageLoader.diskDir = dir;
      ImageLoader.diskBytes = -1;
      ImageLoader.diskKnown = false;
      ImageLoader.scheduleDiskSweep('');
    } catch (e) {
      console.warn('ImageLoader disk cache off: ' + JSON.stringify(e));
    }
  }

  static setSessionGuard(guard: () => boolean): void {
    ImageLoader.sessionGuard = guard;
    ImageLoader.sessionEpoch++;
    ImageLoader.inflight.clear();
  }

  private static resolveGuard(isActive?: () => boolean): () => boolean {
    const session: () => boolean = ImageLoader.sessionGuard;
    if (isActive === undefined) {
      return session;
    }
    return (): boolean => session() && isActive();
  }

  /** 首帧后延迟扫描原缓存；由业务启动完成后的非阻塞调用触发。 */
  static scheduleStartupMaintenance(): void {
    if (ImageLoader.diskDir.length === 0 || ImageLoader.diskMaintenanceRunning ||
      ImageLoader.diskMaintenanceTimer >= 0 || ImageLoader.diskKnown) {
      return;
    }
    ImageLoader.diskMaintenanceTimer = setTimeout((): void => {
      ImageLoader.diskMaintenanceTimer = -1;
      ImageLoader.runDiskMaintenance();
    }, MRDS_IMAGE_MAINTENANCE_DELAY_MS);
  }

  static ratioOf(url: string): number {
    const r: number | undefined = ImageLoader.ratios.get(url);
    return r === undefined ? 0 : r;
  }

  static rememberRatio(url: string, width: number, height: number): void {
    if (width > 0 && height > 0) {
      ImageLoader.ratios.set(url, height / width);
    }
  }

  private static bucketWidth(width: number): number {
    if (width <= 0) {
      return 0;
    }
    if (width <= 200) {
      return 160;
    }
    if (width <= 360) {
      return 320;
    }
    if (width <= 520) {
      return 480;
    }
    if (width <= 800) {
      return 720;
    }
    return 1080;
  }

  private static keyOf(url: string, targetWidth: number): string {
    const w: number = ImageLoader.bucketWidth(targetWidth);
    return w > 0 ? url + '@' + w.toString() : url;
  }

  static cached(url: string, targetWidth: number = 0): image.PixelMap | undefined {
    const key: string = ImageLoader.keyOf(url, targetWidth);
    const hit: image.PixelMap | undefined = ImageLoader.mem.get(key);
    if (hit !== undefined) {
      ImageLoader.touch(key);
      Diag.imageMemHit();
    }
    return hit;
  }

  static async load(url: string, targetWidth: number,
    isActive?: () => boolean): Promise<image.PixelMap | undefined> {
    const guard: () => boolean = ImageLoader.resolveGuard(isActive);
    if (!guard()) {
      return undefined;
    }
    const key: string = ImageLoader.keyOf(url, targetWidth);
    const runningKey: string = ImageLoader.sessionEpoch.toString() + '|' + key;
    const hit: image.PixelMap | undefined = ImageLoader.cached(url, targetWidth);
    if (hit !== undefined) {
      return hit;
    }
    const running: Promise<image.PixelMap | undefined> | undefined = ImageLoader.inflight.get(runningKey);
    if (running !== undefined) {
      Diag.imageInflightJoin();
      return running;
    }
    const task: Promise<image.PixelMap | undefined> = ImageLoader.loadInternal(url, targetWidth, key, guard);
    ImageLoader.inflight.set(runningKey, task);
    try {
      return await task;
    } finally {
      ImageLoader.inflight.delete(runningKey);
    }
  }

  /** 离线缓存用：只下载/解密/落盘，不解码 */
  static async preload(url: string, isActive?: () => boolean): Promise<boolean> {
    const guard: () => boolean = ImageLoader.resolveGuard(isActive);
    if (!guard()) {
      return false;
    }
    if (url.length === 0) {
      return false;
    }
    const startedAt: number = Date.now();
    let ok: boolean = false;
    try {
      const cached: ArrayBuffer | undefined = await ImageLoader.readDisk(url);
      if (!guard()) {
        return false;
      }
      if (cached !== undefined && ImageLoader.isImage(cached)) {
        ok = true;
        return true;
      }
      const raw: ArrayBuffer | undefined = await ImageLoader.download(url, guard);
      if (raw === undefined || !guard()) {
        return false;
      }
      const plain: ArrayBuffer | undefined = await ImageLoader.normalize(raw);
      if (plain === undefined || !guard()) {
        return false;
      }
      await ImageLoader.writeDisk(url, plain);
      if (!guard()) {
        return false;
      }
      ok = true;
      return true;
    } catch (e) {
      return false;
    } finally {
      Diag.imagePreloadDone(ok, Date.now() - startedAt);
    }
  }

  /** 离线缓存：把解密后的原图写到指定文件（原子写） */
  static async saveTo(url: string, destPath: string,
    isActive?: () => boolean): Promise<boolean> {
    const guard: () => boolean = ImageLoader.resolveGuard(isActive);
    if (!guard()) {
      return false;
    }
    try {
      let buf: ArrayBuffer | undefined = await ImageLoader.readDisk(url);
      if (!guard()) {
        return false;
      }
      if (buf !== undefined && !ImageLoader.isImage(buf)) {
        buf = undefined;
      }
      if (buf === undefined) {
        if (!guard()) {
          return false;
        }
        const raw: ArrayBuffer | undefined = await ImageLoader.download(url, guard);
        if (raw === undefined || !guard()) {
          return false;
        }
        const plain: ArrayBuffer | undefined = await ImageLoader.normalize(raw);
        if (plain === undefined || !guard()) {
          return false;
        }
        buf = plain;
        await ImageLoader.writeDisk(url, plain);
        if (!guard()) {
          return false;
        }
      }
      if (!guard()) {
        return false;
      }
      return await ImageLoader.writeFileAtomic(destPath, buf);
    } catch (e) {
      return false;
    }
  }

  /** 离线读取本地图片（file:// 路径） */
  static async loadLocal(path: string, targetWidth: number): Promise<image.PixelMap | undefined> {
    const key: string = ImageLoader.keyOf('file://' + path, targetWidth);
    const hit: image.PixelMap | undefined = ImageLoader.mem.get(key);
    if (hit !== undefined) {
      ImageLoader.touch(key);
      return hit;
    }
    try {
      const buf: ArrayBuffer | undefined = await ImageLoader.readImageFile(path);
      if (buf === undefined) {
        return undefined;
      }
      return await ImageLoader.decode(buf, key, path, targetWidth);
    } catch (e) {
      return undefined;
    }
  }

  private static async loadInternal(url: string, targetWidth: number, key: string,
    guard: () => boolean): Promise<image.PixelMap | undefined> {
    const startedAt: number = Date.now();
    let ok: boolean = false;
    try {
      let buffer: ArrayBuffer | undefined = await ImageLoader.readDisk(url);
      if (!guard()) {
        return undefined;
      }
      if (buffer !== undefined && !ImageLoader.isImage(buffer)) {
        buffer = undefined;
      }
      if (buffer === undefined) {
        if (!guard()) {
          return undefined;
        }
        Diag.imageNetworkLoad();
        const raw: ArrayBuffer | undefined = await ImageLoader.download(url, guard);
        if (raw === undefined || !guard()) {
          return undefined;
        }
        const plain: ArrayBuffer | undefined = await ImageLoader.normalize(raw);
        if (plain === undefined || !guard()) {
          return undefined;
        }
        buffer = plain;
        await ImageLoader.writeDisk(url, plain);
        if (!guard()) {
          return undefined;
        }
      } else {
        Diag.imageDiskHit();
      }
      if (!guard()) {
        return undefined;
      }
      const pm: image.PixelMap | undefined = await ImageLoader.decode(buffer, key, url, targetWidth);
      ok = pm !== undefined;
      return pm;
    } catch (e) {
      return undefined;
    } finally {
      Diag.imageLoadDone(ok, Date.now() - startedAt);
    }
  }

  /** 站点图床返回 AES-128-CBC 密文，先识别文件头，非图片则解密 */
  private static async normalize(raw: ArrayBuffer): Promise<ArrayBuffer | undefined> {
    if (ImageLoader.isImage(raw)) {
      return raw;
    }
    const startedAt: number = Date.now();
    let ok: boolean = false;
    try {
      const generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES128');
      const keyBlob: cryptoFramework.DataBlob = { data: ImageLoader.KEY };
      const symKey: cryptoFramework.SymKey = await generator.convertKey(keyBlob);
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
      const ivBlob: cryptoFramework.DataBlob = { data: ImageLoader.IV };
      const spec: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: ivBlob };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, spec);
      const input: cryptoFramework.DataBlob = { data: new Uint8Array(raw) };
      const output: cryptoFramework.DataBlob = await cipher.doFinal(input);
      if (output.data !== undefined && output.data.length > 600) {
        ok = true;
        return output.data.buffer as ArrayBuffer;
      }
    } catch (e) {
      const err = e as BusinessError;
      console.warn('aes fail: ' + err.message);
    } finally {
      Diag.imageNormalizeDone(ok, Date.now() - startedAt);
    }
    return undefined;
  }

  private static isImage(buf: ArrayBuffer): boolean {
    if (buf.byteLength < 12) {
      return false;
    }
    const b: Uint8Array = new Uint8Array(buf);
    if (b[0] === 0xFF && b[1] === 0xD8) {
      return true;
    }
    if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4E && b[3] === 0x47) {
      return true;
    }
    if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) {
      return true;
    }
    if (b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46) {
      return true;
    }
    return false;
  }

  private static async decode(buffer: ArrayBuffer, key: string, diskUrl: string, targetWidth: number): Promise<image.PixelMap | undefined> {
    const startedAt: number = Date.now();
    let ok: boolean = false;
    let src: image.ImageSource | null = null;
    try {
      src = image.createImageSource(buffer);
      const info: image.ImageInfo = await src.getImageInfo();
      const ratio: number = info.size.height / info.size.width;
      const w: number = Math.min(ImageLoader.bucketWidth(targetWidth), info.size.width);
      const h: number = Math.max(1, Math.round(w * ratio));
      const opts: image.DecodingOptions = { desiredSize: { width: w, height: h } };
      const pm: image.PixelMap = await src.createPixelMap(opts);
      const cached: image.PixelMap = ImageLoader.putMem(key, pm);
      ok = true;
      return cached;
    } catch (e) {
      const err = e as BusinessError;
      console.warn('decode fail ' + diskUrl + ': ' + err.message);
      await ImageLoader.deleteDisk(diskUrl);
      return undefined;
    } finally {
      Diag.imageDecodeDone(ok, Date.now() - startedAt);
      if (src !== null) {
        src.release().catch(() => {
        });
      }
    }
  }

  private static async download(url: string,
    isActive?: () => boolean): Promise<ArrayBuffer | undefined> {
    const startedAt: number = Date.now();
    const guard: () => boolean = isActive !== undefined ? isActive : ImageLoader.sessionGuard;
    if (!guard()) {
      return undefined;
    }
    const active: number = ImageLoader.activeDownloads.get(url) ?? 0;
    const duplicate: boolean = active > 0;
    ImageLoader.activeDownloads.set(url, active + 1);
    let ok: boolean = false;
    try {
      for (let attempt = 0; attempt < 3; attempt++) {
        if (!guard()) {
          return undefined;
        }
        const req: http.HttpRequest = http.createHttp();
        try {
          const header: Record<string, string> = {
            'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
            'Referer': Store.baseUrl() + '/',
            'Accept': 'image/avif,image/webp,image/jpeg,image/png,*/*'
          };
          const opts: http.HttpRequestOptions = {
            method: http.RequestMethod.GET,
            header: header,
            expectDataType: http.HttpDataType.ARRAY_BUFFER,
            connectTimeout: 10000,
            readTimeout: 20000,
            usingCache: false,
            usingProxy: false,
            maxLimit: MRDS_IMAGE_MAX_DOWNLOAD_BYTES,
            addressFamily: http.AddressFamily.ONLY_V4
          };
          if (Store.proxyEnabled()) {
            const proxy: connection.HttpProxy = {
              host: Store.proxyHost(),
              port: Store.proxyPort(),
              exclusionList: []
            };
            opts.usingProxy = proxy;
          }
          const res: http.HttpResponse = await req.request(url, opts);
          if (!guard()) {
            return undefined;
          }
          if (res.responseCode >= 200 && res.responseCode < 300 && res.result instanceof ArrayBuffer) {
            const buf: ArrayBuffer = res.result as ArrayBuffer;
            if (buf.byteLength > MRDS_IMAGE_MAX_DOWNLOAD_BYTES) {
              return undefined;
            }
            if (buf.byteLength > 600) {
              ok = true;
              return buf;
            }
          }
        } catch (e) {
          if (!guard()) {
            return undefined;
          }
          const err: BusinessError = e as BusinessError;
          console.info('image retry ' + attempt + ' code=' + (err.code ?? -1).toString());
        } finally {
          req.destroy();
        }
        if (attempt < 2) {
          await ImageLoader.sleep(150 + attempt * 250);
          if (!guard()) {
            return undefined;
          }
        }
      }
      return undefined;
    } finally {
      const left: number = ImageLoader.activeDownloads.get(url) ?? 1;
      if (left <= 1) {
        ImageLoader.activeDownloads.delete(url);
      } else {
        ImageLoader.activeDownloads.set(url, left - 1);
      }
      Diag.imageDownloadDone(ok, Date.now() - startedAt, duplicate);
    }
  }

  private static sleep(ms: number): Promise<void> {
    const p: Promise<void> = new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
    return p;
  }

  // ---------- 内存 LRU ----------
  private static putMem(key: string, pm: image.PixelMap): image.PixelMap {
    const existing: image.PixelMap | undefined = ImageLoader.mem.get(key);
    if (existing !== undefined) {
      ImageLoader.touch(key);
      // 保留缓存中的原始实例，新解码的重复对象不再被任何地方引用，交给 GC。
      return existing;
    }
    ImageLoader.mem.set(key, pm);
    ImageLoader.lru.push(key);
    ImageLoader.bytes += ImageLoader.sizeOf(pm);
    ImageLoader.trim();
    const kept: image.PixelMap | undefined = ImageLoader.mem.get(key);
    return kept !== undefined ? kept : pm;
  }

  private static sizeOf(pm: image.PixelMap): number {
    try {
      return pm.getPixelBytesNumber();
    } catch (e) {
      return 0;
    }
  }

  /**
   * 共享 PixelMap 所有权约定：同一实例可能同时被 Image 组件或加载调用方持有。
   * 淘汰、低内存裁剪与整体清空都只撤销缓存强引用并同步账本，不主动 release，
   * 让 GC/引用计数在最后一个使用者释放后回收，避免可见图被释放后出现空白或 use-after-release。
   */
  private static evictOldest(): boolean {
    if (ImageLoader.lru.length <= 1) {
      return false;
    }
    const old: string | undefined = ImageLoader.lru.shift();
    if (old === undefined) {
      return false;
    }
    const pm: image.PixelMap | undefined = ImageLoader.mem.get(old);
    ImageLoader.mem.delete(old);
    if (pm !== undefined) {
      ImageLoader.bytes -= ImageLoader.sizeOf(pm);
      if (ImageLoader.bytes < 0) {
        ImageLoader.bytes = 0;
      }
    }
    return true;
  }

  /** 按条数 + 字节双预算淘汰；只移除缓存引用，不强制释放可能仍在显示的共享 PixelMap */
  static trim(): void {
    while (ImageLoader.lru.length > 1 &&
      (ImageLoader.lru.length > ImageLoader.MAX_MEM || ImageLoader.bytes > ImageLoader.MAX_BYTES)) {
      if (!ImageLoader.evictOldest()) {
        break;
      }
    }
  }

  /** 内存告警时把缓存压到指定字节上限（保留最近使用的一半左右） */
  static trimToBytes(limit: number): void {
    const cap: number = limit > 0 ? limit : 0;
    while (ImageLoader.lru.length > 1 && ImageLoader.bytes > cap) {
      if (!ImageLoader.evictOldest()) {
        break;
      }
    }
  }

  /** 页面退出 / 低内存时整体移除缓存引用；账本归零，共享 PixelMap 由引用持有方与 GC 回收 */
  static releaseAll(): void {
    ImageLoader.mem.clear();
    ImageLoader.lru = [];
    ImageLoader.bytes = 0;
  }

  private static touch(url: string): void {
    const idx: number = ImageLoader.lru.indexOf(url);
    if (idx >= 0) {
      ImageLoader.lru.splice(idx, 1);
      ImageLoader.lru.push(url);
    }
  }

  // ---------- 磁盘缓存 ----------
  /** 两个独立种子/乘子的 32 位哈希拼成 64 位文件名，降低 FNV32 碰撞概率 */
  private static hash64(url: string): string {
    let h1: number = 0x811c9dc5;
    let h2: number = 0x9e3779b9;
    for (let i = 0; i < url.length; i++) {
      const c: number = url.charCodeAt(i);
      h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0;
      h2 = Math.imul(h2 ^ c, 0x85ebca6b) >>> 0;
    }
    h2 = (h2 ^ (url.length >>> 0)) >>> 0;
    return h1.toString(16).padStart(8, '0') + h2.toString(16).padStart(8, '0');
  }

  private static diskPath(url: string): string {
    return ImageLoader.diskDir + '/' + ImageLoader.hash64(url) + '.img';
  }

  private static async readDisk(url: string): Promise<ArrayBuffer | undefined> {
    if (ImageLoader.diskDir.length === 0) {
      return undefined;
    }
    return ImageLoader.readImageFile(ImageLoader.diskPath(url), MRDS_IMAGE_MAX_DOWNLOAD_BYTES);
  }

  private static async readImageFile(path: string, maxBytes?: number): Promise<ArrayBuffer | undefined> {
    ImageLoader.protectDiskPath(path);
    try {
      const file: fs.File = await fs.open(path, fs.OpenMode.READ_ONLY);
      try {
        const size: number = (await fs.stat(file.fd)).size;
        if (size <= 600 || (maxBytes !== undefined && size > maxBytes)) {
          return undefined;
        }
        const buf: ArrayBuffer = new ArrayBuffer(size);
        let total: number = 0;
        while (total < size) {
          const chunk: ArrayBuffer = total === 0 ? buf : new ArrayBuffer(size - total);
          const bytesRead: number = await fs.read(file.fd, chunk);
          if (bytesRead <= 0) {
            return undefined;
          }
          if (total > 0) {
            new Uint8Array(buf, total, bytesRead).set(new Uint8Array(chunk, 0, bytesRead));
          }
          total += bytesRead;
        }
        return buf;
      } finally {
        await fs.close(file);
      }
    } catch (e) {
      return undefined;
    } finally {
      ImageLoader.releaseDiskPath(path);
    }
  }

  private static async deleteDisk(url: string): Promise<void> {
    try {
      await fs.unlink(ImageLoader.diskPath(url));
    } catch (e) {
    }
  }

  private static nextTmpPath(target: string): string {
    ImageLoader.tmpSeq++;
    return target + '.tmp.' + Date.now().toString() + '.' + ImageLoader.tmpSeq.toString();
  }

  /** 循环写完整个 buffer：异步 write 可能短写 */
  private static async writeAll(fd: number, buf: ArrayBuffer): Promise<boolean> {
    try {
      const total: number = buf.byteLength;
      let written: number = 0;
      while (written < total) {
        const chunk: ArrayBuffer = written === 0 ? buf : buf.slice(written);
        const n: number = await fs.write(fd, chunk);
        if (n <= 0) {
          return false;
        }
        written += n;
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  /** 同目录唯一临时文件写完并关闭后再 rename 原子替换；失败清理临时文件，不留下半写目标 */
  private static async writeFileAtomic(target: string, buf: ArrayBuffer): Promise<boolean> {
    const tmp: string = ImageLoader.nextTmpPath(target);
    let file: fs.File | undefined = undefined;
    let renamed: boolean = false;
    try {
      file = await fs.open(tmp, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      if (!(await ImageLoader.writeAll(file.fd, buf))) {
        return false;
      }
      await fs.close(file);
      file = undefined;
      await fs.rename(tmp, target);
      renamed = true;
      return true;
    } catch (e) {
      return false;
    } finally {
      if (file !== undefined) {
        try {
          await fs.close(file);
        } catch (e) {
        }
      }
      if (!renamed) {
        try {
          await fs.unlink(tmp);
        } catch (e) {
        }
      }
    }
  }

  private static async writeDisk(url: string, buf: ArrayBuffer): Promise<void> {
    if (ImageLoader.diskDir.length === 0) {
      return;
    }
    const target: string = ImageLoader.diskPath(url);
    let written: boolean = false;
    await ImageLoader.enqueueDiskPath(target, async (): Promise<void> => {
      ImageLoader.protectDiskPath(target);
      try {
        written = await ImageLoader.writeFileAtomic(target, buf);
        if (written) {
          ImageLoader.noteDiskWrite(target, buf.byteLength);
        }
      } finally {
        ImageLoader.releaseDiskPath(target);
      }
    });
    if (!written) {
      console.warn('disk write fail: ' + target);
      return;
    }
  }

  /** 写盘成功后只更新内存估算；估算未知或超过高水位时调度异步校准。 */
  private static noteDiskWrite(protectedPath: string, bytes: number): void {
    ImageLoader.diskMutationSeq++;
    if (!ImageLoader.diskPathMutationSeq.has(protectedPath)) {
      ImageLoader.diskMutationPaths.push(protectedPath);
    }
    ImageLoader.diskPathMutationSeq.set(protectedPath, ImageLoader.diskMutationSeq);
    ImageLoader.diskPathMutationBytes.set(protectedPath, bytes);
    if (ImageLoader.diskBytes < 0) {
      ImageLoader.scheduleDiskSweep(protectedPath);
      return;
    }
    ImageLoader.diskBytes += Math.max(0, bytes);
    if (ImageLoader.diskBytes > MRDS_IMAGE_MAX_DISK_BYTES) {
      ImageLoader.scheduleDiskSweep(protectedPath);
    }
  }

  /** 同一路径的写入替换与维护删除串行化，避免扫描删除覆盖刚写入的新图。 */
  private static enqueueDiskPath(path: string, task: () => Promise<void>): Promise<void> {
    const previous: Promise<void> = ImageLoader.diskPathTails.get(path) ?? Promise.resolve();
    const run: Promise<void> = previous.then(task, task);
    const tail: Promise<void> = run.catch((): void => {
    });
    ImageLoader.diskPathTails.set(path, tail);
    tail.then((): void => {
      if (ImageLoader.diskPathTails.get(path) === tail) {
        ImageLoader.diskPathTails.delete(path);
      }
    });
    return run;
  }

  private static protectDiskPath(path: string): void {
    const count: number = ImageLoader.diskProtectedPaths.get(path) ?? 0;
    ImageLoader.diskProtectedPaths.set(path, count + 1);
  }

  private static releaseDiskPath(path: string): void {
    const count: number = ImageLoader.diskProtectedPaths.get(path) ?? 0;
    if (count <= 1) {
      ImageLoader.diskProtectedPaths.delete(path);
    } else {
      ImageLoader.diskProtectedPaths.set(path, count - 1);
    }
  }

  private static scheduleDiskMaintenance(): void {
    ImageLoader.scheduleDiskSweep('');
  }

  /** 单飞调度：清理期间到达的写入合并为结束后的一次复查，并保留最新写入路径用于保护。 */
  private static scheduleDiskSweep(protectedPath: string): void {
    if (ImageLoader.diskDir.length === 0) {
      return;
    }
    if (ImageLoader.diskSweep !== null) {
      if (protectedPath.length > 0) {
        ImageLoader.diskSweepPending = protectedPath;
      }
      return;
    }
    ImageLoader.diskSweepPending = '';
    ImageLoader.startDiskSweep(protectedPath);
  }

  private static startDiskSweep(protectedPath: string): Promise<void> {
    const sweep: Promise<void> = ImageLoader.runDiskSweep(protectedPath);
    let tracked: Promise<void> = Promise.resolve();
    tracked = sweep.catch((): void => {
    }).then((): void => {
      if (ImageLoader.diskSweep === tracked) {
        ImageLoader.diskSweep = null;
        const next: string = ImageLoader.diskSweepPending;
        ImageLoader.diskSweepPending = '';
        if (next.length > 0) {
          ImageLoader.scheduleDiskSweep(next);
        }
      }
    });
    ImageLoader.diskSweep = tracked;
    return tracked;
  }

  /** 兼容原维护入口：若已有清理在跑则复用，否则立即启动一次校准。 */
  private static runDiskMaintenance(): Promise<void> {
    if (ImageLoader.diskSweep !== null) {
      return ImageLoader.diskSweep;
    }
    ImageLoader.diskSweepPending = '';
    return ImageLoader.startDiskSweep('');
  }

  private static async runDiskSweep(protectedPath: string): Promise<void> {
    if (ImageLoader.diskDir.length === 0 || ImageLoader.diskMaintenanceRunning) {
      return;
    }
    ImageLoader.diskMaintenanceRunning = true;
    ImageLoader.diskMaintenanceRequested = false;
    const scanStartSeq: number = ImageLoader.diskMutationSeq;
    try {
      const names: string[] = await fs.listFile(ImageLoader.diskDir);
      const entries: MrdsImageDiskEntry[] = [];
      const scannedSizes: Map<string, number> = new Map<string, number>();
      let total: number = 0;
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        if (!name.endsWith('.img')) {
          continue;
        }
        const path: string = ImageLoader.diskDir + '/' + name;
        try {
          const stat: fs.Stat = await fs.stat(path);
          if (!stat.isFile()) {
            continue;
          }
          entries.push({ path: path, size: stat.size, mtime: stat.mtime });
          scannedSizes.set(path, stat.size);
          total += stat.size;
        } catch (e) {
        }
      }
      const initialMerged: number = ImageLoader.mergeScannedTotal(total, scannedSizes, scanStartSeq);
      if (initialMerged <= MRDS_IMAGE_MAX_DISK_BYTES) {
        ImageLoader.finishDiskMaintenance(initialMerged);
        return;
      }
      entries.sort((a: MrdsImageDiskEntry, b: MrdsImageDiskEntry): number => {
        if (a.mtime !== b.mtime) {
          return a.mtime - b.mtime;
        }
        if (a.path < b.path) {
          return -1;
        }
        if (a.path > b.path) {
          return 1;
        }
        return 0;
      });
      for (let i = 0; i < entries.length; i++) {
        const merged: number = ImageLoader.mergeScannedTotal(total, scannedSizes, scanStartSeq);
        if (merged <= MRDS_IMAGE_LOW_DISK_BYTES) {
          break;
        }
        const entry: MrdsImageDiskEntry = entries[i];
        if (entry.path === protectedPath ||
          (ImageLoader.diskSweepPending.length > 0 && entry.path === ImageLoader.diskSweepPending)) {
          continue;
        }
        if ((ImageLoader.diskProtectedPaths.get(entry.path) ?? 0) > 0) {
          continue;
        }
        if ((ImageLoader.diskPathMutationSeq.get(entry.path) ?? 0) > scanStartSeq) {
          // 该路径在扫描期间被新图替换：由按路径合并统一用最新大小覆盖扫描值。
          continue;
        }
        let removed: boolean = false;
        await ImageLoader.enqueueDiskPath(entry.path, async (): Promise<void> => {
          if ((ImageLoader.diskPathMutationSeq.get(entry.path) ?? 0) > scanStartSeq) {
            return;
          }
          try {
            await fs.unlink(entry.path);
            removed = true;
          } catch (e) {
          }
        });
        if (removed) {
          total -= entry.size;
          scannedSizes.delete(entry.path);
        }
      }
      const finalTotal: number = ImageLoader.mergeScannedTotal(total, scannedSizes, scanStartSeq);
      ImageLoader.finishDiskMaintenance(finalTotal);
    } catch (e) {
      ImageLoader.diskKnown = false;
    } finally {
      ImageLoader.diskMaintenanceRunning = false;
    }
  }

  /**
   * 按路径合并扫描结果与扫描期间的覆盖写入：
   * - 扫描值可能来自写入前/写入后的任意版本，先扣除该路径的扫描大小；
   * - 再记入该路径最后一次成功写入的大小，同路径多次写入不会重复累计。
   */
  private static mergeScannedTotal(rawTotal: number, scannedSizes: Map<string, number>,
    scanStartSeq: number): number {
    let total: number = rawTotal;
    for (let i = 0; i < ImageLoader.diskMutationPaths.length; i++) {
      const path: string = ImageLoader.diskMutationPaths[i];
      if ((ImageLoader.diskPathMutationSeq.get(path) ?? 0) <= scanStartSeq) {
        continue;
      }
      const scanned: number = scannedSizes.get(path) ?? 0;
      const latest: number = ImageLoader.diskPathMutationBytes.get(path) ?? 0;
      total = total - scanned + latest;
    }
    return Math.max(0, total);
  }

  /** 一次维护完成后清空本轮已并入账本的路径变更记录，避免 Map 随写入批次增长。 */
  private static finishDiskMaintenance(total: number): void {
    ImageLoader.diskBytes = total;
    if (total > MRDS_IMAGE_MAX_DISK_BYTES) {
      ImageLoader.diskKnown = false;
      ImageLoader.diskMaintenanceRequested = true;
    } else {
      ImageLoader.diskKnown = true;
      ImageLoader.diskMaintenanceRequested = false;
    }
    ImageLoader.diskPathMutationSeq.clear();
    ImageLoader.diskPathMutationBytes.clear();
    ImageLoader.diskMutationPaths = [];
  }

}
