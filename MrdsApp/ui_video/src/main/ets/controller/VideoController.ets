import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { window } from '@kit.ArkUI';
import { resourceManager } from '@kit.LocalizationKit';
import DateFormatUtil from '../common/util/DateFormatUtil';
import { CommonConstants, AvplayerStatus, Events, SliderMode } from '../common/constants/CommonConstants';
import { PlayConstants } from '../common/constants/PlayConstants';
import { VideoItem } from '../viewmodel/VideoItem';
import { PlayerModel } from '../common/model/PlayerModel';
import { Logger } from '@hw-agconnect/ui-base';
import { BusinessError } from '@kit.BasicServicesKit';

@ObservedV2
export class VideoController {
  private videoList: VideoItem[] = [];
  private avPlayer: media.AVPlayer | null = null;
  private creating: Promise<media.AVPlayer | null> | null = null;
  private disposed: boolean = false;
  private errorResets: number = 0;
  private duration: number = 0;
  private loop: boolean = false;
  private url?: resourceManager.RawFileDescriptor = {} as resourceManager.RawFileDescriptor;
  private iUrl: string = '';
  private surfaceId: string = '';
  private seekTime: number = PlayConstants.PROGRESS_SEEK_TIME;
  private positionX: number = PlayConstants.POSITION_X;
  private positionY: number = PlayConstants.POSITION_Y;
  private currentTime: number = 0;
  /** 由宿主组件注入，不再通过进程级 GlobalContext 读取最后写入的窗口。 */
  public windowClass: window.Window | null = null;
  /** 手势换算使用的实际窗口 vp 高度。 */
  public screenHeightVp: number = 0;
  @Trace public isSliderChange: boolean = false;
  @Trace public screenWidth: number = 0;
  @Trace public completed: boolean = false;
  @Trace public isLockScreen: boolean = false;
  @Trace public aspect: number = 9 / 16;
  @Trace public playerModel: PlayerModel;
  @Trace public status: number = -1;
  @Trace public index: number = 0;
  @Trace public videoHeight: number = 0;
  @Trace public videoWidth: number = 0;
  @Trace public positionMs: number = 0;
  @Trace public durationMs: number = 0;
  @Trace public callBack: (aspect: number) => void = (aspect: number): void => {
  };

  constructor() {
    this.playerModel = new PlayerModel();
  }

  private async createAVPlayer(): Promise<media.AVPlayer | null> {
    if (this.disposed) {
      return null;
    }
    if (this.avPlayer !== null) {
      return this.avPlayer;
    }
    if (this.creating !== null) {
      return this.creating;
    }
    const task: Promise<media.AVPlayer | null> = this.openPlayer();
    this.creating = task;
    try {
      return await task;
    } finally {
      if (this.creating === task) {
        this.creating = null;
      }
    }
  }

  private async openPlayer(): Promise<media.AVPlayer | null> {
    let player: media.AVPlayer | null = null;
    try {
      player = await media.createAVPlayer();
    } catch (e) {
      Logger.error('createAVPlayer failed: ' + JSON.stringify(e));
      return null;
    }
    if (this.disposed) {
      try {
        player.release().catch((): void => {
        });
      } catch (e) {
      }
      return null;
    }
    this.avPlayer = player;
    this.bindState(player);
    return player;
  }

