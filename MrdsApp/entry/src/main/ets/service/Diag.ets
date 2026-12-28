import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

/** 一条本机诊断事件：只保存脱敏后的主机名/阶段/耗时/错误码，不保存 Cookie 或签名 query。 */
export interface DiagEvent {
  ts: number;
  kind: string;
  stage: string;
  ok: boolean;
  durationMs: number;
  code: number;
  host: string;
  attempt: number;
  detail: string;
}

/** M0 性能样本：count 是样本数，totalMs 是累计耗时，maxMs 是单次最大值。 */
class DiagPerfStat {
  key: string = '';
  count: number = 0;
  totalMs: number = 0;
  maxMs: number = 0;
}

/**
 * 轻量诊断：累计网络/解析/播放/评论失败，保留最近事件环形缓冲、冷启动与首内容耗时。
 * 数据只保存在本机（preferences），设置页/诊断页可查看、复制或清空，用于线上问题定位。
 */
export class Diag {
  private static readonly MAX_EVENTS: number = 200;
  private static pref: preferences.Preferences | null = null;
  private static netBlocked: number = 0;
  private static netTimeout: number = 0;
  private static netOther: number = 0;
  private static parseEmpty: number = 0;
  private static playerErrorCount: number = 0;
  private static commentFailCount: number = 0;
  private static crashNote: string = '';
  private static coldStartMs: number = 0;
  private static firstContentMs: number = 0;
  private static launchAt: number = 0;
  private static events: DiagEvent[] = [];
  private static dirty: number = 0;
  /** 按进程重置的“本次首内容是否已记录”标记；耗时值可跨进程展示。 */
  private static contentMeasured: boolean = false;
  private static perfStats: DiagPerfStat[] = [];

