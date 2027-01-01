import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { PRIVACY_POLICY_VERSION } from '../common/PrivacyPolicy';

/**
 * 最小隐私同意存储。
 *
 * 只保存隐私政策版本接受记录，不与收藏、历史、代理等业务数据混在一个偏好文件中。
 * AppStorage 的 privacyAccepted 仅反映最近一次成功读取/写入持久化文件的结果。
 */
export class ConsentStore {
  private static readonly PREF_NAME: string = 'mrds_consent';
  private static readonly KEY_VERSION: string = 'privacyAcceptedVersion';
  private static pref: preferences.Preferences | null = null;
  private static acceptedVersion: string = '';
  /** removePreferencesFromCache 失败时不再信任当前进程内的缓存实例。 */
  private static cacheSuspect: boolean = false;
  /** init/accept 串行执行，避免 put/flush 未结束时被另一次 init 读到缓存中间态。 */
  private static queue: Promise<void> = Promise.resolve();

  private static enqueue(task: () => Promise<void>): Promise<void> {
    const run: Promise<void> = ConsentStore.queue.then(task, task);
    ConsentStore.queue = run.catch((): void => {
    });
    return run;
  }

  private static publish(): void {
    const accepted: boolean = ConsentStore.acceptedVersion === PRIVACY_POLICY_VERSION;
    AppStorage.setOrCreate<boolean>('privacyAccepted', accepted);
    AppStorage.setOrCreate<string>('privacyAcceptedVersion', accepted ? ConsentStore.acceptedVersion : '');
  }

  static async init(context: common.UIAbilityContext): Promise<void> {
    await ConsentStore.enqueue(async (): Promise<void> => {
      await ConsentStore.loadUnlocked(context);
    });
  }

  private static async loadUnlocked(context: common.UIAbilityContext): Promise<void> {
    try {
      if (ConsentStore.pref === null) {
        if (ConsentStore.cacheSuspect) {
          try {
            const opts: preferences.Options = { name: ConsentStore.PREF_NAME };
            await preferences.removePreferencesFromCache(context, opts);
            ConsentStore.cacheSuspect = false;
          } catch (e0) {
            ConsentStore.acceptedVersion = '';
            ConsentStore.publish();
            return;
          }
        }
        const opts: preferences.Options = { name: ConsentStore.PREF_NAME };
        ConsentStore.pref = await preferences.getPreferences(context, opts);
      }
      const pref: preferences.Preferences | null = ConsentStore.pref;
      if (pref === null) {
        ConsentStore.acceptedVersion = '';
      } else {
        ConsentStore.acceptedVersion = pref.getSync(ConsentStore.KEY_VERSION, '') as string;
      }
    } catch (e) {
      ConsentStore.pref = null;
      ConsentStore.acceptedVersion = '';
    }
    ConsentStore.publish();
  }

  static isAccepted(): boolean {
    return ConsentStore.acceptedVersion === PRIVACY_POLICY_VERSION;
  }

  static acceptedPolicyVersion(): string {
    return ConsentStore.acceptedVersion;
  }

  /** 持久化成功后才发布同意状态，避免掉电/写入失败时 UI 先放行。 */
  static async accept(context: common.UIAbilityContext, version: string): Promise<boolean> {
    if (version !== PRIVACY_POLICY_VERSION) {
      return false;
    }
    let accepted: boolean = false;
    await ConsentStore.enqueue(async (): Promise<void> => {
      accepted = await ConsentStore.acceptUnlocked(context, version);
    });
    return accepted;
  }

  private static async acceptUnlocked(context: common.UIAbilityContext, version: string): Promise<boolean> {
    if (ConsentStore.pref === null) {
      await ConsentStore.loadUnlocked(context);
    }
    const pref: preferences.Preferences | null = ConsentStore.pref;
    if (pref === null) {
      return false;
    }
    const previous: string = pref.getSync(ConsentStore.KEY_VERSION, '') as string;
    try {
      await pref.put(ConsentStore.KEY_VERSION, version);
      await pref.flush();
      ConsentStore.acceptedVersion = version;
      ConsentStore.publish();
      return true;
    } catch (e) {
      // put() 已改动 Preferences 缓存；flush 失败时先回滚缓存，再剔除缓存实例并重读磁盘。
      try {
        await pref.put(ConsentStore.KEY_VERSION, previous);
      } catch (e2) {
      }
      ConsentStore.pref = null;
      ConsentStore.acceptedVersion = '';
      let cacheRemoved: boolean = false;
      try {
        const opts: preferences.Options = { name: ConsentStore.PREF_NAME };
        await preferences.removePreferencesFromCache(context, opts);
        cacheRemoved = true;
        ConsentStore.cacheSuspect = false;
      } catch (e3) {
        ConsentStore.cacheSuspect = true;
      }
      if (cacheRemoved) {
        await ConsentStore.loadUnlocked(context);
      } else {
        ConsentStore.pref = null;
        ConsentStore.acceptedVersion = '';
        ConsentStore.publish();
      }
      // 若磁盘实际已经持久化成功，返回真实持久化状态；否则保持未同意。
      return ConsentStore.acceptedVersion === version;
    }
  }
}
