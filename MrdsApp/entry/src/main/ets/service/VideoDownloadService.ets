import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Fetched, HttpClient } from '../net/HttpClient';
import { HtmlUtil } from '../common/HtmlUtil';

/**
 * 应用内离线视频条目。
 * status: queued | running | paused | completed | failed
 */
export class VideoDownload {
  itemId: string = '';
  /** 同一内容里的视频序号（0 起）与总数；单视频为 0 / 1 */
  videoIndex: number = 0;
  videoTotal: number = 1;
  url: string = '';
  title: string = '';
  taskId: string = '';
  dir: string = '';
  cache: string = '';
  status: string = 'queued';
  progress: number = 0;
  size: number = 0;
  speedBps: number = 0;
  error: string = '';
  createdAt: number = 0;
  updatedAt: number = 0;
  sampleBytes: number = 0;
  sampleAt: number = 0;
}

interface DownloadSettings {
  wifiOnly: boolean;
}

/**
 * 离线视频下载中心（HarmonyOS 7 / API 26 系统 AVDownloaderManager 后端）。
 *
 * 产品规则：
 * - 只做应用沙箱内离线库，不导出到公共目录；卸载应用/清除数据即清除。
 * - 串行队列：同一时间只提交一个系统下载任务，其余在应用队列等待，节省流量/功耗。
 * - 默认仅 Wi-Fi；可显式允许蜂窝网络。AVDownloaderManager 自身负责断点/暂停恢复。
 * - 运行时状态由 onProgressChange/onStatusChange 驱动，1秒轮询兜底；进度/状态变化发布 downloadRev。
 * - completed 后把系统缓存复制到 filesDir/videos/<safeId> 持久目录，再释放系统任务，播放器走目录离线源。
 * - API 20~25 没有 AVDownloaderManager：视频离线能力明确降级为不可用；图文离线缓存仍由 OfflineService 提供。
 */
export class VideoDownloadService {
  static readonly MAX_TASKS: number = 20;
  static readonly STORAGE_SOFT_LIMIT_BYTES: number = 2 * 1024 * 1024 * 1024;

