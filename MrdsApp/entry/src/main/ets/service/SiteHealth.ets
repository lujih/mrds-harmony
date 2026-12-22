import { DomainResolver } from './DomainResolver';

export class HealthItem {
  origin: string = '';
  ok: boolean = false;
  latency: number = 0;
}

export class HealthReport {
  items: HealthItem[] = [];
  best: string = '';
  bestLatency: number = 0;
}

/**
 * 线路健康探测：对给定候选逐个做「真实内容页」探测并计时。
 * 是否切换线路由调用方决定，服务本身不修改全局状态。
 */
export class SiteHealth {
  static async check(candidates: string[]): Promise<HealthReport> {
    const report: HealthReport = new HealthReport();
    const unique: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const origin: string = candidates[i].trim();
      if (origin.length > 0 && unique.indexOf(origin) < 0) {
        unique.push(origin);
      }
    }
    const items: HealthItem[] = [];
    for (let i = 0; i < unique.length; i++) {
      items.push(new HealthItem());
    }
    // 慢网下并发过多会互相抢带宽，把可用站点全部拖成超时；固定 3 路足够。
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (cursor < unique.length) {
        const idx: number = cursor;
        cursor++;
        items[idx] = await SiteHealth.probe(unique[idx]);
      }
    };
    const workers: Promise<void>[] = [];
    const parallel: number = Math.min(3, unique.length);
    for (let i = 0; i < parallel; i++) {
      workers.push(worker());
    }
    await Promise.all(workers);
    for (let i = 0; i < items.length; i++) {
      report.items.push(items[i]);
      if (items[i].ok && (report.best.length === 0 || items[i].latency < report.bestLatency)) {
        report.best = items[i].origin;
        report.bestLatency = items[i].latency;
      }
    }
    return report;
  }

  static itemOf(report: HealthReport, origin: string): HealthItem | null {
    for (let i = 0; i < report.items.length; i++) {
      if (report.items[i].origin === origin) {
        return report.items[i];
      }
    }
    return null;
  }

  private static async probe(origin: string): Promise<HealthItem> {
    const item: HealthItem = new HealthItem();
    item.origin = origin;
    const start: number = Date.now();
    try {
      const found: string = await DomainResolver.probeContent(origin, true);
      item.ok = found.length > 0;
    } catch (e) {
      item.ok = false;
    }
    item.latency = Date.now() - start;
    return item;
  }
}
