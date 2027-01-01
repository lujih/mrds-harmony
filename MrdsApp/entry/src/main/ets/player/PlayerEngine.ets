import { media } from '@kit.MediaKit';
import { Diag } from '../service/Diag';
import { audio } from '@kit.AudioKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LocalMediaServer } from '../service/LocalMediaServer';
import {
  PLAYER_DEFAULT_SCALE_INDEX,
  PLAYER_DEFAULT_SPEED_INDEX,
  PLAYER_SCALE_OPTIONS,
  PLAYER_SPEED_OPTIONS,
  clampNumber,
  clampSeekMs
} from './PlayerOptions';

const LOG_DOMAIN: number = 0x1002;
const LOG_TAG: string = 'MrdsPlayer';

export enum PlayerPhase {
  LOADING = 'loading',
  PREPARED = 'prepared',
  PLAYING = 'playing',
  PAUSED = 'paused',
  ENDED = 'ended',
  ERROR = 'error',
  RELEASED = 'released'
}

/**
 * 自研播放引擎：唯一持有 AVPlayer，页面只通过公开命令和只读 getter 驱动 UI。
 * - 仅使用公开 Media Kit API：url、surfaceId、prepare/play/pause/seek/reset/release、
 *   timeUpdate/durationUpdate/seekDone/bufferingUpdate/videoSizeChange/error/audioInterrupt；
 * - 所有异步回调校验 disposed 与实例归属，防止旧实例/销毁后回调污染状态；
 * - surface 先到或后到都能正确 prepare；surface 重建时在允许的状态重绑；
 * - 续播在 prepared 后精确 seek，等 seekDone 再起播；不把展示字符串当数据源。
 */
export class PlayerEngine {
  private player: media.AVPlayer | null = null;
  private creating: Promise<void> | null = null;
  private disposed: boolean = false;
  private onChange: () => void;
  private url: string = '';
  private videoDir: string = '';
  private mediaServer: LocalMediaServer | null = null;
  private surfaceId: string = '';
  private startMs: number = 0;
  private startSeekIssued: boolean = false;
  private prepareStarted: boolean = false;
  private perfSourceKind: string = '';
  private perfSourceAt: number = 0;
  private perfInitialized: boolean = false;
  private perfPrepared: boolean = false;
  private perfFirstPlaying: boolean = false;
  private perfBuffering: boolean = false;
  private perfBufferAt: number = 0;
  private reloadOnIdle: boolean = false;
  private intentPlaying: boolean = false;
  private phase: PlayerPhase = PlayerPhase.LOADING;
  private positionMs: number = 0;
  private durationMs: number = 0;
  private bufferedPercent: number = 0;
  private cachedDurationMs: number = 0;
  private bufferedPercentRaw: number = 0;
  private seeking: boolean = false;
  private pendingPlayAfterSeek: boolean = false;
  private scrubbing: boolean = false;
  private buffering: boolean = false;
  private ended: boolean = false;
  private errorMessage: string = '';
  private errorCode: number = 0;
  private aspectWidth: number = 0;
  private aspectHeight: number = 0;
  private speedIndex: number = PLAYER_DEFAULT_SPEED_INDEX;
  private temporarySpeedActive: boolean = false;
  private lastConfirmedSpeed: number = 0;
  private scaleIndex: number = PLAYER_DEFAULT_SCALE_INDEX;
  private volume: number = 1.0;
  private muted: boolean = false;
  private active: boolean = true;
  private pausedByInterrupt: boolean = false;
  /** 短视频流等场景的循环播放开关：prepared 后写入 AVPlayer.loop，默认关闭。 */
  private loopEnabled: boolean = false;

  constructor(onChange: () => void) {
    this.onChange = onChange;
  }

  private notify(): void {
    if (!this.disposed) {
      this.onChange();
    }
  }

  private log(message: string): void {
    try {
      hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s', message);
    } catch (e) {
    }
  }

  // ---------------------------------------------------------------------------
  // 只读状态
  // ---------------------------------------------------------------------------

  getPhase(): PlayerPhase {
    return this.phase;
  }

  isPlaying(): boolean {
    return this.phase === PlayerPhase.PLAYING;
  }

  isBuffering(): boolean {
    return this.buffering;
  }

  isEnded(): boolean {
    return this.ended;
  }

  isSeeking(): boolean {
    return this.seeking;
  }

  getPositionMs(): number {
    return this.positionMs;
  }

  getDurationMs(): number {
    return this.durationMs;
  }

  getBufferedPercent(): number {
    return clampNumber(this.bufferedPercent, 0, 100);
  }

  getSpeedIndex(): number {
    return this.speedIndex;
  }