  /** 只绑定一次监听；所有回调都校验实例归属与 disposed，避免迟到回调改旧状态。 */
  private bindState(player: media.AVPlayer): void {
    const owned = (): boolean => !this.disposed && this.avPlayer === player;
    player.on(Events.STATE_CHANGE, (state: media.AVPlayerState) => {
      if (!owned()) {
        return;
      }
      this.handleState(player, state);
    });
    player.on(Events.TIME_UPDATE, (time: number) => {
      if (!owned()) {
        return;
      }
      this.positionMs = Math.max(0, time);
      this.initProgress(time);
    });
    player.on(Events.ERROR, (error: BusinessError) => {
      Logger.info('error happened, code=' + error.code + ' message=' + error.message);
      if (owned()) {
        this.handlePlaybackError(player);
      }
    });
    player.on('audioInterrupt', (info: audio.InterruptEvent) => {
      if (!owned()) {
        return;
      }
      // 来电/其他媒体抢占：系统提示暂停或停止时同步暂停，恢复由用户决定，避免后台意外出声。
      if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE ||
        info.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
        if (this.status === CommonConstants.STATUS_START) {
          this.pause();
        }
      }
    });
  }

  private handleState(player: media.AVPlayer, state: media.AVPlayerState): void {
    const avplayerStatus: string = state;
    switch (avplayerStatus) {
      case AvplayerStatus.IDLE:
        this.resetProgress();
        try {
          if (this.iUrl.length > 0) {
            player.url = this.iUrl;
          } else if (this.url !== undefined) {
            player.fdSrc = this.url;
          }
        } catch (e) {
          Logger.error('set source failed: ' + JSON.stringify(e));
        }
        break;
      case AvplayerStatus.INITIALIZED:
        if (this.surfaceId.length > 0) {
          player.surfaceId = this.surfaceId;
        }
        player.prepare().catch((e: BusinessError): void => {
          Logger.error('prepare failed: ' + JSON.stringify(e));
        });
        break;
      case AvplayerStatus.PREPARED:
        player.videoScaleType = 0;
        this.duration = player.duration > 0 ? player.duration : 0;
        this.durationMs = this.duration;
        if (player.width > 0 && player.height > 0) {
          this.videoWidth = player.width;
          this.videoHeight = player.height;
          this.aspect = this.videoHeight / this.videoWidth;
          this.callBack(this.aspect);
        }
        player.play().catch((e: BusinessError): void => {
          Logger.error('play failed: ' + JSON.stringify(e));
        });
        break;
      case AvplayerStatus.PLAYING:
        this.errorResets = 0;
        this.setVolume(this.playerModel.volume);
        this.status = CommonConstants.STATUS_START;
        this.watchStatus();
        break;
      case AvplayerStatus.PAUSED:
        this.status = CommonConstants.STATUS_PAUSE;
        this.watchStatus();
        break;
      case AvplayerStatus.COMPLETED:
        this.playerModel.playSpeed = PlayConstants.PLAY_SPEED;
        if (this.durationMs > 0) {
          this.positionMs = this.durationMs;
        }
        this.duration = PlayConstants.PLAYER_DURATION;
        if (!this.loop && this.videoList.length > 0) {
          const curIndex: number = this.index + PlayConstants.PLAYER_NEXT;
          if (curIndex >= this.videoList.length) {
            this.status = CommonConstants.STATUS_PAUSE;
            this.completed = true;
            this.watchStatus();
            return;
          }
          this.index = curIndex;
          if (this.videoList[this.index].iSrc.length > 0) {
            this.iUrl = this.videoList[this.index].iSrc;
          } else {
            this.iUrl = '';
            this.url = this.videoList[this.index].src;
          }
        }
        try {
          player.reset().catch((e: BusinessError): void => {
            Logger.error('completed reset failed: ' + JSON.stringify(e));
          });
        } catch (e) {
        }
        break;
      case AvplayerStatus.RELEASED:
        this.status = CommonConstants.STATUS_STOP;
        if (this.windowClass !== null) {
          try {
            this.windowClass.setWindowKeepScreenOn(false).catch((): void => {
            });
          } catch (e) {
          }
        }
        break;
      case AvplayerStatus.ERROR:
        this.handlePlaybackError(player);
        break;
      default:
        Logger.info('[PlayVideoModel] unKnown state: ' + state);
        break;
    }
  }

  /**
   * 官方错误处理：error 事件只用于提示；若状态也进入 error，应 reset() 或 release() 退出。
   * 最多自动 reset 一次；再次失败保持停止态，用户返回重进即可重建会话。
   */
  private handlePlaybackError(player: media.AVPlayer): void {
    this.playError();
    if (this.errorResets > 0) {
      this.status = CommonConstants.STATUS_STOP;
      this.watchStatus();
      return;
    }
    this.errorResets++;
    this.status = CommonConstants.STATUS_STOP;
    this.watchStatus();
    try {
      if (player.state !== AvplayerStatus.ERROR && player.state !== AvplayerStatus.RELEASED) {
        return;
      }
      player.reset().catch((e: BusinessError): void => {
        Logger.error('error reset failed: ' + JSON.stringify(e));
      });
    } catch (e) {
    }
  }

  /** 未设置 libraryname 的 SURFACE 通过 XComponentController.onSurfaceCreated 触发。 */
  async firstPlay(videoList: VideoItem[], surfaceId: string): Promise<void> {
    if (this.disposed || videoList.length === 0) {
      return;
    }
    this.videoList = videoList;
    this.index = 0;
    this.url = this.videoList[0].src;
    this.iUrl = this.videoList[0].iSrc;
    this.surfaceId = surfaceId;
    const player: media.AVPlayer | null = await this.createAVPlayer();
    if (player === null || this.disposed || this.avPlayer !== player) {
      return;
    }
    if (player.state === AvplayerStatus.IDLE) {
      try {
        if (this.iUrl.length > 0) {
          player.url = this.iUrl;
        } else {
          player.fdSrc = this.url;
        }
      } catch (e) {
        Logger.error('firstPlay set source failed: ' + JSON.stringify(e));
      }
    } else if (this.surfaceId.length > 0) {
      try {
        player.surfaceId = this.surfaceId;
      } catch (e) {
      }
    }
  }

  onSurfaceDestroyed(surfaceId: string): void {
    if (this.surfaceId !== surfaceId) {
      return;
    }
    this.surfaceId = '';
    if (!this.disposed && this.status === CommonConstants.STATUS_START) {
      this.pause();
    }
  }

  /** 释放只执行一次：先解绑监听、清引用，再调用原生 release（released 回调不再递归 release）。 */
  release(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.status = CommonConstants.STATUS_STOP;
    const player: media.AVPlayer | null = this.avPlayer;
    this.avPlayer = null;
    if (player !== null) {
      try {
        player.off(Events.STATE_CHANGE);
        player.off(Events.TIME_UPDATE);
        player.off(Events.ERROR);
        player.off('audioInterrupt');
      } catch (e) {
      }
      try {
        if (player.state !== AvplayerStatus.RELEASED) {
          player.release().catch((e: BusinessError): void => {
            Logger.error('release failed: ' + JSON.stringify(e));
          });
        }
      } catch (e) {
      }
    }
    if (this.windowClass !== null) {
      try {
        this.windowClass.setWindowKeepScreenOn(false).catch((): void => {
        });
      } catch (e) {
      }
    }
  }

  pause(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed) {
      return;
    }
    try {
      player.pause().catch((e: BusinessError): void => {
        Logger.error('pause failed: ' + JSON.stringify(e));
      });
    } catch (e) {
    }
  }

  /** 对外进度读取（毫秒，真实 AVPlayer timeUpdate 数据，而不是展示字符串反推）。 */
  getPositionMs(): number {
    return this.positionMs;
  }

  getDurationMs(): number {
    return this.durationMs;
  }

  isPlaying(): boolean {
    return this.status === CommonConstants.STATUS_START;
  }

  isCompleted(): boolean {
    return this.completed || (this.durationMs > 0 && this.positionMs >= this.durationMs - 1000);
  }

  setLoop(): void {
    this.loop = !this.loop;
  }

  setSpeed(playSpeed: media.PlaybackSpeed): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed) {
      return;
    }
    if (CommonConstants.OPERATE_STATE.indexOf(player.state) === -1) {
      return;
    }
    if (playSpeed < 0) {
      playSpeed = media.PlaybackSpeed.SPEED_FORWARD_0_125_X;
      Logger.warn('The player speed cannot be lower than 0.125');
    }
    if (playSpeed > 9) {
      playSpeed = media.PlaybackSpeed.SPEED_FORWARD_3_00_X;
      Logger.warn('The player speed cannot be higher than 3');
    }
    this.playerModel.playSpeed = playSpeed;
    try {
      player.setSpeed(playSpeed);
    } catch (e) {
      Logger.error('setSpeed failed: ' + JSON.stringify(e));
    }
  }

  previousVideo(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed || this.videoList.length === 0) {
      return;
    }
    this.playerModel.playSpeed = PlayConstants.PLAY_SPEED;
    const curIndex: number = this.index - PlayConstants.CONTROL_NEXT;
    if (curIndex < 0) {
      return;
    }
    this.index = curIndex;
    if (this.videoList[this.index].iSrc.length > 0) {
      this.iUrl = this.videoList[this.index].iSrc;
    } else {
      this.iUrl = '';
      this.url = this.videoList[this.index].src;
    }
    try {
      player.reset().catch((e: BusinessError): void => {
        Logger.error('previous reset failed: ' + JSON.stringify(e));
      });
    } catch (e) {
    }
  }

  nextVideo(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed || this.videoList.length === 0) {
      return;
    }
    this.playerModel.playSpeed = PlayConstants.PLAY_SPEED;
    const curIndex: number = this.index + PlayConstants.CONTROL_NEXT;
    if (curIndex > this.videoList.length - 1) {
      return;
    }
    this.index = curIndex;
    if (this.videoList[this.index].iSrc.length > 0) {
      this.iUrl = this.videoList[this.index].iSrc;
    } else {
      this.iUrl = '';
      this.url = this.videoList[this.index].src;
    }
    try {
      player.reset().catch((e: BusinessError): void => {
        Logger.error('next reset failed: ' + JSON.stringify(e));
      });
    } catch (e) {
    }
  }

  switchPlayOrPause(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed) {
      return;
    }
    try {
      if (this.status === CommonConstants.STATUS_START) {
        player.pause().catch((e: BusinessError): void => {
          Logger.error('pause failed: ' + JSON.stringify(e));
        });
      } else if (this.completed) {
        this.completed = false;
        this.errorResets = 0;
        this.index = Math.max(0, this.videoList.length - 1);
        player.reset().catch((e: BusinessError): void => {
          Logger.error('replay reset failed: ' + JSON.stringify(e));
        });
      } else {
        player.play().catch((e: BusinessError): void => {
          Logger.error('play failed: ' + JSON.stringify(e));
        });
      }
    } catch (e) {
    }
  }

  /** 以毫秒为目标 seek；供宿主续播与精确跳转使用。 */
  seekToMs(ms: number): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed || this.durationMs <= 0 || this.isLockScreen) {
      return;
    }
    if (CommonConstants.OPERATE_STATE.indexOf(player.state) === -1) {
      return;
    }
    const target: number = Math.max(0, Math.min(ms, Math.max(0, this.durationMs - 500)));
    try {
      player.seek(target, media.SeekMode.SEEK_CLOSEST);
    } catch (e) {
      Logger.error('seek failed: ' + JSON.stringify(e));
    }
  }

  setSeekTime(value: number, mode: SliderChangeMode): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed || this.isLockScreen) {
      return;
    }
    try {
      if (mode === Number(SliderMode.MOVING)) {
        if (value < 0 || value > 100) {
          return;
        }
        this.playerModel.progressVal = value;
        this.playerModel.currentTime = DateFormatUtil.secondToTime(Math.floor(value * this.duration /
          CommonConstants.ONE_HUNDRED / CommonConstants.A_THOUSAND));
      }
      if (this.isSliderChange && mode === Number(SliderMode.END)) {
        this.seekTime = value * this.duration / CommonConstants.ONE_HUNDRED;
        player.seek(this.seekTime, media.SeekMode.SEEK_PREV_SYNC);
        if (this.completed) {
          return;
        }
        player.play().catch((e: BusinessError): void => {
        });
      }
      if (!this.isSliderChange && mode === Number(SliderMode.CLICK)) {
        if (value < 0 || value > 100) {
          return;
        }
        this.seekTime = value * this.duration / CommonConstants.ONE_HUNDRED;
        player.seek(this.seekTime, media.SeekMode.SEEK_PREV_SYNC);
        if (this.completed) {
          return;
        }
        player.play().catch((e: BusinessError): void => {
        });
      }
    } catch (e) {
    }
  }

  setBright(bright: number): void {
    if (this.isLockScreen) {
      return;
    }
    if (bright !== -1 && bright < 0) {
      bright = 0;
      Logger.warn('The player bright cannot be lower than 0');
    }
    if (bright > 1) {
      bright = 1;
      Logger.warn('The player bright cannot be higher than 1');
    }
    this.playerModel.bright = bright;
    if (this.windowClass !== null) {
      try {
        this.windowClass.setWindowBrightness(bright).catch((): void => {
        });
      } catch (e) {
      }
    }
  }

  setVolume(volume: number): void {
    if (this.isLockScreen) {
      return;
    }
    if (volume < 0) {
      volume = 0;
      Logger.warn('The player volume cannot be lower than 0');
    }
    if (volume > 1) {
      volume = 1;
      Logger.warn('The player volume cannot be higher than 1');
    }
    this.playerModel.volume = volume;
    const player: media.AVPlayer | null = this.avPlayer;
    if (player !== null) {
      try {
        player.setVolume(volume);
      } catch (e) {
        Logger.error('setVolume failed: ' + JSON.stringify(e));
      }
    }
  }

  getStatus(): number {
    return this.status;
  }

  getCurrentVideoName(): string {
    if (this.videoList.length > 0 && this.index >= 0 && this.index < this.videoList.length &&
      this.videoList[this.index].name) {
      return this.videoList[this.index].name;
    }
    return '';
  }

  getCurrentVideoEpisode(): string {
    if (this.videoList.length > 0 && this.index >= 0 && this.index < this.videoList.length &&
      this.videoList[this.index].episode) {
      return this.videoList[this.index].episode ?? '';
    }
    return '';
  }

  initProgress(time: number): void {
    const totalMs: number = this.durationMs > 0 ? this.durationMs : this.duration;
    if (!Number.isFinite(time) || time < 0 || !Number.isFinite(totalMs) || totalMs <= 0) {
      return;
    }
    const nowSeconds: number = Math.floor(time / CommonConstants.A_THOUSAND);
    const totalSeconds: number = Math.floor(totalMs / CommonConstants.A_THOUSAND);
    this.playerModel.currentTime = DateFormatUtil.secondToTime(nowSeconds);
    this.playerModel.totalTime = DateFormatUtil.secondToTime(totalSeconds);
    this.playerModel.progressVal = Math.min(100, Math.max(0, Math.floor(nowSeconds * CommonConstants.ONE_HUNDRED /
      Math.max(1, totalSeconds))));
  }

  resetProgress(): void {
    this.seekTime = PlayConstants.PROGRESS_SEEK_TIME;
    this.positionMs = 0;
    this.playerModel.currentTime = PlayConstants.PROGRESS_CURRENT_TIME;
    this.playerModel.progressVal = PlayConstants.PROGRESS_PROGRESS_VAL;
  }

  onActionStart(event?: GestureEvent): void {
    if (!event) {
      return;
    }
    this.positionY = event.offsetY;
  }

  onTimeActionStart(event?: GestureEvent): void {
    if (!event) {
      return;
    }
    this.pause();
    this.positionX = event.offsetX;
    this.isSliderChange = true;
  }

  onActionUpdate(event?: GestureEvent): void {
    if (!event || !event.fingerList[0]) {
      return;
    }
    if (event.fingerList[0].localX >= this.screenWidth) {
      this.onVolumeActionUpdate(event);
    } else {
      this.onBrightActionUpdate(event);
    }
  }

  onVolumeActionUpdate(event?: GestureEvent): void {
    if (!event || this.avPlayer === null) {
      return;
    }
    if (CommonConstants.OPERATE_STATE.indexOf(this.avPlayer.state) === -1) {
      return;
    }
    this.playerModel.volumeShow = true;
    const screenHeight: number = this.screenHeightVp > 0 ? this.screenHeightVp : 1;
    const changeVolume: number = (this.positionY - event.offsetY) / screenHeight;
    const currentVolume: number = this.playerModel.volume + changeVolume;
    const volumeMinFlag: boolean = currentVolume <= PlayConstants.MIN_VALUE;
    const volumeMaxFlag: boolean = currentVolume > PlayConstants.MAX_VALUE;
    this.playerModel.volume = volumeMinFlag ? PlayConstants.MIN_VALUE :
      (volumeMaxFlag ? PlayConstants.MAX_VALUE : currentVolume);
    this.setVolume(this.playerModel.volume);
    this.positionY = event.offsetY;
  }

  onBrightActionUpdate(event?: GestureEvent): void {
    if (!event) {
      return;
    }
    this.playerModel.brightShow = true;
    const screenHeight: number = this.screenHeightVp > 0 ? this.screenHeightVp : 1;
    const changeBright: number = (this.positionY - event.offsetY) / screenHeight;
    const currentBright: number = this.playerModel.bright + changeBright;
    const brightMinFlag: boolean = currentBright <= PlayConstants.MIN_VALUE;
    const brightMaxFlag: boolean = currentBright > PlayConstants.MAX_VALUE;
    this.playerModel.bright = brightMinFlag ? PlayConstants.MIN_VALUE :
      (brightMaxFlag ? PlayConstants.MAX_VALUE : currentBright);
    this.setBright(this.playerModel.bright);
    this.positionY = event.offsetY;
  }

  onTimeActionUpdate(event?: GestureEvent): void {
    if (!event || this.avPlayer === null) {
      return;
    }
    if (CommonConstants.OPERATE_STATE.indexOf(this.avPlayer.state) === -1) {
      return;
    }
    if (this.avPlayer.state === AvplayerStatus.COMPLETED && this.index === this.videoList.length - 1) {
      this.completed = true;
      return;
    }
    const screenWidth: number = this.screenWidth > 0 ? this.screenWidth * 2 : 1;
    const changeTime: number = (event.offsetX - this.positionX) / screenWidth * 100;
    this.positionX = event.offsetX;
    const time: number = this.playerModel.progressVal + changeTime;
    this.currentTime = time;
    this.setSeekTime(this.currentTime, SliderChangeMode.Moving);
  }

  onActionEnd(): void {
    setTimeout((): void => {
      this.playerModel.volumeShow = false;
      this.playerModel.brightShow = false;
      this.positionX = PlayConstants.POSITION_X;
      this.positionY = PlayConstants.POSITION_Y;
    }, PlayConstants.DISAPPEAR_TIME);
  }

  onActionTimeEnd(): void {
    const player: media.AVPlayer | null = this.avPlayer;
    if (player === null || this.disposed) {
      return;
    }
    this.isSliderChange = false;
    this.seekTime = this.playerModel.progressVal * this.duration / CommonConstants.ONE_HUNDRED;
    try {
      if (player.state === AvplayerStatus.COMPLETED && this.index === this.videoList.length - 1) {
        return;
      }
      player.seek(this.seekTime, media.SeekMode.SEEK_PREV_SYNC);
      this.switchPlayOrPause();
    } catch (e) {
    }
  }

  watchStatus(): void {
    if (this.windowClass === null) {
      return;
    }
    try {
      this.windowClass.setWindowKeepScreenOn(this.status === CommonConstants.STATUS_START).catch((): void => {
      });
    } catch (e) {
    }
  }

  playError(): void {
    if (this.windowClass === null) {
      return;
    }
    try {
      this.windowClass.getUIContext().getPromptAction().showToast({
        alignment: Alignment.Center,
        duration: PlayConstants.PLAY_ERROR_TIME,
        message: $r('app.string.play_error'),
      });
    } catch (e) {
    }
  }
}
