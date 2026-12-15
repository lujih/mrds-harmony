import { media } from '@kit.MediaKit';

/** 播控可选倍速：值映射到 API 26 media.PlaybackSpeed 枚举，不经任意数值透传。 */
export class PlayerSpeedOption {
  label: string;
  rate: number;
  speed: media.PlaybackSpeed;

  constructor(label: string, rate: number, speed: media.PlaybackSpeed) {
    this.label = label;
    this.rate = rate;
    this.speed = speed;
  }
}

export const PLAYER_SPEED_OPTIONS: PlayerSpeedOption[] = [
  new PlayerSpeedOption('0.5×', 0.5, media.PlaybackSpeed.SPEED_FORWARD_0_50_X),
  new PlayerSpeedOption('0.75×', 0.75, media.PlaybackSpeed.SPEED_FORWARD_0_75_X),
  new PlayerSpeedOption('1.0×', 1.0, media.PlaybackSpeed.SPEED_FORWARD_1_00_X),
  new PlayerSpeedOption('1.25×', 1.25, media.PlaybackSpeed.SPEED_FORWARD_1_25_X),
  new PlayerSpeedOption('1.5×', 1.5, media.PlaybackSpeed.SPEED_FORWARD_1_50_X),
  new PlayerSpeedOption('1.75×', 1.75, media.PlaybackSpeed.SPEED_FORWARD_1_75_X),
  new PlayerSpeedOption('2.0×', 2.0, media.PlaybackSpeed.SPEED_FORWARD_2_00_X),
  new PlayerSpeedOption('3.0×', 3.0, media.PlaybackSpeed.SPEED_FORWARD_3_00_X)
];

export const PLAYER_DEFAULT_SPEED_INDEX: number = 2;

/** 画面缩放：对应 AVPlayer.videoScaleType（仅 prepared 及之后可动态设置）。 */
export class PlayerScaleOption {
  label: string;
  hint: string;
  mode: media.VideoScaleType;

  constructor(label: string, hint: string, mode: media.VideoScaleType) {
    this.label = label;
    this.hint = hint;
    this.mode = mode;
  }
}

export const PLAYER_SCALE_OPTIONS: PlayerScaleOption[] = [
  new PlayerScaleOption('适应', '完整显示画面', media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT),
  new PlayerScaleOption('铺满', '等比裁剪边缘', media.VideoScaleType.VIDEO_SCALE_TYPE_FIT_CROP),
  new PlayerScaleOption('拉伸', '拉伸填满屏幕', media.VideoScaleType.VIDEO_SCALE_TYPE_FIT)
];

export const PLAYER_DEFAULT_SCALE_INDEX: number = 0;

/** 把毫秒格式化为 mm:ss 或 h:mm:ss；非有限/负值归一为 00:00。 */
export function formatPlaybackTime(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '00:00';
  }
  const totalSeconds: number = Math.floor(ms / 1000);
  const hours: number = Math.floor(totalSeconds / 3600);
  const minutes: number = Math.floor((totalSeconds % 3600) / 60);
  const seconds: number = totalSeconds % 60;
  const secText: string = seconds < 10 ? '0' + seconds.toString() : seconds.toString();
  if (hours > 0) {
    const minText: string = minutes < 10 ? '0' + minutes.toString() : minutes.toString();
    return hours.toString() + ':' + minText + ':' + secText;
  }
  const minText: string = minutes < 10 ? '0' + minutes.toString() : minutes.toString();
  return minText + ':' + secText;
}

/** 时长摘要（用于设置面板/时间标签），与进度时间格式一致。 */
export function formatPlaybackDuration(ms: number): string {
  return formatPlaybackTime(ms);
}

export function clampNumber(value: number, min: number, max: number): number {
  if (!Number.isFinite(value)) {
    return min;
  }
  return Math.min(max, Math.max(min, value));
}

export function clampSeekMs(targetMs: number, durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return clampNumber(Math.round(targetMs), 0, Math.floor(durationMs));
}

/** 横向滑动手势的 seek 预览：整屏约对应 15% 片长，限制在 30s–120s。 */
export function gestureSeekTarget(startMs: number, deltaVp: number, viewWidthVp: number, durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0 || viewWidthVp <= 0) {
    return clampSeekMs(startMs, durationMs);
  }
  const windowMs: number = clampNumber(durationMs * 0.15, 30000, 120000);
  return clampSeekMs(startMs + deltaVp / viewWidthVp * windowMs, durationMs);
}

export function seekDeltaMs(positionMs: number, deltaMs: number, durationMs: number): number {
  return clampSeekMs(positionMs + deltaMs, durationMs);
}

/** 滑条百分比/拖动目标转换。 */
export function percentToMs(percent: number, durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return clampNumber(percent, 0, 100) / 100 * durationMs;
}

export function msToPercent(ms: number, durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return clampNumber(ms / durationMs * 100, 0, 100);
}

export function trackRatio(ms: number, durationMs: number): number {
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return 0;
  }
  return clampNumber(ms / durationMs, 0, 1);
}
