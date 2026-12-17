import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { clampNumber } from './PlayerOptions';

const VOLUME_LOG_DOMAIN: number = 0x1002;
const VOLUME_LOG_TAG: string = 'MrdsVolume';

/**
 * 只读系统媒体音量监视器。
 *
 * 公开 API 26 不允许应用直接写系统音量档位；本类只做官方允许的：
 * - getVolumeByStream(STREAM_USAGE_MUSIC) / getMinVolumeByStream / getMaxVolumeByStream 读取；
 * - on('streamVolumeChange') 监听用户在 AVVolumePanel、硬件音量键或控制中心里的调节。
 * 写入只由系统组件 AVVolumePanel 在用户 UI 操作时完成，绝不调用 AudioManager.setVolume。
 */
export class PlayerSystemVolumeMonitor {
  private volumeManager: audio.AudioVolumeManager | null = null;
  private streamUsage: audio.StreamUsage = audio.StreamUsage.STREAM_USAGE_MUSIC;
  private minLevel: number = 0;
  private maxLevel: number = 15;
  private level: number = 0;
  private ready: boolean = false;
  private disposed: boolean = false;
  private onChange: (percent: number, level: number, minLevel: number, maxLevel: number, updateUi: boolean) => void;
  private volumeEventCallback: ((event: audio.StreamVolumeEvent) => void) | null = null;

  constructor(onChange: (percent: number, level: number, minLevel: number, maxLevel: number, updateUi: boolean) => void) {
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
      const audioManager: audio.AudioManager = audio.getAudioManager();
      this.volumeManager = audioManager.getVolumeManager();
      this.minLevel = this.volumeManager.getMinVolumeByStream(this.streamUsage);
      this.maxLevel = this.volumeManager.getMaxVolumeByStream(this.streamUsage);
      if (!Number.isFinite(this.maxLevel) || this.maxLevel <= this.minLevel) {
        this.maxLevel = this.minLevel + 1;
      }
      this.level = this.clampLevel(this.volumeManager.getVolumeByStream(this.streamUsage));
      this.volumeEventCallback = (event: audio.StreamVolumeEvent): void => {
        this.handleStreamVolumeChange(event);
      };
      this.volumeManager.on('streamVolumeChange', this.streamUsage, this.volumeEventCallback);
      this.ready = true;
      this.log('system media volume monitor ready level=' + this.level.toString() + ' min=' + this.minLevel.toString() +
        ' max=' + this.maxLevel.toString());
      this.emit(false);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.ready = false;
      this.log('system media volume monitor unavailable code=' + (err.code ?? -1).toString());
    }
  }

  private clampLevel(value: number): number {
    if (!Number.isFinite(value)) {
      return this.minLevel;
    }
    return clampNumber(Math.round(value), this.minLevel, this.maxLevel);
  }

  private getPercentFor(level: number): number {
    return clampNumber((level - this.minLevel) / (this.maxLevel - this.minLevel), 0, 1);
  }

  private emit(updateUi: boolean): void {
    if (!this.disposed) {
      this.onChange(this.getPercentFor(this.level), this.level, this.minLevel, this.maxLevel, updateUi);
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
    this.log('system volume event level=' + this.level.toString() + '/' + this.maxLevel.toString() +
      ' updateUi=' + String(event.updateUi));
    this.emit(event.updateUi);
  }

  refresh(): void {
    if (!this.ready || this.volumeManager === null) {
      return;
    }
    try {
      const actual: number = this.clampLevel(this.volumeManager.getVolumeByStream(this.streamUsage));
      if (actual !== this.level) {
        this.level = actual;
        this.emit(false);
      }
    } catch (e) {
    }
  }

  isReady(): boolean {
    return this.ready && !this.disposed;
  }

  getLevel(): number {
    return this.level;
  }

  getMinLevel(): number {
    return this.minLevel;
  }

  getMaxLevel(): number {
    return this.maxLevel;
  }

  getPercent(): number {
    return this.ready ? this.getPercentFor(this.level) : 0;
  }

  isMuted(): boolean {
    return this.ready && this.level <= this.minLevel;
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