  getSpeedLabel(): string {
    return PLAYER_SPEED_OPTIONS[this.speedIndex].label;
  }

  getScaleIndex(): number {
    return this.scaleIndex;
  }

  getScaleLabel(): string {
    return PLAYER_SCALE_OPTIONS[this.scaleIndex].label;
  }

  getErrorMessage(): string {
    return this.errorMessage;
  }

  getErrorCode(): number {
    return this.errorCode;
  }

  getVideoWidth(): number {
    return this.aspectWidth;
  }

  getVideoHeight(): number {
    return this.aspectHeight;
  }

  getVolume(): number {
    return this.muted ? 0 : this.volume;
  }

  isMuted(): boolean {
    return this.muted;
  }

  // ---------------------------------------------------------------------------
  // M0 播放性能样本：只观察，不改变播放状态机与用户可见行为
  // ---------------------------------------------------------------------------

  private beginPerfSource(): void {
    this.finishPerfBuffering();
    this.perfSourceKind = this.videoDir.length > 0 ? 'offline' : 'online';
    this.perfSourceAt = Date.now();
    this.perfInitialized = false;
    this.perfPrepared = false;
    this.perfFirstPlaying = false;
    this.perfBuffering = false;
    this.perfBufferAt = 0;
    Diag.playerSourceStart(this.perfSourceKind);
  }

  private endPerfSource(): void {
    this.finishPerfBuffering();
    this.perfSourceAt = 0;
    this.perfInitialized = false;
    this.perfPrepared = false;
    this.perfFirstPlaying = false;
    this.perfBuffering = false;
    this.perfBufferAt = 0;
  }

  private finishPerfBuffering(): void {
    if (!this.perfBuffering) {
      return;
    }
    this.perfBuffering = false;
    const elapsed: number = this.perfBufferAt > 0 ? Date.now() - this.perfBufferAt : 0;
    this.perfBufferAt = 0;
    if (this.perfSourceKind.length > 0) {
      Diag.playerBufferEnd(this.perfSourceKind, elapsed);
    }
  }

  private perfElapsed(): number {
    return this.perfSourceAt > 0 ? Date.now() - this.perfSourceAt : 0;
  }

  // ---------------------------------------------------------------------------
  // 启动 / 生命周期
  // ---------------------------------------------------------------------------

  /**
   * @param autoPlay false 时仅创建 AVPlayer 并异步 prepare（静默预加载），
   *   等待页面调用 play() 再起播；默认 true 与全屏播放器旧行为一致。
   */
  start(url: string, startMs: number, videoDir: string = '', autoPlay: boolean = true): void {
    if (this.disposed) {
      return;
    }
    if (url.length === 0 && videoDir.length === 0) {
      this.fail('视频地址不可用');
      return;
    }
    this.url = url;
    this.videoDir = videoDir;
    this.startMs = Number.isFinite(startMs) && startMs > 0 ? Math.round(startMs) : 0;
    this.startSeekIssued = false;
    this.prepareStarted = false;
    this.intentPlaying = autoPlay;
    this.phase = PlayerPhase.LOADING;
    this.errorCode = 0;
    this.errorMessage = '';
    this.notify();
    this.ensurePlayer();
  }

  private ensurePlayer(): void {
    if (this.disposed || this.player !== null || this.creating !== null) {
      return;
    }
    const task: Promise<void> = this.openPlayer();
    this.creating = task;
    task.then(() => {
      if (this.creating === task) {
        this.creating = null;
      }
    }).catch(() => {
      if (this.creating === task) {
        this.creating = null;
      }
    });
  }

  private async openPlayer(): Promise<void> {
    let created: media.AVPlayer | null = null;
    try {
      created = await media.createAVPlayer();
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('createAVPlayer failed code=' + (err.code ?? -1).toString());
      this.fail('播放器初始化失败，请重试');
      return;
    }
    if (this.disposed) {
      this.detach(created);
      return;
    }
    if (this.player !== null) {
      this.detach(created);
      return;
    }
    this.player = created;
    this.bind(created);
    this.setSource(created);
  }

  private setSource(p: media.AVPlayer): void {
    if (this.disposed || this.player !== p) {
      return;
    }
    this.beginPerfSource();
    if (this.videoDir.length > 0) {
      if (this.videoDir.endsWith('.m3u8')) {
        this.setPlaylistSource(p);
      } else {
        this.setDirectorySource(p);
      }
      return;
    }
    if (this.url.length === 0) {
      this.fail('视频地址不可用');
      return;
    }
    try {
      p.url = this.url;
      this.log('source assigned');
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('assign url failed code=' + (err.code ?? -1).toString());
      this.fail('视频地址无效，请返回重试');
    }
  }

