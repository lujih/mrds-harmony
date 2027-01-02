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
@ObservedV2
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
  @Trace status: string = 'queued';
  @Trace progress: number = 0;
  @Trace size: number = 0;
  @Trace speedBps: number = 0;
  @Trace error: string = '';
  /** 离线密钥是否就绪：由下载完成、启动恢复或补拉密钥的异步流程维护，UI 只读内存状态。 */
  @Trace keyReady: boolean = false;
  createdAt: number = 0;
  updatedAt: number = 0;
  sampleBytes: number = 0;
  sampleAt: number = 0;
}

interface DownloadSettings {
  wifiOnly: boolean;
}

/** 单轮初始化的恢复结果：在会话与代次确认前不修改全局任务数组。 */
class DownloadRestoreResult {
  tasks: VideoDownload[];
  changed: boolean;
  finishTargets: VideoDownload[];
  refreshKeys: VideoDownload[];

  constructor(tasks: VideoDownload[], changed: boolean,
    finishTargets: VideoDownload[], refreshKeys: VideoDownload[]) {
    this.tasks = tasks;
    this.changed = changed;
    this.finishTargets = finishTargets;
    this.refreshKeys = refreshKeys;
  }
}

/** 任务索引落盘用的纯数据快照；字段与 VideoDownload 一一对应。 */
interface MrdsDownloadPersistRow {
  itemId: string;
  videoIndex: number;
  videoTotal: number;
  url: string;
  title: string;
  taskId: string;
  dir: string;
  cache: string;
  status: string;
  progress: number;
  size: number;
  speedBps: number;
  error: string;
  keyReady: boolean;
  createdAt: number;
  updatedAt: number;
  sampleBytes: number;
  sampleAt: number;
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
  private static pollBusy: boolean = false;
  /** 任务索引与设置文件的写入串行异步执行，保持最后快照顺序且不阻塞 UI 线程。 */
  private static writeQueue: Promise<void> = Promise.resolve();
  private static rev: number = 0;
  private static lastActionMessage: string = '';
  private static finishing: string[] = [];
  private static submittingTask: VideoDownload | null = null;
  /** 批量暂停开关：为 true 时 pump 不自动启动后续排队任务，直到单条继续或 resumeAll/enqueue。 */
  private static batchPaused: boolean = false;
  private static lastPublishAt: number = 0;
  private static progressCallback: ((taskId: string, progress: number) => void) | null = null;
  private static statusCallback: ((taskId: string, state: media.AVDownloadTaskState) => void) | null = null;
  private static authorizationGuard: () => boolean = (): boolean => true;
  private static initTokenSeq: number = 0;
  private static activeInitToken: number = 0;

  static setAuthorizationGuard(guard: () => boolean): void {
    VideoDownloadService.authorizationGuard = guard;
  }

  private static isAuthorized(): boolean {
    return VideoDownloadService.authorizationGuard();
  }

