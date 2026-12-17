import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { http } from '@kit.NetworkKit';

export class VideoDownload {
  itemId: string = '';
  taskId: string = '';
  title: string = '';
  dir: string = '';
  cache: string = '';
  status: string = 'queued';
  progress: number = 0;
  ivHex: string = '';
}

/**
 * 离线视频：走系统 AVDownloaderManager（API 26）。
 * - 系统缓存目录可能被清理，完成后复制到 filesDir/videos/<itemId>；
 * - 播放时用 media.createMediaSourceWithDirectory(dir) 交给 AVPlayer；
 * - 进度/状态通过 AppStorage 暴露给设置页。
 */
export class VideoDownloadService {
  private static dir: string = '';
  private static manager: media.AVDownloaderManager | null = null;
  private static tasks: VideoDownload[] = [];
  private static ready: boolean = false;
  private static timer: number = -1;

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    VideoDownloadService.dir = ctx.filesDir + '/videos';
    try {
      if (!fs.accessSync(VideoDownloadService.dir)) {
        fs.mkdirSync(VideoDownloadService.dir);
      }
    } catch (e) {
      console.warn('VDL create dir failed');
    }
    VideoDownloadService.load();
    try {
      const mgr: media.AVDownloaderManager = await media.createAVDownloaderManager();
      VideoDownloadService.manager = mgr;
      mgr.onProgressChange((taskId: string, progress: number) => {
        const t: VideoDownload | null = VideoDownloadService.byTask(taskId);
        if (t !== null) {
          t.progress = progress;
          t.status = 'running';
          console.info('VDL progress ' + t.itemId + ' ' + progress.toString());
          if (t.cache.length === 0 && VideoDownloadService.manager !== null) {
            try {
              t.cache = VideoDownloadService.manager.getTaskCacheDirectory(taskId);
            } catch (e) {
              console.warn('cache dir not ready');
            }
          }
          VideoDownloadService.persist();
          VideoDownloadService.publish();
        }
      });
      mgr.onStatusChange((taskId: string, state: media.AVDownloadTaskState) => {
        const t: VideoDownload | null = VideoDownloadService.byTask(taskId);
        if (t === null) {
          return;
        }
        t.status = state.toString();
        console.info('VDL state ' + t.itemId + ' ' + t.status + ' cache=' + t.cache);
        if (VideoDownloadService.manager !== null && t.cache.length === 0) {
          try {
            t.cache = VideoDownloadService.manager.getTaskCacheDirectory(taskId);
          } catch (e) {
            console.warn('cache dir missing at state ' + t.status);
          }
        }
        VideoDownloadService.persist();
        VideoDownloadService.publish();
        if (t.status === 'completed') {
          VideoDownloadService.finish(t);
        }
      });
      mgr.allowsCellularAccess(true);
      VideoDownloadService.ready = true;
      VideoDownloadService.startPoll();
      console.info('VDL manager ready');
    } catch (e) {
      console.warn('VDL init failed: ' + JSON.stringify(e));
    }
    VideoDownloadService.publish();
  }

  static isReady(): boolean {
    return VideoDownloadService.ready;
  }

  static list(): VideoDownload[] {
    return VideoDownloadService.tasks;
  }

  static count(): number {
    let n: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].status === 'completed') {
        n++;
      }
    }
    return n;
  }

  static dirOf(itemId: string): string {
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.itemId === itemId && t.status === 'completed' && t.dir.length > 0) {
        return t.dir;
      }
    }
    return '';
  }

  static taskOf(itemId: string): VideoDownload | null {
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].itemId === itemId) {
        return VideoDownloadService.tasks[i];
      }
    }
    return null;
  }

  static async enqueue(itemId: string, url: string, title: string): Promise<boolean> {
    if (VideoDownloadService.manager === null || itemId.length === 0 || url.length === 0) {
      return false;
    }
    if (VideoDownloadService.taskOf(itemId) !== null) {
      return false;
    }
    try {
      const source: media.MediaSource = media.createMediaSourceWithUrl(url, { 'User-Agent': 'Mozilla/5.0' });
      const taskId: string = VideoDownloadService.manager.addAVDownloadTask(source);
      console.info('VDL add ' + itemId + ' task=' + taskId);
      const t: VideoDownload = new VideoDownload();
      t.itemId = itemId;
      t.taskId = taskId;
      t.title = title;
      t.status = 'queued';
      VideoDownloadService.tasks.push(t);
      VideoDownloadService.captureKey(t, url);
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      VideoDownloadService.startPoll();
      return true;
    } catch (e) {
      console.warn('video download add failed: ' + JSON.stringify(e));
      return false;
    }
  }

  /** 把下载目录里的 ts 分片解密后按序合并成单个 video.ts，供导出 */
  static async mergedPath(itemId: string): Promise<string> {
    const dir: string = VideoDownloadService.dirOf(itemId);
    if (dir.length === 0) {
      return '';
    }
    const out: string = dir + '/video.ts';
    const parts: string[] = [];
    VideoDownloadService.collectTs(dir, parts);
    parts.sort((a: string, b: string) => VideoDownloadService.tsIndex(a) - VideoDownloadService.tsIndex(b));
    if (parts.length === 0) {
      return '';
    }
    try {
      let expected: number = 0;
      for (let i = 0; i < parts.length; i++) {
        expected += fs.statSync(parts[i]).size;
      }
      if (fs.accessSync(out) && fs.statSync(out).size > expected * 0.9) {
        // 已合并（解密后体积会略小于密文总和）
        return out;
      }
    } catch (e) {
      return '';
    }
    const task: VideoDownload | null = VideoDownloadService.taskOf(itemId);
    if (task === null) {
      return '';
    }
    const keyInfo: HlsKey = await VideoDownloadService.readKey(dir, task);
    try {
      if (fs.accessSync(out)) {
        fs.unlinkSync(out);
      }
      const w = fs.openSync(out, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      for (let i = 0; i < parts.length; i++) {
        await VideoDownloadService.appendDecrypted(parts[i], w.fd, keyInfo);
      }
      fs.closeSync(w);
      return out;
    } catch (e) {
      console.warn('merge ts failed ' + JSON.stringify(e));
      return '';
    }
  }

  private static async readKey(dir: string, task: VideoDownload): Promise<HlsKey> {
    const info: HlsKey = new HlsKey();
    const m3u8: string = VideoDownloadService.findM3u8(dir);
    if (m3u8.length === 0) {
      return info;
    }
    try {
      const text: string = fs.readTextSync(m3u8);
      const uri: RegExpMatchArray | null = text.match(/URI="([^"]+)"/);
      const iv: RegExpMatchArray | null = text.match(/IV=0x([0-9a-fA-F]+)/);
      if (uri !== null) {
        info.uri = uri[1];
      }
      if (iv !== null) {
        info.iv = iv[1];
      }
      if (task.ivHex.length > 0) {
        info.iv = task.ivHex;
      }
      const keyFile: string = dir + '/key.bin';
      if (fs.accessSync(keyFile)) {
        const kf = fs.openSync(keyFile, fs.OpenMode.READ_ONLY);
        const kb: ArrayBuffer = new ArrayBuffer(16);
        fs.readSync(kf.fd, kb);
        fs.closeSync(kf);
        info.key = new Uint8Array(kb);
        return info;
      }
      if (info.uri.length > 0) {
        info.key = await VideoDownloadService.fetchKey(info.uri);
        if (info.key.length === 16) {
          const kf = fs.openSync(keyFile, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
          fs.writeSync(kf.fd, info.key.buffer as ArrayBuffer);
          fs.closeSync(kf);
        }
      }
    } catch (e) {
      console.warn('read key failed ' + JSON.stringify(e));
    }
    return info;
  }

  private static findM3u8(dir: string): string {
    try {
      const names: string[] = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        const p: string = dir + '/' + names[i];
        if (fs.statSync(p).isDirectory()) {
          const found: string = VideoDownloadService.findM3u8(p);
          if (found.length > 0) {
            return found;
          }
        } else if (names[i].endsWith('.m3u8')) {
          return p;
        }
      }
    } catch (e) {
    }
    return '';
  }

  /** 下载开始时就抓取 key 并落盘，避免导出时 token 过期 */
  private static async captureKey(task: VideoDownload, playlist: string): Promise<void> {
    try {
      const req = http.createHttp();
      const res: http.HttpResponse = await req.request(playlist, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: 15000
      });
      req.destroy();
      if (res.responseCode < 200 || res.responseCode >= 300 || typeof res.result !== 'string') {
        return;
      }
      const text: string = res.result as string;
      const uri: RegExpMatchArray | null = text.match(/URI="([^"]+)"/);
      const iv: RegExpMatchArray | null = text.match(/IV=0x([0-9a-fA-F]+)/);
      if (iv !== null) {
        task.ivHex = iv[1];
      }
      if (uri === null) {
        return;
      }
      const key: Uint8Array = await VideoDownloadService.fetchKey(uri[1]);
      if (key.length !== 16) {
        return;
      }
      const dir: string = VideoDownloadService.dir + '/' + task.itemId;
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      const kf = fs.openSync(dir + '/key.bin', fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(kf.fd, key.buffer as ArrayBuffer);
      fs.closeSync(kf);
      VideoDownloadService.persist();
      console.info('VDL key captured ' + task.itemId);
    } catch (e) {
      console.warn('VDL key capture failed');
    }
  }

  private static async fetchKey(uri: string): Promise<Uint8Array> {
    const req = http.createHttp();
    try {
      const res: http.HttpResponse = await req.request(uri, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 15000
      });
      if (res.responseCode >= 200 && res.responseCode < 300 && res.result instanceof ArrayBuffer) {
        return new Uint8Array(res.result as ArrayBuffer);
      }
    } catch (e) {
      console.warn('fetch key failed');
    } finally {
      req.destroy();
    }
    return new Uint8Array(0);
  }

  private static async appendDecrypted(src: string, dstFd: number, info: HlsKey): Promise<void> {
    let size: number = 0;
    try {
      size = fs.statSync(src).size;
    } catch (e) {
      console.warn('VDL stat segment failed');
      return;
    }
    if (size <= 0) {
      return;
    }
    const buf: ArrayBuffer = new ArrayBuffer(size);
    let r: fs.File | null = null;
    let n: number = 0;
    try {
      r = fs.openSync(src, fs.OpenMode.READ_ONLY);
      n = fs.readSync(r.fd, buf);
    } catch (e) {
      console.warn('VDL read segment failed');
      return;
    } finally {
      if (r !== null) {
        try {
          fs.closeSync(r);
        } catch (e) {
          console.warn('VDL close segment failed');
        }
      }
    }
    if (n <= 0) {
      return;
    }
    if (info.key.length !== 16) {
      VideoDownloadService.writeSegment(dstFd, buf, 0, n);
      return;
    }
    try {
      const generator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES128');
      const symKey: cryptoFramework.SymKey = await generator.convertKey({ data: info.key });
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES128|CBC|PKCS7');
      const iv: Uint8Array = VideoDownloadService.hexToBytes(info.iv);
      const spec: cryptoFramework.IvParamsSpec = {
        algName: 'IvParamsSpec',
        iv: { data: iv }
      };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, spec);
      const out: cryptoFramework.DataBlob = await cipher.doFinal({ data: new Uint8Array(buf, 0, n) });
      if (out.data !== undefined && out.data.length > 0) {
        VideoDownloadService.writeSegment(dstFd, out.data.buffer as ArrayBuffer, 0, out.data.length);
      }
    } catch (e) {
      console.warn('decrypt segment failed');
      VideoDownloadService.writeSegment(dstFd, buf, 0, n);
    }
  }

  private static writeSegment(fd: number, data: ArrayBuffer, offset: number, length: number): void {
    try {
      fs.writeSync(fd, data, { offset: offset, length: length });
    } catch (e) {
      console.warn('VDL write segment failed');
    }
  }

  private static hexToBytes(hex: string): Uint8Array {
    const out: Uint8Array = new Uint8Array(16);
    for (let i = 0; i < 16 && i * 2 + 1 < hex.length; i++) {
      out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
    }
    return out;
  }

  private static collectTs(dir: string, out: string[]): void {
    try {
      const names: string[] = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        const p: string = dir + '/' + names[i];
        const stat = fs.statSync(p);
        if (stat.isDirectory()) {
          VideoDownloadService.collectTs(p, out);
        } else if (names[i].endsWith('.ts')) {
          out.push(p);
        }
      }
    } catch (e) {
    }
  }

  private static tsIndex(path: string): number {
    const name: string = path.substring(path.lastIndexOf('/') + 1);
    let i: number = name.length - 1;
    while (i >= 0 && name.charAt(i) >= '0' && name.charAt(i) <= '9') {
      i--;
    }
    const num: number = parseInt(name.substring(i + 1).replace('.ts', ''), 10);
    return isNaN(num) ? 0 : num;
  }

  /** 导出合并后的 video.ts 到用户选择的位置 */
  static async exportVideo(itemId: string, ctx: common.UIAbilityContext): Promise<string> {
    const src: string = await VideoDownloadService.mergedPath(itemId);
    if (src.length === 0) {
      return '';
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await documentPicker.save({
        newFileNames: ['mrds-' + itemId + '.ts']
      });
      if (uris.length === 0) {
        return '';
      }
      fs.copyFileSync(src, uris[0]);
      return uris[0];
    } catch (e) {
      console.warn('export failed ' + JSON.stringify(e));
      return '';
    }
  }

  static remove(itemId: string): void {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId);
    if (t === null) {
      return;
    }
    if (VideoDownloadService.manager !== null && t.taskId.length > 0) {
      try {
        VideoDownloadService.manager.removeDownloadTask(t.taskId);
      } catch (e) {
        console.warn('remove task failed');
      }
    }
    if (t.dir.length > 0) {
      VideoDownloadService.removeDir(t.dir);
    }
    const idx: number = VideoDownloadService.tasks.indexOf(t);
    if (idx >= 0) {
      VideoDownloadService.tasks.splice(idx, 1);
    }
    VideoDownloadService.persist();
    VideoDownloadService.publish();
  }

  private static async finish(t: VideoDownload): Promise<void> {
    if (VideoDownloadService.manager === null || t.dir.length > 0) {
      return;
    }
    try {
      const cache: string = t.cache.length > 0 ? t.cache :
        VideoDownloadService.manager.getTaskCacheDirectory(t.taskId);
      const target: string = VideoDownloadService.dir + '/' + t.itemId;
      if (fs.accessSync(target)) {
        VideoDownloadService.removeDir(target);
      }
      fs.mkdirSync(target);
      VideoDownloadService.copyDir(cache, target);
      t.dir = target;
      t.progress = 1;
      console.info('VDL copied ' + t.itemId + ' -> ' + target);
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      console.info('video downloaded ' + t.itemId + ' -> ' + target);
    } catch (e) {
      // 复制失败时退回系统缓存目录，至少能立即播放；缓存可能被系统清理
      if (t.cache.length > 0) {
        t.dir = t.cache;
        t.status = 'completed';
        console.info('VDL fallback cache ' + t.itemId + ' -> ' + t.cache);
      } else {
        t.status = 'failed';
      }
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      console.warn('VDL move failed: ' + JSON.stringify(e));
    }
  }

  private static copyDir(src: string, dst: string): void {
    try {
      const names: string[] = fs.listFileSync(src);
      for (let i = 0; i < names.length; i++) {
        const sp: string = src + '/' + names[i];
        const dp: string = dst + '/' + names[i];
        const stat = fs.statSync(sp);
        if (stat.isDirectory()) {
          if (!fs.accessSync(dp)) {
            fs.mkdirSync(dp);
          }
          VideoDownloadService.copyDir(sp, dp);
        } else {
          fs.copyFileSync(sp, dp);
        }
      }
    } catch (e) {
      console.warn('VDL copy dir failed');
    }
  }

  private static removeDir(path: string): void {
    try {
      const names: string[] = fs.listFileSync(path);
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        const stat = fs.statSync(p);
        if (stat.isDirectory()) {
          VideoDownloadService.removeDir(p);
        } else {
          fs.unlinkSync(p);
        }
      }
      fs.rmdirSync(path);
    } catch (e) {
      console.warn('remove video dir failed ' + path);
    }
  }

  /** 轮询兜底：部分设备 onStatusChange/onProgressChange 不稳定 */
  private static startPoll(): void {
    if (VideoDownloadService.timer >= 0) {
      return;
    }
    VideoDownloadService.timer = setInterval(() => {
      VideoDownloadService.poll();
    }, 2000);
  }

  private static poll(): void {
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (mgr === null) {
      return;
    }
    let active: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'completed' || t.status === 'failed') {
        continue;
      }
      active++;
      try {
        const state: media.AVDownloadTaskState = mgr.getTaskStatus(t.taskId);
        t.status = state.toString();
        try {
          t.progress = mgr.getTaskProgress(t.taskId);
        } catch (e) {
        }
        if (t.cache.length === 0) {
          try {
            t.cache = mgr.getTaskCacheDirectory(t.taskId);
          } catch (e) {
          }
        }
        console.info('VDL poll ' + t.itemId + ' ' + t.status + ' ' + t.progress.toString());
        if (t.status === 'completed') {
          VideoDownloadService.finish(t);
        }
        VideoDownloadService.persist();
        VideoDownloadService.publish();
      } catch (e) {
        // 任务终态后系统可能已清理：有缓存目录就复制，否则标记失败
        if (t.cache.length > 0) {
          VideoDownloadService.finish(t);
        } else {
          t.status = 'failed';
          VideoDownloadService.persist();
          VideoDownloadService.publish();
        }
      }
    }
    if (active === 0 && VideoDownloadService.timer >= 0) {
      clearInterval(VideoDownloadService.timer);
      VideoDownloadService.timer = -1;
    }
  }

  private static byTask(taskId: string): VideoDownload | null {
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].taskId === taskId) {
        return VideoDownloadService.tasks[i];
      }
    }
    return null;
  }

  private static publish(): void {
    let running: number = 0;
    let done: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].status === 'running') {
        running++;
      }
      if (VideoDownloadService.tasks[i].status === 'completed') {
        done++;
      }
    }
    AppStorage.setOrCreate<number>('videoDownloads', done);
    AppStorage.setOrCreate<number>('videoDownloading', running);
    let last: VideoDownload | null = null;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      last = VideoDownloadService.tasks[i];
    }
    if (last !== null) {
      AppStorage.setOrCreate<string>('videoDlItem', last.itemId);
      AppStorage.setOrCreate<string>('videoDlStatus', last.status);
      AppStorage.setOrCreate<number>('videoDlProgress', last.progress);
    } else {
      AppStorage.setOrCreate<string>('videoDlItem', '');
      AppStorage.setOrCreate<string>('videoDlStatus', '');
      AppStorage.setOrCreate<number>('videoDlProgress', 0);
    }
  }

  private static path(): string {
    return VideoDownloadService.dir + '/tasks.json';
  }

  private static load(): void {
    try {
      if (!fs.accessSync(VideoDownloadService.path())) {
        return;
      }
      const raw: string = fs.readTextSync(VideoDownloadService.path());
      const arr: VideoDownload[] = JSON.parse(raw) as VideoDownload[];
      if (arr !== undefined && arr !== null) {
        VideoDownloadService.tasks = arr;
      }
    } catch (e) {
      VideoDownloadService.tasks = [];
    }
  }

  private static persist(): void {
    try {
      const file = fs.openSync(VideoDownloadService.path(),
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, JSON.stringify(VideoDownloadService.tasks));
      fs.closeSync(file);
    } catch (e) {
      console.warn('video tasks persist failed');
    }
  }
}


class HlsKey {
  uri: string = '';
  iv: string = '';
  key: Uint8Array = new Uint8Array(0);
}
