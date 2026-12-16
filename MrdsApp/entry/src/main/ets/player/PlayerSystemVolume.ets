import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { clampNumber } from './PlayerOptions';

const VOLUME_LOG_DOMAIN: number = 0x1002;
const VOLUME_LOG_TAG: string = 'MrdsVolume';

/**
 * 系统媒体音量桥接。
 *
 * - 读取使用 API 20+ 的 AudioVolumeManager.getVolumeByStream(STREAM_USAGE_MUSIC) /
 *   getMinVolumeByStream / getMaxVolumeByStream，按系统真实档位（非虚构 0..100 连续值）工作；
 * - 写入使用 AudioManager.setVolume(AudioVolumeType.MEDIA, level)。公开 API 26 中
 *   AudioVolumeGroupManager 只有只读档位，不带 system setter；AudioManager.setVolume
 *   虽标记 deprecated，但对 MEDIA 流仍可写且无需铃声策略权限，写入后由系统音量事件回读校验；
 * - 监听 streamVolumeChange（API 20+），硬件音量键或控制中心改音量时播放器 UI/手势基线同步；
 * - 若系统 API 初始化/写入失败，页面可回退到 AVPlayer.setVolume，不影响视频播放。
 */
export class PlayerSystemVolume {
  private audioManager: audio.AudioManager | null = null;
  private volumeManager: audio.AudioVolumeManager | null = null;
  private streamUsage: audio.StreamUsage = audio.StreamUsage.STREAM_USAGE_MUSIC;
  private volumeType: audio.AudioVolumeType = audio.AudioVolumeType.MEDIA;
  private minLevel: number = 0;
  private maxLevel: number = 15;
  private level: number = 15;
  private lastNonZeroLevel: number = 15;
  private ready: boolean = false;
  private disposed: boolean = false;
  private onChange: (percent: number, level: number, maxLevel: number) => void;
  private volumeEventCallback: ((event: audio.StreamVolumeEvent) => void) | null = null;

  constructor(onChange: (percent: number, level: number, maxLevel: number) => void) {
    this.onChange = onChange;
  }

  private log(message: string): void {
    try {
      hilog.info(VOLUME_LOG_DOMAIN, VOLUME_LOG_TAG, '%{public}s', message);
    } catch (e) {
    }
  }

  initialize(): void {
    if (this.disposed || this.ready) {
      return;
    }
    try {
      this.audioManager = audio.getAudioManager();
      this.volumeManager = this.audioManager.getVolumeManager();
      this.minLevel = this.volumeManager.getMinVolumeByStream(this.streamUsage);
      this.maxLevel = this.volumeManager.getMaxVolumeByStream(this.streamUsage);
      if (!Number.isFinite(this.maxLevel) || this.maxLevel <= this.minLevel) {
        this.maxLevel = this.minLevel + 1;
      }
      this.level = this.clampLevel(this.volumeManager.getVolumeByStream(this.streamUsage));
      if (this.level > this.minLevel) {
        this.lastNonZeroLevel = this.level;
      }
      this.volumeEventCallback = (event: audio.StreamVolumeEvent): void => {
        this.handleStreamVolumeChange(event);
      };
      this.volumeManager.on('streamVolumeChange', this.streamUsage, this.volumeEventCallback);
      this.ready = true;
      this.log('system media volume ready level=' + this.level.toString() + ' min=' + this.minLevel.toString() +
        ' max=' + this.maxLevel.toString());
      this.emit();
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.ready = false;
      this.log('system media volume unavailable code=' + (err.code ?? -1).toString());
    }
  }

  private clampLevel(value: number): number {
    if (!Number.isFinite(value)) {
      return this.minLevel;
    }
    return clampNumber(Math.round(value), this.minLevel, this.maxLevel);
  }

  private emit(): void {
    if (!this.disposed) {
      this.onChange(this.getPercent(), this.level, this.maxLevel);
    }
  }

  private handleStreamVolumeChange(event: audio.StreamVolumeEvent): void {
    if (this.disposed || event.streamUsage !== this.streamUsage || !Number.isFinite(event.volume)) {
      return;
    }
    const next: number = this.clampLevel(event.volume);
    if (next === this.level) {
      return;
    }
    this.level = next;
    if (next > this.minLevel) {
      this.lastNonZeroLevel = next;
    }
    this.log('system volume event level=' + this.level.toString() + ' updateUi=' + String(event.updateUi));
    this.emit();
  }

  isReady(): boolean {
    return this.ready && !this.disposed;
  }

  getPercent(): number {
    if (!this.ready) {
      return 1.0;
    }
    return clampNumber((this.level - this.minLevel) / (this.maxLevel - this.minLevel), 0, 1);
  }

  getLevel(): number {
    return this.level;
  }

  getMaxLevel(): number {
    return this.maxLevel;
  }

  isMuted(): boolean {
    return this.ready && this.level <= this.minLevel;
  }

  private readBackSystemLevel(): void {
    if (this.volumeManager === null) {
      return;
    }
    try {
      const actual: number = this.clampLevel(this.volumeManager.getVolumeByStream(this.streamUsage));
      if (actual !== this.level) {
        this.level = actual;
        if (actual > this.minLevel) {
          this.lastNonZeroLevel = actual;
        }
        this.emit();
      }
    } catch (e) {
    }
  }

  private applyLevel(targetLevel: number): void {
    if (!this.ready || this.disposed) {
      return;
    }
    const next: number = this.clampLevel(targetLevel);
    if (next > this.minLevel) {
      this.lastNonZeroLevel = next;
    }
    const changed: boolean = next !== this.level;
    this.level = next;
    if (!changed) {
      return;
    }
    this.emit();
    const manager: audio.AudioManager | null = this.audioManager;
    if (manager === null) {
      return;
    }
    try {
      manager.setVolume(this.volumeType, next).then((): void => {
        if (this.disposed) {
          return;
        }
        this.readBackSystemLevel();
        this.log('system volume set level=' + this.level.toString() + '/' + this.maxLevel.toString());
      }).catch((err: BusinessError): void => {
        this.log('system volume set rejected code=' + (err.code ?? -1).toString());
        this.readBackSystemLevel();
      });
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('system volume set failed code=' + (err.code ?? -1).toString());
      this.readBackSystemLevel();
    }
  }

  /** 0..1 百分比映射到系统整数档位；写入成功后 UI 以系统档位对应百分比为准。 */
  setPercent(percent: number): void {
    if (!this.ready) {
      return;
    }
    const normalized: number = clampNumber(percent, 0, 1);
    this.applyLevel(this.minLevel + normalized * (this.maxLevel - this.minLevel));
  }

  setLevel(level: number): void {
    this.applyLevel(level);
  }

  toggleMute(): void {
    if (!this.ready) {
      return;
    }
    if (this.level > this.minLevel) {
      this.lastNonZeroLevel = this.level;
      this.applyLevel(this.minLevel);
    } else {
      const restore: number = this.lastNonZeroLevel > this.minLevel ?
        this.lastNonZeroLevel : this.minLevel + Math.max(1, Math.round((this.maxLevel - this.minLevel) / 2));
      this.applyLevel(restore);
    }
  }

  release(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    if (this.volumeManager !== null && this.volumeEventCallback !== null) {
      try {
        this.volumeManager.off('streamVolumeChange', this.volumeEventCallback);
      } catch (e) {
      }
    }
    this.volumeEventCallback = null;
    this.ready = false;
  }
}