  static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      const opts: preferences.Options = { name: 'mrds_diag' };
      Diag.pref = await preferences.getPreferences(context, opts);
      Diag.netBlocked = Diag.pref.getSync('netBlocked', 0) as number;
      Diag.netTimeout = Diag.pref.getSync('netTimeout', 0) as number;
      Diag.netOther = Diag.pref.getSync('netOther', 0) as number;
      Diag.parseEmpty = Diag.pref.getSync('parseEmpty', 0) as number;
      Diag.playerErrorCount = Diag.pref.getSync('playerError', 0) as number;
      Diag.commentFailCount = Diag.pref.getSync('commentFail', 0) as number;
      Diag.crashNote = Diag.pref.getSync('crashNote', '') as string;
      Diag.coldStartMs = Diag.pref.getSync('coldStart', 0) as number;
      Diag.firstContentMs = Diag.pref.getSync('firstContent', 0) as number;
      Diag.events = Diag.decodeEvents(Diag.pref.getSync('events', '[]') as string);
      Diag.perfStats = Diag.decodePerf(Diag.pref.getSync('perfStats', '[]') as string);
      Diag.contentMeasured = false;
    } catch (e) {
      console.warn('Diag init failed: ' + JSON.stringify(e));
    }
  }

  /** 在 Ability onCreate 最早期调用，作为冷启动/首内容耗时的统一起点。 */
  static markLaunchStart(): void {
    if (Diag.launchAt <= 0) {
      Diag.launchAt = Date.now();
    }
    Diag.contentMeasured = false;
  }

  private static decodeEvents(raw: string): DiagEvent[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: DiagEvent[] = JSON.parse(raw) as DiagEvent[];
      if (!(arr instanceof Array)) {
        return [];
      }
      return arr.length > Diag.MAX_EVENTS ? arr.slice(arr.length - Diag.MAX_EVENTS) : arr;
    } catch (e) {
      return [];
    }
  }

  private static decodePerf(raw: string): DiagPerfStat[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const arr: DiagPerfStat[] = JSON.parse(raw) as DiagPerfStat[];
      return arr instanceof Array ? arr : [];
    } catch (e) {
      return [];
    }
  }

  private static hostOf(url: string): string {
    let h: string = url;
    const scheme: number = h.indexOf('://');
    if (scheme >= 0) {
      h = h.substring(scheme + 3);
    }
    const slash: number = h.indexOf('/');
    if (slash >= 0) {
      h = h.substring(0, slash);
    }
    const q: number = h.indexOf('?');
    if (q >= 0) {
      h = h.substring(0, q);
    }
    return h.length > 80 ? h.substring(0, 80) : h;
  }

  private static safeDetail(detail: string): string {
    let s: string = detail.replace(/[\r\n]+/g, ' ').trim();
    if (s.length > 160) {
      s = s.substring(0, 160);
    }
    return s;
  }

  /** 记录一条诊断事件，供诊断页与后续 Profiler 定位使用。 */
  static record(kind: string, stage: string, ok: boolean, durationMs: number = 0, code: number = 0,
    host: string = '', attempt: number = 0, detail: string = ''): void {
    const ev: DiagEvent = {
      ts: Date.now(),
      kind: kind,
      stage: stage,
      ok: ok,
      durationMs: Math.max(0, Math.round(durationMs)),
      code: code,
      host: Diag.hostOf(host),
      attempt: Math.max(0, attempt),
      detail: Diag.safeDetail(detail)
    };
    Diag.events.push(ev);
    if (Diag.events.length > Diag.MAX_EVENTS) {
      Diag.events.splice(0, Diag.events.length - Diag.MAX_EVENTS);
    }
    Diag.tick();
  }

  private static findPerf(key: string): DiagPerfStat | undefined {
    for (let i = 0; i < Diag.perfStats.length; i++) {
      if (Diag.perfStats[i].key === key) {
        return Diag.perfStats[i];
      }
    }
    return undefined;
  }

  private static perfOf(key: string): DiagPerfStat {
    const existing: DiagPerfStat | undefined = Diag.findPerf(key);
    if (existing !== undefined) {
      return existing;
    }
    const created: DiagPerfStat = new DiagPerfStat();
    created.key = key;
    Diag.perfStats.push(created);
    return created;
  }

  /** 计时样本不单独触发落盘；由同路径的关键事件/首内容/退后台统一 flush，避免滚动时频繁写 preferences。 */
  private static perfTime(key: string, durationMs: number): void {
    const value: number = Math.max(0, Math.round(durationMs));
    const stat: DiagPerfStat = Diag.perfOf(key);
    stat.count++;
    stat.totalMs += value;
    if (value > stat.maxMs) {
      stat.maxMs = value;
    }
  }

  private static perfCount(key: string, count: number = 1): void {
    if (count <= 0) {
      return;
    }
    const stat: DiagPerfStat = Diag.perfOf(key);
    stat.count += count;
    stat.totalMs += count;
    if (count > stat.maxMs) {
      stat.maxMs = count;
    }
  }

  /** Feed 第 1 页取数/解析样本；缓存命中字段为 M1 预留，当前恒为 miss。 */
  static feedLoad(kind: string, page: number, ok: boolean, fetchMs: number, parseMs: number,
    itemCount: number, cacheHit: boolean = false): void {
    if (page <= 1) {
      Diag.perfCount('feed.first.starts');
      Diag.perfCount(ok ? 'feed.first.ok' : 'feed.first.fail');
      if (cacheHit) {
        Diag.perfCount('feed.first.cacheHit');
      }
      Diag.perfTime('feed.first.fetch', fetchMs);
      if (parseMs >= 0) {
        Diag.perfTime('feed.first.parse', parseMs);
      }
    }
    const fetched: number = Math.max(0, Math.round(fetchMs));
    const parsed: string = parseMs >= 0 ? Math.max(0, Math.round(parseMs)).toString() + 'ms' : '-';
    Diag.record('feed', 'load', ok, fetched + (parseMs > 0 ? parseMs : 0), 0, '', 0,
      kind + ' p' + page.toString() + ' fetch=' + fetched.toString() + 'ms parse=' + parsed +
      ' items=' + itemCount.toString() + (cacheHit ? ' cache=hit' : ' cache=miss'));
  }

  static imageMemHit(): void {
    Diag.perfCount('image.memHit');
  }

  static imageDiskHit(): void {
    Diag.perfCount('image.diskHit');
  }

  static imageNetworkLoad(): void {
    Diag.perfCount('image.network');
  }

  static imageInflightJoin(): void {
    Diag.perfCount('image.join');
  }

  static imageLoadDone(ok: boolean, durationMs: number): void {
    Diag.perfTime('image.load', durationMs);
    Diag.perfCount(ok ? 'image.loadOk' : 'image.loadFail');
  }

  static imagePreloadDone(ok: boolean, durationMs: number): void {
    Diag.perfTime('image.preload', durationMs);
    Diag.perfCount(ok ? 'image.preloadOk' : 'image.preloadFail');
  }

  static imageDownloadDone(ok: boolean, durationMs: number, duplicate: boolean): void {
    Diag.perfTime('image.download', durationMs);
    if (!ok) {
      Diag.perfCount('image.downloadFail');
    }
    if (duplicate) {
      Diag.perfCount('image.downloadDup');
    }
  }

  static imageNormalizeDone(ok: boolean, durationMs: number): void {
    Diag.perfTime('image.normalize', durationMs);
    if (!ok) {
      Diag.perfCount('image.normalizeFail');
    }
  }

  static imageDecodeDone(ok: boolean, durationMs: number): void {
    Diag.perfTime('image.decode', durationMs);
    if (!ok) {
      Diag.perfCount('image.decodeFail');
    }
  }

  private static playerKind(sourceKind: string): string {
    return sourceKind === 'offline' ? 'offline' : 'online';
  }

  private static playerKey(sourceKind: string, stage: string): string {
    return 'player.' + Diag.playerKind(sourceKind) + '.' + stage;
  }

  static playerSourceStart(sourceKind: string): void {
    Diag.perfCount(Diag.playerKey(sourceKind, 'start'));
  }

  static playerInitialized(sourceKind: string, durationMs: number): void {
    Diag.perfTime(Diag.playerKey(sourceKind, 'init'), durationMs);
  }

  static playerPrepared(sourceKind: string, durationMs: number): void {
    Diag.perfTime(Diag.playerKey(sourceKind, 'prepare'), durationMs);
    Diag.record('player', 'prepare', true, durationMs, 0, '', 0, Diag.playerKind(sourceKind));
  }

  static playerFirstPlay(sourceKind: string, durationMs: number): void {
    Diag.perfTime(Diag.playerKey(sourceKind, 'firstPlay'), durationMs);
    Diag.record('player', 'firstPlay', true, durationMs, 0, '', 0, Diag.playerKind(sourceKind));
  }

  static playerBufferStart(sourceKind: string): void {
    Diag.perfCount(Diag.playerKey(sourceKind, 'bufferStarts'));
  }

  static playerBufferEnd(sourceKind: string, durationMs: number): void {
    Diag.perfCount(Diag.playerKey(sourceKind, 'bufferEnds'));
    Diag.perfTime(Diag.playerKey(sourceKind, 'bufferTime'), durationMs);
    Diag.record('player', 'buffering', true, durationMs, 0, '', 0, Diag.playerKind(sourceKind));
  }

  /** 2300999 / 2300060 等 TLS/连接被重置；2300028 超时；其余归类为 other */
  static netFail(code: number, url: string, message: string = '', durationMs: number = 0): void {
    if (code === 2300999 || code === 2300060 || code === 2300047) {
      Diag.netBlocked++;
    } else if (code === 2300028) {
      Diag.netTimeout++;
    } else {
      Diag.netOther++;
    }
    Diag.record('network', 'request', false, durationMs, code, url, 0, message);
    console.warn('netFail code=' + code.toString() + ' url=' + Diag.hostOf(url));
    Diag.tick();
  }

  /** HTTP 层在挑战/最终响应时补一条脱敏事件。 */
  static netStage(stage: string, ok: boolean, durationMs: number, status: number, url: string,
    attempts: number = 0, detail: string = ''): void {
    Diag.record('network', stage, ok, durationMs, status, url, attempts, detail);
  }

  static parseEmptyPage(path: string): void {
    Diag.parseEmpty++;
    Diag.record('parser', 'parse', false, 0, 0, '', 0, 'empty ' + path);
    Diag.tick();
  }

  static commentFail(message: string): void {
    Diag.commentFailCount++;
    Diag.record('comment', 'request', false, 0, 0, '', 0, message);
    Diag.tick();
  }

  static playerError(message: string, code: number = 0, sourceKind: string = ''): void {
    Diag.playerErrorCount++;
    Diag.record('player', 'playback', false, 0, code, '', 0,
      (sourceKind.length > 0 ? sourceKind + ' · ' : '') + message);
    console.warn('player error code=' + code.toString() + ' ' + message);
    Diag.tick();
  }

  static setColdStart(ms: number): void {
    Diag.coldStartMs = ms;
    Diag.record('startup', 'loadContent', true, ms, 0, '', 0, 'window content loaded');
    console.info('cold start: ' + ms.toString() + 'ms');
    Diag.flush();
  }

  /** 首页第一批内容已可见时调用；只在本次进程记录第一次。 */
  static firstContentReady(): void {
    if (Diag.contentMeasured) {
      return;
    }
    const ms: number = Diag.launchAt > 0 ? Date.now() - Diag.launchAt : 0;
    if (ms <= 0) {
      return;
    }
    // 进程被挂起/长时间后台后恢复时，Date.now()-launchAt 会把数十秒/数分钟前的内容
    // 误记为“冷启动首内容耗时”（真机曾出现 2514962ms）。超过 2 分钟不再作为样本。
    if (ms > 120000) {
      Diag.contentMeasured = true;
      return;
    }
    Diag.contentMeasured = true;
    Diag.firstContentMs = ms;
    Diag.record('startup', 'firstContent', true, ms, 0, '', 0, 'home feed visible');
    Diag.flush();
  }

  static async setCrashNote(note: string): Promise<void> {
    Diag.crashNote = note;
    Diag.record('crash', 'system', false, 0, 0, '', 0, note);
    if (Diag.pref !== null) {
      try {
        await Diag.pref.put('crashNote', note);
        await Diag.pref.flush();
      } catch (e) {
        // 崩溃备注落盘失败不能影响主流程
      }
    }
  }

  private static perfCountOf(key: string): number {
    const stat: DiagPerfStat | undefined = Diag.findPerf(key);
    return stat !== undefined ? stat.count : 0;
  }

  private static timeText(key: string): string {
    const stat: DiagPerfStat | undefined = Diag.findPerf(key);
    if (stat === undefined || stat.count <= 0) {
      return '未记录';
    }
    return '平均 ' + Math.round(stat.totalMs / stat.count).toString() + ' ms · 最大 ' +
      Math.round(stat.maxMs).toString() + ' ms（' + stat.count.toString() + ' 次）';
  }

  private static bufferText(sourceKind: string): string {
    const starts: number = Diag.perfCountOf(Diag.playerKey(sourceKind, 'bufferStarts'));
    const ends: number = Diag.perfCountOf(Diag.playerKey(sourceKind, 'bufferEnds'));
    const stat: DiagPerfStat | undefined = Diag.findPerf(Diag.playerKey(sourceKind, 'bufferTime'));
    if (starts <= 0) {
      return '起播后缓冲：未记录';
    }
    const total: number = stat !== undefined ? Math.round(stat.totalMs) : 0;
    const max: number = stat !== undefined ? Math.round(stat.maxMs) : 0;
    return '起播后缓冲 ' + starts.toString() + ' 次 · 结束 ' + ends.toString() + ' 次 · 累计 ' +
      total.toString() + ' ms（单次最大 ' + max.toString() + ' ms）';
  }

  private static playerLines(label: string, sourceKind: string): string[] {
    const starts: number = Diag.perfCountOf(Diag.playerKey(sourceKind, 'start'));
    if (starts <= 0) {
      return [label + '：未记录'];
    }
    return [
      label + '：启动 ' + starts.toString() + ' 次',
      '  初始化 ' + Diag.timeText(Diag.playerKey(sourceKind, 'init')),
      '  准备 ' + Diag.timeText(Diag.playerKey(sourceKind, 'prepare')),
      '  首次播放 ' + Diag.timeText(Diag.playerKey(sourceKind, 'firstPlay')),
      '  ' + Diag.bufferText(sourceKind)
    ];
  }

  static summary(): string {
    const latest: DiagEvent | null = Diag.events.length > 0 ? Diag.events[Diag.events.length - 1] : null;
    const lines: string[] = [
      '网络失败：',
      '  连接被重置 ' + Diag.netBlocked.toString(),
      '  超时 ' + Diag.netTimeout.toString(),
      '  其他 ' + Diag.netOther.toString(),
      '解析空页：' + Diag.parseEmpty.toString(),
      '播放失败：' + Diag.playerErrorCount.toString(),
      '评论失败：' + Diag.commentFailCount.toString(),
      '窗口加载：' + Diag.durationText(Diag.coldStartMs),
      '首内容可见：' + Diag.durationText(Diag.firstContentMs),
      '最近崩溃/卡顿：' + (Diag.crashNote.length > 0 ? Diag.crashNote : '无记录'),
      '最近事件：' + Diag.events.length.toString() + ' 条' + (latest !== null ?
        ' · ' + latest.kind + '/' + latest.stage + ' ' + (latest.ok ? 'OK' : 'FAIL') : ''),
      '',
      '性能样本（累计，清空诊断可重置）'
    ];
    const feedStarts: number = Diag.perfCountOf('feed.first.starts');
    if (feedStarts > 0) {
      lines.push('Feed 首屏（首页/分类/搜索第 1 页）：' + feedStarts.toString() + ' 次 · 成功 ' +
        Diag.perfCountOf('feed.first.ok').toString() + ' · 失败 ' +
        Diag.perfCountOf('feed.first.fail').toString() + ' · 缓存命中 ' +
        Diag.perfCountOf('feed.first.cacheHit').toString());
      lines.push('  取数 ' + Diag.timeText('feed.first.fetch'));
      lines.push('  解析 ' + Diag.timeText('feed.first.parse'));
    } else {
      lines.push('Feed 首屏：未记录');
    }
    lines.push('图片：内存命中 ' + Diag.perfCountOf('image.memHit').toString() + ' · 磁盘命中 ' +
      Diag.perfCountOf('image.diskHit').toString() + ' · 网络取图 ' +
      Diag.perfCountOf('image.network').toString() + ' · 在途合并 ' +
      Diag.perfCountOf('image.join').toString());
    lines.push('  加载 ' + Diag.timeText('image.load'));
    lines.push('  下载 ' + Diag.timeText('image.download'));
    lines.push('  解密 ' + Diag.timeText('image.normalize') + ' · 解码 ' + Diag.timeText('image.decode'));
    lines.push('  预取：成功 ' + Diag.perfCountOf('image.preloadOk').toString() + ' / 失败 ' +
      Diag.perfCountOf('image.preloadFail').toString() + ' · 同 URL 并发重复下载 ' +
      Diag.perfCountOf('image.downloadDup').toString() + ' 次');
    lines.push('  失败：加载 ' + Diag.perfCountOf('image.loadFail').toString() + ' · 下载 ' +
      Diag.perfCountOf('image.downloadFail').toString() + ' · 解密 ' +
      Diag.perfCountOf('image.normalizeFail').toString() + ' · 解码 ' +
      Diag.perfCountOf('image.decodeFail').toString());
    const online: string[] = Diag.playerLines('在线播放', 'online');
    for (let i = 0; i < online.length; i++) {
      lines.push(online[i]);
    }
    const offline: string[] = Diag.playerLines('离线播放', 'offline');
    for (let i = 0; i < offline.length; i++) {
      lines.push(offline[i]);
    }
    return lines.join('\n');
  }

  /** 诊断耗时统一格式：短耗时用 ms，长耗时用秒，异常大值明确标注。 */
  private static durationText(ms: number): string {
    if (ms <= 0) {
      return '未记录';
    }
    if (ms > 600000) {
      return (ms / 1000).toFixed(1) + ' s（异常偏大）';
    }
    if (ms >= 10000) {
      return (ms / 1000).toFixed(2) + ' s';
    }
    return ms.toString() + ' ms';
  }

  static eventList(): DiagEvent[] {
    return Diag.events.slice(0);
  }

  static async clearAll(): Promise<void> {
    Diag.netBlocked = 0;
    Diag.netTimeout = 0;
    Diag.netOther = 0;
    Diag.parseEmpty = 0;
    Diag.playerErrorCount = 0;
    Diag.commentFailCount = 0;
    Diag.crashNote = '';
    Diag.coldStartMs = 0;
    Diag.firstContentMs = 0;
    Diag.events = [];
    Diag.contentMeasured = false;
    Diag.perfStats = [];
    Diag.dirty = 0;
    await Diag.flush();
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
      await Diag.pref.put('commentFail', Diag.commentFailCount);
      await Diag.pref.put('crashNote', Diag.crashNote);
      await Diag.pref.put('coldStart', Diag.coldStartMs);
      await Diag.pref.put('firstContent', Diag.firstContentMs);
      await Diag.pref.put('events', JSON.stringify(Diag.events));
      await Diag.pref.put('perfStats', JSON.stringify(Diag.perfStats));
      await Diag.pref.flush();
    } catch (e) {
      console.warn('Diag flush failed: ' + JSON.stringify(e));
    }
  }
}