  static async init(ctx: common.UIAbilityContext, isActive: () => boolean = (): boolean => true): Promise<boolean> {
    if (!isActive()) {
      return false;
    }
    // 注入初始化会话校验；运行时可在新窗口开始时覆盖为当前窗口的动态 guard。
    VideoDownloadService.authorizationGuard = isActive;
    const token: number = ++VideoDownloadService.initTokenSeq;
    VideoDownloadService.activeInitToken = token;
    VideoDownloadService.rootDir = ctx.filesDir + '/videos';
    try {
      if (!fs.accessSync(VideoDownloadService.rootDir)) {
        fs.mkdirSync(VideoDownloadService.rootDir);
      }
    } catch (e) {
      console.warn('[VDL] create dir failed');
    }
    const loadedWifiOnly: boolean | null = await VideoDownloadService.loadSettings(isActive, token);
    if (loadedWifiOnly === null || !isActive() || token !== VideoDownloadService.activeInitToken) {
      return false;
    }
    VideoDownloadService.wifiOnly = loadedWifiOnly;
    const loadedTasks: VideoDownload[] | null = await VideoDownloadService.load(isActive, token);
    if (loadedTasks === null || !isActive() || token !== VideoDownloadService.activeInitToken) {
      return false;
    }
    VideoDownloadService.supported = deviceInfo.sdkApiVersion >= 26;
    if (!VideoDownloadService.supported) {
      // API20~25：不触碰 API26 media.createAVDownloaderManager。
      VideoDownloadService.ready = false;
      VideoDownloadService.manager = null;
      VideoDownloadService.lastActionMessage = '离线视频需要 HarmonyOS 7，当前系统可使用图文离线缓存';
      console.info('[VDL] AVDownloader unavailable below API 26; video offline disabled');
      VideoDownloadService.publish();
      return true;
    }
    let mgr: media.AVDownloaderManager | null = null;
    let progressCallback: ((taskId: string, progress: number) => void) | null = null;
    let statusCallback: ((taskId: string, state: media.AVDownloadTaskState) => void) | null = null;
    let progressRegistered: boolean = false;
    let statusRegistered: boolean = false;
    try {
      mgr = await media.createAVDownloaderManager();
      if (!isActive() || token !== VideoDownloadService.activeInitToken) {
        return false;
      }
      mgr.setRequestTimeout(30000);
      mgr.allowsCellularAccess(!VideoDownloadService.wifiOnly);
      const progressHandler: (taskId: string, progress: number) => void =
        (taskId: string, progress: number): void => {
          if (VideoDownloadService.manager === mgr) {
            VideoDownloadService.onProgress(taskId, progress);
          }
        };
      const statusHandler: (taskId: string, state: media.AVDownloadTaskState) => void =
        (taskId: string, state: media.AVDownloadTaskState): void => {
          if (VideoDownloadService.manager === mgr) {
            VideoDownloadService.onState(taskId, state);
          }
        };
      progressCallback = progressHandler;
      statusCallback = statusHandler;
      mgr.onProgressChange(progressHandler);
      progressRegistered = true;
      mgr.onStatusChange(statusHandler);
      statusRegistered = true;
      if (!isActive() || token !== VideoDownloadService.activeInitToken) {
        mgr.offStatusChange(statusHandler);
        mgr.offProgressChange(progressHandler);
        progressRegistered = false;
        statusRegistered = false;
        return false;
      }
      const restored: DownloadRestoreResult | null =
        await VideoDownloadService.recover(loadedTasks, mgr, isActive, token);
      if (restored === null || !isActive() || token !== VideoDownloadService.activeInitToken) {
        try {
          mgr.offStatusChange(statusHandler);
        } catch (e2) {
        }
        try {
          mgr.offProgressChange(progressHandler);
        } catch (e3) {
        }
        return false;
      }
      // 所有异步读取/校验均通过后才一次性提交本轮任务快照与管理器。
      VideoDownloadService.manager = mgr;
      VideoDownloadService.progressCallback = progressHandler;
      VideoDownloadService.statusCallback = statusHandler;
      VideoDownloadService.tasks = restored.tasks;
      VideoDownloadService.ready = true;
      if (restored.changed) {
        VideoDownloadService.persist();
      }
      console.info('[VDL] manager ready wifiOnly=' + String(VideoDownloadService.wifiOnly));
      VideoDownloadService.publish();
      for (let i = 0; i < restored.finishTargets.length; i++) {
        VideoDownloadService.startFinish(restored.finishTargets[i]);
      }
      for (let i = 0; i < restored.refreshKeys.length; i++) {
        VideoDownloadService.refreshLegacyKey(restored.refreshKeys[i], token, isActive);
      }
      VideoDownloadService.pump();
      return true;
    } catch (e) {
      if (mgr !== null) {
        try {
          if (statusRegistered && statusCallback !== null) {
            mgr.offStatusChange(statusCallback);
          }
        } catch (e2) {
        }
        try {
          if (progressRegistered && progressCallback !== null) {
            mgr.offProgressChange(progressCallback);
          }
        } catch (e3) {
        }
      }
      const currentAttempt: boolean = token === VideoDownloadService.activeInitToken;
      const ownsManager: boolean = VideoDownloadService.manager === null ||
        (mgr !== null && VideoDownloadService.manager === mgr);
      if (currentAttempt && ownsManager) {
        VideoDownloadService.ready = false;
        VideoDownloadService.manager = null;
        VideoDownloadService.progressCallback = null;
        VideoDownloadService.statusCallback = null;
      }
      if (!isActive() || !currentAttempt) {
        return false;
      }
      if (ownsManager) {
        VideoDownloadService.lastActionMessage = '离线下载服务暂时不可用，请稍后重试';
        console.warn('[VDL] init failed: ' + JSON.stringify(e));
        VideoDownloadService.publish();
      }
      return false;
    }
  }

