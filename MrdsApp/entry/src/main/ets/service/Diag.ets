import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

/**
 * 轻量诊断：按错误类型累计网络失败、解析空页、播放失败，并保存最近一次崩溃/卡顿摘要。
 * 数据只保存在本机（preferences），设置页可查看，用于线上问题定位。
 */
export class Diag {
  private static pref: preferences.Preferences | null = null;
  private static netBlocked: number = 0;
  private static netTimeout: number = 0;
  private static netOther: number = 0;
  private static parseEmpty: number = 0;
  private static playerErrorCount: number = 0;
  private static commentFailCount: number = 0;
  private static crashNote: string = '';
  private static coldStartMs: number = 0;
  private static dirty: number = 0;

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_diag' };
      Diag.pref = await preferences.getPreferences(context, opts);
      Diag.netBlocked = Diag.pref.getSync('netBlocked', 0) as number;
      Diag.netTimeout = Diag.pref.getSync('netTimeout', 0) as number;
      Diag.netOther = Diag.pref.getSync('netOther', 0) as number;
      Diag.parseEmpty = Diag.pref.getSync('parseEmpty', 0) as number;
      Diag.playerErrorCount = Diag.pref.getSync('playerError', 0) as number;
      Diag.crashNote = Diag.pref.getSync('crashNote', '') as string;
      Diag.coldStartMs = Diag.pref.getSync('coldStart', 0) as number;
    } catch (e) {
      console.warn('Diag init failed: ' + JSON.stringify(e));
    }
  }

  /** 2300999 / 2300060 等 TLS/连接被重置；2300028 超时；其余归类为 other */
  static netFail(code: number, url: string): void {
    if (code === 2300999 || code === 2300060 || code === 2300047) {
      Diag.netBlocked++;
    } else if (code === 2300028) {
      Diag.netTimeout++;
    } else {
      Diag.netOther++;
    }
    console.warn('netFail code=' + code.toString() + ' url=' + url);
    Diag.tick();
  }

  static parseEmptyPage(path: string): void {
    Diag.parseEmpty++;
    console.warn('parse empty page: ' + path);
    Diag.tick();
  }

  static commentFail(message: string): void {
    Diag.commentFailCount++;
    Diag.tick();
    console.warn('diag comment fail: ' + message);
  }

  static playerError(message: string): void {
    Diag.playerErrorCount++;
    console.warn('player error: ' + message);
    Diag.tick();
  }

  static setColdStart(ms: number): void {
    Diag.coldStartMs = ms;
    console.info('cold start: ' + ms.toString() + 'ms');
    Diag.flush();
  }

  static async setCrashNote(note: string): Promise<void> {
    Diag.crashNote = note;
    if (Diag.pref !== null) {
      try {
        await Diag.pref.put('crashNote', note);
        await Diag.pref.flush();
      } catch (e) {
        // 崩溃备注落盘失败不能影响主流程
      }
    }
  }

  static summary(): string {
    const commentLine: string = '评论失败 ' + Diag.commentFailCount.toString();
    const lines: string[] = [
      '网络失败：',
      '  连接被重置 ' + Diag.netBlocked.toString(),
      '  超时 ' + Diag.netTimeout.toString(),
      '  其他 ' + Diag.netOther.toString(),
      '解析空页：' + Diag.parseEmpty.toString(),
      '播放失败：' + Diag.playerErrorCount.toString(),
      commentLine,
      '冷启动：' + (Diag.coldStartMs > 0 ? Diag.coldStartMs.toString() + ' ms' : '未记录'),
      '最近崩溃/卡顿：' + (Diag.crashNote.length > 0 ? Diag.crashNote : '无记录')
    ];
    return lines.join('\n');
  }

  private static tick(): void {
    Diag.dirty++;
    if (Diag.dirty >= 5) {
      Diag.flush();
    }
  }

  static async flush(): Promise<void> {
    if (Diag.pref === null) {
      return;
    }
    Diag.dirty = 0;
    try {
      await Diag.pref.put('netBlocked', Diag.netBlocked);
      await Diag.pref.put('netTimeout', Diag.netTimeout);
      await Diag.pref.put('netOther', Diag.netOther);
      await Diag.pref.put('parseEmpty', Diag.parseEmpty);
      await Diag.pref.put('playerError', Diag.playerErrorCount);
      await Diag.pref.put('coldStart', Diag.coldStartMs);
      await Diag.pref.flush();
    } catch (e) {
      console.warn('Diag flush failed: ' + JSON.stringify(e));
    }
  }
}