  /** API 26 离线库：AVDownloaderManager 缓存目录通过系统 MediaSource 目录接口交给 AVPlayer。 */
  private async setDirectorySource(p: media.AVPlayer): Promise<void> {
    if (deviceInfo.sdkApiVersion < 26) {
      this.fail('离线视频需要 HarmonyOS 7，请联网播放');
      return;
    }
    try {
      const source: media.MediaSource | undefined = await media.createMediaSourceWithDirectory(this.videoDir);
      if (this.disposed || this.player !== p) {
        return;
      }
      if (source === undefined || source === null) {
        this.fail('离线视频文件不可用，请重新下载');
        return;
      }
      await p.setMediaSource(source);
      this.log('offline directory source assigned');
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('offline source failed code=' + (err.code ?? -1).toString());
      this.fail('离线视频无法播放，请重新下载或联网播放');
    }
  }

  /** 本地 m3u8：本机回环 HTTP 服务提供播放列表与本地分片，AVPlayer 按普通 HLS 播放。 */
  private async setPlaylistSource(p: media.AVPlayer): Promise<void> {
    try {
      const server: LocalMediaServer = new LocalMediaServer();
      const url: string = await server.start(this.videoDir);
      if (this.disposed || this.player !== p) {
        await server.stop();
        return;
      }
      this.mediaServer = server;
      // 本机回环几乎不限速：不设上限时 HLS 栈会在数秒内把整片缓冲进内存（真机实测 RSS 1.2GB）。
      const source: media.MediaSource = media.createMediaSourceWithUrl(url, {});
      const strategy: media.PlaybackStrategy = { preferredBufferDuration: 10 };
      await p.setMediaSource(source, strategy);
      this.log('offline local playlist assigned ' + url);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('offline playlist failed code=' + (err.code ?? -1).toString());
      this.fail('离线视频无法播放，请重新下载或联网播放');
    }
  }

  private bind(p: media.AVPlayer): void {
    const owned = (): boolean => !this.disposed && this.player === p;

    p.on('stateChange', (state: media.AVPlayerState) => {
      if (!owned()) {
        return;
      }
      this.onPlayerState(p, state);
    });
    p.on('timeUpdate', (time: number) => {
      if (!owned() || this.seeking || this.scrubbing) {
        return;
      }
      if (Number.isFinite(time) && time >= 0) {
        this.positionMs = this.durationMs > 0 ? Math.min(time, this.durationMs) : time;
        this.notify();
      }
    });
    p.on('durationUpdate', (duration: number) => {
      if (!owned() || !Number.isFinite(duration) || duration <= 0) {
        return;
      }
      this.durationMs = duration;
      this.recalcBuffered();
      if (this.positionMs > duration) {
        this.positionMs = duration;
      }
      this.notify();
    });
    p.on('seekDone', (seekTime: number) => {
      if (!owned()) {
        return;
      }
      this.onSeekDone(p, seekTime);
    });
    p.on('speedDone', (speed: number) => {
      if (!owned()) {
        return;
      }
      this.onSpeedDone(speed);
    });
    p.on('bufferingUpdate', (infoType: media.BufferingInfoType, value: number) => {
      if (!owned()) {
        return;
      }
      this.onBuffering(infoType, value);
    });
    p.on('videoSizeChange', (width: number, height: number) => {
      if (!owned()) {
        return;
      }
      if (Number.isFinite(width) && Number.isFinite(height) && width > 0 && height > 0) {
        this.aspectWidth = width;
        this.aspectHeight = height;
        this.notify();
      }
    });
    p.on('error', (error: BusinessError) => {
      if (!owned()) {
        return;
      }
      this.handlePlaybackError(error);
    });
    p.on('audioInterrupt', (info: audio.InterruptEvent) => {
      if (!owned()) {
        return;
      }
      this.onAudioInterrupt(p, info);
    });
  }

  private detach(p: media.AVPlayer | null): void {
    if (p === null) {
      return;
    }
    try {
      p.off('stateChange');
      p.off('timeUpdate');
      p.off('durationUpdate');
    p.off('seekDone');
    p.off('speedDone');
      p.off('bufferingUpdate');
      p.off('videoSizeChange');
      p.off('error');
      p.off('audioInterrupt');
    } catch (e) {
    }
    try {
      if (p.state !== 'released') {
        p.release().catch((_e: BusinessError) => {
        });
      }
    } catch (e) {
    }
  }

  release(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.endPerfSource();
    this.phase = PlayerPhase.RELEASED;
    this.intentPlaying = false;
    this.seeking = false;
    this.pendingPlayAfterSeek = false;
    const p: media.AVPlayer | null = this.player;
    this.player = null;
    if (this.mediaServer !== null) {
      this.mediaServer.stop().catch((): void => {
      });
      this.mediaServer = null;
    }
    this.detach(p);
    this.log('released');
  }