  /** 重新授权或回前台后恢复串行队列调度；原有管理器与任务状态保持不变。 */
  static resumeQueue(): void {
    if (!VideoDownloadService.ready || VideoDownloadService.manager === null ||
      !VideoDownloadService.isAuthorized()) {
      return;
    }
    VideoDownloadService.pump();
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

  static setWifiOnly(onlyWifi: boolean): boolean {
    const previous: boolean = VideoDownloadService.wifiOnly;
    if (VideoDownloadService.manager !== null) {
      try {
        VideoDownloadService.manager.allowsCellularAccess(!onlyWifi);
      } catch (e) {
        try {
          VideoDownloadService.manager.allowsCellularAccess(!previous);
        } catch (ignore) {
        }
        VideoDownloadService.lastActionMessage = '网络下载策略应用失败，已保留原设置';
        console.warn('[VDL] allowsCellularAccess failed, keep previous policy');
        if (onlyWifi) {
          VideoDownloadService.pauseAll();
          VideoDownloadService.lastActionMessage = '仅 Wi-Fi 策略应用失败，已暂停下载任务';
        }
        VideoDownloadService.publish();
        return false;
      }
    }
    VideoDownloadService.wifiOnly = onlyWifi;
    VideoDownloadService.saveSettings();
    VideoDownloadService.lastActionMessage = onlyWifi ? '已开启仅 Wi-Fi 下载' : '已允许蜂窝网络下载';
    console.info('[VDL] wifiOnly=' + String(onlyWifi));
    VideoDownloadService.publish();
    return true;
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

  /** 离线播放前异步定位 m3u8；避免点击播放时在主线程递归 listFileSync/statSync。 */
  static async playlistOfAsync(itemId: string, videoIndex: number = 0): Promise<string> {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null || t.status !== 'completed' || t.dir.length === 0) {
      return '';
    }
    try {
      if (!(await VideoDownloadService.existsAsync(t.dir))) {
        return '';
      }
      const stat: fs.Stat = await fs.stat(t.dir);
      if (!stat.isDirectory()) {
        return '';
      }
    } catch (e) {
      return '';
    }
    return await VideoDownloadService.findFileAsync(t.dir, '.m3u8', 0);
  }

  private static async findFileAsync(path: string, suffix: string, depth: number): Promise<string> {
    if (depth > 3) {
      return '';
    }
    try {
      const names: string[] = await fs.listFile(path);
      for (let i = 0; i < names.length; i++) {
        if (names[i].endsWith(suffix)) {
          return path + '/' + names[i];
        }
      }
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        try {
          const stat: fs.Stat = await fs.stat(p);
          if (stat.isDirectory()) {
            const found: string = await VideoDownloadService.findFileAsync(p, suffix, depth + 1);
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
    if (VideoDownloadService.batchPaused || !VideoDownloadService.isReady() ||
      VideoDownloadService.manager === null || !VideoDownloadService.isAuthorized()) {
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
  static async cleanupOrphans(): Promise<number> {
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
      names = await fs.listFile(VideoDownloadService.rootDir);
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
        const stat: fs.Stat = await fs.stat(p);
        if (!stat.isDirectory() || referenced.indexOf(p) >= 0 || !VideoDownloadService.isOwnedDir(p)) {
          continue;
        }
        const bytes: number = await VideoDownloadService.dirSizeAsync(p);
        await VideoDownloadService.removeDirAsync(p);
        if (!(await VideoDownloadService.existsAsync(p))) {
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

  static async removeMissingFiles(): Promise<void> {
    for (let i = VideoDownloadService.tasks.length - 1; i >= 0; i--) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      if (t.status === 'completed' && t.dir.length > 0) {
        let ok: boolean = false;
        try {
          if (await VideoDownloadService.existsAsync(t.dir)) {
            const stat: fs.Stat = await fs.stat(t.dir);
            ok = stat.isDirectory();
          }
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
      if (cache.length === 0 || !(await VideoDownloadService.existsAsync(cache))) {
        throw new Error('cache missing');
      }
      await fs.mkdir(staging);
      await VideoDownloadService.copyDirAsync(cache, staging);
      const copied: number = await VideoDownloadService.dirSizeAsync(staging);
      if (copied <= 0) {
        throw new Error('empty offline copy');
      }
      const target: string = VideoDownloadService.rootDir + '/' + dirName;
      if (await VideoDownloadService.existsAsync(target)) {
        await VideoDownloadService.removeDirAsync(target);
      }
      await fs.rename(staging, target);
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
      t.keyReady = await VideoDownloadService.keyReadyAsync(t);
      t.updatedAt = Date.now();
      VideoDownloadService.lastActionMessage = '下载完成：' + t.title;
      console.info('[VDL] completed ' + t.itemId + ' bytes=' + copied.toString() + ' dir=' + target);
      try {
        mgr.removeDownloadTask(taskId);
      } catch (e) {
      }
    } catch (e) {
      try {
        if (await VideoDownloadService.existsAsync(staging)) {
          await VideoDownloadService.removeDirAsync(staging);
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
      VideoDownloadService.poll().catch(() => {
      });
    }, 1000);
  }

  /** 轮询兜底并采集缓存目录字节数计算平均速度；事件仍是主驱动。 */
  private static async poll(): Promise<void> {
    const mgr: media.AVDownloaderManager | null = VideoDownloadService.manager;
    if (mgr === null || VideoDownloadService.pollBusy) {
      return;
    }
    VideoDownloadService.pollBusy = true;
    try {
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
          const bytes: number = await VideoDownloadService.dirSizeAsync(t.cache);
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
    } finally {
      VideoDownloadService.pollBusy = false;
    }
  }

  private static async recover(tasks: VideoDownload[], mgr: media.AVDownloaderManager | null,
    isActive: () => boolean, token: number): Promise<DownloadRestoreResult | null> {
    const valid = (): boolean => isActive() && token === VideoDownloadService.activeInitToken;
    let changed: boolean = false;
    const finishTargets: VideoDownload[] = [];
    const refreshKeys: VideoDownload[] = [];
    for (let i = tasks.length - 1; i >= 0; i--) {
      const t: VideoDownload = tasks[i];
      if (!valid()) {
        return null;
      }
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
          if (t.dir.length > 0 && await VideoDownloadService.existsAsync(t.dir)) {
            if (!valid()) {
              return null;
            }
            const stat: fs.Stat = await fs.stat(t.dir);
            if (!valid()) {
              return null;
            }
            if (stat.isDirectory()) {
              existingSize = await VideoDownloadService.dirSizeAsync(t.dir);
              if (!valid()) {
                return null;
              }
            }
          }
          ok = existingSize > 0;
        } catch (e) {
        }
        if (!valid()) {
          return null;
        }
        if (!ok) {
          tasks.splice(i, 1);
          changed = true;
        } else if (t.size !== existingSize) {
          // 旧版只记了目录未记大小，统一以磁盘实测回填。
          t.size = existingSize;
          t.progress = 1;
          changed = true;
        }
        t.keyReady = await VideoDownloadService.keyReadyAsync(t);
        if (!valid()) {
          return null;
        }
        if (!t.keyReady) {
          // 旧版离线库没有缓存密钥：提交本轮快照后再补拉，避免旧窗口恢复触发发布。
          refreshKeys.push(t);
        }
        continue;
      }
      if (t.status === 'failed') {
        if (t.url.length === 0) {
          // 旧原型没有持久化 URL，无法重试；迁移时移除，避免永久占位。
          tasks.splice(i, 1);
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
            finishTargets.push(t);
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
    if (!valid()) {
      return null;
    }
    return new DownloadRestoreResult(tasks, changed, finishTargets, refreshKeys);
  }

  /** 旧版已完成任务缺密钥时异步补拉；仅在本轮初始化仍为当前会话且任务仍在队列时发布。 */
  private static refreshLegacyKey(t: VideoDownload, token: number,
    isActive: () => boolean): void {
    VideoDownloadService.cacheKey(t.dir).then((ready: boolean): void => {
      if (!ready || !isActive() || token !== VideoDownloadService.activeInitToken) {
        return;
      }
      if (VideoDownloadService.tasks.indexOf(t) < 0) {
        return;
      }
      t.keyReady = true;
      VideoDownloadService.publish();
    }).catch((): void => {
    });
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
      return t.keyReady ? text : text + ' · 密钥缺失，请重新下载';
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

  private static async keyPathOfAsync(t: VideoDownload): Promise<string> {
    const list: string = t.dir.length > 0 ? await VideoDownloadService.findFileAsync(t.dir, '.m3u8', 0) : '';
    if (list.length === 0) {
      return '';
    }
    const slash: number = list.lastIndexOf('/');
    return slash > 0 ? list.substring(0, slash) + '/crypt.key' : '';
  }

  private static async keyReadyAsync(t: VideoDownload): Promise<boolean> {
    const keyPath: string = await VideoDownloadService.keyPathOfAsync(t);
    if (keyPath.length === 0) {
      return false;
    }
    try {
      const stat: fs.Stat = await fs.stat(keyPath);
      return stat.isFile() && stat.size === 16;
    } catch (e) {
      return false;
    }
  }

  /** 离线条目的密钥是否已缓存（无目录视为可用） */
  static keyReadyOf(itemId: string, videoIndex: number = 0): boolean {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    return t === null || t.keyReady;
  }

  static async keyReadyOfAsync(itemId: string, videoIndex: number = 0): Promise<boolean> {
    const t: VideoDownload | null = VideoDownloadService.taskOf(itemId, videoIndex);
    if (t === null) {
      return true;
    }
    if (t.keyReady) {
      return true;
    }
    t.keyReady = await VideoDownloadService.keyReadyAsync(t);
    return t.keyReady;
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
    if (await VideoDownloadService.keyReadyAsync(t)) {
      t.keyReady = true;
      return true;
    }
    if (await VideoDownloadService.cacheKey(t.dir)) {
      t.keyReady = true;
      VideoDownloadService.publish();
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
      const keyPath: string = await VideoDownloadService.keyPathOfAsync(t);
      if (keyPath.length === 0) {
        return false;
      }
      await VideoDownloadService.writeBytesAsync(keyPath, key);
      t.keyReady = true;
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

  private static async existsAsync(path: string): Promise<boolean> {
    try {
      // fs.access 的 Promise 解析为 boolean：文件不存在时返回 false，而不是抛异常。
      return await fs.access(path);
    } catch (e) {
      return false;
    }
  }

  private static async dirSizeAsync(path: string): Promise<number> {
    try {
      let total: number = 0;
      const names: string[] = await fs.listFile(path);
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        try {
          const stat: fs.Stat = await fs.stat(p);
          if (stat.isDirectory()) {
            total += await VideoDownloadService.dirSizeAsync(p);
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

  /** 完成持久化复制使用异步文件接口，避免大目录在主线程同步复制。 */
  private static async copyDirAsync(src: string, dst: string): Promise<void> {
    const names: string[] = await fs.listFile(src);
    for (let i = 0; i < names.length; i++) {
      const sp: string = src + '/' + names[i];
      const dp: string = dst + '/' + names[i];
      const stat: fs.Stat = await fs.stat(sp);
      if (stat.isDirectory()) {
        if (!(await VideoDownloadService.existsAsync(dp))) {
          await fs.mkdir(dp);
        }
        await VideoDownloadService.copyDirAsync(sp, dp);
      } else {
        await fs.copyFile(sp, dp);
      }
    }
  }

  private static async removeDirAsync(path: string): Promise<void> {
    if (!VideoDownloadService.isOwnedDir(path)) {
      return;
    }
    try {
      const names: string[] = await fs.listFile(path);
      for (let i = 0; i < names.length; i++) {
        const p: string = path + '/' + names[i];
        const stat: fs.Stat = await fs.stat(p);
        if (stat.isDirectory()) {
          await VideoDownloadService.removeDirAsync(p);
        } else {
          await fs.unlink(p);
        }
      }
      await fs.rmdir(path);
    } catch (e) {
      console.warn('[VDL] remove dir async failed');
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

  private static async load(isActive: () => boolean,
    token: number): Promise<VideoDownload[] | null> {
    try {
      if (!(await VideoDownloadService.existsAsync(VideoDownloadService.tasksPath()))) {
        return isActive() && token === VideoDownloadService.activeInitToken ? [] : null;
      }
      const raw: string = await fs.readText(VideoDownloadService.tasksPath());
      if (!isActive() || token !== VideoDownloadService.activeInitToken) {
        return null;
      }
      const arr: VideoDownload[] = JSON.parse(raw) as VideoDownload[];
      if (arr === undefined || arr === null) {
        return [];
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
        const rawStatus: string = typeof src.status === 'string' ? src.status : '';
        if (rawStatus === 'queued' || rawStatus === 'running' || rawStatus === 'paused' ||
          rawStatus === 'completed' || rawStatus === 'failed') {
          t.status = rawStatus;
        } else if (t.dir.length > 0) {
          // 兼容被 V2 代理序列化成 __ob_* 内部键的旧记录：有持久目录的按已完成交给 recover 校验有效性。
          t.status = 'completed';
        } else {
          t.status = 'queued';
        }
        t.progress = Number.isFinite(src.progress) ? src.progress : 0;
        t.size = Number.isFinite(src.size) ? src.size : 0;
        t.speedBps = Number.isFinite(src.speedBps) ? src.speedBps : 0;
        t.error = src.error ?? '';
        t.keyReady = src.keyReady === true;
        t.createdAt = Number.isFinite(src.createdAt) && src.createdAt > 0 ? src.createdAt : Date.now();
        t.updatedAt = Number.isFinite(src.updatedAt) ? src.updatedAt : t.createdAt;
        clean.push(t);
      }
      return clean;
    } catch (e) {
      return isActive() && token === VideoDownloadService.activeInitToken ? [] : null;
    }
  }

  private static persist(): void {
    const path: string = VideoDownloadService.tasksPath();
    const text: string = VideoDownloadService.serializeTasks();
    VideoDownloadService.enqueueWrite(async (): Promise<void> => {
      await VideoDownloadService.writeTextAsync(path, text);
    }).catch((): void => {
      console.warn('[VDL] tasks persist failed');
    });
  }

  /**
   * 将任务转成纯数据快照再序列化。ArkUI V2 可观察实例在运行时会持有 __ob_* 内部字段，
   * 直接 JSON.stringify(tasks) 只会写出 __ob_status 等内部键，重启后 status/progress/size 全部丢失。
   */
  private static serializeTasks(): string {
    const rows: MrdsDownloadPersistRow[] = [];
    for (let i = 0; i < VideoDownloadService.tasks.length; i++) {
      const t: VideoDownload = VideoDownloadService.tasks[i];
      rows.push({
        itemId: t.itemId,
        videoIndex: t.videoIndex,
        videoTotal: t.videoTotal,
        url: t.url,
        title: t.title,
        taskId: t.taskId,
        dir: t.dir,
        cache: t.cache,
        status: t.status,
        progress: t.progress,
        size: t.size,
        speedBps: t.speedBps,
        error: t.error,
        keyReady: t.keyReady,
        createdAt: t.createdAt,
        updatedAt: t.updatedAt,
        sampleBytes: t.sampleBytes,
        sampleAt: t.sampleAt
      });
    }
    return JSON.stringify(rows);
  }

  private static async loadSettings(isActive: () => boolean,
    token: number): Promise<boolean | null> {
    try {
      if (await VideoDownloadService.existsAsync(VideoDownloadService.settingsPath())) {
        const raw: string = await fs.readText(VideoDownloadService.settingsPath());
        if (!isActive() || token !== VideoDownloadService.activeInitToken) {
          return null;
        }
        const cfg: DownloadSettings = JSON.parse(raw) as DownloadSettings;
        return cfg === undefined || cfg === null || cfg.wifiOnly === undefined ? true : cfg.wifiOnly;
      }
      return isActive() && token === VideoDownloadService.activeInitToken ? true : null;
    } catch (e) {
      return isActive() && token === VideoDownloadService.activeInitToken ? true : null;
    }
  }

  private static saveSettings(): void {
    const cfg: DownloadSettings = { wifiOnly: VideoDownloadService.wifiOnly };
    const path: string = VideoDownloadService.settingsPath();
    const text: string = JSON.stringify(cfg);
    VideoDownloadService.enqueueWrite(async (): Promise<void> => {
      await VideoDownloadService.writeTextAsync(path, text);
    }).catch((): void => {
      console.warn('[VDL] settings persist failed');
    });
  }

  private static enqueueWrite(task: () => Promise<void>): Promise<void> {
    const run: Promise<void> = VideoDownloadService.writeQueue.then(task, task);
    VideoDownloadService.writeQueue = run.catch((): void => {
    });
    return run;
  }

  private static async writeTextAsync(path: string, text: string): Promise<void> {
    let file: fs.File | null = null;
    try {
      file = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      await fs.write(file.fd, text);
    } finally {
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (e) {
        }
      }
    }
  }

  private static async writeBytesAsync(path: string, data: ArrayBuffer): Promise<void> {
    let file: fs.File | null = null;
    try {
      file = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      await fs.write(file.fd, data);
    } finally {
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (e) {
        }
      }
    }
  }

  /** 下载完成后缓存 AES-128 密钥，离线播放时由本机回环服务提供，不再依赖远端。 */
  private static async cacheKey(dir: string): Promise<boolean> {
    const list: string = await VideoDownloadService.findFileAsync(dir, '.m3u8', 0);
    if (list.length === 0) {
      return false;
    }
    try {
      const text: string = await fs.readText(list);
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
        await VideoDownloadService.writeBytesAsync(keyPath, key);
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