  private static rootDir: string = '';
  private static manager: media.AVDownloaderManager | null = null;
  private static tasks: VideoDownload[] = [];
  private static ready: boolean = false;
  private static supported: boolean = false;
  private static wifiOnly: boolean = true;
  private static timer: number = -1;
  private static rev: number = 0;
  private static lastActionMessage: string = '';
  private static finishing: string[] = [];
  private static submittingTask: VideoDownload | null = null;
  /** 批量暂停开关：为 true 时 pump 不自动启动后续排队任务，直到单条继续或 resumeAll/enqueue。 */
  private static batchPaused: boolean = false;
  private static lastPublishAt: number = 0;
  private static progressCallback: ((taskId: string, progress: number) => void) | null = null;
  private static statusCallback: ((taskId: string, state: media.AVDownloadTaskState) => void) | null = null;

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    VideoDownloadService.rootDir = ctx.filesDir + '/videos';
    try {
      if (!fs.accessSync(VideoDownloadService.rootDir)) {
        fs.mkdirSync(VideoDownloadService.rootDir);
      }
    } catch (e) {
      console.warn('[VDL] create dir failed');
    }
    VideoDownloadService.loadSettings();
    VideoDownloadService.load();
    VideoDownloadService.supported = deviceInfo.sdkApiVersion >= 26;
    if (!VideoDownloadService.supported) {
      // API20~25：不触碰 API26 media.createAVDownloaderManager。
      VideoDownloadService.ready = false;
      VideoDownloadService.manager = null;
      VideoDownloadService.lastActionMessage = '离线视频需要 HarmonyOS 7，当前系统可使用图文离线缓存';
      console.info('[VDL] AVDownloader unavailable below API 26; video offline disabled');
      VideoDownloadService.publish();
      return;
    }
    try {
      const mgr: media.AVDownloaderManager = await media.createAVDownloaderManager();
      VideoDownloadService.manager = mgr;
      mgr.setRequestTimeout(30000);
      mgr.allowsCellularAccess(!VideoDownloadService.wifiOnly);
      VideoDownloadService.progressCallback = (taskId: string, progress: number): void => {
        VideoDownloadService.onProgress(taskId, progress);
      };
      VideoDownloadService.statusCallback = (taskId: string, state: media.AVDownloadTaskState): void => {
        VideoDownloadService.onState(taskId, state);
      };
      mgr.onProgressChange(VideoDownloadService.progressCallback);
      mgr.onStatusChange(VideoDownloadService.statusCallback);
      VideoDownloadService.ready = true;
      VideoDownloadService.recover();
      console.info('[VDL] manager ready wifiOnly=' + String(VideoDownloadService.wifiOnly));
      VideoDownloadService.publish();
      VideoDownloadService.pump();
    } catch (e) {
      VideoDownloadService.ready = false;
      VideoDownloadService.manager = null;
      VideoDownloadService.lastActionMessage = '离线下载服务暂时不可用，请稍后重试';
      console.warn('[VDL] init failed: ' + JSON.stringify(e));
      VideoDownloadService.publish();
    }
  }

  static isReady(): boolean {
    return VideoDownloadService.ready && VideoDownloadService.manager !== null;
  }

  static isSupported(): boolean {
    return VideoDownloadService.supported;
  }

  static getLastMessage(): string {
    return VideoDownloadService.lastActionMessage;
  }

  static getWifiOnly(): boolean {
    return VideoDownloadService.wifiOnly;
  }

  static setWifiOnly(onlyWifi: boolean): void {
    VideoDownloadService.wifiOnly = onlyWifi;
    if (VideoDownloadService.manager !== null) {
      try {
        VideoDownloadService.manager.allowsCellularAccess(!onlyWifi);
      } catch (e) {
        console.warn('[VDL] allowsCellularAccess failed');
      }
    }
    VideoDownloadService.saveSettings();
    console.info('[VDL] wifiOnly=' + String(onlyWifi));
    VideoDownloadService.publish();
  }

  static list(): VideoDownload[] {
    return VideoDownloadService.tasks;
  }

  static count(): number {
    let done: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].status === 'completed') {
        done++;
      }
    }
    return done;
  }

  static activeCount(): number {
    let n: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const s: string = VideoDownloadService.tasks[i].status;
      if (s === 'queued' || s === 'running' || s === 'paused') {
        n++;
      }
    }
    return n;
  }

  static totalBytes(): number {
    let total: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'completed') {
        total += Math.max(0, t.size);
      } else if (t.status === 'running' || t.status === 'paused') {
        total += Math.max(0, t.sampleBytes);
      }
    }
    return total;
  }

  static dirOf(itemId: string, videoIndex: number = 0): string {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null || t.status !== 'completed' || t.dir.length === 0) {
      return '';
    }
    try {
      if (fs.accessSync(t.dir) && fs.statSync(t.dir).isDirectory()) {
        return t.dir;
      }
    } catch (e) {
    }
    return '';
  }

  /** 离线播放列表路径：原始 m3u8 由本机回环服务按本地分片重写后提供给 AVPlayer。 */
  static playlistOf(itemId: string, videoIndex: number = 0): string {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null || t.status !== 'completed' || t.dir.length === 0) {
      return '';
    }
    try {
      if (!fs.accessSync(t.dir) || !fs.statSync(t.dir).isDirectory()) {
        return '';
      }
    } catch (e) {
      return '';
    }
    return VideoDownloadService.findFile(t.dir, '.m3u8', 0);
  }

  private static findFile(path: string, suffix: string, depth: number): string {
    if (depth > 3) {
      return '';
    }
    try {
      const names: string[] = fs.listFileSync(path);
      for (let i = 0; i < names.length; i++) {
        if (names[i].endsWith(suffix)) {
          return path + '/' + names[i];
        }
      }
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        try {
          if (fs.statSync(p).isDirectory()) {
            const found: string = VideoDownloadService.findFile(p, suffix, depth + 1);
            if (found.length > 0) {
              return found;
            }
          }
        } catch (e) {
        }
      }
    } catch (e) {
    }
    return '';
  }

  static taskOf(itemId: string, videoIndex: number = 0): VideoDownload | null {
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].itemId === itemId &&
        VideoDownloadService.tasks[i].videoIndex === videoIndex) {
        return VideoDownloadService.tasks[i];
      }
    }
    return null;
  }

  static async enqueue(itemId: string, url: string, title: string, videoIndex: number = 0,
    videoTotal: number = 1): Promise<boolean> {
    if (!VideoDownloadService.isReady()) {
      VideoDownloadService.lastActionMessage = VideoDownloadService.supported ?
        '下载服务尚未就绪，请稍后重试' : '离线视频需要 HarmonyOS 7，当前系统可使用图文离线缓存';
      return false;
    }
    if (itemId.length === 0 || url.length === 0) {
      VideoDownloadService.lastActionMessage = '没有可下载的视频';
      return false;
    }
    if (VideoDownloadService.taskOf(itemId, videoIndex) !== null) {
      VideoDownloadService.lastActionMessage = '该视频已在离线列表';
      return false;
    }
    if (VideoDownloadService.tasks.length >= VideoDownloadService.MAX_TASKS) {
      VideoDownloadService.lastActionMessage = '离线列表已满，请先删除部分下载';
      return false;
    }
    if (VideoDownloadService.totalBytes() >= VideoDownloadService.STORAGE_SOFT_LIMIT_BYTES) {
      VideoDownloadService.lastActionMessage = '离线视频已超过 2GB，请先清理后再下载';
      return false;
    }
    const t: VideoDownload = new VideoDownload();
    t.itemId = itemId;
    t.videoIndex = videoIndex;
    t.videoTotal = videoTotal;
    t.url = url;
    t.title = title;
    t.status = 'queued';
    t.createdAt = Date.now();
    t.updatedAt = t.createdAt;
    VideoDownloadService.tasks.push(t);
    VideoDownloadService.batchPaused = false;
    VideoDownloadService.lastActionMessage = '已加入离线队列';
    VideoDownloadService.persist();
    VideoDownloadService.publish();
    VideoDownloadService.pump();
    return true;
  }

  /** 串行队列：仅当没有 running 任务时提交队首等待任务。 */
  private static pump(): void {
    if (VideoDownloadService.batchPaused || !VideoDownloadService.isReady() || VideoDownloadService.manager === null) {
      return;
    }
    let running: number = 0;
    let next: VideoDownload | null = null;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'running') {
        running++;
      }
      if (next === null && t.status === 'queued' && t.taskId.length === 0) {
        next = t;
      }
    }
    if (running > 0 || next === null) {
      if (running > 0) {
        VideoDownloadService.startPoll();
      }
      return;
    }
    try {
      console.info('[VDL] source ' + VideoDownloadService.sourceSummary(next.url));
      const source: media.MediaSource = media.createMediaSourceWithUrl(next.url, { 'User-Agent': 'Mozilla/5.0' });
      VideoDownloadService.submittingTask = next;
      // Beta NAPI 可能以数值返回内部 taskId；统一转字符串，避免 === 比较失配导致事件丢失。
      const taskId: string = String(VideoDownloadService.manager.addAVDownloadTask(source));
      VideoDownloadService.submittingTask = null;
      next.taskId = taskId;
      try {
        const cachePath: string = VideoDownloadService.manager.getTaskCacheDirectory(taskId);
        next.cache = typeof cachePath === 'string' ? cachePath : '';
      } catch (e) {
      }
      if (next.status !== 'failed') {
        next.status = 'running';
        next.error = '';
        next.progress = 0;
        next.sampleBytes = 0;
        next.sampleAt = Date.now();
        next.updatedAt = next.sampleAt;
      }
      console.info('[VDL] add ' + next.itemId + ' task=' + taskId);
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      VideoDownloadService.startPoll();
      if (next.status === 'failed') {
        VideoDownloadService.pump();
      }
    } catch (e) {
      VideoDownloadService.submittingTask = null;
      next.status = 'failed';
      next.error = '创建下载任务失败，请重试';
      next.updatedAt = Date.now();
      console.warn('[VDL] add failed ' + JSON.stringify(e));
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      VideoDownloadService.pump();
    }
  }

  static pause(itemId: string, videoIndex: number = 0): boolean {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (t === null || mgr === null || t.taskId.length === 0 || t.status !== 'running') {
      VideoDownloadService.lastActionMessage = '当前任务无法暂停';
      return false;
    }
    try {
      mgr.pauseDownloadTask(t.taskId);
      t.status = 'paused';
      t.speedBps = 0;
      t.updatedAt = Date.now();
      VideoDownloadService.lastActionMessage = '已暂停下载';
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      VideoDownloadService.pump();
      return true;
    } catch (e) {
      VideoDownloadService.lastActionMessage = '暂停失败，请稍后重试';
      console.warn('[VDL] pause failed ' + JSON.stringify(e));
      return false;
    }
  }

  static resume(itemId: string, videoIndex: number = 0): boolean {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (t === null || mgr === null || t.taskId.length === 0 || t.status !== 'paused') {
      VideoDownloadService.lastActionMessage = '当前任务无法继续';
      return false;
    }
    try {
      VideoDownloadService.batchPaused = false;
      mgr.resumeDownloadTask(t.taskId);
      t.status = 'running';
      t.updatedAt = Date.now();
      t.sampleAt = t.updatedAt;
      VideoDownloadService.lastActionMessage = '继续下载';
      VideoDownloadService.persist();
      VideoDownloadService.publish();
      VideoDownloadService.startPoll();
      return true;
    } catch (e) {
      VideoDownloadService.lastActionMessage = '恢复下载失败，请重试';
      console.warn('[VDL] resume failed ' + JSON.stringify(e));
      return false;
    }
  }

  static retry(itemId: string, freshUrl: string = '', videoIndex: number = 0): boolean {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null || !VideoDownloadService.isReady() || t.url.length === 0) {
      VideoDownloadService.lastActionMessage = '任务已失效，请在详情页重新发起下载';
      return false;
    }
    if (t.status !== 'failed') {
      return false;
    }
    if (freshUrl.length > 0) {
      t.url = freshUrl;
    }
    if (t.taskId.length > 0 && VideoDownloadService.manager !== null) {
      try {
        VideoDownloadService.manager.removeDownloadTask(t.taskId);
      } catch (e) {
      }
    }
    t.taskId = '';
    t.cache = '';
    t.dir = '';
    t.progress = 0;
    t.size = 0;
    t.sampleBytes = 0;
    t.sampleAt = 0;
    t.speedBps = 0;
    t.error = '';
    t.status = 'queued';
    t.updatedAt = Date.now();
    VideoDownloadService.batchPaused = false;
    VideoDownloadService.lastActionMessage = '已重新加入离线队列';
    VideoDownloadService.persist();
    VideoDownloadService.publish();
    VideoDownloadService.pump();
    return true;
  }

  static remove(itemId: string, videoIndex: number = 0): void {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null) {
      return;
    }
    if (VideoDownloadService.manager !== null && t.taskId.length > 0) {
      try {
        VideoDownloadService.manager.removeDownloadTask(t.taskId);
      } catch (e) {
        console.warn('[VDL] remove system task failed');
      }
    }
    if (t.dir.length > 0 && VideoDownloadService.isOwnedDir(t.dir)) {
      VideoDownloadService.removeDir(t.dir);
    }
    const idx: number = VideoDownloadService.tasks.indexOf(t);
    if (idx >= 0) {
      VideoDownloadService.tasks.splice(idx, 1);
    }
    VideoDownloadService.lastActionMessage = '已删除离线视频';
    console.info('[VDL] removed ' + itemId);
    VideoDownloadService.persist();
    VideoDownloadService.publish();
    VideoDownloadService.pump();
  }

  static clearCompleted(): number {
    const done: VideoDownload[] = [];
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].status === 'completed') {
        done.push(VideoDownloadService.tasks[i]);
      }
    }
    for (let i = 0; i < done.length; i++) {
      VideoDownloadService.remove(done[i].itemId, done[i].videoIndex);
    }
    return done.length;
  }

  /** 批量暂停：暂停正在运行的任务，并阻止排队任务自动启动；排队项保持排队。 */
  static pauseAll(): number {
    VideoDownloadService.batchPaused = true;
    let paused: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'running' && VideoDownloadService.pause(t.itemId, t.videoIndex)) {
        paused++;
      }
    }
    VideoDownloadService.lastActionMessage = paused > 0 ? '已暂停 ' + paused.toString() + ' 个任务' : '当前没有运行中的任务';
    return paused;
  }

  /** 批量继续：解除批量暂停并恢复所有系统任务仍有效的 paused 项，随后由 pump 接续排队项。 */
  static resumeAll(): number {
    VideoDownloadService.batchPaused = false;
    let resumed: number = 0;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'paused' && t.taskId.length > 0 && VideoDownloadService.resume(t.itemId, t.videoIndex)) {
        resumed++;
      }
    }
    VideoDownloadService.pump();
    VideoDownloadService.lastActionMessage = resumed > 0 ? '已继续 ' + resumed.toString() + ' 个任务' : '已继续队列';
    return resumed;
  }

  /** 批量删除失败任务；已完成项由 clearCompleted 单独处理。 */
  static clearFailed(): number {
    const failed: VideoDownload[] = [];
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].status === 'failed') {
        failed.push(VideoDownloadService.tasks[i]);
      }
    }
    for (let i = 0; i < failed.length; i++) {
      VideoDownloadService.remove(failed[i].itemId, failed[i].videoIndex);
    }
    if (failed.length > 0) {
      VideoDownloadService.lastActionMessage = '已清理 ' + failed.length.toString() + ' 个失败任务';
    }
    return failed.length;
  }

  /**
   * 清理 videos 根目录下未被任何任务引用的目录（含异常退出留下的 .staging-*）。
   * 只在没有 finish 复制进行时清理 staging，避免误删正在复制的文件；返回释放字节数。
   */
  static cleanupOrphans(): number {
    if (VideoDownloadService.rootDir.length === 0 || VideoDownloadService.finishing.length > 0) {
      return 0;
    }
    const referenced: string[] = [];
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.dir.length > 0) {
        referenced.push(t.dir);
      }
    }
    let names: string[] = [];
    try {
      names = fs.listFileSync(VideoDownloadService.rootDir);
    } catch (e) {
      return 0;
    }
    let freed: number = 0;
    for (let i = 0; i < names.length; i++) {
      const name: string = names[i];
      if (name === 'tasks.json' || name === 'settings.json') {
        continue;
      }
      const p: string = VideoDownloadService.rootDir + '/' + name;
      try {
        if (!fs.statSync(p).isDirectory() || referenced.indexOf(p) >= 0 || !VideoDownloadService.isOwnedDir(p)) {
          continue;
        }
        const bytes: number = VideoDownloadService.dirSize(p);
        VideoDownloadService.removeDir(p);
        if (!fs.accessSync(p)) {
          freed += bytes;
        }
      } catch (e) {
      }
    }
    if (freed > 0) {
      VideoDownloadService.lastActionMessage = '已清理孤儿文件 ' + VideoDownloadService.formatBytes(freed);
    }
    return freed;
  }

  static removeMissingFiles(): void {
    for (let i = VideoDownloadService.tasks.length - 1; i >= 0; i--) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'completed' && t.dir.length > 0) {
        let ok: boolean = false;
        try {
          ok = fs.accessSync(t.dir) && fs.statSync(t.dir).isDirectory();
        } catch (e) {
        }
        if (!ok) {
          VideoDownloadService.tasks.splice(i, 1);
        }
      }
    }
  }

  private static onProgress(taskId: string, progress: number): void {
    let t: VideoDownload | null = VideoDownloadService.byTask(String(taskId));
    if (t === null && VideoDownloadService.submittingTask !== null) {
      t = VideoDownloadService.submittingTask;
    }
    if (t === null || t.status === 'completed' || t.status === 'failed') {
      return;
    }
    const p: number = Number.isFinite(progress) ? Math.max(0, Math.min(1, progress)) : t.progress;
    if (t.status === 'queued') {
      t.status = 'running';
    }
    t.progress = Math.max(t.progress, p);
    const now: number = Date.now();
    if (now - VideoDownloadService.lastPublishAt >= 180 || p >= 1) {
      VideoDownloadService.lastPublishAt = now;
      VideoDownloadService.publish();
    }
  }

  private static onState(taskId: string, state: media.AVDownloadTaskState): void {
    const raw: string = state.toString();
    console.info('[VDL] event task=' + taskId + ' raw=' + raw);
    let t: VideoDownload | null = VideoDownloadService.byTask(String(taskId));
    if (t === null && VideoDownloadService.submittingTask !== null) {
      t = VideoDownloadService.submittingTask;
    }
    if (t === null || t.status === 'completed') {
      console.info('[VDL] event ignored task=' + String(taskId) + ' found=' + String(t !== null) +
        ' submitting=' + (VideoDownloadService.submittingTask !== null ?
          VideoDownloadService.submittingTask.itemId : '') + ' count=' + VideoDownloadService.tasks.length.toString() +
        ' firstTask=' + (VideoDownloadService.tasks.length > 0 ? String(VideoDownloadService.tasks[0].taskId) : '') +
        ' firstStatus=' + (VideoDownloadService.tasks.length > 0 ? VideoDownloadService.tasks[0].status : ''));
      return;
    }
    const s: string = VideoDownloadService.stateName(state);
    console.info('[VDL] state ' + t.itemId + ' ' + s);
    if (s === 'running') {
      t.status = 'running';
      t.sampleAt = Date.now();
      VideoDownloadService.startPoll();
    } else if (s === 'paused') {
      t.status = 'paused';
      t.speedBps = 0;
    } else if (s === 'queued' || s === 'init') {
      if (t.status !== 'paused') {
        t.status = 'queued';
      }
    } else if (s === 'completed') {
      t.progress = 1;
      VideoDownloadService.startFinish(t);
      return;
    } else if (s === 'error') {
      t.status = 'failed';
      t.error = VideoDownloadService.errorText(t);
      t.speedBps = 0;
      if (VideoDownloadService.submittingTask === null) {
        VideoDownloadService.pump();
      }
    }
    t.updatedAt = Date.now();
    VideoDownloadService.persist();
    VideoDownloadService.publish();
  }

  private static errorText(t: VideoDownload): string {
    if (VideoDownloadService.wifiOnly) {
      return '下载中断：请检查网络，或连接 Wi-Fi 后重试';
    }
    return '下载失败，请检查网络或存储空间后重试';
  }

  /** 诊断日志只输出协议、主机与路径扩展名，不记录签名 query/token。 */
  private static sourceSummary(raw: string): string {
    const q: number = raw.indexOf('?');
    const base: string = q >= 0 ? raw.substring(0, q) : raw;
    const schemeEnd: number = base.indexOf('://');
    const scheme: string = schemeEnd > 0 ? base.substring(0, schemeEnd) : 'unknown';
    const hostStart: number = schemeEnd > 0 ? schemeEnd + 3 : 0;
    const slash: number = base.indexOf('/', hostStart);
    const host: string = slash > hostStart ? base.substring(hostStart, slash) : '';
    const dot: number = base.lastIndexOf('.');
    const ext: string = dot >= 0 ? base.substring(dot).substring(0, 8) : '';
    return 'scheme=' + scheme + ' host=' + host + ' ext=' + ext + ' query=' + String(q >= 0);
  }

  /** 兼容正式版的字符串联合与部分 Beta 运行时透传的内部数值状态。 */
  private static stateName(state: media.AVDownloadTaskState): string {
    const raw: string = state.toString();
    if (raw === 'init' || raw === 'queued' || raw === 'running' || raw === 'completed' || raw === 'paused' ||
      raw === 'removing' || raw === 'error') {
      return raw;
    }
    // 当前 Beta1 NAPI 透传原生枚举：1=queued/init，6=running；其余按失败处理，等待后续事件校正。
    if (raw === '0' || raw === '1') {
      return 'queued';
    }
    if (raw === '6') {
      return 'running';
    }
    return 'error';
  }

  /** 从系统缓存复制到应用持久目录；成功后释放系统任务和重复缓存。 */
  private static taskKey(t: VideoDownload): string {
    return t.itemId + '#' + t.videoIndex.toString();
  }

  private static startFinish(t: VideoDownload): void {
    const key: string = VideoDownloadService.taskKey(t);
    if (VideoDownloadService.finishing.indexOf(key) >= 0) {
      return;
    }
    VideoDownloadService.finishing.push(key);
    VideoDownloadService.finish(t).then((): void => {
      const idx: number = VideoDownloadService.finishing.indexOf(key);
      if (idx >= 0) {
        VideoDownloadService.finishing.splice(idx, 1);
      }
    }).catch((): void => {
      const idx: number = VideoDownloadService.finishing.indexOf(key);
      if (idx >= 0) {
        VideoDownloadService.finishing.splice(idx, 1);
      }
    });
  }

  private static async finish(t: VideoDownload): Promise<void> {
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (mgr === null || t.status === 'completed') {
      return;
    }
    const taskId: string = t.taskId;
    const dirName: string = VideoDownloadService.dirNameOf(t);
    const staging: string = VideoDownloadService.rootDir + '/.staging-' + dirName + '-' +
      Date.now().toString();
    try {
      const cache: string = t.cache.length > 0 ? t.cache : mgr.getTaskCacheDirectory(taskId);
      if (cache.length === 0 || !fs.accessSync(cache)) {
        throw new Error('cache missing');
      }
      fs.mkdirSync(staging);
      VideoDownloadService.copyDir(cache, staging);
      const copied: number = VideoDownloadService.dirSize(staging);
      if (copied <= 0) {
        throw new Error('empty offline copy');
      }
      const target: string = VideoDownloadService.rootDir + '/' + dirName;
      if (fs.accessSync(target)) {
        VideoDownloadService.removeDir(target);
      }
      fs.renameSync(staging, target);
      await VideoDownloadService.cacheKey(target);
      t.dir = target;
      t.cache = '';
      t.taskId = '';
      t.progress = 1;
      t.status = 'completed';
      t.error = '';
      t.size = copied;
      t.sampleBytes = copied;
      t.speedBps = 0;
      t.updatedAt = Date.now();
      VideoDownloadService.lastActionMessage = '下载完成：' + t.title;
      console.info('[VDL] completed ' + t.itemId + ' bytes=' + copied.toString() + ' dir=' + target);
      try {
        mgr.removeDownloadTask(taskId);
      } catch (e) {
      }
    } catch (e) {
      try {
        if (fs.accessSync(staging)) {
          VideoDownloadService.removeDir(staging);
        }
      } catch (ignored) {
      }
      t.status = 'failed';
      t.error = '保存离线视频失败，请检查存储空间后重试';
      t.speedBps = 0;
      t.updatedAt = Date.now();
      console.warn('[VDL] finish failed ' + t.itemId + ' ' + JSON.stringify(e));
    }
    VideoDownloadService.persist();
    VideoDownloadService.publish();
    VideoDownloadService.pump();
  }

  /** 持久目录名：视频 1 沿用旧目录保证已下载内容可继续播放，视频 2 起加 -vN 后缀。 */
  private static dirNameOf(t: VideoDownload): string {
    const base: string = VideoDownloadService.safeName(t.itemId);
    return t.videoIndex > 0 ? base + '-v' + (t.videoIndex + 1).toString() : base;
  }

  private static startPoll(): void {
    if (VideoDownloadService.timer >= 0) {
      return;
    }
    VideoDownloadService.timer = setInterval((): void => {
      VideoDownloadService.poll();
    }, 1000);
  }

  /** 轮询兜底并采集缓存目录字节数计算平均速度；事件仍是主驱动。 */
  private static poll(): void {
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (mgr === null) {
      return;
    }
    let active: number = 0;
    let changed: boolean = false;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.taskId.length === 0 || t.status === 'completed' || t.status === 'failed') {
        continue;
      }
      active++;
    let stage: string = 'status';
    try {
      const state: string = VideoDownloadService.stateName(mgr.getTaskStatus(t.taskId));
      stage = 'progress';
      let p: number = t.progress;
      try {
        p = mgr.getTaskProgress(t.taskId);
        } catch (e) {
        }
        if (Number.isFinite(p)) {
          t.progress = Math.max(t.progress, Math.max(0, Math.min(1, p)));
        }
      stage = 'cache';
      if (t.cache.length === 0) {
          try {
            t.cache = mgr.getTaskCacheDirectory(t.taskId);
          } catch (e) {
          }
        }
      stage = 'bytes';
      const now: number = Date.now();
        if ((t.status === 'running' || t.status === 'queued') && t.cache.length > 0) {
          const bytes: number = VideoDownloadService.dirSize(t.cache);
          if (t.sampleAt > 0 && now > t.sampleAt && bytes >= t.sampleBytes) {
            t.speedBps = Math.round((bytes - t.sampleBytes) * 1000 / (now - t.sampleAt));
          }
          if (bytes > t.sampleBytes) {
            t.sampleBytes = bytes;
          }
          t.sampleAt = now;
        }
      stage = 'transition';
      if (state === 'completed') {
          t.progress = 1;
          t.speedBps = 0;
          VideoDownloadService.startFinish(t);
          changed = true;
        } else if (state === 'error') {
          t.status = 'failed';
          t.error = VideoDownloadService.errorText(t);
          t.speedBps = 0;
          t.updatedAt = now;
          changed = true;
          active--;
        } else if (state === 'paused') {
          if (t.status !== 'paused') {
            t.status = 'paused';
            changed = true;
          }
          t.speedBps = 0;
        } else if (state === 'running') {
          if (t.status !== 'running') {
            t.status = 'running';
            changed = true;
          }
        } else if (state === 'queued' || state === 'init') {
          if (t.status !== 'queued' && t.status !== 'paused') {
            t.status = 'queued';
            changed = true;
          }
        }
        t.updatedAt = now;
      } catch (e) {
        // 系统已不认识该 taskId（进程重启/缓存被清理）：给出明确失败态供重试。
        console.warn('[VDL] poll failed ' + t.itemId + ' stage=' + stage + ' ' + JSON.stringify(e));
        t.status = 'failed';
        t.error = VideoDownloadService.errorText(t);
        t.taskId = '';
        t.speedBps = 0;
        t.updatedAt = Date.now();
        changed = true;
        active--;
      }
    }
    if (changed) {
      VideoDownloadService.persist();
      VideoDownloadService.pump();
    }
    VideoDownloadService.publish();
    if (active === 0 && VideoDownloadService.timer >= 0) {
      clearInterval(VideoDownloadService.timer);
      VideoDownloadService.timer = -1;
    }
  }

  private static recover(): void {
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    let changed: boolean = false;
    for (let i = VideoDownloadService.tasks.length - 1; i >= 0; i--) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'completed') {
        // 系统 taskId 每个管理器实例从1递增；已完成条目只保留持久目录，绝不保留旧 taskId 与新任务冲突。
        if (t.taskId.length > 0 || t.cache.length > 0) {
          t.taskId = '';
          t.cache = '';
          changed = true;
        }
        let ok: boolean = false;
        let existingSize: number = 0;
        try {
          existingSize = t.dir.length > 0 && fs.accessSync(t.dir) && fs.statSync(t.dir).isDirectory() ?
            VideoDownloadService.dirSize(t.dir) : 0;
          ok = existingSize > 0;
        } catch (e) {
        }
        if (!ok) {
          VideoDownloadService.tasks.splice(i, 1);
          changed = true;
        } else if (t.size !== existingSize) {
          // 旧版只记了目录未记大小，统一以磁盘实测回填。
          t.size = existingSize;
          t.progress = 1;
          changed = true;
        }
        try {
          const keyPath: string = VideoDownloadService.keyPathOf(t);
          if (keyPath.length === 0 || !fs.accessSync(keyPath)) {
            // 旧版离线库没有缓存密钥：联网时补一次，失败不影响已有分片。
            VideoDownloadService.cacheKey(t.dir).catch((): void => {
            });
          }
        } catch (e) {
        }
        continue;
      }
      if (t.status === 'failed') {
        if (t.url.length === 0) {
          // 旧原型没有持久化 URL，无法重试；迁移时移除，避免永久占位。
          VideoDownloadService.tasks.splice(i, 1);
          changed = true;
          continue;
        }
        t.taskId = '';
        t.speedBps = 0;
        continue;
      }
      if (mgr !== null && t.taskId.length > 0) {
        try {
          const state: string = VideoDownloadService.stateName(mgr.getTaskStatus(t.taskId));
          if (state === 'completed') {
            t.progress = 1;
            VideoDownloadService.startFinish(t);
            continue;
          } else if (state === 'running' || state === 'paused' || state === 'queued' || state === 'init') {
            t.status = state === 'paused' ? 'paused' : 'running';
            continue;
          }
        } catch (e) {
          // 旧任务已失效，落到下面按待下载恢复。
        }
      }
      t.taskId = '';
      t.cache = '';
      t.speedBps = 0;
      t.sampleBytes = 0;
      t.sampleAt = 0;
      if (t.url.length > 0) {
        t.status = 'queued';
        t.progress = 0;
        t.error = '';
      } else {
        t.status = 'failed';
        t.error = '旧版任务缺少下载地址，请删除后重新下载';
      }
      changed = true;
    }
    if (changed) {
      VideoDownloadService.persist();
    }
  }

  private static byTask(taskId: string): VideoDownload | null {
    const key: string = String(taskId);
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      if (VideoDownloadService.tasks[i].taskId === key && key.length > 0 &&
        VideoDownloadService.tasks[i].status !== 'completed') {
        return VideoDownloadService.tasks[i];
      }
    }
    return null;
  }

  private static publish(): void {
    VideoDownloadService.rev++;
    let running: number = 0;
    let done: number = 0;
    let activeItem: VideoDownload | null = null;
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'running') {
        running++;
      }
      if (t.status === 'completed') {
        done++;
      }
      if (activeItem === null && (t.status === 'running' || t.status === 'paused')) {
        activeItem = t;
      }
    }
    AppStorage.setOrCreate<number>('videoDownloads', done);
    AppStorage.setOrCreate<number>('videoDownloading', running);
    AppStorage.setOrCreate<number>('downloadRev', VideoDownloadService.rev);
    AppStorage.setOrCreate<number>('videoDownloadTaskCount', VideoDownloadService.tasks.length);
    AppStorage.setOrCreate<number>('videoDownloadBytes', VideoDownloadService.totalBytes());
    AppStorage.setOrCreate<boolean>('videoDownloadSupported', VideoDownloadService.supported);
    AppStorage.setOrCreate<boolean>('downloadWifiOnly', VideoDownloadService.wifiOnly);
    if (activeItem !== null) {
      AppStorage.setOrCreate<string>('videoDlItem', activeItem.itemId);
      AppStorage.setOrCreate<string>('videoDlStatus', activeItem.status);
      AppStorage.setOrCreate<number>('videoDlProgress', activeItem.progress);
    } else if (VideoDownloadService.tasks.length > 0) {
      const last: VideoDownload = VideoDownloadService.tasks[VideoDownloadService.tasks.length - 1];
      AppStorage.setOrCreate<string>('videoDlItem', last.itemId);
      AppStorage.setOrCreate<string>('videoDlStatus', last.status);
      AppStorage.setOrCreate<number>('videoDlProgress', last.progress);
    } else {
      AppStorage.setOrCreate<string>('videoDlItem', '');
      AppStorage.setOrCreate<string>('videoDlStatus', '');
      AppStorage.setOrCreate<number>('videoDlProgress', 0);
    }
  }

  static statusLabel(t: VideoDownload): string {
    if (t.status === 'completed') {
      const text: string = '已离线缓存 · ' + VideoDownloadService.formatBytes(t.size);
      return VideoDownloadService.keyReady(t) ? text : text + ' · 密钥缺失，请重新下载';
    }
    if (t.status === 'paused') {
      return '已暂停 · ' + Math.round(t.progress * 100).toString() + '%';
    }
    if (t.status === 'failed') {
      return t.error.length > 0 ? t.error : '下载失败';
    }
    if (t.status === 'queued') {
      return t.taskId.length === 0 ? '排队等待' : '等待网络…';
    }
    if (t.status === 'running') {
      const speed: string = t.speedBps > 0 ? ' · ' + VideoDownloadService.formatBytes(t.speedBps) + '/s' : '';
      const size: string = t.sampleBytes > 0 ? ' · ' + VideoDownloadService.formatBytes(t.sampleBytes) : '';
      return '下载中 ' + Math.round(t.progress * 100).toString() + '%' + size + speed;
    }
    return t.status;
  }

  /** 旧离线条目可能没有缓存 AES-128 密钥：远端密钥过期后无法播放，需要重新下载。 */
  private static keyReady(t: VideoDownload): boolean {
    const keyPath: string = VideoDownloadService.keyPathOf(t);
    if (keyPath.length === 0) {
      return false;
    }
    try {
      // 只有非空的 16 字节密钥才算可用：历史失败可能留下 0 字节文件。
      const stat = fs.statSync(keyPath);
      return stat.isFile() && stat.size === 16;
    } catch (e) {
      return false;
    }
  }

  /** 密钥与 m3u8 同目录：播放列表可能在下载目录的子目录里。 */
  private static keyPathOf(t: VideoDownload): string {
    const list: string = t.dir.length > 0 ? VideoDownloadService.findFile(t.dir, '.m3u8', 0) : '';
    if (list.length === 0) {
      return '';
    }
    const slash: number = list.lastIndexOf('/');
    return slash > 0 ? list.substring(0, slash) + '/crypt.key' : '';
  }

  /** 离线条目的密钥是否已缓存（无目录视为可用） */
  static keyReadyOf(itemId: string, videoIndex: number = 0): boolean {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    return t === null || VideoDownloadService.keyReady(t);
  }

  /**
   * 播放前确保离线密钥可用：先用下载时保存的密钥地址，失败再用当前在线播放列表刷新。
   * 返回密钥是否可用。
   */
  static async ensureKey(itemId: string, onlineUrl: string, videoIndex: number = 0): Promise<boolean> {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null || t.dir.length === 0) {
      return false;
    }
    if (VideoDownloadService.keyReady(t)) {
      return true;
    }
    if (await VideoDownloadService.cacheKey(t.dir)) {
      return true;
    }
    if (onlineUrl.length === 0) {
      return false;
    }
    const keyUri: string = await VideoDownloadService.keyUriOf(onlineUrl);
    if (keyUri.length === 0) {
      return false;
    }
    try {
      const key: ArrayBuffer = await HttpClient.fetchBytes(keyUri);
      if (key.byteLength !== 16) {
        return false;
      }
      const keyPath: string = VideoDownloadService.keyPathOf(t);
      if (keyPath.length === 0) {
        return false;
      }
      VideoDownloadService.writeBytes(keyPath, key);
      console.info('[VDL] key refreshed bytes=' + key.byteLength.toString());
      VideoDownloadService.publish();
      return true;
    } catch (e) {
      return false;
    }
  }

  /** 从在线 m3u8 里取 AES-128 密钥地址 */
  private static async keyUriOf(playlistUrl: string): Promise<string> {
    try {
      const base: string = HttpClient.originOf(playlistUrl) + '/';
      const page: Fetched = await HttpClient.fetchPageQuick(playlistUrl, base);
      const at: number = page.html.indexOf('#EXT-X-KEY');
      if (at < 0) {
        return '';
      }
      const lineEnd: number = page.html.indexOf('\n', at);
      const line: string = lineEnd > at ? page.html.substring(at, lineEnd) : page.html.substring(at);
      const uriAt: number = line.indexOf('URI="');
      if (uriAt < 0) {
        return '';
      }
      const end: number = line.indexOf('"', uriAt + 5);
      if (end < 0) {
        return '';
      }
      return HtmlUtil.abs(page.url, line.substring(uriAt + 5, end));
    } catch (e) {
      return '';
    }
  }

  static formatBytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 MB';
    }
    if (bytes >= 1073741824) {
      return (bytes / 1073741824).toFixed(2) + ' GB';
    }
    return (bytes / 1048576).toFixed(1) + ' MB';
  }

  private static safeName(id: string): string {
    let out: string = '';
    for (let i = 0; i < id.length && i < 96; i++) {
      const c: string = id.charAt(i);
      if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c === '_' || c === '-') {
        out += c;
      }
    }
    return out.length > 0 ? out : 'video';
  }

  private static isOwnedDir(path: string): boolean {
    return path.length > VideoDownloadService.rootDir.length &&
      path.startsWith(VideoDownloadService.rootDir + '/');
  }

  private static dirSize(path: string): number {
    try {
      let total: number = 0;
      const names: string[] = fs.listFileSync(path);
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        try {
          const stat = fs.statSync(p);
          if (stat.isDirectory()) {
            total += VideoDownloadService.dirSize(p);
          } else {
            total += Math.max(0, stat.size);
          }
        } catch (e) {
        }
      }
      return total;
    } catch (e) {
      return 0;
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
      const err: Error = e as Error;
      throw err;
    }
  }

  private static removeDir(path: string): void {
    if (!VideoDownloadService.isOwnedDir(path)) {
      return;
    }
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
      console.warn('[VDL] remove dir failed ' + path);
    }
  }

  private static tasksPath(): string {
    return VideoDownloadService.rootDir + '/tasks.json';
  }

  private static settingsPath(): string {
    return VideoDownloadService.rootDir + '/settings.json';
  }

  private static load(): void {
    try {
      if (!fs.accessSync(VideoDownloadService.tasksPath())) {
        return;
      }
      const raw: string = fs.readTextSync(VideoDownloadService.tasksPath());
      const arr: VideoDownload[] = JSON.parse(raw) as VideoDownload[];
      if (arr === undefined || arr === null) {
        return;
      }
      const clean: VideoDownload[] = [];
      for (let i = 0; i < arr.length; i++) {
        const src: VideoDownload = arr[i];
        if (src === undefined || src === null || src.itemId === undefined || src.itemId.length === 0) {
          continue;
        }
        const t: VideoDownload = new VideoDownload();
        t.itemId = src.itemId;
        t.videoIndex = Number.isFinite(src.videoIndex) ? src.videoIndex : 0;
        t.videoTotal = Number.isFinite(src.videoTotal) && src.videoTotal > 0 ? src.videoTotal : 1;
        t.url = src.url ?? '';
        t.title = src.title ?? '';
        t.taskId = src.taskId ?? '';
        t.dir = src.dir ?? '';
        t.cache = src.cache ?? '';
        t.status = src.status ?? 'queued';
        t.progress = Number.isFinite(src.progress) ? src.progress : 0;
        t.size = Number.isFinite(src.size) ? src.size : 0;
        t.speedBps = Number.isFinite(src.speedBps) ? src.speedBps : 0;
        t.error = src.error ?? '';
        t.createdAt = Number.isFinite(src.createdAt) && src.createdAt > 0 ? src.createdAt : Date.now();
        t.updatedAt = Number.isFinite(src.updatedAt) ? src.updatedAt : t.createdAt;
        clean.push(t);
      }
      VideoDownloadService.tasks = clean;
    } catch (e) {
      VideoDownloadService.tasks = [];
    }
  }

  private static persist(): void {
    VideoDownloadService.writeText(VideoDownloadService.tasksPath(), JSON.stringify(VideoDownloadService.tasks));
  }

  private static loadSettings(): void {
    try {
      if (fs.accessSync(VideoDownloadService.settingsPath())) {
        const cfg: DownloadSettings = JSON.parse(fs.readTextSync(VideoDownloadService.settingsPath())) as DownloadSettings;
        VideoDownloadService.wifiOnly = cfg === undefined || cfg === null || cfg.wifiOnly === undefined ?
          true : cfg.wifiOnly;
      }
    } catch (e) {
      VideoDownloadService.wifiOnly = true;
    }
  }

  private static saveSettings(): void {
    const cfg: DownloadSettings = { wifiOnly: VideoDownloadService.wifiOnly };
    VideoDownloadService.writeText(VideoDownloadService.settingsPath(), JSON.stringify(cfg));
  }

  private static writeText(path: string, text: string): void {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
    } catch (e) {
      console.warn('[VDL] persist failed ' + path);
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (e) {
        }
      }
    }
  }

  private static writeBytes(path: string, data: ArrayBuffer): void {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, data);
    } catch (e) {
      console.warn('[VDL] key persist failed');
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (e) {
        }
      }
    }
  }

  /** 下载完成后缓存 AES-128 密钥，离线播放时由本机回环服务提供，不再依赖远端。 */
  private static async cacheKey(dir: string): Promise<boolean> {
    const list: string = VideoDownloadService.findFile(dir, '.m3u8', 0);
    if (list.length === 0) {
      return false;
    }
    try {
      const text: string = fs.readTextSync(list);
      const at: number = text.indexOf('#EXT-X-KEY');
      if (at < 0) {
        return false;
      }
      const lineEnd: number = text.indexOf('\n', at);
      const line: string = lineEnd > at ? text.substring(at, lineEnd) : text.substring(at);
      const uriAt: number = line.indexOf('URI="');
      if (uriAt < 0) {
        return false;
      }
      const end: number = line.indexOf('"', uriAt + 5);
      if (end < 0) {
        return false;
      }
      const uri: string = line.substring(uriAt + 5, end);
      if (!uri.startsWith('http')) {
        return false;
      }
      const key: ArrayBuffer = await HttpClient.fetchBytes(uri);
      if (key.byteLength === 16) {
        const slash: number = list.lastIndexOf('/');
        const keyPath: string = slash > 0 ? list.substring(0, slash) + '/crypt.key' : dir + '/crypt.key';
        VideoDownloadService.writeBytes(keyPath, key);
        console.info('[VDL] key cached bytes=' + key.byteLength.toString());
        VideoDownloadService.publish();
        return true;
      }
    } catch (e) {
      console.warn('[VDL] key cache failed ' + (e as Error).message);
    }
    return false;
  }
}