  /** 页面隐藏/退后台时调用：暂停并让后续回到前台保持暂停，用户可手动继续。 */
  handlePageHidden(): void {
    this.active = false;
    this.pausedByInterrupt = false;
    if (this.player !== null && this.player.state === 'playing') {
      this.pause();
    } else {
      this.intentPlaying = false;
    }
  }

  setActive(active: boolean): void {
    this.active = active;
  }

  // ---------------------------------------------------------------------------
  // surface 绑定
  // ---------------------------------------------------------------------------

  attachSurface(surfaceId: string): void {
    if (this.disposed || surfaceId.length === 0) {
      return;
    }
    const isNew: boolean = this.surfaceId !== surfaceId;
    this.surfaceId = surfaceId;
    this.log('surface attached changed=' + (isNew ? '1' : '0'));
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    try {
      const state: string = p.state;
      if (state === 'initialized') {
        this.preparePlayer(p);
      } else if (state === 'prepared' || state === 'playing' || state === 'paused' || state === 'completed' ||
        state === 'stopped') {
        p.surfaceId = surfaceId;
        if (this.intentPlaying && (state === 'prepared' || state === 'paused' || state === 'stopped')) {
          this.safePlay(p);
        }
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('attachSurface failed code=' + (err.code ?? -1).toString());
    }
  }

  detachSurface(surfaceId: string): void {
    if (surfaceId !== this.surfaceId) {
      return;
    }
    this.surfaceId = '';
    this.log('surface detached');
    const p: media.AVPlayer | null = this.player;
    if (p !== null && p.state === 'playing') {
      try {
        p.pause().catch((_e: BusinessError) => {
        });
      } catch (e) {
      }
    }
  }

  // ---------------------------------------------------------------------------
  // AVPlayer 状态机
  // ---------------------------------------------------------------------------

  private onPlayerState(p: media.AVPlayer, state: media.AVPlayerState): void {
    switch (state) {
      case 'idle':
        if (this.reloadOnIdle) {
          this.reloadOnIdle = false;
          this.prepareStarted = false;
          this.setSource(p);
        }
        break;
      case 'initialized':
        if (this.perfSourceAt > 0 && !this.perfInitialized) {
          this.perfInitialized = true;
          Diag.playerInitialized(this.perfSourceKind, this.perfElapsed());
        }
        this.phase = this.ended ? PlayerPhase.LOADING : this.phase;
        if (this.surfaceId.length > 0) {
          this.preparePlayer(p);
        } else {
          this.log('waiting for surface');
          if (this.phase !== PlayerPhase.LOADING) {
            this.phase = PlayerPhase.LOADING;
            this.notify();
          }
        }
        break;
      case 'prepared':
        this.onPrepared(p);
        break;
      case 'playing':
        if (this.perfSourceAt > 0 && !this.perfFirstPlaying) {
          this.perfFirstPlaying = true;
          Diag.playerFirstPlay(this.perfSourceKind, this.perfElapsed());
        }
        this.finishPerfBuffering();
        this.phase = PlayerPhase.PLAYING;
        this.ended = false;
        this.buffering = false;
        this.intentPlaying = true;
        this.pausedByInterrupt = false;
        this.log('state=playing');
        this.notify();
        break;
      case 'paused':
        this.finishPerfBuffering();
        this.buffering = false;
        if (!this.ended) {
          this.phase = PlayerPhase.PAUSED;
        }
        this.log('state=paused');
        this.notify();
        break;
      case 'completed':
        this.onCompleted(p);
        break;
      case 'stopped':
        this.finishPerfBuffering();
        if (!this.ended) {
          this.phase = PlayerPhase.PAUSED;
        }
        this.notify();
        break;
      case 'error':
        this.fail(this.errorMessage.length > 0 ? this.errorMessage : '视频加载或播放出错，请稍后重试');
        break;
      case 'released':
        this.endPerfSource();
        break;
      default:
        break;
    }
  }

  private preparePlayer(p: media.AVPlayer): void {
    if (this.prepareStarted) {
      return;
    }
    this.prepareStarted = true;
    try {
      p.surfaceId = this.surfaceId;
      p.prepare().catch((err: BusinessError) => {
        if (!this.disposed && this.player === p) {
          this.log('prepare rejected code=' + (err.code ?? -1).toString());
          this.fail('视频加载失败，请检查网络后重试');
        }
      });
      this.log('prepare requested');
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('prepare failed code=' + (err.code ?? -1).toString());
      this.fail('视频加载失败，请检查网络后重试');
    }
  }

  private onPrepared(p: media.AVPlayer): void {
    this.prepareStarted = true;
    if (this.perfSourceAt > 0 && !this.perfPrepared) {
      this.perfPrepared = true;
      Diag.playerPrepared(this.perfSourceKind, this.perfElapsed());
    }
    if (p.duration > 0 && Number.isFinite(p.duration)) {
      this.durationMs = p.duration;
    }
    if (p.width > 0 && p.height > 0) {
      this.aspectWidth = p.width;
      this.aspectHeight = p.height;
    }
    this.log('prepared duration=' + Math.round(this.durationMs).toString() + ' size=' +
      Math.round(this.aspectWidth).toString() + 'x' + Math.round(this.aspectHeight).toString());
    this.applyScale(p);
    this.applyVolume(p);
    this.applyStoredSpeed(p);
    this.applyLoop(p);
    const resumeAt: number = this.startMs;
    this.startMs = 0;
    const shouldResume: boolean = resumeAt >= 3000 && this.durationMs > 0 &&
      resumeAt < this.durationMs - 3000 && !this.startSeekIssued;
    if (shouldResume) {
      this.startSeekIssued = true;
      this.seeking = true;
      this.pendingPlayAfterSeek = this.intentPlaying;
      this.positionMs = clampSeekMs(resumeAt, this.durationMs);
      this.log('resume seek to ' + Math.round(this.positionMs).toString() + 'ms');
      this.notify();
      try {
        p.seek(this.positionMs, media.SeekMode.SEEK_CLOSEST);
      } catch (e) {
        this.seeking = false;
        this.pendingPlayAfterSeek = false;
        this.log('resume seek failed');
      }
      return;
    }
    if (this.intentPlaying) {
      this.safePlay(p);
    } else {
      this.phase = PlayerPhase.PAUSED;
      this.notify();
    }
  }

  private onCompleted(p: media.AVPlayer): void {
    this.finishPerfBuffering();
    this.phase = PlayerPhase.ENDED;
    this.ended = true;
    this.intentPlaying = false;
    this.buffering = false;
    this.seeking = false;
    this.pendingPlayAfterSeek = false;
    this.pausedByInterrupt = false;
    if (this.durationMs > 0) {
      this.positionMs = this.durationMs;
    }
    this.speedIndex = PLAYER_DEFAULT_SPEED_INDEX;
    this.temporarySpeedActive = false;
    try {
      p.setSpeed(PLAYER_SPEED_OPTIONS[PLAYER_DEFAULT_SPEED_INDEX].speed);
    } catch (e) {
    }
    this.log('state=completed');
    this.notify();
  }

  private onSeekDone(p: media.AVPlayer, seekTime: number): void {
    this.seeking = false;
    let landed: number = seekTime;
    try {
      const actual: number = p.currentTime;
      if (Number.isFinite(actual) && actual >= 0) {
        landed = actual;
      }
    } catch (e) {
    }
    if (this.durationMs > 0) {
      landed = clampSeekMs(landed, this.durationMs);
    }
    this.positionMs = landed;
    const resume: boolean = this.pendingPlayAfterSeek;
    this.pendingPlayAfterSeek = false;
    this.log('seekDone at ' + Math.round(landed).toString() + 'ms');
    // 拖动进度/横滑时页面先暂停以冻结画面；resume 由手势开始时是否在播放/已结束决定。
    // 用户若在 seek 等待期间主动暂停，pause() 会清掉 pendingPlayAfterSeek，因此这里无需再要求 intentPlaying。
    if (resume && !this.disposed) {
      this.intentPlaying = true;
      this.safePlay(p);
    } else {
      if (this.phase === PlayerPhase.LOADING || this.phase === PlayerPhase.PREPARED) {
        this.phase = PlayerPhase.PAUSED;
      }
      this.notify();
    }
  }

  private onBuffering(infoType: media.BufferingInfoType, value: number): void {
    if (infoType === media.BufferingInfoType.BUFFERING_START) {
      if (!this.buffering) {
        this.buffering = true;
        this.notify();
      }
      if (this.perfSourceAt > 0 && this.perfFirstPlaying && !this.perfBuffering) {
        this.perfBuffering = true;
        this.perfBufferAt = Date.now();
        Diag.playerBufferStart(this.perfSourceKind);
      }
    } else if (infoType === media.BufferingInfoType.BUFFERING_END) {
      if (this.buffering) {
        this.buffering = false;
        this.notify();
      }
      this.finishPerfBuffering();
    } else if (infoType === media.BufferingInfoType.CACHED_DURATION) {
      if (Number.isFinite(value) && value >= 0) {
        this.cachedDurationMs = value;
        this.recalcBuffered();
        this.notify();
      }
    } else if (infoType === media.BufferingInfoType.BUFFERING_PERCENT) {
      if (Number.isFinite(value) && value >= 0) {
        this.bufferedPercentRaw = Math.min(100, value);
        if (this.cachedDurationMs <= 0) {
          this.bufferedPercent = this.bufferedPercentRaw;
          this.notify();
        }
      }
    }
  }

  private recalcBuffered(): void {
    let pct: number = this.bufferedPercentRaw;
    if (this.cachedDurationMs > 0 && this.durationMs > 0) {
      pct = Math.max(pct, this.cachedDurationMs / this.durationMs * 100);
    }
    const next: number = clampNumber(pct, 0, 100);
    if (Math.abs(next - this.bufferedPercent) >= 0.25) {
      this.bufferedPercent = next;
    }
  }

  private handlePlaybackError(error: BusinessError): void {
    this.errorCode = error.code ?? 0;
    this.log('playback error code=' + this.errorCode.toString());
    Diag.playerError('playback error code=' + this.errorCode.toString(), this.errorCode,
      this.videoDir.length > 0 ? 'offline' : 'online');
    this.fail('视频加载或播放出错，请检查网络后重试');
  }

  private fail(message: string): void {
    if (this.disposed) {
      return;
    }
    this.endPerfSource();
    this.errorMessage = message;
    this.phase = PlayerPhase.ERROR;
    this.intentPlaying = false;
    this.seeking = false;
    this.pendingPlayAfterSeek = false;
    this.buffering = false;
    this.pausedByInterrupt = false;
    this.notify();
  }

  // ---------------------------------------------------------------------------
  // 公开播控命令
  // ---------------------------------------------------------------------------

  private safePlay(p: media.AVPlayer): void {
    this.intentPlaying = true;
    try {
      p.play().catch((err: BusinessError) => {
        if (!this.disposed && this.player === p) {
          this.log('play rejected code=' + (err.code ?? -1).toString());
          this.fail('无法继续播放，请重试');
        }
      });
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('play failed code=' + (err.code ?? -1).toString());
      this.fail('无法继续播放，请重试');
    }
  }

  play(): void {
    if (this.disposed || this.phase === PlayerPhase.ERROR || this.phase === PlayerPhase.RELEASED) {
      return;
    }
    if (this.ended) {
      this.replay();
      return;
    }
    this.intentPlaying = true;
    this.pausedByInterrupt = false;
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    const state: string = p.state;
    if (state === 'playing') {
      return;
    }
    if (state === 'prepared' || state === 'paused' || state === 'stopped') {
      this.safePlay(p);
    } else if (state === 'completed') {
      this.replay();
    }
  }

  pause(): void {
    if (this.disposed) {
      return;
    }
    this.intentPlaying = false;
    this.pausedByInterrupt = false;
    this.pendingPlayAfterSeek = false;
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    try {
      if (p.state === 'playing') {
        p.pause().catch((err: BusinessError) => {
          this.log('pause rejected code=' + (err.code ?? -1).toString());
        });
      } else if (p.state === 'prepared' && !this.seeking) {
        this.phase = PlayerPhase.PAUSED;
        this.notify();
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('pause failed code=' + (err.code ?? -1).toString());
    }
  }

  togglePlay(): void {
    if (this.ended) {
      this.replay();
      return;
    }
    if (this.phase === PlayerPhase.PLAYING) {
      this.pause();
    } else if (this.phase === PlayerPhase.PAUSED || this.phase === PlayerPhase.PREPARED ||
      this.phase === PlayerPhase.LOADING) {
      // 加载/seek 中允许先设置播放意图；真正起播仍等待 prepared/seekDone。
      this.play();
      if (this.phase === PlayerPhase.LOADING) {
        this.intentPlaying = true;
        this.notify();
      }
    }
  }

  replay(): void {
    if (this.disposed) {
      return;
    }
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    this.ended = false;
    this.intentPlaying = true;
    this.speedIndex = PLAYER_DEFAULT_SPEED_INDEX;
    this.temporarySpeedActive = false;
    this.applyStoredSpeed(p);
    this.applyScale(p);
    this.seekInternal(p, 0, true);
  }

  /** 以毫秒为目标精确跳转；可选在 seekDone 后自动起播。 */
  seekTo(targetMs: number, resumeAfterSeek: boolean): void {
    if (this.disposed) {
      return;
    }
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return;
    }
    this.seekInternal(p, clampSeekMs(targetMs, this.durationMs), resumeAfterSeek);
  }

  /** 快进/快退（方向键或双击），保持原播放状态；已结束则重播目标位置。 */
  seekRelative(deltaMs: number): void {
    if (this.disposed) {
      return;
    }
    const resume: boolean = this.phase === PlayerPhase.PLAYING || this.ended;
    const base: number = this.positionMs;
    this.seekTo(base + deltaMs, resume);
  }

  private seekInternal(p: media.AVPlayer, targetMs: number, resumeAfterSeek: boolean): void {
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed' &&
      state !== 'stopped') {
      return;
    }
    const target: number = this.durationMs > 0 ? clampSeekMs(targetMs, this.durationMs) : Math.max(0, targetMs);
    this.seeking = true;
    this.ended = false;
    this.pendingPlayAfterSeek = resumeAfterSeek;
    this.positionMs = target;
    this.log('seek request ' + Math.round(target).toString() + 'ms');
    this.notify();
    try {
      p.seek(target, media.SeekMode.SEEK_CLOSEST);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('seek failed code=' + (err.code ?? -1).toString());
      this.seeking = false;
      if (resumeAfterSeek) {
        this.safePlay(p);
      } else {
        this.notify();
      }
    }
  }

