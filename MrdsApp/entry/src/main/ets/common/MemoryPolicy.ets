/**
 * 系统 onMemoryLevel 回调中的 MemoryLevel 数值（API 24 起新增 3~6）。
 * 此处显式列出，避免把枚举当成可做连续比较的等级刻度。
 */
const MEMORY_LEVEL_MODERATE: number = 0;
const MEMORY_LEVEL_LOW: number = 1;
const MEMORY_LEVEL_CRITICAL: number = 2;
const MEMORY_LEVEL_UI_HIDDEN: number = 3;
const MEMORY_LEVEL_BACKGROUND_MODERATE: number = 4;
const MEMORY_LEVEL_BACKGROUND_LOW: number = 5;
const MEMORY_LEVEL_BACKGROUND_CRITICAL: number = 6;

/** 内存回调触发的缓存策略。 */
export enum MemoryCacheAction {
  /** 只做温和的 16MB 级裁剪。 */
  TRIM_16MB = 'trim_16mb',
  /** 进一步裁剪到 8MB 级。 */
  TRIM_8MB = 'trim_8mb',
  /** 仅在内存严重不足时释放全部缓存。 */
  RELEASE_ALL = 'release_all'
}

/**
 * 纯决策逻辑，不依赖任何系统 Kit，便于离线测试。
 *
 * - 前台 CRITICAL（2）在所有系统版本上都释放全部缓存。
 * - API 24 及以上才可能收到后台分级：仅 BACKGROUND_CRITICAL（6）全清，
 *   BACKGROUND_LOW（5）裁剪到 8MB。
 * - MODERATE/LOW/UI_HIDDEN/BACKGROUND_MODERATE、旧系统回调以及未知数值
 *   一律保守裁剪 16MB，避免误判为全清或过早进入 8MB 档。
 */
export class MemoryPolicy {
  static decide(level: number, api24Available: boolean): MemoryCacheAction {
    switch (level) {
      case MEMORY_LEVEL_CRITICAL:
        return MemoryCacheAction.RELEASE_ALL;
      case MEMORY_LEVEL_BACKGROUND_CRITICAL:
        if (api24Available) {
          return MemoryCacheAction.RELEASE_ALL;
        }
        return MemoryCacheAction.TRIM_16MB;
      case MEMORY_LEVEL_BACKGROUND_LOW:
        if (api24Available) {
          return MemoryCacheAction.TRIM_8MB;
        }
        return MemoryCacheAction.TRIM_16MB;
      case MEMORY_LEVEL_MODERATE:
      case MEMORY_LEVEL_LOW:
      case MEMORY_LEVEL_UI_HIDDEN:
      case MEMORY_LEVEL_BACKGROUND_MODERATE:
      default:
        // 其余已知档位、旧系统收到的未知档位以及越界值都不触发全清。
        return MemoryCacheAction.TRIM_16MB;
    }
  }
}