  setScrubbing(value: boolean): void {
    this.scrubbing = value;
  }

  setSpeedByIndex(index: number): void {
    if (index < 0 || index >= PLAYER_SPEED_OPTIONS.length) {
      return;
    }
    this.speedIndex = index;
    this.temporarySpeedActive = false;
    const p: media.AVPlayer | null = this.player;
    if (p !== null) {
      this.applyStoredSpeed(p);
    }
    this.notify();
  }

  /** 长按临时倍速：不修改用户选择的 speedIndex，松手/取消时据此恢复。 */
  setTemporarySpeedByIndex(index: number): boolean {
    if (index < 0 || index >= PLAYER_SPEED_OPTIONS.length) {
      return false;
    }
    const p: media.AVPlayer | null = this.player;
    if (p === null) {
      return false;
    }
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      this.log('temporarySpeed ignored state=' + state);
      return false;
    }
    const option = PLAYER_SPEED_OPTIONS[index];
    try {
      this.temporarySpeedActive = true;
      p.setSpeed(option.speed);
      this.log('temporarySpeed request=' + option.label + ' userSpeed=' + PLAYER_SPEED_OPTIONS[this.speedIndex].label);
      return true;
    } catch (e) {
      this.temporarySpeedActive = false;
      const err: BusinessError = e as BusinessError;
      this.log('temporarySpeed failed code=' + (err.code ?? -1).toString());
      return false;
    }
  }

  /** 正常抬手或被打断：恢复用户之前选择的倍速，而非固定1.0×。 */
  restoreUserSpeed(): void {
    if (!this.temporarySpeedActive) {
      return;
    }
    this.temporarySpeedActive = false;
    const p: media.AVPlayer | null = this.player;
    const label: string = PLAYER_SPEED_OPTIONS[this.speedIndex].label;
    this.log('temporarySpeed restore userSpeed=' + label);
    if (p !== null) {
      this.applyStoredSpeed(p);
    }
  }

  private onSpeedDone(speed: number): void {
    this.lastConfirmedSpeed = speed;
    let label: string = 'unknown';
    for (let i = 0; i < PLAYER_SPEED_OPTIONS.length; i++) {
      if (Number(PLAYER_SPEED_OPTIONS[i].speed) === speed) {
        label = PLAYER_SPEED_OPTIONS[i].label;
        break;
      }
    }
    this.log('speedDone value=' + speed.toString() + ' label=' + label +
      ' temporary=' + String(this.temporarySpeedActive));
  }

  private applyStoredSpeed(p: media.AVPlayer): void {
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      return;
    }
    try {
      p.setSpeed(PLAYER_SPEED_OPTIONS[this.speedIndex].speed);
      this.log('speed=' + PLAYER_SPEED_OPTIONS[this.speedIndex].label);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('setSpeed failed code=' + (err.code ?? -1).toString());
    }
  }

  setScaleByIndex(index: number): void {
    if (index < 0 || index >= PLAYER_SCALE_OPTIONS.length) {
      return;
    }
    this.scaleIndex = index;
    const p: media.AVPlayer | null = this.player;
    if (p !== null) {
      this.applyScale(p);
    }
    this.notify();
  }

  /** 短视频流循环播放：AVPlayer.loop 仅在 prepared 及之后可写，提前设置会在 onPrepared 应用。 */
  setLoop(enabled: boolean): void {
    this.loopEnabled = enabled;
    const p: media.AVPlayer | null = this.player;
    if (p !== null) {
      this.applyLoop(p);
    }
  }

  private applyLoop(p: media.AVPlayer): void {
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      return;
    }
    try {
      p.loop = this.loopEnabled;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('setLoop failed code=' + (err.code ?? -1).toString());
    }
  }

  private applyScale(p: media.AVPlayer): void {
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      return;
    }
    try {
      p.videoScaleType = PLAYER_SCALE_OPTIONS[this.scaleIndex].mode;
      this.log('scale=' + PLAYER_SCALE_OPTIONS[this.scaleIndex].label);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('setScale failed code=' + (err.code ?? -1).toString());
    }
  }

  setVolume(value: number): void {
    const next: number = clampNumber(value, 0, 1);
    const changed: boolean = Math.abs(next - (this.muted ? 0 : this.volume)) >= 0.0005;
    this.volume = next;
    this.muted = next <= 0.001;
    const p: media.AVPlayer | null = this.player;
    if (p !== null) {
      this.applyVolume(p);
    }
    if (changed) {
      // 保留三位小数，确认 AVPlayer 增益为连续浮点无级调节（非系统整数档位）。
      this.log('volume=' + this.getVolume().toFixed(3));
    }
    this.notify();
  }

  toggleMute(): void {
    if (this.muted) {
      this.muted = false;
      if (this.volume <= 0.001) {
        this.volume = 0.5;
      }
    } else {
      this.muted = true;
    }
    const p: media.AVPlayer | null = this.player;
    if (p !== null) {
      this.applyVolume(p);
    }
    this.notify();
  }

  private applyVolume(p: media.AVPlayer): void {
    const state: string = p.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      return;
    }
    try {
      p.setVolume(this.muted ? 0.0 : this.volume);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('setVolume failed code=' + (err.code ?? -1).toString());
    }
  }

  // ---------------------------------------------------------------------------
  // 音频焦点
  // ---------------------------------------------------------------------------

  private onAudioInterrupt(p: media.AVPlayer, info: audio.InterruptEvent): void {
    if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      if (p.state === 'playing') {
        this.pausedByInterrupt = this.intentPlaying;
        this.intentPlaying = false;
        try {
          p.pause().catch((_e: BusinessError) => {
          });
        } catch (e) {
        }
      }
    } else if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      this.pausedByInterrupt = false;
      this.intentPlaying = false;
      if (p.state === 'playing') {
        try {
          p.pause().catch((_e: BusinessError) => {
          });
        } catch (e) {
        }
      }
    } else if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
      if (this.pausedByInterrupt && this.active && !this.disposed) {
        this.pausedByInterrupt = false;
        this.intentPlaying = true;
        this.safePlay(p);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 错误恢复
  // ---------------------------------------------------------------------------

  /** 手动重试：error → reset → idle 重新赋源；不可恢复时重建 AVPlayer。 */
  retry(): void {
    if (this.disposed) {
      return;
    }
    this.errorMessage = '';
    this.errorCode = 0;
    this.phase = PlayerPhase.LOADING;
    this.ended = false;
    this.seeking = false;
    this.buffering = true;
    this.prepareStarted = false;
    this.startSeekIssued = false;
    this.startMs = this.positionMs >= 3000 && this.positionMs < this.durationMs - 3000 ? this.positionMs : 0;
    this.intentPlaying = true;
    this.pausedByInterrupt = false;
    this.notify();
    const p: media.AVPlayer | null = this.player;
    if (p === null || p.state === 'released') {
      this.player = null;
      this.ensurePlayer();
      return;
    }
    if (p.state === 'error') {
      this.reloadOnIdle = true;
      try {
        p.reset().catch((_e: BusinessError) => {
          if (!this.disposed && this.player === p) {
            this.recreatePlayer(p);
          }
        });
      } catch (e) {
        this.recreatePlayer(p);
      }
      return;
    }
    if (p.state === 'idle') {
      this.setSource(p);
    } else if (p.state === 'prepared' || p.state === 'paused' || p.state === 'stopped') {
      this.safePlay(p);
    } else if (p.state === 'completed') {
      this.replay();
    } else if (p.state === 'initialized' && this.surfaceId.length > 0) {
      this.preparePlayer(p);
    }
  }

  /** 在线地址失效（如时效签名过期）时改用新地址重试，保留可恢复的播放位置。 */
  retryWithUrl(url: string): void {
    if (this.disposed || url.length === 0) {
      return;
    }
    this.url = url;
    this.videoDir = '';
    this.retry();
  }

  private recreatePlayer(old: media.AVPlayer): void {
    if (this.disposed || this.player !== old) {
      return;
    }
    this.player = null;
    this.creating = null;
    this.detach(old);
    this.prepareStarted = false;
    this.reloadOnIdle = false;
    this.ensurePlayer();
  }
}
